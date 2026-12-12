;;; EVAL-REPL --- minibuffer and *Lisp REPL* entry points, history.
(cl:in-package #:eikonal.editor.platform)

(defun repl-prompt-string (package-name)
  "The *Lisp REPL* prompt line prefix, e.g. ";; CL-USER> "."
  (format nil ";; ~a> " (or package-name "CL-USER")))

(defun lisp-repl-result-text (text summary package-name)
  "TEXT plus a result line and the next prompt; the input tail starts after it."
  (format nil "~a~&;; => ~a~%~a" text summary (repl-prompt-string package-name)))

(defun %lisp-repl-history-path ()
  (merge-pathnames "lisp-repl-history.sexp"
                   (merge-pathnames "_eikonal-fasl/"
                                    (eikonal.editor.platform:platform-eikonal-root))))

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
        (base:with-optional-value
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
                            (format nil ";; *Lisp REPL* — C-j / C-RET evaluates the tail.~%~a"
                                    (repl-prompt-string (package-name *package*)))))
                      (setf *lisp-repl-input-start* (length header))
                      (base:make-text-buffer-from-string
                       header :mode (base:find-mode 'lisp-repl-mode))))))
    (setf (base:buffer-name buffer) "*Lisp REPL*"
          *lisp-repl-input-buffer* buffer)
    (let ((pane *lisp-repl-input-pane*))
      (unless (and pane (eikonal.clim:sheet-grafted-p pane))
        (setf pane (split-window-in-frame)))
      (when pane
        (show-buffer buffer eikonal.clim:*application-frame* pane)
        (setf *lisp-repl-input-pane* pane)
        (if *lisp-repl-history-load-error*
            (display-message "历史损坏，已移到 ~a；在 *Lisp REPL* 里输入，C-c C-j 求值。"
                                  *lisp-repl-history-load-error*)
            (display-message "在 *Lisp REPL* 里输入，C-c C-j 求值。"))))))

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
        (display-message "当前缓冲区不是 *Lisp REPL*。")
        (let* ((text (doc:document-plain-text buffer))
               (start (min *lisp-repl-input-start* (length text)))
               (kept (subseq text 0 start)))
          (base:fill-text-buffer-from-stream
           buffer (make-string-input-stream kept))
          ;; CM2.1：先挪 point，再 show-buffer —— show-buffer 用 buffer 的 point
          ;; 建 session caret；反过来写会让 caret 停在旧位置。
          (let* ((lines (uiop:split-string kept :separator '(#\Newline)))
                 (last-line (car (last lines))))
            (edit:move-cursor-to-line (edit:point buffer) ; CM2-ALLOW: show-buffer 之前的落点
                                      (1- (length lines))
                                      (length last-line)))
          (when (and *lisp-repl-input-pane*
                     (eikonal.clim:sheet-grafted-p *lisp-repl-input-pane*))
            (show-buffer buffer eikonal.clim:*application-frame*
                         *lisp-repl-input-pane*))
          (display-message "已清空 REPL 输入尾巴。")))))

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
        (display-message "当前缓冲区不是 *Lisp REPL*。")
        (let* ((text (doc:document-plain-text buffer))
               (start (min *lisp-repl-input-start* (length text)))
               (input (string-trim '(#\Space #\Tab #\Newline #\Return)
                                   (subseq text start)))
               (package (base:buffer-package buffer)))
          (if (zerop (length input))
              (display-message "REPL 输入为空。")
              (let* ((result (eval-string input
                                          :source :command
                                          :caller :human
                                          :thread :worker
                                          :read-eval t
                                          :package package))
                     (summary (eikonal.editor.platform:eval-result-summary result))
                     (new-text (lisp-repl-result-text
                                text summary
                                (let ((package (base:buffer-package buffer)))
                                  (and package (package-name package))))))
                (setf eikonal.editor.platform:*last-eval-result* result)
                (push input *lisp-repl-history*)
                (when (> (length *lisp-repl-history*) 50)
                  (setf *lisp-repl-history*
                        (subseq *lisp-repl-history* 0 50)))
                (save-lisp-repl-history)
                (eikonal.lisp-mode:refresh-buffer-package buffer)
                (base:fill-text-buffer-from-stream
                 buffer (make-string-input-stream new-text))
                (setf *lisp-repl-input-start* (length new-text))
                ;; CM2.1：point 先于 show-buffer（后者按 point 建 session caret）。
                (let* ((lines (uiop:split-string new-text :separator '(#\Newline)))
                       (last-line (car (last lines))))
                  (edit:move-cursor-to-line (edit:point buffer) ; CM2-ALLOW: show-buffer 之前的落点
                                            (1- (length lines))
                                            (length last-line)))
                (when (and *lisp-repl-input-pane*
                           (eikonal.clim:sheet-grafted-p *lisp-repl-input-pane*))
                  (show-buffer buffer eikonal.clim:*application-frame*
                               *lisp-repl-input-pane*))
                (display-message "~a" summary)))))))

