;;; EVAL.LISP --- structured eval entry (EP1 A0).
;;;
;;; One request type and one result type for human eval, agent tools, pages and
;;; config.  A0 implements the live/worker path and the result protocol; child
;;; image dispatch lands in RP1 A1.  The important part for the agent is that
;;; the result is a value (condition, restarts, output, image identity), not a
;;; prose string that has to be parsed again.
;;;
;;; Thread rule: only the frame thread may touch buffers, CLIM sheets or panes.
;;; `:worker` is for pure Lisp; `:frame` goes through EDITOR-CALL-ON-FRAME.
;;; `:child` is reserved for A1 and answers a failed result, not a silent
;;; fallback to the live image.
(cl:in-package #:eikonal.editor.platform)

(require :sb-posix)

(defvar *eval-log-hook* nil
  "Function (RESULT FORM-TEXT) called after EVAL-STRING/EVAL-BATCH.

EVAL-LOG.LISP installs the append-only shared log; NIL means logging is off.")

(defvar *eval-approval* :none
  "The approval kind of the eval currently being logged.

PLATFORM-LISP-EVAL / PLATFORM-LISP-EVAL-BATCH bind this around EVAL-STRING /
EVAL-BATCH, so an entry can say whether the form ran after a per-call approval
(:ASK) or under a session grant (:SESSION).  A human REPL form leaves :NONE.
Declared here, before those callers compile, so the binding is dynamic.")

(defvar *eval-session-id* nil
  "The session key of the eval currently running.

The shared eval log reads it, so a line can say which conversation produced it.
NIL means the caller did not name a session (a human REPL form, or a socket
path that records the session after the fact).")

;;; ---------------------------------------------------------------------------
;;; Sessions: the package/history/transcript that survives one-shot calls
;;; ---------------------------------------------------------------------------
;;;
;;; A session is per conversation, not per image: socket clients name one
;;; explicitly ("default" unless told otherwise), the in-image agent keys one
;;; per chat session ("chat:<chat-session-id>") and falls back to "default" when
;;; there is no chat session.  EVAL-STRING keeps the package a form leaves in
;;; `*package*`, so `(in-package ...)` persists to the next call in the same
;;; session -- that is the gap this layer closes.
;;;
;;; A session is NOT an image rollback: definitions, loaded systems and global
;;; variables live in the image.  RESET only clears the session's package,
;;; history and transcript cursor; restart the image for a clean world.

(defparameter *eval-session-history-limit* 50
  "How many eval entries each session keeps (socket history).")

(defparameter *eval-session-transcript-limit* 200
  "How many transcript entries each session keeps (newest first).")

(defparameter *eval-session-limit* 64
  "Maximum live sessions; the least recently used is evicted beyond this.")

(defun %eval-shorten-text (value &optional (limit 1000))
  "Printed VALUE, bounded and forced onto one line.

Shared by the eval log and the session transcript: one entry per line is the
file/read contract, and a form that prints a newline would split an entry."
  (when value
    (let* ((text (princ-to-string value))
           (text (subseq text 0 (min (length text) limit))))
      (substitute #\Space #\Newline
                  (substitute #\Space #\Return
                              (substitute #\Space #\Tab text))))))

(defstruct (eval-session (:constructor make-eval-session (name)))
  (name "default" :type string)
  ;; Package name (string) left by the last successful or failed eval; NIL
  ;; means "use CL-USER".
  (package nil)
  (history '())
  (transcript '())
  ;; SP1: whether this session was read back from disk, and whether the last
  ;; snapshot write succeeded.  Neither is authority: the file is a cache of
  ;; the transcript, and definitions still live in the image.
  (restored nil)
  (persisted nil)
  ;; One lock per session: evals in the same conversation serialize, different
  ;; conversations do not share a lock.  *EVAL-SESSION-LOCK* only guards the
  ;; session table itself.
  (lock (eikonal.clim.sys:make-recursive-lock "eikonal eval session")
        :read-only t)
  (created (get-universal-time) :type integer)
  (updated (get-universal-time) :type integer))

(defvar *eval-sessions* (make-hash-table :test #'equal)
  "session name -> EVAL-SESSION.")
(defvar *eval-session-lock* (eikonal.clim.sys:make-lock "eikonal eval sessions")
  "Guards *EVAL-SESSIONS* only; each session's state uses its own lock.")

(defun %eval-session-key (name)
  "NAME as a session key; NIL/empty means the shared \"default\" session."
  (let ((name (and name (string name))))
    (if (and name (plusp (length name))) name "default")))

;;; ---------------------------------------------------------------------------
;;; SP1: transcript persistence
;;; ---------------------------------------------------------------------------
;;;
;;; What survives a restart is "what this conversation did" (package plus
;;; transcript), never definitions: those still live in the image.  A snapshot is
;;; written whole, through a temporary file plus rename, so a crash cannot
;;; truncate the previous copy.  Reading it back evaluates nothing and never
;;; replays automatically; LISP-SESSION-REPLAY is the explicit, gated operation.

(defparameter *eval-session-store-directory-name* "agent-eval-sessions/")
(defparameter *eval-session-store-version* 1)
(defparameter *eval-session-evict-idle-seconds* 5
  "Only evict sessions whose UPDATED is this old.

There is no portable try-lock for the per-session lock here, so an active eval
is protected by the stamp it refreshes at the start (and while it records).")

(defun %eval-session-store-directory ()
  (merge-pathnames *eval-session-store-directory-name*
                   (eikonal.chat:chat-state-directory)))

(defun %eval-session-fnv (string &optional (basis #x811c9dc5))
  "FNV-1a 32-bit of STRING's char codes (the workspace anchor's algorithm)."
  (eikonal.util:fnv1a-32 string :basis basis))

(defun %eval-session-store-name (name)
  "File name for session NAME; DEFAULT keeps its readable name."
  (if (string= name "default")
      "default.sexp"
      (format nil "~8,'0x-~8,'0x.sexp"
              (%eval-session-fnv name)
              ;; A second, independent 32-bit value makes an accidental
              ;; collision between two conversation keys practically impossible.
              (%eval-session-fnv name #x9e3779b9))))

(defun %eval-session-file (session)
  (merge-pathnames (%eval-session-store-name (eval-session-name session))
                   (%eval-session-store-directory)))

(defun %eval-session-snapshot (session)
  (list :version *eval-session-store-version*
        :key (eval-session-name session)
        :package (eval-session-package session)
        :updated (eval-session-updated session)
        :entries (eval-session-transcript session)))

(defun %eval-session-write (session)
  "Write SESSION's transcript snapshot; answer the path, or NIL on failure.

I/O errors are swallowed (like EVAL-LOG): a full disk must not break the eval
that is being recorded.  PERSISTED on the session says whether it worked."
  (handler-case
      (let* ((path (%eval-session-file session))
             (directory (uiop:pathname-directory-pathname path))
             (temporary (merge-pathnames
                         (format nil ".~a.tmp-~a-~a"
                                 (file-namestring path)
                                 (sb-posix:getpid)
                                 (random 1000000))
                         directory)))
        (ensure-directories-exist path)
        (handler-case (sb-posix:chmod (namestring directory) #o700)
          (error () nil))
        (with-open-file (out temporary :direction :output
                                       :if-exists :supersede
                                       :if-does-not-exist :create
                                       :external-format :utf-8)
          (let ((*print-readably* t)
                (*print-circle* t)
                (*print-pretty* nil))
            (write (%eval-session-snapshot session) :stream out)
            (terpri out))
          (force-output out))
        (handler-case (sb-posix:chmod (namestring temporary) #o600)
          (error () nil))
        (rename-file temporary path)
        (setf (eval-session-persisted session) t)
        path)
    (error ()
      (setf (eval-session-persisted session) nil)
      nil)))

(defun %eval-session-entry-readable-p (entry)
  "A transcript entry from an older/future writer that is safe to read back."
  (and (listp entry)
       (integerp (getf entry :time))
       (getf entry :status)
       (or (null (getf entry :form)) (stringp (getf entry :form)))))

(defun %eval-session-corrupt (path)
  "Rename an unreadable snapshot to PATH.corrupt; keep the newest one."
  (let ((corrupt (merge-pathnames
                  (concatenate 'string (file-namestring path) ".corrupt")
                  (uiop:pathname-directory-pathname path))))
    (when (probe-file corrupt)
      (handler-case (delete-file corrupt) (error () nil)))
    (handler-case (rename-file path corrupt) (error () nil))))

(defun %eval-session-restore (session)
  "Read SESSION's snapshot into the fresh session object; answer true when used.

A bad shape is renamed to .corrupt and the session starts empty.  A key/version
mismatch is left alone (another writer owns that file); it is not corruption.
No form is evaluated."
  (let* ((path (%eval-session-file session))
         (snapshot (and (probe-file path)
                        (handler-case
                            (with-open-file (in path :external-format :utf-8)
                              (let ((*read-eval* nil))
                                (read in nil nil)))
                          (error () :unreadable)))))
    (cond
      ((null snapshot) nil)
      ((eq snapshot :unreadable)
       (%eval-session-corrupt path)
       nil)
      ((not (and (listp snapshot)
                 (eql (getf snapshot :version) *eval-session-store-version*)
                 (equal (getf snapshot :key) (eval-session-name session))))
       ;; A hash collision or a newer format: do not rename somebody else's
       ;; file, and do not pretend the session was restored.
       nil)
      ((not (and (or (null (getf snapshot :package))
                     (stringp (getf snapshot :package)))
                 (listp (getf snapshot :entries))
                 (every #'%eval-session-entry-readable-p
                        (getf snapshot :entries))))
       (%eval-session-corrupt path)
       nil)
      (t
       (let* ((entries (getf snapshot :entries))
              (entries (subseq entries
                               0 (min (length entries)
                                      *eval-session-transcript-limit*)))
              (package (getf snapshot :package))
              (package (and package (find-package package))))
         (setf (eval-session-transcript session) entries
               (eval-session-package session) (and package (package-name package))
               (eval-session-updated session)
               (or (getf snapshot :updated) (get-universal-time))
               (eval-session-restored session) t
               (eval-session-persisted session) t)
         t)))))

(defun %eval-session-evict-excess ()
  "Drop least-recently-used sessions above *EVAL-SESSION-LIMIT*.

The caller holds *EVAL-SESSION-LOCK*.  A session whose eval is still running is
not a candidate: EVAL-SESSION-EVAL-STRING refreshes UPDATED before evaluating,
so requiring the stamp to be older than *EVAL-SESSION-EVICT-IDLE-SECONDS* keeps
an in-flight conversation out of the LRU.  If every session is that recent the
table may temporarily exceed the limit; that is safer than evicting work."
  (let ((cutoff (- (get-universal-time) *eval-session-evict-idle-seconds*)))
    (loop while (> (hash-table-count *eval-sessions*) *eval-session-limit*)
          do (let ((oldest nil)
                   (oldest-time most-positive-fixnum))
               (maphash (lambda (name session)
                          (let ((updated (eval-session-updated session)))
                            (when (and (< updated cutoff)
                                       (< updated oldest-time))
                              (setf oldest-time updated
                                    oldest name))))
                        *eval-sessions*)
               (if oldest
                   (remhash oldest *eval-sessions*)
                   (return))))))

(defun find-eval-session (name &key (create t))
  "The session called NAME (created on demand unless CREATE is NIL)."
  (let ((name (%eval-session-key name)))
    (eikonal.clim.sys:with-lock-held (*eval-session-lock*)
      (or (gethash name *eval-sessions*)
          (when create
            (let ((session (make-eval-session name)))
              ;; SP1: a new process picks up package/transcript from the last
              ;; snapshot.  This reads data only; nothing is evaluated.
              (handler-case (%eval-session-restore session) (error () nil))
              (setf (gethash name *eval-sessions*) session)
              (%eval-session-evict-excess)
              session))))))

(defun eval-session-package-name (name)
  "The package designator stored on session NAME, or NIL."
  (let ((session (find-eval-session name :create nil)))
    (and session (eval-session-package session))))

(defun %eval-session-package (session package)
  "Package object for an eval: explicit PACKAGE, else the session's, else CL-USER."
  (or (and package (find-package package))
      (and (eval-session-package session)
           (find-package (eval-session-package session)))
      (find-package :cl-user)
      *package*))

(defun %eval-session-record (session package form result approval)
  "Record the plist RESULT and its FORM on SESSION; caller holds its lock.

PACKAGE is the package the eval was asked to start in; RESULT's :PACKAGE wins,
because `(in-package ...)` inside the form is exactly the state that must
persist.  HISTORY keeps the socket's old shape; TRANSCRIPT adds output, the
condition message, approval kind and the package, newest first."
  (let* ((result-package (getf result :package))
         (home (or (and result-package (find-package result-package))
                   (and package (find-package package))
                   (and (eval-session-package session)
                        (find-package (eval-session-package session))))))
    (when home
      (setf (eval-session-package session) (package-name home)))
    (setf (eval-session-updated session) (get-universal-time))
    (let ((condition (getf result :condition)))
      (push (list :time (get-universal-time)
                  :source (getf result :source)
                  :form form
                  :status (getf result :status)
                  :package (and home (package-name home))
                  :printed (%eval-shorten-text (getf result :printed))
                  :output (%eval-shorten-text (getf result :output))
                  :condition (and condition
                                  (if (stringp condition)
                                      (%eval-shorten-text condition)
                                      (%eval-shorten-text
                                       (getf condition :message))))
                  :approval approval
                  :duration-ms (getf result :duration-ms))
            (eval-session-transcript session)))
    (when (> (length (eval-session-transcript session))
             *eval-session-transcript-limit*)
      (setf (eval-session-transcript session)
            (subseq (eval-session-transcript session)
                    0 *eval-session-transcript-limit*)))
    (push (list :at (get-universal-time)
                :form form
                :status (getf result :status)
                :duration-ms (getf result :duration-ms)
                :printed (getf result :printed))
          (eval-session-history session))
    (when (> (length (eval-session-history session))
             *eval-session-history-limit*)
      (setf (eval-session-history session)
            (subseq (eval-session-history session)
                    0 *eval-session-history-limit*)))
    ;; SP1: one snapshot per record.  The session lock is held, so two evals in
    ;; the same conversation cannot write the file concurrently; I/O failures are
    ;; swallowed by %EVAL-SESSION-WRITE and leave PERSISTED false.
    (%eval-session-write session))
  session)

(defun note-eval-session (name package form result)
  "Record one eval/compile result on session NAME; answer the session.

RESULT is the stable plist (or a compile-file plist); PACKAGE is the package the
request asked for, used when the result does not name one."
  (let ((session (find-eval-session name)))
    (when session
      (eikonal.clim.sys:with-recursive-lock-held ((eval-session-lock session))
        (%eval-session-record session package form result *eval-approval*)))
    session))

(defun eval-session-eval-string (name form-string
                                 &key (source :tool) (caller :agent) package
                                      (thread :worker) (timeout 15)
                                      (approval :none) restart read-eval check)
  "Evaluate FORM-STRING in session NAME, then record it and answer the result.

The session lock covers the eval, so two calls in one conversation cannot
interleave package changes.  `(in-package ...)` persists because the result
carries the package the form left behind (see %EVAL-FORM-NOW)."
  (let ((session (find-eval-session name)))
    (eikonal.clim.sys:with-recursive-lock-held ((eval-session-lock session))
      (setf (eval-session-updated session) (get-universal-time))
      (let ((*eval-session-id* (eval-session-name session))
            (*eval-approval* approval))
        (let ((result (eval-string form-string
                                   :source source
                                   :caller caller
                                   :thread thread
                                   :policy :live
                                   :package (%eval-session-package session package)
                                   :timeout timeout
                                   :approval approval
                                   :restart restart
                                   :read-eval read-eval
                                   :check check)))
          (%eval-session-record session package form-string
                                (eval-result-plist result) approval)
          result)))))

(defun eval-session-eval-batch (name strings &key (source :tool) (caller :agent)
                                                 package (thread :worker)
                                                 (timeout 15) (approval :none) check)
  "Read and evaluate STRINGS in session NAME; record one entry per form.

Each string is read in the package the previous result left behind, so
`(in-package :foo)` really changes where the next `(defun ...)` interns, exactly
as LOAD/REPL would.  PACKAGE only seeds the first form.  The aggregate answer is
the same EVAL-RESULT shape EVAL-BATCH builds."
  (let ((session (find-eval-session name)))
    (eikonal.clim.sys:with-recursive-lock-held ((eval-session-lock session))
      (setf (eval-session-updated session) (get-universal-time))
      (let* ((*eval-session-id* (eval-session-name session))
             (*eval-approval* approval)
             (package (%eval-session-package session package))
             (start (%eval-now-ms))
             (results
               (loop for text in strings
                     ;; Read here, not upfront: the reader must see the package
                     ;; the previous form left behind.
                     for form = (let ((*package* package))
                                  (%read-batch-form text))
                     for result = (eval-form form
                                             :source source
                                             :caller caller
                                             :package package
                                             :thread thread
                                             :policy :live
                                             :timeout timeout
                                             :approval approval
                                             :check check)
                     do (let ((next (eval-result-package result)))
                          (when next
                            (setf package (or (find-package next) package))))
                     collect result))
             (aggregate
               (%eval-batch-result
                results start source
                (and results (eval-result-package (car (last results)))))))
        (loop for entry in results
              for text in strings
              do (%eval-session-record session nil text
                                       (eval-result-plist entry) approval))
        (when *eval-log-hook*
          (funcall *eval-log-hook* aggregate nil))
        aggregate))))

(defun eval-session-plist (name)
  "Session NAME as a plist (created on demand); answers NIL for an empty name."
  (let ((session (find-eval-session name)))
    (when session
      (list :name (eval-session-name session)
            :package (eval-session-package session)
            :created (eval-session-created session)
            :updated (eval-session-updated session)
            :history-count (length (eval-session-history session))
            :transcript-count (length (eval-session-transcript session))
            ;; SP1: whether the snapshot was read back, and whether the last
            ;; write worked.  Neither is an image-rollback promise.
            :restored (and (eval-session-restored session) t)
            :persisted (and (eval-session-persisted session) t)
            :store-path (namestring (%eval-session-file session))))))

(defun eval-session-history-entries (name &key (limit 20))
  "Newest-first eval entries recorded on session NAME."
  (let ((session (find-eval-session name :create nil)))
    (when session
      (eikonal.clim.sys:with-recursive-lock-held ((eval-session-lock session))
        (let ((history (eval-session-history session)))
          (subseq history 0 (min (or limit 20) (length history))))))))

(defun eval-session-transcript-summary (name &key (limit 20) (offset 0))
  "Newest-first transcript entries of session NAME, with a total count."
  (let ((session (find-eval-session name :create nil)))
    (if (null session)
        (list :name (%eval-session-key name) :total 0 :entries '())
        (eikonal.clim.sys:with-recursive-lock-held ((eval-session-lock session))
          (let* ((transcript (eval-session-transcript session))
                 (total (length transcript))
                 (start (min (or offset 0) total))
                 (end (min (+ start (or limit 20)) total)))
            (list :name (eval-session-name session)
                  :package (eval-session-package session)
                  :total total
                  :offset start
                  :entries (subseq transcript start end)))))))

(defun eval-session-reset (name &key (keep-transcript t))
  "Reset session NAME's package and history; answer the new state.

The transcript is audit, not mutable state, so it is kept by default with one
:RESET marker appended.  Definitions, loaded systems and global variables are
NOT touched; this is not an image rollback.
"
  (let ((session (find-eval-session name)))
    (eikonal.clim.sys:with-recursive-lock-held ((eval-session-lock session))
      (setf (eval-session-package session) nil
            (eval-session-history session) '()
            (eval-session-updated session) (get-universal-time))
      (unless keep-transcript
        (setf (eval-session-transcript session) '()))
      (when keep-transcript
        (push (list :time (get-universal-time)
                    :source :session
                    :form "(reset)"
                    :status :reset
                    :package nil
                    :printed nil
                    :output nil
                    :condition nil
                    :approval :none
                    :duration-ms 0)
              (eval-session-transcript session))
        (when (> (length (eval-session-transcript session))
                 *eval-session-transcript-limit*)
          (setf (eval-session-transcript session)
                (subseq (eval-session-transcript session)
                        0 *eval-session-transcript-limit*))))
      (%eval-session-write session)
      (list :status :ok
            :name (eval-session-name session)
            :package nil
            :transcript-kept (and keep-transcript t)
            :history-count 0
            :transcript-count (length (eval-session-transcript session))))))

;;; ---------------------------------------------------------------------------
;;; Conditions and values
;;; ---------------------------------------------------------------------------

(define-condition eval-error (base:eikonal.error)
  ((text :initarg :text :initform nil :reader eval-error-text))
  (:documentation "Base condition for the eval protocol."))

(define-condition incomplete-form (eval-error)
  ()
  (:report
   (lambda (condition stream)
     (format stream "Incomplete form~@[ in ~s~]" (eval-error-text condition))))
  (:documentation "A reader stopped before the form was complete."))

(define-condition eval-read-error (eval-error)
  ((position :initarg :position :initform nil :reader eval-read-error-position))
  (:report
   (lambda (condition stream)
     (format stream "Trailing or unreadable content~@[ at ~a~]"
             (eval-read-error-position condition))))
  (:documentation "The string held more than one form, or trailing junk."))

(define-condition eval-child-not-implemented (eval-error)
  ()
  (:report (lambda (condition stream)
             (declare (ignore condition))
             (format stream "Child-image eval is not implemented yet (RP1 A1).")))
  (:documentation "A0 answers this instead of silently evaluating in the live image."))

(define-condition eval-timeout (eval-error)
  ()
  (:report (lambda (condition stream)
             (declare (ignore condition))
             (format stream "Eval timed out (child, worker, or editor frame).")))
  (:documentation "The child process, a :WORKER form, or a :FRAME form exceeded
the request timeout.  For :FRAME the timer covers only the form itself, never
the frame thread's other work (see the :FRAME branch of EVAL)."))

(define-condition eval-cancelled (eval-error)
  ()
  (:report (lambda (condition stream)
             (declare (ignore condition))
             (format stream "Eval cancelled by Stop.")))
  (:documentation "A running :WORKER form was interrupted by the global Stop."))

(define-condition eval-child-error (eval-error)
  ((message :initarg :message :initform "child failed" :reader eval-child-error-message))
  (:report (lambda (condition stream)
             (format stream "Child eval failed: ~a" (eval-child-error-message condition))))
  (:documentation "The child process exited or produced no response."))

(define-condition eval-denied (eval-error)
  ((reason :initarg :reason :initform "denied" :reader eval-denied-reason))
  (:report (lambda (condition stream)
             (format stream "Eval denied: ~a" (eval-denied-reason condition))))
  (:documentation "Approval or policy refused the request."))

(define-condition eval-frame-error (eval-error)
  ((reason :initarg :reason :initform "frame eval failed"
           :reader eval-frame-error-reason)
   (cause :initarg :cause :initform nil :reader eval-frame-error-cause))
  (:report (lambda (condition stream)
             (format stream "Frame eval failed: ~a"
                     (eval-frame-error-reason condition))))
  (:documentation "The frame handoff itself failed (timeout, busy, no process).

CAUSE keeps the original condition so the wire result can say what really
happened instead of flattening it to one string."))

(defstruct (eval-request
             (:constructor make-eval-request
                 (&key form source caller package readtable buffer mode thread
                       policy timeout approval restart generation source-hash
                       save-first)))
  (form nil)
  (source :tool)
  (caller :human)
  (package *package*)
  (readtable *readtable*)
  (buffer nil)
  (mode nil)
  (thread nil)
  (policy :live)
  (timeout 5)
  (approval :none)
  (restart nil)
  (generation nil)
  (source-hash nil)
  (save-first nil))

(defstruct (eval-result
             (:constructor %make-eval-result
                 (&key (status :ok) values printed output condition restarts
                       backtrace warnings image duration source form batch package
                       replay change)))
  (status :ok)
  (values nil)
  (printed "")
  (output "")
  (condition nil)
  (restarts nil)
  (backtrace nil)
  (warnings nil)
  (image nil)
  (duration 0)
  (source :tool)
  (form nil)
  (batch nil)
  ;; Package name the form left behind; NIL when the image did not report one
  ;; (a child result from an older worker, or a path that never evaluated).
  (package nil)
  ;; IM2: child replay summary (:COUNT :FAILED ...), only on :CHILD results that
  ;; asked for a replay.  NIL means no replay was requested.
  (replay nil)
  ;; IS1.0: the image change this eval produced (nil for :child results).
  (change nil))

(defmethod print-object ((result eval-result) stream)
  (print-unreadable-object (result stream :type t)
    (format stream "~a~@[ ~a~] ~dms"
            (eval-result-status result)
            (and (eval-result-condition result)
                 (type-of (eval-result-condition result)))
            (eval-result-duration result))))

;;; ---------------------------------------------------------------------------
;;; Small helpers
;;; ---------------------------------------------------------------------------

(defun %eval-now-ms ()
  (round (* 1000 (/ (get-internal-real-time) internal-time-units-per-second))))

(defun %eval-image ()
  "The image identity an agent needs: boot mode, counters, drift and suspect.

U0: this used to return one generation number plus three NIL placeholders and
a list that mixed file paths with system names.  IMAGE-IDENTITY is now the one
source; it is cheap (no whole-tree hash), so every result can carry it."
  (base:with-optional-value (eikonal.editor.platform:image-identity)))

(defun %eval-printed (values)
  (if (null values)
      ""
      (format nil "~{~a~^~%~}"
              (mapcar (lambda (value)
                        (eikonal.editor.platform:platform-runtime-print value 1000))
                      values))))

(defun %eval-restarts (condition)
  "Capture restart names while the condition is still active."
  (let ((seen '())
        (result '()))
    (dolist (restart (base:with-optional-value (compute-restarts condition)))
      (let* ((raw (base:with-optional-value (restart-name restart)))
             (name (and raw (if (keywordp raw)
                                raw
                                (intern (symbol-name raw) :keyword)))))
        (when (and name (not (member name seen :test #'eq)))
          (push name seen)
          (push (list :name name
                      :label (string-capitalize (symbol-name name))
                      :description (princ-to-string restart))
                result))))
    (nreverse result)))

(defun %eval-condition-code (condition)
  (cond
    ((typep condition 'incomplete-form) "INCOMPLETE_FORM")
    ((typep condition 'eval-read-error) "EVAL_READ_ERROR")
    ((typep condition 'eval-child-not-implemented) "CHILD_EVAL_NOT_IMPLEMENTED")
    ((typep condition 'eval-timeout) "EVAL_TIMEOUT")
    ((typep condition 'eval-child-error) "EVAL_CHILD_ERROR")
    ((typep condition 'eval-frame-error) "EVAL_FRAME_ERROR")
    ((typep condition 'eval-denied) "EVAL_DENIED")
    ((typep condition 'eikonal.editor.platform:image-busy) "IMAGE_BUSY")
    (t
     (let ((code (base:with-optional-value (command-condition-code condition))))
       (if (or (null code) (string= code "COMMAND_FAILED"))
           "EVAL_FAILED"
           code)))))

(defun %eval-condition-plist (condition)
  (list :class (string-downcase
                (symbol-name (class-name (class-of condition))))
        :message (let* ((message (princ-to-string condition))
                        (diagnostic (%eval-diagnostic-text condition)))
                   (if diagnostic
                       (concatenate 'string message diagnostic)
                       message))
        :code (%eval-condition-code condition)
        :position (and (typep condition 'eval-read-error)
                       (eval-read-error-position condition))
        :cause (let ((cause (and (typep condition 'eval-frame-error)
                                 (eval-frame-error-cause condition))))
                 (when (and cause (typep cause 'condition))
                   (%eval-condition-plist cause)))))

(defun %eval-condition-wire (condition)
  "A condition object from this image or an already-serialized child plist."
  (cond ((null condition) nil)
        ((listp condition) condition)
        (t (%eval-condition-plist condition))))

(defun %eval-failure (condition &key form source start output restarts backtrace
                                    package)
  (%make-eval-result
   :status :failed
   :output (or output "")
   :condition condition
   :restarts (or restarts (and condition (%eval-restarts condition)))
   :backtrace backtrace
   :image (%eval-image)
   :duration (- (%eval-now-ms) (or start (%eval-now-ms)))
   :source source
   :form form
   :package (or package
                (let ((place (find-package *package*)))
                  (and place (package-name place))))))

(defun %eval-success (form values output source start &key package)
  (%make-eval-result
   :status :ok
   :values values
   :printed (%eval-printed values)
   :output output
   :image (%eval-image)
   :duration (- (%eval-now-ms) start)
   :source source
   :form form
   :package (or package
                (let ((place (find-package *package*)))
                  (and place (package-name place))))))

(defun %eval-form-now (form check source &optional package restart
                       &key (capture-p t))
  "Evaluate FORM on the calling thread, capturing condition, restarts and output.

RESTART, when non-NIL, names an active restart to invoke on the first error.
When *EVAL-DEBUGGER-P* is true and DEBUGGER.LISP installed a chooser, the error
also prompts for a restart while the condition is still active (:RETRY re-runs
the whole form, up to *EVAL-DEBUGGER-RETRY-LIMIT* times).

That is the debugger's \"resume instead of unwind\" path: if the restart
returns and evaluation completes, the result is :OK with the resumed values;
if the restart transfers control (ABORT and friends), it unwinds past this
function like any other nonlocal exit."
  (let ((start (%eval-now-ms))
        (attempt 0))
    (loop
      (let ((condition nil)
            (restarts nil)
            (backtrace nil)
            (invoked nil)
            (retry-p nil)
            (values nil)
            (result-package nil)
            (output ""))
        (handler-case
            (handler-bind ((error (lambda (caught)
                                    (unless condition
                                      (setf condition caught
                                            restarts (%eval-restarts caught)
                                            backtrace (eikonal.editor.platform:%eval-backtrace-frames))
                                      (when restart
                                        (let ((wanted (string restart)))
                                          (let ((found
                                                  (find-if
                                                   (lambda (candidate)
                                                     (let ((name (base:with-optional-value
                                                                   (restart-name candidate))))
                                                       (and name
                                                            (string-equal
                                                             wanted (symbol-name name)))))
                                                   (base:with-optional-value
                                                    (compute-restarts caught)))))
                                            (when found
                                              (setf invoked t)
                                              (invoke-restart found)))))
                                      (when (and eikonal.editor.platform:*eval-debugger-p*
                                                 eikonal.editor.platform:*eval-debugger-choice-function*
                                                 (not invoked))
                                        (let ((choice (eikonal.editor.platform:%eval-ask-debugger caught restarts)))
                                          (cond
                                            ((integerp choice)
                                             (let ((live (eikonal.editor.platform:%eval-live-restarts caught)))
                                               (when (< -1 choice (length live))
                                                 (setf invoked t)
                                                 (invoke-restart (nth choice live)))))
                                            ((eq choice :retry)
                                             (setf retry-p t)))))))))
              (when check
                (funcall check form))
              (flet ((evaluate ()
                       (let ((*package* (or (find-package package) *package*)))
                         ;; The package a form leaves in *PACKAGE* is session
                         ;; state (IN-PACKAGE / (SETF *PACKAGE* ...)), not a
                         ;; temporary binding: record it on success, on error and
                         ;; on any nonlocal exit so the next call can resume it.
                         (unwind-protect
                              (setf values (multiple-value-list (eval form)))
                           (setf result-package (package-name *package*))))))
                (setf output
                      (if capture-p
                          (with-output-to-string (stream)
                            (let ((*standard-output* stream)
                                  (*error-output* stream))
                              (evaluate)))
                          (progn (evaluate) "")))))
          (error (caught)
            (unless condition
              (setf condition caught))
            ;; 重启被调用后如果又抛出第二个错误，就不能把它当成成功。
            (setf invoked nil)))
        (cond
          ((and retry-p (< attempt eikonal.editor.platform:*eval-debugger-retry-limit*))
           (incf attempt))
          ((and condition (not invoked))
           (return (%eval-failure condition
                                  :form form :source source :start start
                                  :output output
                                  :restarts restarts :backtrace backtrace
                                  :package result-package)))
          (t
           (return (%eval-success form values output source start
                                  :package result-package))))))))

;;; ---------------------------------------------------------------------------

;;; ---------------------------------------------------------------------------
;;; Running :worker evals, for the global Stop (B1/B4)
;;; ---------------------------------------------------------------------------

(defvar *active-worker-evals* '()
  "The threads currently running a :WORKER form, newest first.

The global Stop (`M-x eikonal.editor.platform:stop-all`) can only interrupt what it can name; before this
list a worker loop was invisible to it.  The list is process-wide, like the
threads themselves; the lock is only for add/remove/copy.")

(defvar *active-worker-evals-lock*
  (sb-thread:make-mutex :name "eikonal active worker evals"))

(defun active-worker-eval-count ()
  "How many :WORKER forms are running right now."
  (sb-thread:with-mutex (*active-worker-evals-lock*)
    (length *active-worker-evals*)))

(defun cancel-active-worker-evals ()
  "Interrupt every running :WORKER form with EVAL-CANCELLED; answer how many.

Each target has a handler-case around its form (the one that also catches the
watchdog's EVAL-TIMEOUT), so the interrupt unwinds that form and publishes a
failed result.  Like the watchdog this is an interrupt, not a rollback: a
half-finished in-image mutation stays done.  The agent's :CHILD path is untouched."
  (let ((threads (sb-thread:with-mutex (*active-worker-evals-lock*)
                   (copy-list *active-worker-evals*))))
    (dolist (thread threads)
      (unless (eq thread sb-thread:*current-thread*)
        ; swallow-ok: 取消运行中的 worker eval 是尽力而为的线程中断；结果路径另行记录
        (ignore-errors
          (sb-thread:interrupt-thread
           thread (lambda () (error 'eval-cancelled))))))
    (length threads)))

(defparameter +frame-eval-timeout-cap+ 10
  "Hard cap (seconds) for a :FRAME eval.

The frame thread is shared with painting and input.  The old handoff timeout
only stopped *waiting*: a form that slept for ten minutes kept the window frozen
after the caller gave up.  The frame branch installs a watchdog that interrupts
the frame thread at the cap, and the interrupt is caught by %EVAL-FORM-NOW's
error handler, so the frame returns to its command loop with a failed result.

A frame probe is meant to answer buffer/CLIM questions in seconds; long work
belongs on :WORKER, :CHILD, or a separate process."
  )

;;; U1: mutation accounting.
;;;
;;; A load is a recorded file/system event; an eval that defines something is a
;;; live mutation with no file to reload from.  Keeping the two counters apart
;;; is what lets IMAGE-IDENTITY say "load 1, mutation 1" instead of pretending
;;; the image still matches the source tree.

(defparameter +eval-mutation-operators+
  '("DEFUN" "DEFMETHOD" "DEFMACRO" "DEFGENERIC" "DEFVAR" "DEFPARAMETER"
    "DEFCONSTANT" "DEFCLASS" "DEFSTRUCT" "DEFINE-CONDITION" "DEFTYPE"
    "DEFINE-SYMBOL-MACRO" "DECLAIM")
  "Top-level operators counted as live definition/state mutations.

This is the conservative, static half of the answer: an eval can always mutate
through a function call, so ANY eval also sets DRIFT :EVALS.  The list only
decides whether MUTATION-GENERATION also moves and under which name.")

(defun %eval-mutation-name (form)
  "Definition name FORM defines, or NIL when FORM is not a definition form."
  (when (and (consp form) (symbolp (car form)))
    (when (member (symbol-name (car form)) +eval-mutation-operators+
                  :test #'string=)
      (let ((name (second form)))
        (cond ((symbolp name) (symbol-name name))
              ((and (consp name) (symbolp (car name)))
               (symbol-name (car name)))
              (t (symbol-name (car form))))))))

;;; IS1.2: what a form's literal LOAD/COMPILE-FILE/LOAD-SYSTEM does to the image.
;;;
;;; EVAL owns this scan because it owns +EVAL-MUTATION-OPERATORS+ and the
;;; condition classes; the transaction layer only applies the answer (records a
;;; load, or marks SUSPECT for a non-literal target).  QUOTE and FUNCTION
;;; subtrees are skipped: `(quote (load ...))` is data, not a load.

(defparameter +eval-load-operators+ '("LOAD" "COMPILE-FILE")
  "Operators whose literal string/pathname argument is a file load for EVAL.")

(defparameter +eval-system-operators+ '("LOAD-SYSTEM" "LOAD-ASD")
  "Operators whose literal keyword/string/symbol argument is a system load.")

(defun scan-eval-effect (form)
  "Statically scan FORM; answer (:loads :systems :definitions :dynamic-load-p).

:LOADS is ((:operator \"LOAD\" :file \"...\") ...); :SYSTEMS is a list of
names; :DEFINITIONS names nested definitions (information only, the mutation is
counted once by %EVAL-MUTATION-NAME); :DYNAMIC-LOAD-P says some load target was
not a literal, so the image cannot be accounted statically."
  (let ((loads '())
        (systems '())
        (definitions '())
        (dynamic nil))
    (labels ((walk (form)
               (when (consp form)
                 (let ((operator (and (symbolp (car form))
                                      (string-upcase (symbol-name (car form))))))
                   (cond
                     ;; Data, not code: (quote (load ...)) / #'(lambda ...).
                     ((member operator '("QUOTE" "FUNCTION" "LAMBDA")
                              :test #'string=)
                      nil)
                     (t
                      (cond
                        ((member operator +eval-load-operators+ :test #'string=)
                         (let ((target (second form)))
                           (if (or (stringp target) (pathnamep target))
                               (push (list :operator operator
                                           :file (namestring target))
                                     loads)
                               (setf dynamic t))))
                        ((member operator +eval-system-operators+ :test #'string=)
                         (let ((target (second form)))
                           (if (or (keywordp target) (stringp target)
                                   (symbolp target))
                               (push (if (symbolp target)
                                         (symbol-name target)
                                         target)
                                     systems)
                               (setf dynamic t))))
                        ((and operator
                              (member operator +eval-mutation-operators+
                                      :test #'string=))
                         ;; A definition's body is not executed by the eval
                         ;; itself: record the name, do not scan the body (a
                         ;; (load ...) there would be a false positive).  The
                         ;; exception is a variable's initform, which DOES run.
                         (let ((name (second form)))
                           (when (symbolp name)
                             (push (symbol-name name) definitions)))
                         (when (member operator '("DEFPARAMETER" "DEFVAR"
                                                  "DEFCONSTANT")
                                       :test #'string=)
                           (dolist (sub (cddr form))
                             (walk sub))))
                        (t
                         (dolist (sub (cdr form))
                           (walk sub))))))))))
      (walk form))
    (list :loads (nreverse loads)
          :systems (nreverse systems)
          :definitions (nreverse definitions)
          :dynamic-load-p dynamic)))

(defun %eval-suspect-reason (condition)
  "One-line SUSPECT reason for a failed eval, or NIL.

IS1.0 keeps the condition-class knowledge here (EVAL owns these classes) and
hands the transaction layer a plain string; EVAL no longer calls
PLATFORM-NOTE-IMAGE-* directly."
  (cond
    ((typep condition 'eval-timeout)
     "EVAL_TIMEOUT：求值被中断，镜像可能停在半完成状态")
    ((typep condition 'eval-cancelled)
     "EVAL_CANCELLED：求值被取消，镜像可能停在半完成状态")
    ((search "RUNTIME_LOAD_FILE_PARTIAL" (princ-to-string condition))
     "RUNTIME_LOAD_FILE_PARTIAL：文件装到一半失败，镜像已不一致")
    (t nil)))

(defun %eval-note-image-mutation (form result source thread)
  "Account FORM's effect on the live image (never on a :CHILD parent result).

IS1.0: the write itself moved into the transaction layer (IMAGE-NOTE-EVAL in
IMAGE-TRANSACTION.LISP).  This function only extracts the mutation name and the
suspect reason from the EVAL-RESULT, then attaches the returned change.
Child evals keep their own image identity; the parent image did not change."
  (unless (eq thread :child)
    (let* ((condition (eval-result-condition result))
           (suspect (and condition (%eval-suspect-reason condition)))
           (name (and (eq (eval-result-status result) :ok)
                      (%eval-mutation-name form)))
           (change (eikonal.editor.platform:image-note-eval
                    (eval-result-status result) source thread name
                    :suspect suspect
                    :effect (scan-eval-effect form))))
      (setf (eval-result-change result) change)
      ;; The result should show the image as it is *after* this eval: a
      ;; definition result that still said mut=0 would repeat the old lie.
      (setf (eval-result-image result) (%eval-image))))
  result)

(defun eval-form (form &key (source :tool) (caller :human) (package *package*)
                            (thread nil) (policy :live) (timeout 15)
                            (approval :none) (restart nil) (check nil)
                            (profile :workspace)
                            (replay-forms nil)
                            (replay-stop-on-error t))
  "Evaluate FORM and answer an EVAL-RESULT.

Both agent and human callers default to :WORKER (H4 decision, 2026-12-04:
trusted local user, lisp-eval defaults to the live image).  A requested :CHILD
never falls back to the live image: child failure is a failed result."
  (declare (ignore approval policy))
  (let ((package (or (find-package package) *package*))
        ;; 交互 debugger 只服务人：agent / child 的失败必须立刻返回，绝不能
        ;; 卡在 minibuffer 上等一个按键。
        (eikonal.editor.platform:*eval-debugger-p* (and (not (eq caller :agent)) eikonal.editor.platform:*eval-debugger-p*)))
   (let ((thread (or thread :worker)))
    (let ((result
            (restart-case
                (case thread
      (:worker
       ;; B4：:WORKER 不再裸 eval。人的 eval 仍在本进程的 worker 线程里跑，但旁边
       ;; 有一个 watchdog；到点就 interrupt 这条线程，让 form unwound 成
       ;; EVAL-TIMEOUT 结果，而不是让 worker 线程和调用方一起无限等。
       ;;
       ;; WITH-DEADLINE 在这里不够：SBCL 的 deadline 只在 blocking/safepoint
       ;; 处生效，`(loop)` 这种纯计算循环永远不检查。watchdog 用
       ;; INTERRUPT-THREAD，能在任意指令边界投递。
       ;;
       ;; 这是**中断式**硬超时：form 在 worker 线程里被 unwind，已经做了一半的
       ;; 进程内修改不会回滚（子进程/事务式的回滚仍走 :CHILD）。所以它只用于
       ;; 人主动发起的 eval；agent 默认 :CHILD，不受这条影响。
       (let* ((budget (or timeout 15))
              (current sb-thread:*current-thread*)
              (lock (sb-thread:make-mutex :name "eikonal worker eval watchdog"))
              (done nil)
              (watchdog nil))
         (setf watchdog
               (sb-thread:make-thread
                (lambda ()
                  (sleep budget)
                  (let ((fire nil))
                    (sb-thread:with-mutex (lock)
                      (unless done (setf fire t)))
                    (when fire
                      ;; A watchdog interrupt failure would let the timed-out
                      ;; form keep running; report it instead of hiding it.
                      (eikonal.conditions:with-noted-errors
                        ("eval: worker watchdog interrupt")
                        (sb-thread:interrupt-thread
                         current
                         (lambda () (error 'eval-timeout)))))))
                :name "eikonal worker eval watchdog"))
         (sb-thread:with-mutex (*active-worker-evals-lock*)
           (push current *active-worker-evals*))
         (unwind-protect
              (handler-case
                  (eikonal.editor.platform:call-with-image-write
                   (lambda ()
                     (handler-case
                         (%eval-form-now form check source package restart)
                       (eval-timeout (condition)
                         (%eval-failure condition :form form :source source))
                       (eval-cancelled (condition)
                         (%eval-failure condition :form form :source source))))
                   :timeout eikonal.editor.platform:*platform-image-write-timeout*)
                (eikonal.editor.platform:image-busy (condition)
                  (%eval-failure condition :form form :source source)))
           (sb-thread:with-mutex (lock)
             (setf done t))
           (sb-thread:with-mutex (*active-worker-evals-lock*)
             (setf *active-worker-evals*
                   (delete current *active-worker-evals* :test #'eq)))
           ; swallow-ok: watchdog thread is already past its fire decision and exits by terminating itself; a failed terminate only leaves a sleeping thread to finish
           (ignore-errors
             (sb-thread:interrupt-thread
              watchdog (lambda () (sb-thread:terminate-thread watchdog)))))))
      (:frame
       (let ((frame (and (boundp 'eikonal.clim:*application-frame*)
                         (symbol-value 'eikonal.clim:*application-frame*))))
         ;; Headless audits bind *APPLICATION-FRAME* to a default application,
         ;; not an EIKONAL frame; that is "no frame", not a handoff failure.
         (if (and frame (typep frame 'eikonal))
             (let ((budget (min (or timeout 15) +frame-eval-timeout-cap+)))
               ;; **不要**用看门狗线程 INTERRUPT-THREAD 打断 frame 线程：frame 线程
               ;; 可能正在做别的事（等人在审批框上回答、跑命令），一次超时的 eval
               ;; 会把那件事一起打断 —— 2026-12-10 实测：一个排队中的 frame eval
               ;; 超时，正好把正在等批准的问答打断，问答被判成「界面出错」并取消，
               ;; 于是审批自己消失、编辑器却仍停在模态读键里。
               ;;
               ;; 超时只包 FORM 自己：EDITOR-CALL-ON-FRAME 已经按墙钟等 BUDGET 秒，
               ;; 并把还没跑到的排队 thunk 标成 cancelled（EDITOR-TOOLS.LISP 的
               ;; B4 路径），所以「表单跑飞了」仍然收得回来，且只收这一条 ——
               ;; 定时器只在 %EVAL-FORM-NOW 的动态范围里有效。
               (handler-case
                   (eikonal.editor.platform:call-with-image-write
                    (lambda ()
                      (handler-case
                          (eikonal.editor.platform:editor-call-on-frame
                           frame
                           (lambda ()
                             (handler-case
                                 (sb-ext:with-timeout budget
                                   (%eval-form-now form check source package restart))
                               (sb-ext:timeout ()
                                 (%eval-failure (make-condition 'eval-timeout)
                                                :form form :source source))))
                           :seconds budget)
                        ;; EDITOR-CALL-ON-FRAME signals when the application has
                        ;; no enabled frame (headless audit, boot window) or when
                        ;; the frame thread did not get to the thunk inside
                        ;; BUDGET.  Turn that into an EVAL-FRAME-ERROR result:
                        ;; the agent must not get a raw condition from a thread
                        ;; handoff.
                        (error (condition)
                          (%eval-failure
                           (make-condition 'eval-frame-error
                                           :reason (princ-to-string condition)
                                           :cause condition)
                           :form form :source source))))
                    :timeout eikonal.editor.platform:*platform-image-write-frame-timeout*)
                 (eikonal.editor.platform:image-busy (condition)
                   (%eval-failure condition :form form :source source))))
             (%eval-failure (make-condition 'eval-denied
                                            :reason "no frame for :frame eval")
                            :form form :source source))))
      (:child
       (eikonal.editor.platform:%eval-in-child form
                       :source source :package package :profile profile
                       :timeout timeout :check check :restart restart
                       :replay-forms replay-forms
                       :replay-stop-on-error replay-stop-on-error))
      (otherwise
       (%eval-failure (make-condition 'eval-denied
                                      :reason (format nil "unknown eval thread ~s" thread))
                      :form form :source source)))
      (:eval-in-child ()
        :report "改在 child 镜像里重试"
        (eikonal.editor.platform:%eval-in-child form :source source :package package
                            :profile profile :timeout timeout :restart restart
                            :replay-forms replay-forms
                            :replay-stop-on-error replay-stop-on-error))
      (:abort-eval ()
        :report "取消这次 eval"
        (%eval-failure (make-condition 'eval-denied :reason "aborted by restart")
                       :form form :source source)))))
      (%eval-note-image-mutation form result source thread)
      result))))

(defun eval-form-noninteractive (form &key (package *package*)
                                            (source :code-cell)
                                            (lock-image t))
  "Evaluate FORM without an interactive debugger or an automatic watchdog.

This is the low-level primitive for the executable code-cell runner; the runner
owns the per-cell deadline, cancellation registration and the bounded output
streams (`*standard-output*`, `*error-output*`, `*trace-output*`).  No output is
captured here, so the caller must bind those streams around the call.

Unlike `EVAL-FORM`, this never installs a watchdog and does not prompt on
errors.  It acquires the live-image write lock with no timeout by default so a
long cell does not surface `IMAGE-BUSY`; a runner that already holds the lock
recursively re-enters it.  The result has an empty `:output`.
"
  (let ((eikonal.editor.platform:*eval-debugger-p* nil))
    (let ((thunk (lambda ()
                   (%eval-form-now form nil source package nil :capture-p nil))))
      (let ((result
              (if lock-image
                  (eikonal.editor.platform:call-with-image-write thunk :timeout nil)
                  (funcall thunk))))
        (%eval-note-image-mutation form result source nil)
        result))))

(defun eval-string (string &key (source :tool) (caller :human)
                               (package *package*) (readtable *readtable*)
                               (thread nil) (policy :live) (timeout 15)
                               (approval :none) (restart nil)
                               (read-eval nil) (check nil)
                               (profile :workspace)
                               (replay-forms nil)
                               (replay-stop-on-error t))
  "Read one form from STRING and evaluate it.  Answers an EVAL-RESULT for read
errors too, so callers never need to catch a reader condition separately."
  (let ((start (%eval-now-ms))
        (eof (list :eof))
        (form nil)
        (condition nil))
    (handler-case
        (multiple-value-bind (value position)
            (let ((*package* (or (find-package package) *package*))
                  (*readtable* readtable)
                  (*read-eval* read-eval))
              (read-from-string string nil eof))
          (cond
            ((eq value eof)
             (setf condition (make-condition 'incomplete-form :text string)))
            ((< position (length string))
             (let ((rest (string-trim '(#\Space #\Tab #\Newline #\Return)
                                      (subseq string position))))
               (unless (zerop (length rest))
                 (setf condition (make-condition 'eval-read-error
                                                 :text string
                                                 :position position)))))
            (t
             (setf form value))))
      (end-of-file ()
        (setf condition (make-condition 'incomplete-form :text string)))
      (error (caught)
        (setf condition caught)))
    (let ((result (if condition
                      (%eval-failure condition
                                     :form form :source source :start start
                                     :package (package-name
                                               (or (find-package package)
                                                   *package*)))
                      (eval-form form
                                 :source source :caller caller :package package
                                 :thread thread :policy policy :timeout timeout
                                 :approval approval :restart restart :check check
                                 :profile profile
                                 :replay-forms replay-forms
                                 :replay-stop-on-error replay-stop-on-error))))
      (when *eval-log-hook*
        (funcall *eval-log-hook* result string))
      result)))

(defun %read-batch-form (string)
  "Read one complete form from STRING for the live batch path.

`*READ-EVAL*` stays off, as it does for every agent-supplied form.  Trailing
whitespace is allowed; a second form is refused rather than silently ignored.
The caller binds `*PACKAGE*`, because a batch reads each string after the
previous form may have changed it."
  (let ((*read-eval* nil)
        (eof (list :eof)))
    (multiple-value-bind (form position)
        (read-from-string string nil eof)
      (when (eq form eof)
        (error "RUNTIME_COMPILE_REFUSED: 空 form"))
      (let ((rest (subseq string position)))
        (unless (every (lambda (character)
                         (find character '(#\Space #\Tab #\Newline #\Return)))
                       rest)
          (error "RUNTIME_COMPILE_REFUSED: 一次只读一个 form：~s" string)))
      form)))

(defun %eval-batch-result (results start source package)
  "Aggregate RESULTS into the one EVAL-RESULT a batch call answers."
  (%make-eval-result
   :status (if (every (lambda (result)
                        (eq (eval-result-status result) :ok))
                      results)
               :ok
               :failed)
   :values (mapcar #'eval-result-values results)
   :printed (format nil "~{~a~^~%~}"
                    (mapcar #'eval-result-printed results))
   :output (format nil "~{~a~}" (mapcar #'eval-result-output results))
   :batch results
   :image (%eval-image)
   ;; The batch's own change is the last entry's; each entry still carries its
   ;; own :CHANGE in :BATCH.
   :change (and results (eval-result-change (car (last results))))
   :duration (- (%eval-now-ms) start)
   :source source
   ;; Where the last form left the reader; the session records this.
   :package package))

(defun eval-batch (forms &key (source :tool) (caller :human) (package *package*)
                            (thread nil) (policy :live) (timeout 15)
                            (approval :none) (check nil)
                            (profile :workspace))
  "Evaluate FORMS in order; answer one EVAL-RESULT whose :batch holds each result.

Each form is evaluated in the package the previous result left behind, so a
pre-read `(in-package ...)` changes evaluation (not where symbols were interned
-- the reader already ran).  Callers that read forms themselves should thread
the package while reading too; the agent batch path (EVAL-SESSION-EVAL-BATCH)
does that.  PACKAGE only seeds the first form."
  (let* ((package (or (find-package package) *package*))
         (start (%eval-now-ms))
         (results
           (loop for form in forms
                 for result = (eval-form form
                                         :source source :caller caller
                                         :package package :thread thread
                                         :policy policy :timeout timeout
                                         :approval approval :check check
                                         :profile profile)
                 do (let ((next (eval-result-package result)))
                      (when next
                        (setf package (or (find-package next) package))))
                 collect result)))
    (let ((result (%eval-batch-result
                   results start source
                   (and results (eval-result-package (car (last results)))))))
      (when *eval-log-hook*
        (funcall *eval-log-hook* result nil))
      result)))

(defun eval-result-plist (result)
  "The stable wire shape used by agent tools and the socket: no prose parsing."
  (list :status (eval-result-status result)
        :values (mapcar (lambda (value)
                          (eikonal.editor.platform:platform-runtime-print value 1000))
                        (eval-result-values result))
        :printed (eval-result-printed result)
        :output (eval-result-output result)
        :condition (%eval-condition-wire (eval-result-condition result))
        :restarts (eval-result-restarts result)
        :backtrace (eval-result-backtrace result)
        :warnings (eval-result-warnings result)
        :image (eval-result-image result)
        :duration-ms (eval-result-duration result)
        :source (eval-result-source result)
        :package (eval-result-package result)
        :form (and (eval-result-form result)
                   (eikonal.editor.platform:platform-runtime-print (eval-result-form result) 500))
        :batch (and (eval-result-batch result)
                    (mapcar #'eval-result-plist (eval-result-batch result)))
        :replay (eval-result-replay result)
        :change (eval-result-change result)))

;;; ---------------------------------------------------------------------------
;;; SP1: explicit replay
;;; ---------------------------------------------------------------------------
;;;
;;; Replay is an action, not a preview: it re-evaluates the successful forms in
;;; order and can therefore DEFUN/LOAD/change globals.  It goes through the same
;;; write gate and symbol check as LISP-EVAL, and every replayed form leaves a
;;; normal transcript entry tagged :SOURCE :REPLAY and :REPLAY-OF.  Definitions
;;; are never restored implicitly; restarting the image and replaying is the
;;; explicit path.

(defun %eval-session-write-gate-check ()
  "Refuse replay unless the runtime write gate is open; answer NIL (no symbol gate, H4)."
  (let ((enabled (and (fboundp 'eikonal.editor.platform:platform-lisp-write-enabled-p)
                      (funcall 'eikonal.editor.platform:platform-lisp-write-enabled-p))))
    (unless enabled
      (error "RUNTIME_COMPILE_REFUSED: 运行时写没有开启（EIKONAL_AGENT_RUNTIME_WRITE）"))
    ;; H4: trusted local; the symbol denylist was removed (B7).  The write gate
    ;; above is the only replay guard now.
    nil))

(defun eval-session-replay (name &key (limit 20) since (dry-run nil)
                                 (continue-on-error nil) (approval :ask))
  "Replay successful transcript entries of session NAME, oldest first.

Only :STATUS :OK entries with a form are candidates; reset markers and failures
are skipped, and previous replay entries are skipped so a second replay does not
compound itself.  LIMIT is capped at 20.  DRY-RUN answers the selection without
evaluating.  CONTINUE-ON-ERROR defaults to NIL: the first failure stops the
replay.  The runtime write gate and the symbol check apply, exactly as for
LISP-EVAL."
  (let* ((limit (max 1 (min (or limit 20) 20)))
         (session (find-eval-session name))
         (entries
           (eikonal.clim.sys:with-recursive-lock-held ((eval-session-lock session))
             (reverse (eval-session-transcript session))))
         (candidates
           (remove-if-not
            (lambda (entry)
              (and (eq (getf entry :status) :ok)
                   (not (eq (getf entry :source) :replay))
                   (let ((form (getf entry :form)))
                     (and (stringp form) (plusp (length form))))
                   (or (null since)
                       (and (integerp (getf entry :time))
                            (>= (getf entry :time) since)))))
            entries))
         (selected (reverse (last candidates limit))))
    (if dry-run
        (list :status :ok
              :dry-run t
              :count (length selected)
              :truncated (max 0 (- (length candidates) (length selected)))
              :entries (loop for entry in selected
                             for index from 1
                             collect (list :index index
                                           :time (getf entry :time)
                                           :form (getf entry :form)
                                           :package (getf entry :package))))
        ;; Each replayed form goes through EVAL-FORM, which takes the image
        ;; lock after the session lock.  Wrapping the whole replay would take
        ;; image -> session and can deadlock against a normal eval.
        (let ((check (%eval-session-write-gate-check))
              (results '())
              (diverged '())
              (failed 0)
              (skipped 0))
          (dolist (entry selected)
            (let* ((form (getf entry :form))
                   (entry-package (getf entry :package))
                   (missing-package
                     (and (stringp entry-package)
                          (plusp (length entry-package))
                          (null (find-package entry-package)))))
              (if missing-package
                  (progn
                    ;; Replaying an unqualified form in the wrong package would
                    ;; bind/intern the wrong symbols; skip and say why.
                    (incf skipped)
                    (push (list :time (getf entry :time)
                                :form form
                                :reason :missing-package
                                :package entry-package)
                          diverged))
                  (let* ((raw (eval-session-eval-string
                               name form
                               :source :replay
                               :caller :agent
                               :package (and (stringp entry-package)
                                             (plusp (length entry-package))
                                             entry-package)
                               :approval approval
                               :check check))
                         (result (eval-result-plist raw))
                         (status (getf result :status)))
                    ;; Tag the entry that %EVAL-SESSION-RECORD just wrote.  It
                    ;; is the newest transcript entry; rewrite the snapshot so
                    ;; the tag survives a restart too.
                    (eikonal.clim.sys:with-recursive-lock-held ((eval-session-lock session))
                      (let* ((transcript (eval-session-transcript session))
                             (record (first transcript)))
                        (when record
                          ;; Prepend instead of (SETF (GETF RECORD ...)): when
                          ;; the key is absent, that would rebind RECORD to a
                          ;; new plist and leave the session's transcript
                          ;; pointing at the old one.
                          (setf (eval-session-transcript session)
                                (cons (list* :replay-of
                                             (list :time (getf entry :time)
                                                   :form form
                                                   :package entry-package)
                                             record)
                                      (rest transcript)))))
                      (%eval-session-write session))
                    (push (list :form form
                                :status status
                                :package entry-package
                                :printed (getf result :printed)
                                :condition (getf result :condition))
                          results)
                    (unless (eq status :ok)
                      (incf failed)
                      (push (list :time (getf entry :time)
                                  :form form
                                  :reason (or (getf (getf result :condition) :message)
                                              "failed")
                                  :package entry-package)
                            diverged)
                      (unless continue-on-error
                        (return)))))))
          (list :status (if (and (zerop failed) (zerop skipped)) :ok :partial)
                :dry-run nil
                :count (length results)
                :failed failed
                :skipped skipped
                :diverged (nreverse diverged)
                :truncated (max 0 (- (length candidates) (length selected)))
                :continue-on-error (and continue-on-error t)
                :results (nreverse results))))))
