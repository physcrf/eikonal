;;; check-chat-command-callable.lisp --- CF1.3 命令可调用面/发现与按键别名。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-chat-command-callable.lisp
;;;
;;; 覆盖：
;;;   1. eikon-insert-toc 的 agent 元数据；eikon-insert-formula 显式拒绝及替代路径；
;;;   2. 文档档 prompt 给的是真实 save-buffer 与 eikon-insert-toc；
;;;   3. COMMAND_NOT_FOUND 带可调用命令的最近匹配；非调用错误带下一步；
;;;   4. BS/RET/C-/ M-< 等按键别名，以及 Unknown key 列出合法键名；
;;;   5. 离屏 frame 里 call-command eikon-insert-toc 真的插入 :toc 声明块并允许 undo。
(cl:in-package #:cl-user)

(defparameter *state*
  (merge-pathnames "eikonal-chat-command-callable/" (uiop:temporary-directory)))
(defparameter *page* (merge-pathnames "command-callable.eikon" *state*))
(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *page*)
(with-open-file (out *page* :direction :output :if-exists :supersede
                          :external-format :utf-8)
  (format out "(preamble :version 1 :requires ())~%")
  (format out "(document (block :heading (list \"Intro\") :attributes (:level 1)) \"body\")~%"))

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload (list "eikonal.editor" "eikonal.editor.api"
                      "eikonal.chat.harness" "eikonal.eikon" "eikonal.math")
                :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *frame* nil)
(defvar *process* nil)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defun command-symbol (package name)
  (find-symbol name package))

