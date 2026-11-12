;;; EVAL-COMMANDS --- C-M-x / M-: style entry points (LM1 L0).
;;;
;;; The command only finds the form span; evaluation still goes through
;;; EVAL-STRING (EP1), so the result is the same structured object the agent
;;; tools use.  The human sees a one-line summary for now; the full *Lisp*
;;; buffer is RP1 A4.
(cl:in-package #:eikonal.editor.base)

(defun %buffer-character-offset (buffer)
  "Point's 0-based character offset into BUFFER's plain text."
  (let* ((point (edit:point buffer))
         (line (edit:cursor-line-number point))
         (column (edit:cursor-column point))
         (text (eikonal.document:document-plain-text buffer))
         (length (length text))
         (offset 0))
    (dotimes (index line)
      (declare (ignore index))
      (let ((newline (position #\Newline text :start offset)))
        (setf offset (if newline (1+ newline) length))))
    (+ offset column)))

(eikonal.editor.base:define-user-command
    (eval-defun :name "Evaluate defun"
                :command-table global-table
                :safety :write
                :approval :never
                :undo-group nil
                :agent-callable :no)
    ()
  "Evaluate the top-level form around point in the current buffer."
  (let ((buffer (current-buffer)))
    (if (null buffer)
        (mini:display-message "没有当前缓冲区。")
        (handler-case
            (let* ((offset (%buffer-character-offset buffer))
                   (mode (base:buffer-mode buffer))
                   (text (eikonal.document:document-plain-text buffer)))
              (multiple-value-bind (start end)
                  (base:mode-defun-bounds mode buffer offset)
                (let ((result (eval-string (subseq text start end)
                                           :source :command
                                           :caller :human
                                           :thread :worker
                                           :read-eval t
                                           :package (base:buffer-package buffer))))
                  (mini:display-message "~a" (eval-result-summary result)))))
          (error (condition)
            (mini:display-message "eval-defun：~a" condition))))))

(eikonal.editor.base:define-user-command
    (eval-expression :name "Evaluate expression"
                     :command-table global-table
                     :safety :write
                     :approval :never
                     :undo-group nil
                     :agent-callable :no)
    ()
  "Read one form in the minibuffer and evaluate it (M-:)."
  (let* ((frame eikonal.clim:*application-frame*)
         (buffer (current-buffer))
         (package (if buffer (base:buffer-package buffer) *package*)))
    (multiple-value-bind (line cancelled-p)
        (read-minibuffer-line (eikonal.clim:frame-standard-input frame)
                              "Eval: " :default "")
      (cond
        (cancelled-p
         (mini:display-message "取消。"))
        ((or (null line) (zerop (length (string-trim '(#\Space #\Tab) line))))
         (mini:display-message "空表达式。"))
        (t
         (let ((result (eval-string line
                                    :source :command
                                    :caller :human
                                    :thread :worker
                                    :read-eval t
                                    :package package)))
           (mini:display-message "~a" (eval-result-summary result))))))))

(bind-key 'global-table '(#\x :control :meta) 'eval-defun)
(bind-key 'global-table '(#\: :meta) 'eval-expression)
