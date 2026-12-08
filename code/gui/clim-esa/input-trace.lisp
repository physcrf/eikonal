;;; INPUT-TRACE --- recent input events and focus transitions (DL1 D2).
;;;
;;; The GUI has no "what just happened" record: a hover bug is diagnosed by
;;; reading the source and guessing which transformation ran.  This file keeps
;;; the last N input events per frame in memory: time, type, pane, coordinates,
;;; focus kind/owner and, for document surfaces, the document position under the
;;; pointer.  It records **no key content** (only the event type), and nothing
;;; is written to disk.
;;;
;;; One writer (the event hook plus a few named transitions), many readers:
;;; DEV/REPL.SH --trace and the failure dump in DEV/AUDITS/AUDIT-SUPPORT.LISP.
(cl:in-package #:eikonal.editor.surface)

;;; ---------------------------------------------------------------------------
;;; Entries and the per-frame ring
;;; ---------------------------------------------------------------------------

(defparameter *input-trace-size* 256
  "Default number of events kept per frame; EIKONAL_INPUT_TRACE_SIZE overrides.")

(defun input-trace-size ()
  (let ((value (uiop:getenv "EIKONAL_INPUT_TRACE_SIZE")))
    (max 1
         (or (and value (plusp (length value))
                  (handler-case (parse-integer value :junk-allowed t) (error () nil)))
             *input-trace-size*))))

(defun input-trace-enabled-p ()
  "EIKONAL_INPUT_TRACE: unset/empty means on; 0 turns the ring off."
  (let ((value (uiop:getenv "EIKONAL_INPUT_TRACE")))
    (not (and value (plusp (length value)) (string= value "0")))))

(defstruct (input-trace-entry
             (:constructor make-input-trace-entry
                 (&key at ms type sheet x y focus chat-focus detail)))
  "One recorded input event; accessors are the read side of the ring.

AT is universal time, MS is the internal-time millisecond stamp used to order
events without a wall-clock jump."
  (at 0 :type integer)
  (ms 0 :type integer)
  (type nil :type symbol)
  (sheet nil)
  (x nil)
  (y nil)
  (focus nil)
  (chat-focus nil)
  (detail nil))

(defmethod print-object ((entry input-trace-entry) stream)
  (print-unreadable-object (entry stream :type t)
    (format stream "~a~@[ @~a,~a~]~@[ ~a~]"
            (input-trace-entry-type entry)
            (input-trace-entry-x entry)
            (input-trace-entry-y entry)
            (input-trace-entry-detail entry))))

(defstruct (input-trace-ring (:constructor %make-input-trace-ring))
  "Fixed-size vector ring; START is the oldest slot once COUNT = LIMIT."
  (limit 256 :type fixnum)
  (entries (make-array 256 :initial-element nil))
  (start 0 :type fixnum)
  (count 0 :type fixnum))

(defun make-input-trace-ring (&optional (limit (input-trace-size)))
  (%make-input-trace-ring :limit limit
                          :entries (make-array limit :initial-element nil)))

(defun %ring-push (ring entry)
  "Add ENTRY, overwriting the oldest once the ring is full."
  (let* ((limit (input-trace-ring-limit ring))
         (entries (input-trace-ring-entries ring))
         (count (input-trace-ring-count ring))
         (start (input-trace-ring-start ring)))
    (if (< count limit)
        (progn
          (setf (aref entries (mod (+ start count) limit)) entry)
          (incf (input-trace-ring-count ring)))
        (progn
          (setf (aref entries start) entry)
          (setf (input-trace-ring-start ring) (mod (1+ start) limit))))
    entry))

(defun %ring-list (ring limit)
  "Newest-first entries, at most LIMIT."
  (let* ((count (input-trace-ring-count ring))
         (start (input-trace-ring-start ring))
         (entries (input-trace-ring-entries ring))
         (size (min limit count)))
    (loop for i from 0 below size
          for index = (mod (+ start (- count 1 i)) (input-trace-ring-limit ring))
          collect (aref entries index))))

(defvar *input-traces* (make-hash-table :test #'eq)
  "frame -> INPUT-TRACE-RING.")
(defvar *input-trace-lock* (eikonal.clim.sys:make-lock "eikonal input trace")
  "One lock for all frames; appends are short and readers copy out.")
(defvar *input-trace-motion-last* (make-hash-table :test #'eq)
  "frame -> INPUT-TRACE-MOTION, for motion throttling.")
(defvar *input-trace-motion-lock*
  (eikonal.clim.sys:make-lock "eikonal input trace motion")
  "Guards *INPUT-TRACE-MOTION-LAST*; separate from the ring lock so a motion
  sample can decide and publish without nesting two locks.")

(defstruct (input-trace-motion (:constructor make-input-trace-motion
                                             (&key at x y sheet)))
  (at 0 :type integer)
  (x 0 :type integer)
  (y 0 :type integer)
  (sheet nil))

(defun %input-trace-now-ms ()
  (round (* 1000 (/ (get-internal-real-time)
                    internal-time-units-per-second))))

(defmacro with-input-trace-guard (&body body)
  "Best-effort evaluation for TRACE hooks.

Tracing is an observability side channel: a missing frame slot or a layout that
is still being built must never turn a key press into an error.  This is the one
place that swallows; callers stay readable."
  `(handler-case (progn ,@body) (error () nil)))

(defun %input-trace-frame (sheet)
  "The eikonal frame SHEET belongs to, or NIL.

Panes carry their frame slot.  Key events arrive on the top-level sheet, whose
reader may not exist; the command loop binds EIKONAL.CLIM:*APPLICATION-FRAME*
while waiting for input, so fall back to that."
  (or (with-input-trace-guard (eikonal.clim:pane-frame sheet))
      (let ((frame (and (boundp 'eikonal.clim:*application-frame*)
                        (symbol-value 'eikonal.clim:*application-frame*))))
        (and (typep frame 'eikonal) frame))))

(defun record-input-trace (frame type &key sheet x y detail)
  "Prepend one event to FRAME's ring; answer the entry (or NIL when off)."
  (when (and frame (input-trace-enabled-p))
    (let ((entry (make-input-trace-entry
                  :at (get-universal-time)
                  :ms (%input-trace-now-ms)
                  :type type
                  :sheet (and sheet (class-name (class-of sheet)))
                  :x x
                  :y y
                  :focus (with-input-trace-guard
                           (let ((target (eikonal.editor.surface:focus-target frame)))
                             (list :kind (eikonal.editor.surface:focus-target-kind target)
                                   :owner (focus-target-owner target)
                                   :pane (and (focus-target-pane target)
                                              (class-name
                                               (class-of (focus-target-pane target)))))))
                  :chat-focus (with-input-trace-guard (frame-chat-focus frame))
                  :detail detail)))
      (eikonal.clim.sys:with-lock-held (*input-trace-lock*)
        (let ((ring (or (gethash frame *input-traces*)
                        (setf (gethash frame *input-traces*)
                              (make-input-trace-ring)))))
          (%ring-push ring entry)))
      entry)))

(defun input-trace-entry-plist (entry)
  "The wire/dump shape of one entry; structs do not leak into the protocol."
  (list :at (input-trace-entry-at entry)
        :ms (input-trace-entry-ms entry)
        :type (input-trace-entry-type entry)
        :sheet (input-trace-entry-sheet entry)
        :x (input-trace-entry-x entry)
        :y (input-trace-entry-y entry)
        :focus (input-trace-entry-focus entry)
        :chat-focus (input-trace-entry-chat-focus entry)
        :detail (input-trace-entry-detail entry)))

(defun input-trace-entries (frame &key (limit 20))
  "Newest-first INPUT-TRACE-ENTRY structs for FRAME, at most LIMIT."
  (when frame
    (eikonal.clim.sys:with-lock-held (*input-trace-lock*)
      (let ((ring (gethash frame *input-traces*)))
        (when ring
          (%ring-list ring (or limit (input-trace-ring-limit ring))))))))

(defun input-trace-entries-plist (frame &key (limit 20))
  "Newest-first plists, for the socket and the failure dump."
  (mapcar #'input-trace-entry-plist (input-trace-entries frame :limit limit)))

(defun clear-input-trace (frame)
  "Forget FRAME's ring and motion throttle; called when a frame is unregistered."
  (eikonal.clim.sys:with-lock-held (*input-trace-lock*)
    (remhash frame *input-traces*))
  (eikonal.clim.sys:with-lock-held (*input-trace-motion-lock*)
    (remhash frame *input-trace-motion-last*))
  t)

(defun note-input-trace-transition (frame kind &key detail)
  "Record a named state transition (focus, composer, session) on FRAME."
  (record-input-trace frame :transition :detail (list* :kind kind detail)))

;;; ---------------------------------------------------------------------------
;;; Hit information: coordinates -> document position
;;; ---------------------------------------------------------------------------

(defun %input-trace-hit (pane x y)
  "For a document surface, the document position under (X, Y); else NIL.

This is exactly the mapping a hover bug needs: coordinates in, block path and
character index out -- no need to re-derive the transformation by reading the
paint code."
  (when (and (typep pane 'eikonal.editor.surface:document-surface-pane) x y)
    (with-input-trace-guard
      (let ((layout (eikonal.editor.surface:document-surface-pane-layout pane))
            (document (eikonal.editor.surface:document-surface-document pane)))
        (when (and layout document)
          (let ((position (eikonal.editor.surface:document-surface-position-at-pixel-position
                           document layout x y pane)))
            (when position
              (list :index (doc:document-position-index position)
                    :offset (doc:document-position-offset position)
                    :path (doc:document-position-path position)))))))))

;;; ---------------------------------------------------------------------------
;;; Event hooks
;;; ---------------------------------------------------------------------------

(defun %input-trace-note-motion (frame sheet x y)
  "Publish a new motion sample for FRAME when it differs enough; answer T when
the caller should also append a ring entry.

Read and write share *INPUT-TRACE-MOTION-LOCK*: two frames' event loops would
otherwise mutate one hash table concurrently (SBCL hash tables are not safe for
concurrent writes).
"
  (eikonal.clim.sys:with-lock-held (*input-trace-motion-lock*)
    (let ((last (gethash frame *input-trace-motion-last*)))
      (when (or (null last)
                (not (eq (input-trace-motion-sheet last) sheet))
                (>= (abs (- x (input-trace-motion-x last))) 2)
                (>= (abs (- y (input-trace-motion-y last))) 2)
                (>= (- (%input-trace-now-ms) (input-trace-motion-at last)) 100))
        (setf (gethash frame *input-trace-motion-last*)
              (make-input-trace-motion :at (%input-trace-now-ms)
                                       :x x :y y :sheet sheet))
        t))))

(defun %input-trace-pointer (sheet event type)
  (let* ((frame (%input-trace-frame sheet))
         ;; CLIM 的指针坐标可能是实数（缩放/子像素）：trace 按整像素记，槽类型是
         ;; INTEGER，不 round 会在事件分发里抛 TYPE-ERROR（2026-11-21 由
         ;; check-document-surface 的 float 坐标触发）。
         (x (round (eikonal.clim:pointer-event-x event)))
         (y (round (eikonal.clim:pointer-event-y event))))
    (when frame
      (if (eq type :motion)
          (when (%input-trace-note-motion frame sheet x y)
            (record-input-trace frame :motion
                                :sheet sheet :x x :y y
                                :detail (%input-trace-hit sheet x y)))
          (record-input-trace frame type
                              :sheet sheet :x x :y y
                              :detail (append
                                       (list :button (with-input-trace-guard
                                                       (eikonal.clim:pointer-event-button event)))
                                       (%input-trace-hit sheet x y)))))))

(defmethod eikonal.clim:handle-event :before
    ((sheet eikonal.clim:sheet) (event eikonal.clim:pointer-motion-event))
  (%input-trace-pointer sheet event :motion))

(defmethod eikonal.clim:handle-event :before
    ((sheet eikonal.clim:sheet) (event eikonal.clim:pointer-button-press-event))
  (%input-trace-pointer sheet event :button))

(defmethod eikonal.clim:handle-event :before
    ((sheet eikonal.clim:sheet) (event eikonal.clim.extensions:pointer-scroll-event))
  (%input-trace-pointer sheet event :scroll))

(defmethod eikonal.clim:handle-event :before
    ((sheet eikonal.clim:sheet) (event eikonal.clim:key-press-event))
  "Keys are recorded as a type only (DL1: no key content on disk or in a dump)."
  (let ((frame (%input-trace-frame sheet)))
    (when frame
      (record-input-trace frame :key :sheet sheet
                          :detail '(:key-content :withheld)))))
