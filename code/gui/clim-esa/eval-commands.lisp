;;; EVAL-COMMANDS --- C-M-x / M-: style entry points (LM1 L0).
;;;
;;; The command only finds the form span; evaluation still goes through
;;; EVAL-STRING (EP1), so the result is the same structured object the agent
;;; tools use.  The human sees a one-line summary for now; the full *Lisp*
;;; buffer is RP1 A4.
(cl:in-package #:eikonal.editor.base)

(defvar *eval-result-history* ""
  "Text accumulated in the *Lisp* result buffer (A4 will replace this with a
proper REPL buffer; the command path already feeds it).")

(defvar *eval-result-pane* nil
  "The split pane showing *Lisp*, if one has been made.")

(defvar *eval-result-buffer* nil
  "The latest *Lisp* result buffer, so SHOW-LISP-RESULTS can bring it back.")

(defun %lisp-repl-history-path ()
  (merge-pathnames "lisp-repl-history.sexp"
                   (merge-pathnames "_eikonal-fasl/"
                                    (platform-eikonal-root))))

(defun load-lisp-repl-history (&optional (path (%lisp-repl-history-path)))
  (when (probe-file path)
    (handler-case
        (with-open-file (in path :direction :input :external-format :utf-8)
          (let ((*read-eval* nil))
            (let* ((data (read in nil :eof)))
              (unless (and (listp data) (not (eq data :eof)))
                (error "malformed REPL history file"))
              (let ((history (if (and (listp data) (eq (first data) :version))
                                 (getf data :history)
                                 data)))
                (when (listp history)
                (setf *lisp-repl-history*
                      (subseq history 0 (min 50 (length history)))
                      *lisp-repl-history-load-error* nil))))))
      (error ()
        (ignore-errors
          (let ((backup (merge-pathnames
                         (concatenate 'string (file-namestring path) ".corrupt")
                         path)))
            (when (probe-file backup)
              (delete-file backup))
            (rename-file path backup)
            (setf *lisp-repl-history-load-error* (namestring backup))))
        (setf *lisp-repl-history* nil))))
  *lisp-repl-history*)

(defun save-lisp-repl-history (&optional (path (%lisp-repl-history-path)))
  (handler-case
      (let ((path path))
        (ensure-directories-exist path)
        (with-open-file (out path :direction :output :if-exists :supersede
                                  :external-format :utf-8)
          (let ((*print-circle* t) (*print-readably* t))
            (write (list :version 1
                         :history (subseq *lisp-repl-history*
                                          0 (min 50 (length *lisp-repl-history*))))
                   :stream out)
            (terpri out))))
    (error () nil))
  *lisp-repl-history*)

(defvar *lisp-repl-history* '()
  "Completed forms entered in LISP-REPL, newest first (max 50).")

(defvar *lisp-repl-history-load-error* nil
  "Path of a corrupt REPL history file moved aside at load time.")

(load-lisp-repl-history)

(defvar *last-eval-buffer* nil
  "Buffer that produced *LAST-EVAL-RESULT*, for reader-error jumps.")

(defvar *last-eval-form-positions* nil
  "Start offsets of the forms in the last LISP-EVAL-BUFFER run.")

(defvar *last-failure-index* -1
  "Index of the last failed batch form visited by LISP-GOTO-NEXT-FAILURE.")

(defvar *last-eval-result* nil
  "The most recent EVAL-RESULT, so LISP-SHOW-LAST-ERROR can expand it.")

(defun present-eval-text (entry)
  "Append ENTRY to the *Lisp* result buffer and show it in a split pane."
  (handler-case
      (let* ((history (concatenate 'string *eval-result-history* entry))
             (buffer (base:make-text-buffer-from-string
                      history :mode (base:find-mode 'text-mode))))
        (setf (base:buffer-name buffer) "*Lisp*"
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
  (present-eval-text
   (format nil "~&> ~a~%~a~%" form (eval-result-summary result))))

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
                 (index (ignore-errors (parse-integer (string-trim '(#\Space #\Tab)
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
  "Compile the DEFUN around point; other forms fall back to EVAL (C-c C-c)."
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
                (ignore-errors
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
        (format out "backtrace:~%~a~%" (getf plist :backtrace))))))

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
        (mini:display-message "还没有求值结果。")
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
        (mini:display-message "上次求值没有错误。")
        (present-eval-text
         (format nil "~&--- last error ---~%~a~%~%backtrace~%~a~%"
                 condition
                 (or (getf plist :backtrace) "(no backtrace)"))))))

(defvar *lisp-repl-input-buffer* nil
  "The *Lisp REPL* editable input buffer (buffer-based REPL).")

(defvar *lisp-repl-input-pane* nil
  "The split pane showing *Lisp REPL*, if one has been made.")

(defvar *lisp-repl-input-start* 0
  "Character offset where the current *Lisp REPL* input begins.")

(eikonal.editor.base:define-user-command
    (lisp-repl-buffer :name "Lisp REPL buffer"
                      :command-table global-table
                      :safety :read
                      :approval :never
                      :undo-group nil
                      :agent-callable :no)
    ()
  "Open the *Lisp REPL* input buffer in a split pane (M-x)."
  (let ((buffer (or *lisp-repl-input-buffer*
                    (let ((header
                            ";; *Lisp REPL* — type forms after this line; C-c C-j evaluates the tail.~%"))
                      (setf *lisp-repl-input-start* (length header))
                      (base:make-text-buffer-from-string
                       header :mode eikonal.lisp-mode:lisp-mode)))))
    (setf (base:buffer-name buffer) "*Lisp REPL*"
          *lisp-repl-input-buffer* buffer)
    (let ((pane *lisp-repl-input-pane*))
      (unless (and pane (eikonal.clim:sheet-grafted-p pane))
        (setf pane (split-window-in-frame)))
      (when pane
        (show-buffer buffer eikonal.clim:*application-frame* pane)
        (setf *lisp-repl-input-pane* pane)
        (if *lisp-repl-history-load-error*
            (mini:display-message "历史损坏，已移到 ~a；在 *Lisp REPL* 里输入，C-c C-j 求值。"
                                  *lisp-repl-history-load-error*)
            (mini:display-message "在 *Lisp REPL* 里输入，C-c C-j 求值。"))))))

(eikonal.editor.base:define-user-command
    (lisp-repl-clear :name "Clear Lisp REPL input"
                     :command-table global-table
                     :safety :read
                     :approval :never
                     :undo-group nil
                     :agent-callable :no)
    ()
  "Discard the unsubmitted tail of *Lisp REPL* (C-c C-g)."
  (let ((buffer (current-buffer)))
    (if (not (and buffer (string= (base:buffer-name buffer) "*Lisp REPL*")))
        (mini:display-message "当前缓冲区不是 *Lisp REPL*。")
        (let* ((text (eikonal.document:document-plain-text buffer))
               (start (min *lisp-repl-input-start* (length text)))
               (kept (subseq text 0 start)))
          (base:fill-text-buffer-from-stream
           buffer (make-string-input-stream kept))
          (when (and *lisp-repl-input-pane*
                     (eikonal.clim:sheet-grafted-p *lisp-repl-input-pane*))
            (show-buffer buffer eikonal.clim:*application-frame*
                         *lisp-repl-input-pane*))
          (let* ((lines (uiop:split-string kept :separator '(#\Newline)))
                 (last-line (car (last lines))))
            (edit:move-cursor-to-line (edit:point buffer)
                                      (1- (length lines))
                                      (length last-line)))
          (mini:display-message "已清空 REPL 输入尾巴。")))))

(eikonal.editor.base:define-user-command
    (lisp-repl-submit :name "Submit Lisp REPL buffer"
                      :command-table global-table
                      :safety :write
                      :approval :never
                      :undo-group nil
                      :agent-callable :no)
    ()
  "Evaluate the *Lisp REPL* tail after the last result, append the result, and clear the tail."
  (let ((buffer (current-buffer)))
    (if (not (and buffer (string= (base:buffer-name buffer) "*Lisp REPL*")))
        (mini:display-message "当前缓冲区不是 *Lisp REPL*。")
        (let* ((text (eikonal.document:document-plain-text buffer))
               (start (min *lisp-repl-input-start* (length text)))
               (input (string-trim '(#\Space #\Tab #\Newline #\Return)
                                   (subseq text start)))
               (package (base:buffer-package buffer)))
          (if (zerop (length input))
              (mini:display-message "REPL 输入为空。")
              (let* ((result (eval-string input
                                          :source :command
                                          :caller :human
                                          :thread :worker
                                          :read-eval t
                                          :package package))
                     (summary (eval-result-summary result))
                     (new-text (format nil "~a~&;; => ~a~%" text summary)))
                (setf *last-eval-result* result)
                (push input *lisp-repl-history*)
                (when (> (length *lisp-repl-history*) 50)
                  (setf *lisp-repl-history*
                        (subseq *lisp-repl-history* 0 50)))
                (save-lisp-repl-history)
                (eikonal.lisp-mode:refresh-buffer-package buffer)
                (base:fill-text-buffer-from-stream
                 buffer (make-string-input-stream new-text))
                (setf *lisp-repl-input-start* (length new-text))
                (when (and *lisp-repl-input-pane*
                           (eikonal.clim:sheet-grafted-p *lisp-repl-input-pane*))
                  (show-buffer buffer eikonal.clim:*application-frame*
                               *lisp-repl-input-pane*))
                (let* ((lines (uiop:split-string new-text :separator '(#\Newline)))
                       (last-line (car (last lines))))
                  (edit:move-cursor-to-line (edit:point buffer)
                                            (1- (length lines))
                                            (length last-line)))
                (mini:display-message "~a" summary)))))))

(eikonal.editor.base:define-user-command
    (lisp-search-repl-history :name "Search Lisp REPL history"
                               :command-table global-table
                               :safety :read
                               :approval :never
                               :undo-group nil
                               :agent-callable :no)
    ()
  "Filter LISP-REPL history by substring and list matches (M-x)."
  (multiple-value-bind (needle cancelled-p)
      (read-minibuffer-line
       (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
       "History substring: " :default "")
    (if (or cancelled-p (null needle) (zerop (length (string-trim '(#\Space #\Tab)
                                                                  needle))))
        (mini:display-message "取消。")
        (let ((matches (loop for form in *lisp-repl-history*
                             for index from 0
                             when (search needle form :test #'char-equal)
                               collect (cons index form))))
          (if (null matches)
              (mini:display-message "没有匹配的历史。")
              (present-eval-text
               (with-output-to-string (out)
                 (format out "~&--- history matching ~s ---~%" needle)
                 (dolist (match matches)
                   (format out "~d: ~a~%" (car match) (cdr match))))))))))

(eikonal.editor.base:define-user-command
    (lisp-remove-corrupt-history :name "Remove corrupt Lisp history"
                                 :command-table global-table
                                 :safety :destructive
                                 :approval :never
                                 :undo-group nil
                                 :agent-callable :no)
    ()
  "Delete the .corrupt REPL history file and clear the recovery flag (M-x)."
  (if (null *lisp-repl-history-load-error*)
      (mini:display-message "没有损坏的 REPL 历史。")
      (progn
        (ignore-errors (delete-file *lisp-repl-history-load-error*))
        (mini:display-message "已删除 ~a。" *lisp-repl-history-load-error*)
        (setf *lisp-repl-history-load-error* nil))))

(eikonal.editor.base:define-user-command
    (lisp-history-status :name "Lisp REPL history status"
                         :command-table global-table
                         :safety :read
                         :approval :never
                         :undo-group nil
                         :agent-callable :no)
    ()
  "Show REPL history count and any corrupt-file recovery path (M-x)."
  (present-eval-text
   (format nil "~&--- REPL history status ---~%count: ~d~%path: ~a~%recovered: ~a~%"
           (length *lisp-repl-history*)
           (namestring (%lisp-repl-history-path))
           (or *lisp-repl-history-load-error* "none"))))

(eikonal.editor.base:define-user-command
    (lisp-show-repl-history :name "Show Lisp REPL history"
                            :command-table global-table
                            :safety :read
                            :approval :never
                            :undo-group nil
                            :agent-callable :no)
    ()
  "List the recent LISP-REPL forms in *Lisp* (M-x)."
  (if (null *lisp-repl-history*)
      (mini:display-message "REPL 历史为空。")
      (present-eval-text
       (with-output-to-string (out)
         (format out "~&--- REPL history (newest first) ---~%")
         (loop for form in *lisp-repl-history*
               for index from 0
               do (format out "~d: ~a~%" index form))))))

(eikonal.editor.base:define-user-command
    (lisp-insert-repl-history :name "Insert Lisp REPL history entry"
                              :command-table global-table
                              :safety :read
                              :approval :never
                              :undo-group nil
                              :agent-callable :no)
    ()
  "Insert a REPL history form into the *Lisp REPL* input tail (M-x)."
  (let ((buffer (current-buffer)))
    (if (not (and buffer (string= (base:buffer-name buffer) "*Lisp REPL*")))
        (mini:display-message "当前缓冲区不是 *Lisp REPL*。")
        (multiple-value-bind (line cancelled-p)
            (read-minibuffer-line
             (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
             (format nil "REPL history index 0..~d: "
                     (1- (length *lisp-repl-history*)))
             :default "0")
          (if cancelled-p
              (mini:display-message "取消。")
              (let* ((index (ignore-errors
                             (parse-integer (string-trim '(#\Space #\Tab) line))))
                     (form (and index (nth index *lisp-repl-history*))))
                (if (null form)
                    (mini:display-message "索引无效。")
                    (let* ((text (eikonal.document:document-plain-text buffer))
                           (new-text (concatenate 'string text form
                                                  (string #\Newline))))
                      (base:fill-text-buffer-from-stream
                       buffer (make-string-input-stream new-text))
                      (let* ((lines (uiop:split-string new-text
                                                       :separator '(#\Newline)))
                             (last-line (car (last lines))))
                        (edit:move-cursor-to-line (edit:point buffer)
                                                  (1- (length lines))
                                                  (length last-line)))
                      (mini:display-message "已插入历史 ~d。" index)))))))))

(eikonal.editor.base:define-user-command
    (lisp-run-repl-history :name "Run Lisp REPL history entry"
                           :command-table global-table
                           :safety :write
                           :approval :never
                           :undo-group nil
                           :agent-callable :no)
    ()
  "Re-evaluate a REPL history entry by index (M-x)."
  (multiple-value-bind (line cancelled-p)
      (read-minibuffer-line
       (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
       (format nil "REPL history index 0..~d: "
               (1- (length *lisp-repl-history*)))
       :default "0")
    (if cancelled-p
        (mini:display-message "取消。")
        (let* ((index (ignore-errors
                       (parse-integer (string-trim '(#\Space #\Tab) line))))
               (form (and index (nth index *lisp-repl-history*)))
               (buffer (current-buffer))
               (package (if buffer (base:buffer-package buffer) *package*)))
          (if (null form)
              (mini:display-message "索引无效。")
              (let ((result (eval-string form
                                         :source :command
                                         :caller :human
                                         :thread :worker
                                         :read-eval t
                                         :package package)))
                (when buffer
                  (eikonal.lisp-mode:refresh-buffer-package buffer))
                (present-eval-result form result)
                (mini:display-message "~a" (eval-result-summary result))))))))

(eikonal.editor.base:define-user-command
    (lisp-repl-last :name "Lisp REPL last form"
                    :command-table global-table
                    :safety :write
                    :approval :never
                    :undo-group nil
                    :agent-callable :no)
    ()
  "Re-evaluate the newest LISP-REPL form."
  (let* ((form (first *lisp-repl-history*))
         (buffer (current-buffer))
         (package (if buffer (base:buffer-package buffer) *package*)))
    (if (null form)
        (mini:display-message "REPL 历史为空。")
        (let ((result (eval-string form
                                   :source :command
                                   :caller :human
                                   :thread :worker
                                   :read-eval t
                                   :package package)))
          (when buffer
            (eikonal.lisp-mode:refresh-buffer-package buffer))
          (present-eval-result form result)
          (mini:display-message "~a" (eval-result-summary result))))))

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
           eikonal.clim:*application-frame* (editor-window) :force-p t)
          (mini:display-message "已刷新 Lisp font-lock。"))
        (mini:display-message "当前缓冲区不是 Lisp 模式。"))))

(eikonal.editor.base:define-user-command
    (lisp-repl :name "Lisp REPL"
               :command-table global-table
               :safety :write
               :approval :never
               :undo-group nil
               :agent-callable :no)
    ()
  "Minimal REPL: read forms from the minibuffer until Escape/empty input."
  (when *lisp-repl-history-load-error*
    (mini:display-message "历史损坏，已移到 ~a。" *lisp-repl-history-load-error*))
  (let* ((frame eikonal.clim:*application-frame*)
         (buffer (current-buffer))
         (package (if buffer (base:buffer-package buffer) *package*)))
    (loop
      (multiple-value-bind (line cancelled-p)
          (read-minibuffer-line (eikonal.clim:frame-standard-input frame)
                                "Lisp> " :default ""
                                :history *lisp-repl-history*)
        (when (or cancelled-p
                  (null line)
                  (zerop (length (string-trim '(#\Space #\Tab) line))))
          (return))
        (let ((text line))
          (loop
            (let ((result (eval-string text
                                       :source :command
                                       :caller :human
                                       :thread :worker
                                       :read-eval t
                                       :package package)))
              (if (let ((condition (getf (eval-result-plist result) :condition)))
                    (and condition
                         (string= (getf condition :class) "incomplete-form")))
                  (multiple-value-bind (more more-cancelled-p)
                      (read-minibuffer-line
                       (eikonal.clim:frame-standard-input frame)
                       "Lisp... " :default "")
                    (if (or more-cancelled-p
                            (null more)
                            (zerop (length (string-trim '(#\Space #\Tab) more))))
                        (return)
                        (setf text (concatenate 'string text " " more))))
                  (progn
                    (push text *lisp-repl-history*)
                    (when (> (length *lisp-repl-history*) 50)
                      (setf *lisp-repl-history*
                            (subseq *lisp-repl-history* 0 50)))
                    (save-lisp-repl-history)
                    (when buffer
                      (eikonal.lisp-mode:refresh-buffer-package buffer))
                    (present-eval-result text result)
                    (mini:display-message "~a" (eval-result-summary result))
                    (return))))))))))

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
        (mini:display-message "还没有 *Lisp* 结果。")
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
  (mini:display-message "已清空 *Lisp*。"))

(bind-key 'global-table '((#\c :control) (#\c :control)) 'lisp-compile-defun)
(bind-key 'global-table '((#\c :control) (#\k :control)) 'lisp-load-file)
(bind-key 'global-table '((#\c :control) (#\e :control)) 'eval-region)
(bind-key 'global-table '((#\c :control) (#\g :control)) 'lisp-repl-clear)
(bind-key 'global-table '((#\c :control) (#\j :control)) 'lisp-repl-submit)
(bind-key 'global-table '((#\c :control) (#\f :control)) 'lisp-refresh-font-lock)
(bind-key 'global-table '((#\c :control) (#\r :control)) 'lisp-repl)
(bind-key 'global-table '((#\c :control) (#\z :control)) 'show-lisp-results)
(bind-key 'global-table '((#\c :control) (#\d :control)) 'lisp-describe-symbol-at-point)
(bind-key 'global-table '(#\x :control :meta) 'eval-defun)
(bind-key 'global-table '((#\x :control) (#\e :control)) 'eval-last-sexp)
(bind-key 'global-table '(#\: :meta) 'eval-expression)
