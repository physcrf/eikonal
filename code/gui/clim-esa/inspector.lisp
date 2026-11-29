;;; INSPECTOR --- structured object inspection (RP1 A2).
;;;
;;; The agent gets one shape for every object worth looking at:
;;;
;;;   (:type :path :doc :slots :elements)
;;;
;;; :TYPE is a lowercase class name; :SLOTS is a list of (:name :value) where
;;; the value is already printed with PLATFORM-RUNTIME-PRINT (bounded); :ELEMENTS
;;; is used for sequences and decorations.  Nothing here mutates the object, and
;;; every read of optional state (a mode that may be absent, a slot that may be
;;; unbound) goes through %INSPECT-PROBE: an inspector must never fail because
;;; one slot cannot be read.
(cl:in-package #:eikonal.editor.base)

(defparameter *inspect-limit* 20)
(defparameter *inspect-value-limit* 200)

(defun %inspect-probe (thunk)
  "Answer THUNK's value, or NIL when reading that optional bit fails."
  (handler-case (funcall thunk)
    (error () nil)))

(defun %inspect-value (value &key (limit *inspect-value-limit*))
  (%inspect-probe (lambda () (platform-runtime-print value limit))))

(defun %inspect-type-name (object)
  (string-downcase (symbol-name (class-name (class-of object)))))

(defun %inspect-decoration-entry (decoration index)
  (list :index index
        :line (base:decoration-start-line decoration)
        :column (base:decoration-start-column decoration)
        :end-line (base:decoration-end-line decoration)
        :end-column (base:decoration-end-column decoration)
        :attributes (%inspect-value (base:decoration-attributes decoration))))

(defun %inspect-decoration (decoration path)
  (list :type "decoration"
        :path path
        :doc nil
        :slots nil
        :elements (list (%inspect-decoration-entry decoration 0))))

(defun %inspect-buffer-slots (buffer)
  (list (list :name "name" :value (%inspect-value (base:buffer-name buffer)))
        (list :name "file" :value (%inspect-value (base:buffer-filepath buffer)))
        (list :name "modified" :value (if (base:buffer-modified-p buffer) "t" "nil"))
        (list :name "read-only" :value (if (base:buffer-read-only-p buffer) "t" "nil"))
        (list :name "mode" :value
              (or (%inspect-probe
                   (lambda () (base:mode-name (base:buffer-mode buffer))))
                  "nil"))
        (list :name "point" :value
              (or (%inspect-probe (lambda () (base:buffer-character-offset buffer)))
                  "nil"))
        (list :name "lines" :value
              (or (%inspect-probe (lambda () (edit:buffer-line-count buffer))) "nil"))
        (list :name "package" :value
              (or (%inspect-probe
                   (lambda () (package-name (base:buffer-package buffer))))
                  "nil"))))

(defun %inspect-buffer-elements (buffer limit)
  (let ((decorations (%inspect-probe (lambda () (base:buffer-decorations buffer)))))
    (loop for decoration in decorations
          for index from 0
          when (< index limit)
            collect (%inspect-decoration-entry decoration index))))

(defun %inspect-buffer (buffer path limit)
  (list :type "buffer"
        :path path
        :doc (%inspect-value (base:buffer-name buffer))
        :slots (%inspect-buffer-slots buffer)
        :elements (%inspect-buffer-elements buffer limit)))

(defun %inspect-chat-message (message path)
  (list :type "chat-message"
        :path path
        :doc nil
        :slots (list (list :name "role"
                           :value (%inspect-value
                                   (eikonal.chat:chat-message-role message)))
                     (list :name "kind"
                           :value (%inspect-value
                                   (eikonal.chat:chat-message-kind message)))
                     (list :name "text"
                           :value (%inspect-value
                                   (eikonal.chat:chat-message-text message)))
                     (list :name "timestamp"
                           :value (%inspect-value
                                   (eikonal.chat:chat-message-timestamp message))))
        :elements nil))

(defun %inspect-slots (object limit)
  #+sbcl
  (when (typep object 'standard-object)
    (let ((slots (%inspect-probe (lambda () (sb-mop:class-slots (class-of object))))))
      (loop for slot in slots
            for index from 0
            while (< index limit)
            for name = (sb-mop:slot-definition-name slot)
            when (%inspect-probe (lambda () (slot-boundp object name)))
              collect (list :name (string-downcase (symbol-name name))
                            :value (%inspect-value
                                    (%inspect-probe
                                     (lambda () (slot-value object name))))))))
  #-sbcl
  nil)

(defun %inspect-elements (object limit)
  (cond
    ((and (vectorp object) (not (stringp object)))
     (loop for index below (min limit (length object))
           collect (list :index index
                         :value (%inspect-value (aref object index)))))
    ((listp object)
     (loop for item in object
           for index from 0
           when (>= index limit) return nil
           collect (list :index index :value (%inspect-value item))))
    (t nil)))

(defun inspect-object (object &key (path nil) (limit *inspect-limit*))
  "Structured, read-only view of OBJECT.

Answers (:type :path :doc :slots :elements).  Buffers, decorations and chat
messages get purpose-built slots; everything else falls back to class, printed
documentation, bound slots (standard objects) and sequence elements."
  (let ((limit (or limit *inspect-limit*)))
    (cond
      ((typep object 'base:buffer)
       (%inspect-buffer object path limit))
      ((typep object 'base:decoration)
       (%inspect-decoration object path))
      ((typep object 'eikonal.chat:chat-message)
       (%inspect-chat-message object path))
      (t
       (list :type (%inspect-type-name object)
             :path path
             :doc (%inspect-value
                   (%inspect-probe (lambda () (documentation object t))))
             :slots (%inspect-slots object limit)
             :elements (%inspect-elements object limit))))))

;;; ---------------------------------------------------------------------------
;;; Agent entry: resolve the target on the frame thread, then inspect it.
;;; ---------------------------------------------------------------------------

(defun %inspect-buffer-designator (buffer-name frame)
  (if (and buffer-name (plusp (length buffer-name)))
      (or (buffer-for-name buffer-name (eikonal.esclados.frame:buffers frame))
          (error "没有打开的缓冲区叫 ~a（用 editor-buffers 列出来）。" buffer-name))
      (eikonal.esclados.frame:present-buffer frame)))

(defun %inspect-decoration-at (buffer index)
  (let ((decorations (%inspect-probe (lambda () (base:buffer-decorations buffer)))))
    (unless (and (integerp index)
                 (<= 0 index)
                 (< index (length decorations)))
      (error "缓冲区 ~a 没有第 ~a 个 decoration（共 ~a 个）。"
             (base:buffer-name buffer) index (length decorations)))
    (nth index decorations)))

(defun %inspect-chat-message-at (frame index)
  (let* ((session (and (typep frame 'eikonal) (frame-chat-session frame)))
         (messages (if session
                       (%inspect-probe
                        (lambda () (eikonal.chat:chat-session-messages session)))
                       nil)))
    (unless messages
      (error "当前窗口没有聊天会话。"))
    (unless (and (integerp index) (<= 0 index) (< index (length messages)))
      (error "会话里没有第 ~a 条消息（共 ~a 条）。" index (length messages)))
    (nth index messages)))

(defun platform-inspect (&key target buffer index limit frame)
  "Platform query :INSPECT.  TARGET is :BUFFER (default), :DECORATION or :MESSAGE."
  (let* ((frame (or frame eikonal.clim:*application-frame*))
         (target (or target :buffer))
         (limit (or limit *inspect-limit*)))
    (case target
      (:buffer
       (inspect-object (%inspect-buffer-designator buffer frame) :limit limit))
      (:decoration
       (let ((object (%inspect-buffer-designator buffer frame)))
         (inspect-object (%inspect-decoration-at object (or index 0))
                         :path (format nil "~a#~a" (base:buffer-name object) (or index 0))
                         :limit limit)))
      (:message
       (inspect-object (%inspect-chat-message-at frame (or index 0))
                       :path (format nil "message#~a" (or index 0))
                       :limit limit))
      (otherwise
       (error "未知的 inspect target：~s（用 buffer / decoration / message）。"
              target)))))