(defvar *lisp-transcript-buffer* nil
  "The read-only *Lisp Transcript* buffer, if one has been made.")
(defvar *lisp-transcript-pane* nil
  "The split pane showing *Lisp Transcript*, if one has been made.")

(defun %lisp-transcript-time (time)
  (if (integerp time)
      (multiple-value-bind (second minute hour day month year)
          (decode-universal-time time)
        (format nil "~4,'0d-~2,'0d-~2,'0d ~2,'0d:~2,'0d:~2,'0d"
                year month day hour minute second))
      "?"))

(defun lisp-transcript-text (row)
  "Plain text for the read-only *Lisp Transcript* buffer."
  (with-output-to-string (out)
    (format out ";; --- eval transcript ---~%")
    (format out ";; session ~a  package ~a  total ~a~%"
            (getf row :name)
            (or (getf row :package) "CL-USER")
            (getf row :total))
    (if (null (getf row :entries))
        (format out ";; (no entries yet)~%")
        (dolist (entry (getf row :entries))
          (format out "~a  ~a  ~a  ~ams~@[  (~a)~]~%"
                  (%lisp-transcript-time (getf entry :time))
                  (getf entry :status)
                  (or (getf entry :package) "?")
                  (getf entry :duration-ms)
                  (getf entry :approval))
          (format out "  form: ~a~%" (or (getf entry :form) ""))
          (when (getf entry :printed)
            (format out "  => ~a~%" (getf entry :printed)))
          (when (getf entry :condition)
            (format out "  !! ~a~%" (getf entry :condition)))
          (when (and (getf entry :output)
                     (plusp (length (getf entry :output))))
            (format out "  out: ~a~%" (getf entry :output)))))))

