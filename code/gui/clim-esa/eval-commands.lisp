;;; EVAL-COMMANDS --- eikonal.editor.platform:eval-defun/region/expression and source jumps.
(cl:in-package #:eikonal.editor.platform)

(defvar *last-eval-buffer* nil
  "Buffer that produced *LAST-EVAL-RESULT*, for reader-error jumps.")

(defvar *last-eval-form-positions* nil
  "Start offsets of the forms in the last LISP-EVAL-BUFFER run.")

(defvar *last-failure-index* -1
  "Index of the last failed batch form visited by LISP-GOTO-NEXT-FAILURE.")


(defun %buffer-range-text (buffer start end)
  "Plain text between document positions START and END."
  (let* ((count (doc:document-node-count buffer))
         (start-index (min (max 0 (doc:document-position-index start))
                           count))
         (end-index (min (max 0 (doc:document-position-index end))
                         count))
         (start-offset (doc:document-position-offset start))
         (end-offset (doc:document-position-offset end)))
    (when (>= end-index count)
      ;; A position at document-end is (node-count 0); its text is the end of
      ;; the last node, not an empty node at COUNT.
      (when (plusp count)
        (setf end-offset
              (length (doc:node-plain-text
                       (doc:document-node-at buffer (1- count)))))))
    (cond
      ((and (= start-index end-index) (= start-index count))
       "")
      ((= start-index end-index)
       (let* ((node (doc:document-node-at buffer start-index))
              (text (doc:node-plain-text node)))
         (subseq text start-offset end-offset)))
      (t
       (with-output-to-string (out)
         (loop for index from start-index below end-index
               for node = (doc:document-node-at buffer index)
               for text = (doc:node-plain-text node)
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
        (display-message "没有当前缓冲区。")
        (handler-case
            (multiple-value-bind (forms positions)
                (%read-buffer-forms
                 (doc:document-plain-text buffer)
                 (base:buffer-package buffer))
              (if (null forms)
                  (display-message "缓冲区没有 form。")
                  (let ((result (eval-batch forms
                                            :source :command
                                            :caller :human
                                            :thread :worker
                                            :package (base:buffer-package buffer))))
                    (setf *last-eval-buffer* buffer
                          *last-eval-form-positions* positions)
                    (eikonal.lisp-mode:refresh-buffer-package buffer)
                    (eikonal.editor.platform:present-eval-result "<buffer>" result)
                    (display-message "~a" (eikonal.editor.platform:eval-result-summary result)))))
          (error (condition)
            (let ((result (%eval-failure condition :source :command)))
              (setf *last-eval-buffer* buffer)
              (eikonal.editor.platform:present-eval-result "<buffer>" result)
              (display-message "~a" (eikonal.editor.platform:eval-result-summary result))))))))

(defun %offset-line-column (buffer offset)
  (let* ((text (doc:document-plain-text buffer))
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
    ;; CM2.1：buffer 显示在 surface 上时写 session caret，point 是投影。
    (goto-buffer-line-column buffer line column)))

;; :FACE decorations; `clim-style-context` resolves them to text-style/ink (V1).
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
  (let* ((result eikonal.editor.platform:*last-eval-result*)
         (plist (and result (eval-result-plist result)))
         (batch (and plist (getf plist :batch)))
         (failed (loop for entry in batch
                       for i from 0
                       when (eq (getf entry :status) :failed)
                         collect (cons i entry))))
    (if (null failed)
        (display-message "上次 batch 没有失败。")
        (eikonal.editor.platform:present-eval-text
         (with-output-to-string (out)
           (format out "~&--- failed forms ---~%")
           (dolist (entry failed)
             (let* ((index (car entry))
                    (range (nth index *last-eval-form-positions*))
                    (source (and range *last-eval-buffer*
                                 (subseq (doc:document-plain-text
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
  (let* ((result eikonal.editor.platform:*last-eval-result*)
         (plist (and result (eval-result-plist result)))
         (batch (and plist (getf plist :batch)))
         (positions *last-eval-form-positions*)
         (buffer *last-eval-buffer*)
         (failed (loop for entry in batch
                       for i from 0
                       when (eq (getf entry :status) :failed)
                         collect i)))
    (cond
      ((null failed) (display-message "上次 batch 没有失败。"))
      ((or (null buffer) (null positions))
       (display-message "没有失败 form 的位置。"))
      (t
       (let* ((after (position-if (lambda (index) (> index *last-failure-index*))
                                  failed))
              (index (if after (nth after failed) (first failed)))
              (range (nth index positions)))
         (setf *last-failure-index* index)
         (%goto-buffer-offset buffer (car range))
         (%decorate-eval-form buffer (car range) (cdr range))
         (show-buffer buffer)
         (display-message "失败 form ~d。" index))))))

(eikonal.editor.base:define-user-command
    (lisp-goto-first-failure :name "Goto first failed eval form"
                             :command-table global-table
                             :safety :read
                             :approval :never
                             :undo-group nil
                             :agent-callable :no)
    ()
  "Jump to the first failed form of the last LISP-EVAL-BUFFER batch (M-x)."
  (let* ((result eikonal.editor.platform:*last-eval-result*)
         (plist (and result (eval-result-plist result)))
         (batch (and plist (getf plist :batch)))
         (positions *last-eval-form-positions*)
         (buffer *last-eval-buffer*)
         (index (loop for entry in batch
                      for i from 0
                      when (eq (getf entry :status) :failed)
                        return i)))
    (cond
      ((null batch) (display-message "上次不是 batch 求值。"))
      ((null index) (display-message "上次 batch 没有失败。"))
      ((or (null buffer) (>= index (length positions)))
       (display-message "没有失败 form 的位置。"))
      (t
       (let ((range (nth index positions)))
         (%goto-buffer-offset buffer (car range))
         (%decorate-eval-form buffer (car range) (cdr range))
         (show-buffer buffer)
         (display-message "跳到失败 form ~d。" index))))))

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
        (display-message "没有 eval-buffer 的 form 记录。")
        (multiple-value-bind (line cancelled-p)
            (eikonal.editor.chat:read-minibuffer-line
             (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
             (format nil "Form index 0..~d: " (1- (length positions)))
             :default "0")
          (let* ((answer (if cancelled-p "" line))
                 (index (base:with-optional-value (parse-integer (string-trim '(#\Space #\Tab)
                                                                    answer)))))
            (if (or (null index) (not (<= 0 index (1- (length positions)))))
                (display-message "索引无效。")
                (let ((range (nth index positions)))
                  (%goto-buffer-offset buffer (car range))
                  (%decorate-eval-form buffer (car range) (cdr range))
                  (show-buffer buffer)
                  (display-message "跳到 form ~d（位置 ~d）。" index (car range)))))))))

(eikonal.editor.base:define-user-command
    (lisp-goto-last-error :name "Goto last reader error"
                          :command-table global-table
                          :safety :read
                          :approval :never
                          :undo-group nil
                          :agent-callable :no)
    ()
  "Jump to the position of the last EVAL-READ-ERROR (M-x)."
  (let* ((result eikonal.editor.platform:*last-eval-result*)
         (plist (and result (eval-result-plist result)))
         (condition (and plist (getf plist :condition)))
         (position (and condition (getf condition :position))))
    (cond
      ((null condition)
       (display-message "上次求值没有错误。"))
      ((not (string= (getf condition :class) "eval-read-error"))
       (display-message "上次错误不是 reader error。"))
      ((null position)
       (display-message "reader error 没有位置。"))
      (t
       (let ((buffer (or *last-eval-buffer* (current-buffer))))
         (if (null buffer)
             (display-message "找不到出错缓冲区。")
             (progn
               (%goto-buffer-offset buffer position)
               (%decorate-reader-error buffer position)
               (show-buffer buffer)
               (display-message "跳到位置 ~d。" position))))))))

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
                     mode buffer (base:buffer-character-offset buffer (eikonal.editor.base:current-cursor))))))
    (if (null name)
        (progn
          (eikonal.clim:beep)
          (display-message "光标下没有 Lisp 符号。"))
        (with-help-errors (:label "描述符号失败")
          (let ((symbol (help-find-symbol name)))
            (if symbol
                (help-show-topic (list :symbol symbol))
                (help-out-missing-note name "符号")))))))

;;; WITH-NOTED-ERRORS 的计数在 image 里；给 M-x 一个不重启就能看的入口。
(define-user-command (show-noted-errors :name "Show noted errors"
                                        :command-table global-table
                                        :safety :read
                                        :approval :never
                                        :undo-group nil
                                        :agent-callable :no)
    ()
  "Show the counted WITH-NOTED-ERRORS sites (top 3 sites + total)."
  (let ((rows (eikonal.conditions:noted-error-summary)))
    (if (null rows)
        (display-message "没有记录到被吞掉的错误。")
        (let* ((top-n (subseq rows 0 (min 3 (length rows))))
               (top-text (format nil "~{~a（~d 次）~^；~}"
                                  (loop for (site . n) in top-n
                                        for short = (subseq site 0 (min 50 (length site)))
                                        append (list short n))))
               (last (eikonal.conditions:noted-error-last))
               (last-class (and last (getf last :class)))
               (last-message (and last (getf last :message)))
               (last-context (and last (getf last :context))))
          (display-message
           "~d 处 / 共 ~d 次；最多：~a~@[；最近：~a [~a]（~a）~]。EIKONAL_NOTED_ERRORS=all+backtrace 可复现。"
           (length rows)
           (eikonal.conditions:noted-error-count)
           top-text
           (and last-message
                (subseq last-message 0 (min (length last-message) 100)))
           (and last-class
                (subseq last-class 0 (min (length last-class) 40)))
           (and last-context
                (subseq last-context 0 (min (length last-context) 60))))))))

(defun stop-running-work ()
  "B1 的全局 Stop：停掉当前能停的东西，返回做了什么。

- 每个 in-flight 的 child eval：SIGKILL 那个独立进程（`(loop)` 也能停）；
- 每个正在跑的 `:WORKER` 求值：对它的线程投 `EVAL-CANCELLED`（B4 第二片起
  worker 有登记表；`(loop)` 也能停，但中断不回滚半成品）；
- 每条正在跑的聊天回合：请 harness `agent-cancel`，工具体的 fused signal 随之
  收尾（bash 家族会杀进程组）；随后起一个宽限期 supervisor（B5.2）——到点仍在
  运行的回合会写一条可见说明并 dump 线程栈，**不强杀**。

**不能停**：在 `:FRAME` 线程里跑飞的 Lisp 死循环——那会把 UI 线程 unwind 到
未知状态，本函数不假装能杀；`:FRAME` 的交接超时只取消**还没开始**的 thunk。"
  (let ((children (cancel-all-eval-children))
        (workers (cancel-active-worker-evals))
        (turns 0)
        (running (loop for session in (eikonal.chat:all-chat-sessions)
                       when (eq :running (eikonal.chat:chat-session-state session))
                         collect session)))
    (dolist (session running)
      (when (eikonal.chat:chat-interrupt-turn session)
        (incf turns)))
    ;; B5.2: if a turn ignores the interrupt, record it visibly after a grace
    ;; period and dump its stack; never kill the thread.
    (eikonal.chat:chat-supervise-stop running)
    (list :eval-children children :eval-workers workers :turns turns)))

(define-user-command (revert-last-turn
                      :name "Revert last turn's source edits"
                      :command-table global-table
                      :safety :write
                      :approval :never
                      :undo-group nil
                      :agent-callable :no)
    ()
  "Copy the last chat turn's source snapshots back to disk (B6/U2).

Only files edited through LISP-SOURCE-REPLACE-FORM during that turn are covered;
package installs/config files are not yet.  This restores SOURCE and open
buffers; it is not an image rollback.  Definitions loaded from the restored
files stay live until a reload or a restart, and the answer says which
(:RELOADED / :RELOAD-REQUIRED / :RESTART-REQUIRED / :NO-IMAGE-CHANGE).
Use M-x revert-last-turn-reload to restore and reinstall the definitions."
  (let* ((result (%revert-last-turn :frame eikonal.clim:*application-frame*))
         (failed (getf result :failed))
         (failure-suffix
           (if failed
               (format nil "；~d 项恢复失败：~a"
                       (length failed) (getf (first failed) :reason))
               "")))
    (display-message
     "~a~a"
     (case (getf result :image)
       (:reloaded
        (format nil "回滚了上一回合的 ~d 个源文件，并重装了定义（image 已跟上）"
                (getf result :restored)))
       (:restart-required
        (format nil "回滚了上一回合的 ~d 个源文件；重装遇到结构改动，需要重启 image：~a"
                (getf result :restored) (getf result :reason)))
       (:reload-required
        (format nil "回滚了上一回合的 ~d 个源文件；image 里的定义还在（受影响 ~a 个），用 reload t 或重启"
                (getf result :restored) (getf result :affected)))
       (t
        (format nil "回滚了上一回合的 ~d 个源文件（image 未受影响）"
                (getf result :restored))))
     failure-suffix)
    result))

(define-user-command (repair-stale-turns
                      :name "Repair stale chat turns"
                      :command-table global-table
                      :safety :write
                      :approval :never
                      :undo-group nil
                      :agent-callable :no)
    ()
  "Reset chat sessions stuck in :running with no living turn thread (B5.3).
Each repair appends an explicit error message, so it is visible rather than
silent; the backend is not asked anything (its thread is gone)."
  (let ((count (eikonal.chat:chat-repair-stale-turns)))
    (display-message "复位了 ~d 个陈旧回合" count)
    count))

(define-user-command (stop-all :name "Stop all running work"
                               :command-table global-table
                               :safety :write
                               :approval :never
                               :undo-group nil
                               :agent-callable :no)
    ()
  "Stop all running work (B1): kill in-flight child evals, interrupt running
:worker evals, ask every running chat turn's agent to cancel.  :frame loops are
not force-killed (only queued handoffs are cancelled)."
  (let ((result (stop-running-work)))
    (display-message "全局 Stop：杀掉 ~d 个 child eval，向 ~d 个回合发出打断。"
                     (getf result :eval-children) (getf result :turns))))

(define-user-command (show-resources :name "Show resources"
                                      :command-table global-table
                                      :safety :read
                                      :approval :never
                                      :undo-group nil
                                      :agent-callable :no)
    ()
  "Show the on-demand dashboard (B10): RSS, fd, threads, error inbox, and the
p50/p95 of input handling and repaint time collected since the frame started."
  (help-show-topic '(:resources)))

(define-user-command (show-error-inbox :name "Show error inbox"
                                         :command-table global-table
                                         :safety :read
                                         :approval :never
                                         :undo-group nil
                                         :agent-callable :no)
    ()
  "Show the bounded history of errors swallowed by WITH-NOTED-ERRORS.

The newest entry is first; the first failure at each site carries a short
backtrace.  The status bar shows the same count as「错误 N」 (B9)."
  (help-show-topic '(:error-inbox)))

(define-user-command (reset-noted-errors :name "Reset noted errors"
                                         :command-table global-table
                                         :safety :write
                                         :approval :never
                                         :undo-group nil
                                         :agent-callable :no)
    ()
  "Clear the WITH-NOTED-ERRORS de-duplication table."
  (display-message "清掉 ~d 处 noted error。"
                        (eikonal.conditions:clear-noted-errors)))
