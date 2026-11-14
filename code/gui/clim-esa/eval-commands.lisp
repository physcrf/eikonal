;;; EVAL-COMMANDS --- eval-defun/region/expression and source jumps.
(cl:in-package #:eikonal.editor.base)

(defvar *last-eval-buffer* nil
  "Buffer that produced *LAST-EVAL-RESULT*, for reader-error jumps.")

(defvar *last-eval-form-positions* nil
  "Start offsets of the forms in the last LISP-EVAL-BUFFER run.")

(defvar *last-failure-index* -1
  "Index of the last failed batch form visited by LISP-GOTO-NEXT-FAILURE.")


(defun %buffer-range-text (buffer start end)
  "Plain text between document positions START and END."
  (let* ((count (eikonal.document:document-node-count buffer))
         (start-index (min (max 0 (eikonal.document:document-position-index start))
                           count))
         (end-index (min (max 0 (eikonal.document:document-position-index end))
                         count))
         (start-offset (eikonal.document:document-position-offset start))
         (end-offset (eikonal.document:document-position-offset end)))
    (when (>= end-index count)
      ;; A position at document-end is (node-count 0); its text is the end of
      ;; the last node, not an empty node at COUNT.
      (when (plusp count)
        (setf end-offset
              (length (eikonal.document:node-plain-text
                       (eikonal.document:document-node-at buffer (1- count)))))))
    (cond
      ((and (= start-index end-index) (= start-index count))
       "")
      ((= start-index end-index)
       (let* ((node (eikonal.document:document-node-at buffer start-index))
              (text (eikonal.document:node-plain-text node)))
         (subseq text start-offset end-offset)))
      (t
       (with-output-to-string (out)
         (loop for index from start-index below end-index
               for node = (eikonal.document:document-node-at buffer index)
               for text = (eikonal.document:node-plain-text node)
               for from = (if (= index start-index) start-offset 0)
               for to = (if (= index (1- end-index)) end-offset (length text))
               do (write-string text out :start from :end to)))))))

(defun %read-buffer-forms (text package)
  "Read every top-level form in TEXT in PACKAGE."
  (let ((*package* (or (find-package package) *package*))
        (*read-eval* t)
        (position 0)
        (forms '())
        (positions '())
        (eof (list :eof)))
    (loop
      (let ((start (position-if-not (lambda (character)
                                      (member character
                                              '(#\Space #\Tab #\Newline #\Return)
                                              :test #'char=))
                                    text :start position)))
        (when (or (null start) (>= start (length text)))
          (return (values (nreverse forms) (nreverse positions))))
        (multiple-value-bind (form end)
            (handler-case
                (read-from-string text nil eof :start start)
              (error ()
                (error (make-condition 'eval-read-error
                                       :text text :position start))))
          (if (eq form eof)
              (return (values (nreverse forms) (nreverse positions)))
              (progn
                (push form forms)
                (push (cons start end) positions)
                (setf position end))))))))

(eikonal.editor.base:define-user-command
    (lisp-eval-buffer :name "Evaluate Lisp buffer"
                      :command-table global-table
                      :safety :write
                      :approval :never
                      :undo-group nil
                      :agent-callable :no)
    ()
  "Evaluate every top-level form in the current buffer (M-x)."
  (let ((buffer (current-buffer)))
    (if (null buffer)
        (mini:display-message "没有当前缓冲区。")
        (handler-case
            (multiple-value-bind (forms positions)
                (%read-buffer-forms
                 (eikonal.document:document-plain-text buffer)
                 (base:buffer-package buffer))
              (if (null forms)
                  (mini:display-message "缓冲区没有 form。")
                  (let ((result (eval-batch forms
                                            :source :command
                                            :caller :human
                                            :thread :worker
                                            :package (base:buffer-package buffer))))
                    (setf *last-eval-buffer* buffer
                          *last-eval-form-positions* positions)
                    (eikonal.lisp-mode:refresh-buffer-package buffer)
                    (present-eval-result "<buffer>" result)
                    (mini:display-message "~a" (eval-result-summary result)))))
          (error (condition)
            (let ((result (%eval-failure condition :source :command)))
              (setf *last-eval-buffer* buffer)
              (present-eval-result "<buffer>" result)
              (mini:display-message "~a" (eval-result-summary result))))))))

(defun %offset-line-column (buffer offset)
  (let* ((text (eikonal.document:document-plain-text buffer))
         (offset (min (max 0 offset) (length text)))
         (line 0) (column 0) (position 0))
    (loop while (< position offset)
          do (let ((newline (position #\Newline text :start position
                                                       :end offset)))
               (if newline
                   (progn (incf line)
                          (setf position (1+ newline)
                                column 0))
                   (progn (incf column)
                          (incf position)))))
    (values line column)))

(defun %goto-buffer-offset (buffer offset)
  (multiple-value-bind (line column) (%offset-line-column buffer offset)
    (edit:move-cursor-to-line (edit:point buffer) line column)
    (values line column)))

(defun %decorate-eval-form (buffer start end)
  (base:remove-decorations-with-tag buffer :lisp-eval-form)
  (multiple-value-bind (start-line start-column) (%offset-line-column buffer start)
    (multiple-value-bind (end-line end-column) (%offset-line-column buffer end)
      (base:add-decoration buffer start-line start-column end-line end-column
                           (list :face :highlight :tag :lisp-eval-form))))
  buffer)

(defun %decorate-reader-error (buffer offset)
  (base:remove-decorations-with-tag buffer :lisp-reader-error)
  (multiple-value-bind (line column) (%offset-line-column buffer offset)
    (base:add-decoration buffer line column line (1+ column)
                         (list :face :error :tag :lisp-reader-error)))
  buffer)

(eikonal.editor.base:define-user-command
    (lisp-show-failures :name "Show failed eval forms"
                        :command-table global-table
                        :safety :read
                        :approval :never
                        :undo-group nil
                        :agent-callable :no)
    ()
  "List failed forms from the last LISP-EVAL-BUFFER batch (M-x)."
  (let* ((result *last-eval-result*)
         (plist (and result (eval-result-plist result)))
         (batch (and plist (getf plist :batch)))
         (failed (loop for entry in batch
                       for i from 0
                       when (eq (getf entry :status) :failed)
                         collect (cons i entry))))
    (if (null failed)
        (mini:display-message "上次 batch 没有失败。")
        (present-eval-text
         (with-output-to-string (out)
           (format out "~&--- failed forms ---~%")
           (dolist (entry failed)
             (let* ((index (car entry))
                    (range (nth index *last-eval-form-positions*))
                    (source (and range *last-eval-buffer*
                                 (subseq (eikonal.document:document-plain-text
                                          *last-eval-buffer*)
                                         (car range) (cdr range)))))
               (format out "~d: ~a~%" index
                       (or source (getf (cdr entry) :form))))))))))

(eikonal.editor.base:define-user-command
    (lisp-goto-next-failure :name "Goto next failed eval form"
                            :command-table global-table
                            :safety :read
                            :approval :never
                            :undo-group nil
                            :agent-callable :no)
    ()
  "Cycle through failed forms of the last LISP-EVAL-BUFFER batch (M-x)."
  (let* ((result *last-eval-result*)
         (plist (and result (eval-result-plist result)))
         (batch (and plist (getf plist :batch)))
         (positions *last-eval-form-positions*)
         (buffer *last-eval-buffer*)
         (failed (loop for entry in batch
                       for i from 0
                       when (eq (getf entry :status) :failed)
                         collect i)))
    (cond
      ((null failed) (mini:display-message "上次 batch 没有失败。"))
      ((or (null buffer) (null positions))
       (mini:display-message "没有失败 form 的位置。"))
      (t
       (let* ((after (position-if (lambda (index) (> index *last-failure-index*))
                                  failed))
              (index (if after (nth after failed) (first failed)))
              (range (nth index positions)))
         (setf *last-failure-index* index)
         (%goto-buffer-offset buffer (car range))
         (%decorate-eval-form buffer (car range) (cdr range))
         (show-buffer buffer)
         (mini:display-message "失败 form ~d。" index))))))

(eikonal.editor.base:define-user-command
    (lisp-goto-first-failure :name "Goto first failed eval form"
                             :command-table global-table
                             :safety :read
                             :approval :never
                             :undo-group nil
                             :agent-callable :no)
    ()
  "Jump to the first failed form of the last LISP-EVAL-BUFFER batch (M-x)."
  (let* ((result *last-eval-result*)
         (plist (and result (eval-result-plist result)))
         (batch (and plist (getf plist :batch)))
         (positions *last-eval-form-positions*)
         (buffer *last-eval-buffer*)
         (index (loop for entry in batch
                      for i from 0
                      when (eq (getf entry :status) :failed)
                        return i)))
    (cond
      ((null batch) (mini:display-message "上次不是 batch 求值。"))
      ((null index) (mini:display-message "上次 batch 没有失败。"))
      ((or (null buffer) (>= index (length positions)))
       (mini:display-message "没有失败 form 的位置。"))
      (t
       (let ((range (nth index positions)))
         (%goto-buffer-offset buffer (car range))
         (%decorate-eval-form buffer (car range) (cdr range))
         (show-buffer buffer)
         (mini:display-message "跳到失败 form ~d。" index))))))

(eikonal.editor.base:define-user-command
    (lisp-goto-eval-form :name "Goto evaluated form"
                         :command-table global-table
                         :safety :read
                         :approval :never
                         :undo-group nil
                         :agent-callable :no)
    ()
  "Jump to a form from the last LISP-EVAL-BUFFER run (M-x)."
  (let* ((buffer *last-eval-buffer*)
         (positions *last-eval-form-positions*))
    (if (or (null buffer) (null positions))
        (mini:display-message "没有 eval-buffer 的 form 记录。")
        (multiple-value-bind (line cancelled-p)
            (read-minibuffer-line
             (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
             (format nil "Form index 0..~d: " (1- (length positions)))
             :default "0")
          (let* ((answer (if cancelled-p "" line))
                 (index (base:with-optional-value (parse-integer (string-trim '(#\Space #\Tab)
                                                                    answer)))))
            (if (or (null index) (not (<= 0 index (1- (length positions)))))
                (mini:display-message "索引无效。")
                (let ((range (nth index positions)))
                  (%goto-buffer-offset buffer (car range))
                  (%decorate-eval-form buffer (car range) (cdr range))
                  (show-buffer buffer)
                  (mini:display-message "跳到 form ~d（位置 ~d）。" index (car range)))))))))

(eikonal.editor.base:define-user-command
    (lisp-goto-last-error :name "Goto last reader error"
                          :command-table global-table
                          :safety :read
                          :approval :never
                          :undo-group nil
                          :agent-callable :no)
    ()
  "Jump to the position of the last EVAL-READ-ERROR (M-x)."
  (let* ((result *last-eval-result*)
         (plist (and result (eval-result-plist result)))
         (condition (and plist (getf plist :condition)))
         (position (and condition (getf condition :position))))
    (cond
      ((null condition)
       (mini:display-message "上次求值没有错误。"))
      ((not (string= (getf condition :class) "eval-read-error"))
       (mini:display-message "上次错误不是 reader error。"))
      ((null position)
       (mini:display-message "reader error 没有位置。"))
      (t
       (let ((buffer (or *last-eval-buffer* (current-buffer))))
         (if (null buffer)
             (mini:display-message "找不到出错缓冲区。")
             (progn
               (%goto-buffer-offset buffer position)
               (%decorate-reader-error buffer position)
               (show-buffer buffer)
               (mini:display-message "跳到位置 ~d。" position))))))))

(eikonal.editor.base:define-user-command
    (lisp-describe-symbol-at-point :name "Describe Lisp symbol at point"
                                   :command-table global-table
                                   :safety :read
                                   :approval :never
                                   :undo-group nil
                                   :agent-callable :no)
    ()
  "Describe the Lisp symbol under point without prompting (C-c C-d)."
  (let* ((buffer (current-buffer))
         (mode (and buffer (base:buffer-mode buffer)))
         (name (and buffer
                    (base:mode-symbol-at-point
                     mode buffer (base:buffer-character-offset buffer)))))
    (if (null name)
        (progn
          (eikonal.clim:beep)
          (mini:display-message "光标下没有 Lisp 符号。"))
        (with-help-errors (:label "描述符号失败")
          (let ((symbol (help-find-symbol name)))
            (if symbol
                (help-show-topic (list :symbol symbol))
                (help-out-missing-note name "符号")))))))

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
       (mini:display-message "当前缓冲区没有文件路径。"))
      ((base:buffer-modified-p buffer)
       (multiple-value-bind (answer cancelled-p)
           (read-minibuffer-line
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
                 (present-eval-result form result)
                 (mini:display-message "~a" (eval-result-summary result))))
             (mini:display-message "取消加载。"))))
      (t
        (let* ((form (format nil "(load ~s)" (namestring path)))
               (result (eval-string form
                                    :source :command
                                    :caller :human
                                    :thread :worker
                                    :read-eval t
                                    :package (base:buffer-package buffer))))
          (eikonal.lisp-mode:refresh-buffer-package buffer)
          (present-eval-result form result)
          (mini:display-message "~a" (eval-result-summary result)))))))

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
         (selection (and buffer (getf (platform-selection) :selection))))
    (if (null selection)
        (mini:display-message "没有选区。")
        (destructuring-bind ((start-index start-offset) (end-index end-offset))
            selection
          (let* ((start (eikonal.document:make-document-position
                         start-index start-offset))
                 (end (eikonal.document:make-document-position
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
              (present-eval-result text result)
              (mini:display-message "~a" (eval-result-summary result))))))))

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
        (mini:display-message "没有当前缓冲区。")
        (handler-case
            (let* ((offset (base:buffer-character-offset buffer))
                   (mode (base:buffer-mode buffer))
                   (text (eikonal.document:document-plain-text buffer))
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
                  (present-eval-result (subseq text begin end) result)
                  (mini:display-message "~a" (eval-result-summary result)))))
          (error (condition)
            (let ((result (%eval-failure condition
                                         :form nil :source :command
                                         :start (%eval-now-ms))))
              (when buffer
                (base:with-optional-value
                  (multiple-value-bind (begin end)
                      (base:mode-defun-bounds
                       (base:buffer-mode buffer) buffer
                       (base:buffer-character-offset buffer))
                    (setf *last-eval-buffer* buffer
                          *last-eval-form-positions* (list (cons begin end)))
                    (%decorate-eval-form buffer begin end))))
              (present-eval-result "<compile>" result)
              (mini:display-message "~a" (eval-result-summary result))))))))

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
            (let* ((offset (base:buffer-character-offset buffer))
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
                  (eikonal.lisp-mode:refresh-buffer-package buffer)
                  (present-eval-result (subseq text start end) result)
                  (mini:display-message "~a" (eval-result-summary result)))))
          (error (condition)
            (mini:display-message "eval-defun：~a" condition))))))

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
        (mini:display-message "没有当前缓冲区。")
        (handler-case
            (let* ((offset (base:buffer-character-offset buffer))
                   (mode (base:buffer-mode buffer))
                   (text (eikonal.document:document-plain-text buffer)))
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
                    (present-eval-result form result)
                    (mini:display-message "~a" (eval-result-summary result))))))
          (error (condition)
            (mini:display-message "eval-last-sexp：~a" condition))))))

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
           (when buffer
             (eikonal.lisp-mode:refresh-buffer-package buffer))
           (present-eval-result line result)
           (mini:display-message "~a" (eval-result-summary result))))))))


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
          (mini:display-message "已刷新 Lisp font-lock。"))
        (mini:display-message "当前缓冲区不是 Lisp 模式。"))))