(eikonal.editor.base:define-user-command
    (lisp-transcript :name "Lisp transcript"
                     :command-table global-table
                     :safety :read
                     :approval :never
                     :undo-group nil
                     :agent-callable :no)
    ()
  "Open the current conversation's eval transcript in a read-only buffer (M-x)."
  (let* ((frame eikonal.clim:*application-frame*)
         (session (and (typep frame 'eikonal) (frame-chat-session frame)))
         (key (if session
                  (format nil "chat:~a" (eikonal.chat:chat-session-id session))
                  "default"))
         (row (eval-session-transcript-summary key :limit 200))
         (buffer (base:make-text-buffer-from-string
                  (lisp-transcript-text row)
                  :mode (base:find-mode 'text-mode))))
    (setf (base:buffer-name buffer) "*Lisp Transcript*"
          (base:buffer-read-only-p buffer) t
          *lisp-transcript-buffer* buffer)
    (let ((pane *lisp-transcript-pane*))
      (unless (and pane (eikonal.clim:sheet-grafted-p pane))
        (setf pane (split-window-in-frame)))
      (when pane
        (show-buffer buffer frame pane)
        (setf *lisp-transcript-pane* pane)))
    (display-message "会话 ~a：~a 条 eval 记录。" key (getf row :total))))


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
      (eikonal.editor.chat:read-minibuffer-line
       (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
       "History substring: " :default "")
    (if (or cancelled-p (null needle) (zerop (length (string-trim '(#\Space #\Tab)
                                                                  needle))))
        (display-message "取消。")
        (let ((matches (loop for form in *lisp-repl-history*
                             for index from 0
                             when (search needle form :test #'char-equal)
                               collect (cons index form))))
          (if (null matches)
              (display-message "没有匹配的历史。")
              (eikonal.editor.platform:present-eval-text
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
      (display-message "没有损坏的 REPL 历史。")
      (progn
        (base:with-optional-value (delete-file *lisp-repl-history-load-error*))
        (display-message "已删除 ~a。" *lisp-repl-history-load-error*)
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
  (eikonal.editor.platform:present-eval-text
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
      (display-message "REPL 历史为空。")
      (eikonal.editor.platform:present-eval-text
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
        (display-message "当前缓冲区不是 *Lisp REPL*。")
        (multiple-value-bind (line cancelled-p)
            (eikonal.editor.chat:read-minibuffer-line
             (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
             (format nil "REPL history index 0..~d: "
                     (1- (length *lisp-repl-history*)))
             :default "0")
          (if cancelled-p
              (display-message "取消。")
              (let* ((index (base:with-optional-value
                             (parse-integer (string-trim '(#\Space #\Tab) line))))
                     (form (and index (nth index *lisp-repl-history*))))
                (if (null form)
                    (display-message "索引无效。")
                    (let* ((text (doc:document-plain-text buffer))
                           (new-text (concatenate 'string text form
                                                  (string #\Newline))))
                      (base:fill-text-buffer-from-stream
                       buffer (make-string-input-stream new-text))
                      (let* ((lines (uiop:split-string new-text
                                                       :separator '(#\Newline)))
                             (last-line (car (last lines))))
                        ;; CM2.1：显示中的 REPL 走 session caret（这里不 show-buffer）。
                        (goto-buffer-line-column buffer
                                                 (1- (length lines))
                                                 (length last-line)))
                      (display-message "已插入历史 ~d。" index)))))))))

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
      (eikonal.editor.chat:read-minibuffer-line
       (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
       (format nil "REPL history index 0..~d: "
               (1- (length *lisp-repl-history*)))
       :default "0")
    (if cancelled-p
        (display-message "取消。")
        (let* ((index (base:with-optional-value
                       (parse-integer (string-trim '(#\Space #\Tab) line))))
               (form (and index (nth index *lisp-repl-history*)))
               (buffer (current-buffer))
               (package (if buffer (base:buffer-package buffer) *package*)))
          (if (null form)
              (display-message "索引无效。")
              (let ((result (eval-string form
                                         :source :command
                                         :caller :human
                                         :thread :worker
                                         :read-eval t
                                         :package package)))
                (when buffer
                  (eikonal.lisp-mode:refresh-buffer-package buffer))
                (eikonal.editor.platform:present-eval-result form result)
                (display-message "~a" (eikonal.editor.platform:eval-result-summary result))))))))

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
        (display-message "REPL 历史为空。")
        (let ((result (eval-string form
                                   :source :command
                                   :caller :human
                                   :thread :worker
                                   :read-eval t
                                   :package package)))
          (when buffer
            (eikonal.lisp-mode:refresh-buffer-package buffer))
          (eikonal.editor.platform:present-eval-result form result)
          (display-message "~a" (eikonal.editor.platform:eval-result-summary result))))))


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
    (display-message "历史损坏，已移到 ~a。" *lisp-repl-history-load-error*))
  (let* ((frame eikonal.clim:*application-frame*)
         (buffer (current-buffer))
         (package (if buffer (base:buffer-package buffer) *package*)))
    (loop
      (multiple-value-bind (line cancelled-p)
          (eikonal.editor.chat:read-minibuffer-line (eikonal.clim:frame-standard-input frame)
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
                      (eikonal.editor.chat:read-minibuffer-line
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
                    (eikonal.editor.platform:present-eval-result text result)
                    (display-message "~a" (eikonal.editor.platform:eval-result-summary result))
                    (return))))))))))


(bind-key 'global-table '((#\c :control) (#\r :control)) 'lisp-repl)
(bind-key 'global-table '((#\c :control) (#\j :control)) 'lisp-repl-submit)
(bind-key 'global-table '((#\c :control) (#\g :control)) 'lisp-repl-clear)

;;; ---------------------------------------------------------------------------
;;; *Lisp REPL* 的输入模式（RP1 A4：C-j / C-RET 提交）
;;; ---------------------------------------------------------------------------

(eikonal.clim:define-command-table lisp-repl-table
  :inherit-from (text-editing-table))

(base:define-mode lisp-repl-mode
    (:description "Lisp REPL"
     :documentation "可编辑的 *Lisp REPL* 输入缓冲：C-j / C-RET 提交输入尾巴，C-c C-g 清空。"
     :parent eikonal.lisp-mode:lisp-mode
     :lighter "LISP-REPL"
     :command-table 'lisp-repl-table
     :keys ((lisp-repl-submit ((#\Return :control)))
            (lisp-repl-submit ((#\j :control)))
            (complete-at-point ((#\Tab)))))
  nil)
;;; FM1-LEGACY: direct caret/point writes remain; see dev/cursor-writes.json.