(defun call-command (name &optional argument)
  (eikonal.editor.platform:platform-call-command
   name (if argument (list argument) '()) :frame *frame*))

;;; --- 1. 元数据与 prompt。
(let* ((toc (command-symbol "EIKONAL.EIKON" "EIKON-INSERT-TOC"))
       (policy (eikonal.editor.platform:platform-command-policy toc)))
  (check "eikon-insert-toc 可被 agent 调用"
         (and (eq (getf policy :callable) :yes)
              (eq (getf policy :safety) :write)
              (eq (getf policy :approval) :never)
              (getf policy :undo-group))
         (format nil "~s" policy)))

(let* ((formula (command-symbol "EIKONAL.MATH" "EIKON-INSERT-FORMULA"))
       (policy (eikonal.editor.platform:platform-command-policy formula)))
  (check "eikon-insert-formula 显式不可调用"
         (and (eq (getf policy :callable) :no)
              (getf policy :declared))
         (format nil "~s" policy)))

(let ((text eikonal.chat.harness::+mode-document-routing-text+))
  (check "文档档 prompt 指向 save-buffer 与 eikon-insert-toc"
         (and (search "save-buffer" text)
              (search "eikon-insert-toc" text)
              (not (search "(save)" text)))
         text))
(let ((text eikonal.chat.harness::+mode-editor-act-routing-text+))
  (check "editor-act 档 prompt 指向 save-buffer"
         (and (search "save-buffer" text)
              (search "save-buffer" text))
         text))

(check "save-buffer 的 agent 条件已声明"
       (eq :conditional
           (getf (eikonal.editor.platform:platform-command-policy
                  (command-symbol "EIKONAL.EDITOR.BASE" "SAVE-BUFFER"))
                 :callable)))

;;; --- 2. 错误命令发现与不可调用替代。
(handler-case
    (progn
      (eikonal.editor.platform:platform-call-command
       "save-document" '() :frame nil)
      (check "save-document 报 COMMAND_NOT_FOUND" nil "no error"))
  (error (condition)
    (let ((text (princ-to-string condition)))
      (check "COMMAND_NOT_FOUND 给出 save-buffer 最近匹配"
             (and (search "COMMAND_NOT_FOUND" text)
                  (search "save-buffer" text)
                  (search "editor {op:\"commands\"}" text))
             text))))

(handler-case
    (progn
      (eikonal.editor.platform:platform-call-command
       "eikon-insert-formula" '() :frame nil)
      (check "eikon-insert-formula 拒绝调用" nil "no error"))
  (error (condition)
    (let ((text (princ-to-string condition)))
      (check "eikon-insert-formula 拒绝时给出 page-set-node 替代"
             (and (search "COMMAND_NOT_AGENT_CALLABLE" text)
                  (search "page-set-node" text))
             text))))

;;; --- 3. 按键别名与合法名字。
(flet ((key (token)
         (multiple-value-list
          (eikonal.editor.platform::platform-parse-key-token token))))
  (check "BS 是 backspace"
         (equal (key "BS") (list :scancode-backspace 0))
         (format nil "~s" (key "BS")))
  (check "M-BS 带 meta 的 backspace"
         (equal (key "M-BS") (list :scancode-backspace #x100))
         (format nil "~s" (key "M-BS")))
  (check "RET 是 return"
         (equal (key "RET") (list :scancode-return 0))
         (format nil "~s" (key "RET")))
  (check "C-/ 映射到 control+slash"
         (equal (key "C-/") (list :scancode-slash #x40))
         (format nil "~s" (key "C-/")))
  (check "M-< 映射到 meta+shift+comma"
         (equal (key "M-<") (list :scancode-comma #x101))
         (format nil "~s" (key "M-<"))))

(handler-case
    (progn
      (eikonal.editor.platform::platform-parse-key-token "M-nope")
      (check "Unknown key 报错" nil "no error"))
  (error (condition)
    (let ((text (princ-to-string condition)))
      (check "Unknown key 列出合法名字"
             (and (search "backspace" text)
                  (search "return" text)
                  (search "f1-f24" text))
             text))))

;;; --- 4. 离屏 frame：editor-act 同一条 call-command 路径插入目录。
(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-open :command-table global-table)
    ((path 'string))
  (open-path path))
(cl:in-package #:cl-user)

(defun document-snapshot ()
  (eikonal.editor.platform::editor-call-on-frame
   *frame*
   (lambda ()
     (let* ((pane (eikonal.editor.base:frame-main-surface-pane *frame*))
            (session (and pane
                          (eikonal.editor.surface:document-surface-session pane)))
            (document (and session
                           (eikonal.editor.base::session-document session))))
       (list :count (and document
                         (eikonal.document:document-node-count document))
             :nodes (and document
                         (loop for index below
                               (eikonal.document:document-node-count document)
                               for node = (eikonal.document:document-node-at
                                           document index)
                               collect (list :kind (eikonal.document:node-kind node)
                                             :block-kind
                                             (and (eq (eikonal.document:node-kind node)
                                                      :block)
                                                  (eikonal.document:node-block-kind node))
                                             :attributes
                                             (eikonal.document:node-attributes node)))))))))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "chat command callable"))
       (check "离屏 editor frame 起来"
              (loop repeat 9000
                    until (and *frame* (eikonal.editor.api:editor-window *frame*))
                    do (sleep 0.01)
                    finally (return (and *frame*
                                         (eikonal.editor.api:editor-window *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* (list 'eikonal.editor.base::com-probe-open (namestring *page*)))
       (loop repeat 600
             until (let ((description
                           (ignore-errors
                             (eikonal.editor.chat:editor-page-description *frame*))))
                     (and description
                          (string= (namestring (getf description :path))
                                   (namestring *page*))))
             do (sleep 0.02))
       (sleep 0.2)
       (let ((before (document-snapshot)))
         (check "初始页面是 heading + 文本"
                (and (eql 2 (getf before :count))
                     (equal (mapcar (lambda (node) (getf node :kind))
                                    (getf before :nodes))
                            '(:block :text)))
                (format nil "~s" before))
         (call-command "eikon-insert-toc")
         (let ((after (document-snapshot)))
           (check "agent call-command 生成 :toc 声明块"
                  (and (eql 3 (getf after :count))
                       (eq (getf (first (getf after :nodes)) :block-kind) :toc)
                       (integerp (getf (getf (first (getf after :nodes))
                                            :attributes)
                                       :depth)))
                  (format nil "~s" after))
           (call-command "undo")
           (let ((undo (document-snapshot)))
             (check "一次 undo 撤回目录声明块"
                    (and (eql 2 (getf undo :count))
                         (equal (mapcar (lambda (node) (getf node :kind))
                                        (getf undo :nodes))
                                '(:block :text)))
                    (format nil "~s" undo))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(ignore-errors (uiop:delete-directory-tree *state* :validate t))

(format t "~&@@@ CHAT-COMMAND-CALLABLE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ CHAT-COMMAND-CALLABLE-~:[FAILED~;OK~]~%" (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
