;;; INSPECTOR-UI --- the human *Inspector* pane (RP1 A4).
;;;
;;; INSPECTOR.LISP answers the data (inspect-object); this file renders it,
;;; resolves "the thing at point" (a decoration covering the cursor, else the
;;; buffer) and owns the *Inspector* split pane.  The agent tool and the human
;;; view therefore share one inspect-object implementation.
(cl:in-package #:eikonal.editor.base)

(defvar *inspector-buffer* nil
  "The latest *Inspector* buffer.")
(defvar *inspector-pane* nil
  "The split pane showing *Inspector*, if one has been made.")

(defun fformat-inspect-entry (entry)
  "One elements entry as a line; decorations and sequence items differ in shape."
  (if (loop for (key value) on entry by #'cddr thereis (eq key :value))
      (format nil "[~d] ~a" (getf entry :index) (getf entry :value))
      (format nil "~a:~a-~a:~a ~a"
              (getf entry :line) (getf entry :column)
              (getf entry :end-line) (getf entry :end-column)
              (getf entry :attributes))))

(defun format-inspect-text (object &key path)
  "Human-readable rendering of INSPECT-OBJECT for the *Inspector* pane."
  (let ((row (inspect-object object :path path)))
    (with-output-to-string (out)
      (format out "--- inspector ---~%")
      (format out "type: ~a~%" (getf row :type))
      (format out "path: ~a~%" (or (getf row :path) "(none)"))
      (when (getf row :doc)
        (format out "doc:  ~a~%" (getf row :doc)))
      (format out "slots:~%")
      (if (null (getf row :slots))
          (format out "  (none)~%")
          (loop for slot in (getf row :slots)
                do (format out "  ~a = ~a~%"
                           (getf slot :name) (getf slot :value))))
      (format out "elements:~%")
      (if (null (getf row :elements))
          (format out "  (none)~%")
          (loop for entry in (getf row :elements)
                do (format out "  ~a~%" (fformat-inspect-entry entry))))
      (format out "~%M-x lisp-inspect-quit 收起。~%"))))

(defun decoration-covering-p (decoration line column)
  "Is (LINE, COLUMN) inside DECORATION?  Spans are half open [start, end)."
  (let ((start-line (base:decoration-start-line decoration))
        (start-column (base:decoration-start-column decoration))
        (end-line (base:decoration-end-line decoration))
        (end-column (base:decoration-end-column decoration)))
    (and (or (> line start-line)
             (and (= line start-line) (>= column start-column)))
         (or (< line end-line)
             (and (= line end-line) (< column end-column))))))

(defun decoration-at-point (buffer)
  "The first decoration covering BUFFER's cursor, or NIL."
  (let ((line (current-line-number buffer))
        (column (current-column buffer))
        (decorations (handler-case (base:buffer-decorations buffer)
                       (error () nil))))
    (and (integerp line) (integerp column)
         (find-if (lambda (decoration)
                    (decoration-covering-p decoration line column))
                  decorations))))

(defun inspect-target-at-point (&optional (buffer (current-buffer)))
  "The decoration under the cursor, else BUFFER; NIL without a buffer."
  (and buffer (or (decoration-at-point buffer) buffer)))

(defun show-inspector (object &key path)
  "Show OBJECT's inspect view in a read-only *Inspector* split pane."
  (handler-case
      (let ((buffer (base:make-text-buffer-from-string
                     (format-inspect-text object :path path)
                     :mode (base:find-mode 'text-mode))))
        (setf (base:buffer-name buffer) "*Inspector*"
              (base:buffer-read-only-p buffer) t
              *inspector-buffer* buffer)
        (let ((pane *inspector-pane*))
          (unless (and pane (eikonal.clim:sheet-grafted-p pane))
            (setf pane (split-window-in-frame)))
          (when pane
            (show-buffer buffer eikonal.clim:*application-frame* pane)
            (setf *inspector-pane* pane))
          buffer))
    (error (condition)
      (declare (ignore condition))
      nil)))

(defun node-at-point-object (&optional (frame eikonal.clim:*application-frame*))
  "The document node under the caret, or NIL without a session/caret."
  (let* ((state (and frame (eikonal.editor.platform:platform-current-state frame)))
         (caret (and state (base:view-state-caret state)))
         (document (and frame (eikonal.editor.platform:platform-current-document frame))))
    (when (and document caret)
      ;; CM1.6：块内光标要用 path 取叶节点；只拿根层 index 会看到整个块。
      (doc:document-node-at-path
       document (doc:document-position-path caret)))))

(defun presentation-object-of-node (node)
  "The semantic object a document node presents: a chat message, else NODE."
  (cond
    ((null node) nil)
    ((typep node 'eikonal.chat:message-node)
     (eikonal.chat:message-node-message node))
    (t node)))

(defun presentation-object-at-point (&optional (frame eikonal.clim:*application-frame*))
  "PRESENTATION-OBJECT-OF-NODE applied to the node under the caret."
  (presentation-object-of-node (node-at-point-object frame)))

(eikonal.editor.base:define-user-command
    (lisp-inspect :name "Inspect"
                  :command-table global-table
                  :safety :read
                  :approval :never
                  :undo-group nil
                  :agent-callable :no)
    ()
  "Inspect the decoration/node at point, else the current buffer (M-x inspect)."
  (let* ((buffer (current-buffer))
         (target (or (and buffer (decoration-at-point buffer))
                     (presentation-object-at-point)
                     buffer)))
    (if target
        (show-inspector target
                        :path (format nil "~a" (base:buffer-name (current-buffer))))
        (display-message "没有可检查的缓冲区。"))))

(eikonal.editor.base:define-user-command
    (lisp-inspect-state :name "Inspect view state"
                        :command-table global-table
                        :safety :read
                        :approval :never
                        :undo-group nil
                        :agent-callable :no)
    ()
  "Inspect the current view state; its caret slot prints the node path (CM1.6)."
  (let ((state (and eikonal.clim:*application-frame*
                    (eikonal.editor.platform:platform-current-state eikonal.clim:*application-frame*))))
    (if state
        (show-inspector state :path "state")
        (display-message "没有当前 view state。"))))

(eikonal.editor.base:define-user-command
    (lisp-inspect-buffer :name "Inspect buffer"
                         :command-table global-table
                         :safety :read
                         :approval :never
                         :undo-group nil
                         :agent-callable :no)
    ()
  "Inspect the current buffer itself (M-x lisp-inspect-buffer)."
  (let ((buffer (current-buffer)))
    (if buffer
        (show-inspector buffer :path (base:buffer-name buffer))
        (display-message "没有当前缓冲区。"))))

(eikonal.editor.base:define-user-command
    (lisp-inspect-quit :name "Quit inspector window"
                       :command-table global-table
                       :safety :read
                       :approval :never
                       :undo-group nil
                       :agent-callable :no)
    ()
  "Hide the *Inspector* split pane (M-x)."
  (let ((pane *inspector-pane*))
    (if (and pane (eikonal.clim:sheet-grafted-p pane))
        (progn (delete-window-in-frame eikonal.clim:*application-frame* pane)
               (setf *inspector-pane* nil)
               (display-message "已收起 *Inspector*。"))
        (display-message "没有打开的 *Inspector*。"))))
