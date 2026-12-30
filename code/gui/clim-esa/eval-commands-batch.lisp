;;; Lisp eval 的批量/失败导航命令（GB1：从 EVAL-COMMANDS.LISP 拆出）。
(cl:in-package #:eikonal.editor.platform)

(eikonal.editor.base:define-user-command
    (lisp-load-file :name "Load Lisp file"
                    :command-table global-table
                    :safety :write
                    :approval :never
                    :undo-group nil
                    :agent-callable :no)
    ()
  "LOAD the current buffer's file from disk (C-c C-k)."
  (let* ((buffer (current-buffer))
         (path (and buffer (base:buffer-filepath buffer))))
    (cond
      ((null path)
       (display-message "当前缓冲区没有文件路径。"))
      ((base:buffer-modified-p buffer)
       (multiple-value-bind (answer cancelled-p)
           (eikonal.editor.chat:read-minibuffer-line
            (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
            "缓冲区有未保存修改；输入 save 保存后加载，回车取消: " :default "")
         (if (and (not cancelled-p) answer
                  (string-equal (string-trim '(#\Space #\Tab) answer) "save"))
             (progn
               (save-buffer-file buffer)
               (let* ((form (format nil "(load ~s)" (namestring path)))
                      (result (eval-string form
                                           :source :command
                                           :caller :human
                                           :thread :worker
                                           :read-eval t
                                           :package (base:buffer-package buffer))))
                 (eikonal.lisp-mode:refresh-buffer-package buffer)
                 (eikonal.editor.platform:present-eval-result form result)
                 (display-message "~a" (eikonal.editor.platform:eval-result-summary result))))
             (display-message "取消加载。"))))
      (t
        (let* ((form (format nil "(load ~s)" (namestring path)))
               (result (eval-string form
                                    :source :command
                                    :caller :human
                                    :thread :worker
                                    :read-eval t
                                    :package (base:buffer-package buffer))))
          (eikonal.lisp-mode:refresh-buffer-package buffer)
          (eikonal.editor.platform:present-eval-result form result)
          (display-message "~a" (eikonal.editor.platform:eval-result-summary result)))))))

(eikonal.editor.base:define-user-command
    (eval-region :name "Evaluate region"
                :command-table global-table
                :safety :write
                :approval :never
                :undo-group nil
                :agent-callable :no)
    ()
  "Evaluate the selected region (C-c C-e)."
  (let* ((buffer (current-buffer))
         (selection (and buffer (getf (eikonal.editor.platform:platform-selection) :selection))))
    (if (null selection)
        (display-message "没有选区。")
        (destructuring-bind ((start-index start-offset) (end-index end-offset))
            selection
          (let* ((start (doc:make-document-position
                         start-index start-offset))
                 (end (doc:make-document-position
                       end-index end-offset))
                 (text (if (or (< end-index start-index)
                               (and (= end-index start-index)
                                    (< end-offset start-offset)))
                           (%buffer-range-text buffer end start)
                           (%buffer-range-text buffer start end))))
            (let ((result (eval-string text
                                       :source :command
                                       :caller :human
                                       :thread :worker
                                       :read-eval t
                                       :package (base:buffer-package buffer))))
              (eikonal.lisp-mode:refresh-buffer-package buffer)
              (eikonal.editor.platform:present-eval-result text result)
              (display-message "~a" (eikonal.editor.platform:eval-result-summary result))))))))

(eikonal.editor.base:define-user-command
    (lisp-compile-defun :name "Compile defun"
                        :command-table global-table
                        :safety :write
                        :approval :never
                        :undo-group nil
                        :agent-callable :no)
    ()
  "Compile the DEFUN around point; other forms fall back to EVAL (C-c C-m)."
  (let ((buffer (current-buffer)))
    (if (null buffer)
        (display-message "没有当前缓冲区。")
        (handler-case
            (let* ((offset (base:buffer-character-offset buffer (eikonal.editor.base:current-cursor)))
                   (mode (base:buffer-mode buffer))
                   (text (doc:document-plain-text buffer))
                   (start (%eval-now-ms)))
              (multiple-value-bind (begin end)
                  (base:mode-defun-bounds mode buffer offset)
                (let* ((form (read-from-string text nil nil :start begin :end end))
                       (package (base:buffer-package buffer))
                       (*package* package)
                       (values (if (and (consp form)
                                        (eq (car form) 'defun)
                                        (symbolp (second form))
                                        (listp (third form)))
                                   (list (compile (second form)
                                                  `(lambda ,(third form)
                                                     ,@(cdddr form))))
                                   (multiple-value-list (eval form))))
                       (result (%eval-success form values "" :command start)))
                  (eikonal.lisp-mode:refresh-buffer-package buffer)
                  (eikonal.editor.platform:present-eval-result (subseq text begin end) result)
                  (display-message "~a" (eikonal.editor.platform:eval-result-summary result)))))
          (error (condition)
            (let ((result (%eval-failure condition
                                         :form nil :source :command
                                         :start (%eval-now-ms))))
              (when buffer
                (base:with-optional-value
                  (multiple-value-bind (begin end)
                      (base:mode-defun-bounds
                       (base:buffer-mode buffer) buffer
                       (base:buffer-character-offset buffer (eikonal.editor.base:current-cursor)))
                    (setf *last-eval-buffer* buffer
                          *last-eval-form-positions* (list (cons begin end)))
                    (%decorate-eval-form buffer begin end))))
              (eikonal.editor.platform:present-eval-result "<compile>" result)
              (display-message "~a" (eikonal.editor.platform:eval-result-summary result))))))))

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
        (display-message "没有当前缓冲区。")
        (handler-case
            (let* ((offset (base:buffer-character-offset buffer (eikonal.editor.base:current-cursor)))
                   (mode (base:buffer-mode buffer))
                   (text (doc:document-plain-text buffer)))
              (multiple-value-bind (start end)
                  (base:mode-defun-bounds mode buffer offset)
                (let ((result (eval-string (subseq text start end)
                                           :source :command
                                           :caller :human
                                           :thread :worker
                                           :read-eval t
                                           :package (base:buffer-package buffer))))
                  (eikonal.lisp-mode:refresh-buffer-package buffer)
                  (eikonal.editor.platform:present-eval-result (subseq text start end) result)
                  (display-message "~a" (eikonal.editor.platform:eval-result-summary result)))))
          (error (condition)
            (display-message "eval-defun：~a" condition))))))

(eikonal.editor.base:define-user-command
    (eval-last-sexp :name "Evaluate last sexp"
                    :command-table global-table
                    :safety :write
                    :approval :never
                    :undo-group nil
                    :agent-callable :no)
    ()
  "Evaluate the top-level form ending at or around point (C-x C-e)."
  (let ((buffer (current-buffer)))
    (if (null buffer)
        (display-message "没有当前缓冲区。")
        (handler-case
            (let* ((offset (base:buffer-character-offset buffer (eikonal.editor.base:current-cursor)))
                   (mode (base:buffer-mode buffer))
                   (text (doc:document-plain-text buffer)))
              (multiple-value-bind (start end)
                  (base:mode-defun-bounds mode buffer (max 0 (1- offset)))
                (let ((form (subseq text start end)))
                  (let ((result (eval-string form
                                             :source :command
                                             :caller :human
                                             :thread :worker
                                             :read-eval t
                                             :package (base:buffer-package buffer))))
                    (eikonal.lisp-mode:refresh-buffer-package buffer)
                    (eikonal.editor.platform:present-eval-result form result)
                    (display-message "~a" (eikonal.editor.platform:eval-result-summary result))))))
          (error (condition)
            (display-message "eval-last-sexp：~a" condition))))))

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
        (eikonal.editor.chat:read-minibuffer-line (eikonal.clim:frame-standard-input frame)
                              "Eval: " :default "")
      (cond
        (cancelled-p
         (display-message "取消。"))
        ((or (null line) (zerop (length (string-trim '(#\Space #\Tab) line))))
         (display-message "空表达式。"))
        (t
         (let ((result (eval-string line
                                    :source :command
                                    :caller :human
                                    :thread :worker
                                    :read-eval t
                                    :package package)))
           (when buffer
             (eikonal.lisp-mode:refresh-buffer-package buffer))
           (eikonal.editor.platform:present-eval-result line result)
           (display-message "~a" (eikonal.editor.platform:eval-result-summary result))))))))


(eikonal.editor.base:define-user-command
    (lisp-refresh-font-lock :name "Refresh Lisp font-lock"
                            :command-table global-table
                            :safety :read
                            :approval :never
                            :undo-group nil
                            :agent-callable :no)
    ()
  "Re-scan the current Lisp buffer's comments/strings/keywords (C-c C-f)."
  (let ((buffer (current-buffer)))
    (if (and buffer
             (typep (base:buffer-mode buffer) 'eikonal.lisp-mode:lisp-mode))
        (progn
          (eikonal.lisp-mode:font-lock-buffer buffer)
          (eikonal.clim:redisplay-frame-pane
           eikonal.clim:*application-frame*
           (editor-window eikonal.clim:*application-frame*) :force-p t)
          (display-message "已刷新 Lisp font-lock。"))
        (display-message "当前缓冲区不是 Lisp 模式。"))))

(bind-key 'global-table '((#\c :control) (#\m :control)) 'lisp-compile-defun)
(bind-key 'global-table '((#\c :control) (#\k :control)) 'lisp-load-file)
(bind-key 'global-table '((#\c :control) (#\e :control)) 'eval-region)
(bind-key 'global-table '((#\c :control) (#\d :control)) 'lisp-describe-symbol-at-point)
(bind-key 'global-table '(#\x :control :meta) 'eval-defun)
(bind-key 'global-table '((#\x :control) (#\e :control)) 'eval-last-sexp)
(bind-key 'global-table '(#\: :meta) 'eval-expression)

;;; ---------------------------------------------------------------------------
;;; LV1：撤销会话级授权（live 写族 + 通用工具审批）
;;; ---------------------------------------------------------------------------

(defun %revoke-live-write-grants ()
  "Clear every session-level approval grant; NIL when the chat backend is not loaded.

The chat backend is optional (`EIKONAL_CHAT=0` skips it), so the command looks the
symbol up at call time instead of making the editor depend on harness.  Newer
backends clear live-write grants and per-tool session grants together; the old
symbol is kept as a fallback for an image that still has the previous backend."
  (let* ((package (find-package "EIKONAL.CHAT.HARNESS"))
         (symbol (and package
                      (or (find-symbol "REVOKE-ALL-SESSION-APPROVALS" package)
                          (find-symbol "REVOKE-ALL-LIVE-WRITES" package)))))
    (when (and symbol (fboundp symbol))
      (funcall symbol))))

(eikonal.editor.base:define-user-command
    (live-write-revoke :name "Revoke session approvals"
                       :command-table global-table
                       :safety :write
                       :approval :never
                       :undo-group nil
                       :agent-callable :no)
    ()
  "Revoke every session's approval grants (LV1 + per-tool approvals).

The next `lisp-eval` / `lisp-load` / `lisp-source` or approved tool (for example
`web_fetch`) asks again.
"
  (if (%revoke-live-write-grants)
      (display-message "已撤销会话级审批授权；下一次工具调用会重新询问。")
      (display-message "聊天后端未加载，没有可撤销的会话级审批授权。")))