(bind-key 'global-table '((#\c :control) (#\m :control)) 'lisp-compile-defun)
(bind-key 'global-table '((#\c :control) (#\k :control)) 'lisp-load-file)
(bind-key 'global-table '((#\c :control) (#\e :control)) 'eval-region)
(bind-key 'global-table '((#\c :control) (#\d :control)) 'lisp-describe-symbol-at-point)
(bind-key 'global-table '(#\x :control :meta) 'eval-defun)
(bind-key 'global-table '((#\x :control) (#\e :control)) 'eval-last-sexp)
(bind-key 'global-table '(#\: :meta) 'eval-expression)

;;; ---------------------------------------------------------------------------
;;; LV1：撤销会话级 live 写授权
;;; ---------------------------------------------------------------------------

(defun %revoke-live-write-grants ()
  "Clear every live-write session grant; NIL when the chat backend is not loaded.

The chat backend is optional (`EIKONAL_CHAT=0` skips it), so the command looks the
symbol up at call time instead of making the editor depend on harness."
  (let* ((package (find-package "EIKONAL.CHAT.HARNESS"))
         (symbol (and package (find-symbol "REVOKE-ALL-LIVE-WRITES" package))))
    (when (and symbol (fboundp symbol))
      (funcall symbol))))

(eikonal.editor.base:define-user-command
    (live-write-revoke :name "Revoke live write grants"
                       :command-table global-table
                       :safety :write
                       :approval :never
                       :undo-group nil
                       :agent-callable :no)
    ()
  "Revoke every session's live-write grant (LV1).

The next `lisp-eval` / `eval-batch` / `lisp-compile` / `lisp-load-*` asks again.
"
  (if (%revoke-live-write-grants)
      (mini:display-message "已撤销 live 写授权；下一次 eval/compile/load 会重新询问。")
      (mini:display-message "聊天后端未加载，没有可撤销的 live 写授权。")))
