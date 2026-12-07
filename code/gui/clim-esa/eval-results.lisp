;;; EVAL-RESULTS --- *Lisp* result buffer, formatting and last-error views.
(cl:in-package #:eikonal.editor.platform)

(defun eval-result-summary (result)
  "One line for a human-facing pane; agent tools use EVAL-RESULT-PLIST."
  (case (eval-result-status result)
    (:ok (if (plusp (length (eval-result-printed result)))
             (eval-result-printed result)
             "OK"))
    (:failed
     (let ((condition (%eval-condition-wire (eval-result-condition result))))
       (format nil "~a: ~a"
               (getf condition :code)
               (getf condition :message))))
    (otherwise (string-downcase (symbol-name (eval-result-status result))))))


(defvar *eval-result-history* ""
  "Text accumulated in the *Lisp* result buffer (A4 will replace this with a
proper REPL buffer; the command path already feeds it).")

(defvar *eval-result-pane* nil
  "The split pane showing *Lisp*, if one has been made.")

(defvar *eval-result-buffer* nil
  "The latest *Lisp* result buffer, so SHOW-LISP-RESULTS can bring it back.")

(defvar *last-eval-result* nil
  "The most recent EVAL-RESULT, so LISP-SHOW-LAST-ERROR can expand it.")

(defun present-eval-text (entry)
  "Append ENTRY to the *Lisp* result buffer and show it in a split pane."
  (handler-case
      (let* ((history (concatenate 'string *eval-result-history* entry))
             (buffer (base:make-text-buffer-from-string
                      history :mode (base:find-mode 'text-mode))))
        (setf (base:buffer-name buffer) "*Lisp*"
              ;; Results are output, not an editing surface: the editable REPL
              ;; is *Lisp REPL* (C-j/C-RET).  Copy/kill still work.
              (base:buffer-read-only-p buffer) t
              *eval-result-history* history
              *eval-result-buffer* buffer)
        (let ((pane *eval-result-pane*))
          (unless (and pane (eikonal.clim:sheet-grafted-p pane))
            (setf pane (split-window-in-frame)))
          (when pane
            (show-buffer buffer eikonal.clim:*application-frame* pane)
            (setf *eval-result-pane* pane))))
    (error (condition)
      (declare (ignore condition))
      nil)))

(defun present-eval-result (form result)
  "Append FORM + RESULT to the *Lisp* result buffer and show it in a split pane."
  (setf *last-eval-result* result)
  (when (eq (eval-result-status result) :failed)
    ;; T4: the user-facing first line is a Chinese summary; the raw condition
    ;; is the detail line, kept for copying into a debug report.
    (base:present-user-error
     :eval
     :detail (getf (%eval-condition-wire (eval-result-condition result))
                   :message)))
  (present-eval-text
   (format nil "~&> ~a~%~a~%" form (eval-result-summary result))))


(defun eval-backtrace-text (backtrace &key (limit 20))
  "Render BACKTRACE for humans.

BACKTRACE is normally the structured frame list from EVAL-FORM.  A string is
kept for results produced by an older child image, which used to print the
backtrace."
  (cond
    ((null backtrace) "")
    ((stringp backtrace) backtrace)
    ((listp backtrace)
     (with-output-to-string (out)
       (loop for frame in (if (> (length backtrace) limit)
                              (subseq backtrace 0 limit)
                              backtrace)
             for index from 0
             do (format out "~2d: ~a~@[  (~a)~]~%"
                        index
                        (or (getf frame :function) "(unknown)")
                        (getf frame :source)))))
    (t (princ-to-string backtrace))))

(defun format-eval-result (result)
  "Human-readable multi-section view of RESULT for *Lisp*."
  (let ((plist (eval-result-plist result)))
    (with-output-to-string (out)
      (format out "~&--- eval result ---~%")
      (format out "status:   ~a~%" (getf plist :status))
      (format out "values:   ~s~%" (getf plist :values))
      (format out "printed:  ~a~%" (getf plist :printed))
      (format out "output:   ~a~%" (getf plist :output))
      (format out "duration: ~a ms~%" (getf plist :duration-ms))
      (format out "image:    ~s~%" (getf plist :image))
      (when (getf plist :condition)
        (format out "condition:~%~s~%" (getf plist :condition)))
      (when (getf plist :restarts)
        (format out "restarts:~%~s~%" (getf plist :restarts)))
      (when (getf plist :batch)
        (format out "batch:~%")
        (loop for entry in (getf plist :batch)
              for index from 0
              do (format out "  ~d: ~a~@[ ~s~]~%"
                         index (getf entry :status) (getf entry :form))))
      (when (getf plist :backtrace)
        (format out "backtrace:~%~a~%" (eval-backtrace-text (getf plist :backtrace)))))))

(eikonal.editor.base:define-user-command
    (lisp-show-last-result :name "Show last Lisp result"
                           :command-table global-table
                           :safety :read
                           :approval :never
                           :undo-group nil
                           :agent-callable :no)
    ()
  "Show the full last eval-result plist in *Lisp* (M-x)."
  (let ((result *last-eval-result*))
    (if (null result)
        (display-message "还没有求值结果。")
        (present-eval-text (format-eval-result result)))))

(eikonal.editor.base:define-user-command
    (lisp-show-last-error :name "Show last Lisp error"
                          :command-table global-table
                          :safety :read
                          :approval :never
                          :undo-group nil
                          :agent-callable :no)
    ()
  "Expand the last eval result's condition and backtrace into *Lisp*."
  (let* ((result *last-eval-result*)
         (plist (and result (eval-result-plist result)))
         (condition (and plist (getf plist :condition))))
    (if (null condition)
        (display-message "上次求值没有错误。")
        (present-eval-text
         (format nil "~&--- last error ---~%~a~%~%backtrace~%~a~%"
                 condition
                 (eval-backtrace-text (getf plist :backtrace)))))))


(eikonal.editor.base:define-user-command
    (show-lisp-results :name "Show Lisp results"
                       :command-table global-table
                       :safety :read
                       :approval :never
                       :undo-group nil
                       :agent-callable :no)
    ()
  "Show the *Lisp* result buffer in a split pane (C-c C-z)."
  (let ((buffer *eval-result-buffer*))
    (if (null buffer)
        (display-message "还没有 *Lisp* 结果。")
        (let ((pane *eval-result-pane*))
          (unless (and pane (eikonal.clim:sheet-grafted-p pane))
            (setf pane (split-window-in-frame)))
          (when pane
            (show-buffer buffer eikonal.clim:*application-frame* pane)
            (setf *eval-result-pane* pane))))))

(eikonal.editor.base:define-user-command
    (clear-lisp-results :name "Clear Lisp results"
                        :command-table global-table
                        :safety :read
                        :approval :never
                        :undo-group nil
                        :agent-callable :no)
    ()
  "Clear the *Lisp* result history and buffer."
  (setf *eval-result-history* ""
        *eval-result-buffer* nil)
  (let ((pane *eval-result-pane*))
    (when (and pane (eikonal.clim:sheet-grafted-p pane))
      (let ((buffer (base:make-text-buffer-from-string
                     "" :mode (base:find-mode 'text-mode))))
        (setf (base:buffer-name buffer) "*Lisp*")
        (show-buffer buffer eikonal.clim:*application-frame* pane))))
  (display-message "已清空 *Lisp*。"))


(bind-key 'global-table '((#\c :control) (#\z :control)) 'show-lisp-results)
