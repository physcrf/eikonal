;;; 编辑器只读桥 → dsh 工具的接线审计（不开窗、不连网）。
;;;
;;;   sbcl --non-interactive --load check-editor-tools.lisp
;;;
;;; 它证明：窗口填进 CHAT:*EDITOR-BRIDGE* 后，dsh 的 minimal 树能把
;;; EDITOR_BUFFERS / EDITOR_READ 注册进工具运行时；EDITOR_READ 返回的正文来自桥
;;; （包括没落盘的缓冲区），而不是磁盘。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))
(defparameter *bridge-buffer*
  (list :name "scratch" :path nil :modified t :format nil :revision 7
        :current t :text "unsaved body"))

(defparameter *last-edit* nil)

(setf eikonal.chat:*editor-bridge*
      (eikonal.chat:make-editor-bridge
       :list-buffers (lambda () (list *bridge-buffer*))
       :read-buffer (lambda (name)
                      (when (string= name "scratch") *bridge-buffer*))
       :current-buffer (lambda () *bridge-buffer*)
       :edit (lambda (designator revision ops)
               (setf *last-edit* (list designator revision ops))
               (list :name "scratch"
                     :revision-before revision
                     :revision-after (1+ revision)
                     :undo-count 1
                     :ops (list (list :kind :insert
                                      :start (list 0 0)
                                      :end (list 0 0)
                                      :text "x"))))))

(defparameter *config*
  (eikonal.harness.boot.minimal:resolve-config (list :workspace "/tmp")))
(defparameter *ctx* (eikonal.harness.boot.minimal:boot-tree *config*))
(defparameter *registry*
  (cordis:context-get *ctx* eikonal.harness.core.tools:+tool-runtime-service-name+))
(defparameter *signal* (eikonal.harness.util.timeout:make-abort-signal))

(unwind-protect
     (progn
       (eikonal.chat.harness::%install-editor-tools *ctx*)
       (check "editor-buffers 注册进了工具运行时"
              (not (null (eikonal.harness.core.tools:tool-runtime-get
                          *registry* "editor-buffers" nil))))
       (check "editor-read 注册进了工具运行时"
              (not (null (eikonal.harness.core.tools:tool-runtime-get
                          *registry* "editor-read" nil))))
       (check "editor-edit 注册进了工具运行时"
              (not (null (eikonal.harness.core.tools:tool-runtime-get
                          *registry* "editor-edit" nil))))
       (check "editor-write 已从工具面移除"
              (null (eikonal.harness.core.tools:tool-runtime-get
                     *registry* "editor-write" nil)))
       ;; DL1 后续：镜像内开发工具与 socket 共用 EVAL-AGENT 核心。
       (dolist (name '("lisp-compile-file" "lisp-apropos"
                       "lisp-find-definition" "lisp-disassemble"))
         (check (format nil "~a 注册进了工具运行时" name)
                (not (null (eikonal.harness.core.tools:tool-runtime-get
                            *registry* name nil)))))
       (let ((buffer (eikonal.base:make-empty-standard-buffer)))
         (eikonal.editor.base:insert-document buffer (list "hello world"))
         (check "纯文本替换成功"
                (equal "hello there"
                       (eikonal.editor.base::apply-editor-text-edit
                        buffer "world" "there"))
                (eikonal.base:buffer-text buffer)))
       ;; 回归（2026-11-15）：tree document 的 EDITOR-EDIT 必须走 base 的 run 内
       ;; 写路径，保留 prefix/suffix 的 :ATTRIBUTES 并重映射注解；直接 make-text-run
       ;; + document-replace 会把富文本/链接属性一起丢掉。
       (let* ((run (eikonal.document:make-text-run
                    "abc" :attributes '(:bold t)))
              (document (eikonal.base:make-tree-document
                         :nodes (list run)))
              (start (eikonal.document:make-document-position 0 1))
              (op (eikonal.editor.base::%make-editor-edit-op
                   :kind :insert :start start :end start
                   :nodes (list (eikonal.document:make-text-run "X")))))
         (eikonal.document:document-add-annotation
          document
          (eikonal.document:make-annotation
           (eikonal.document:make-document-position 0 0)
           (eikonal.document:make-document-position 0 3)
           '(:tag :audit)))
         (eikonal.editor.base::%apply-tree-editor-op document op)
         (let ((nodes (eikonal.document:document-nodes document)))
           (check "tree editor-edit 保留 run 的 :attributes"
                  (and (equal "aXbc" (eikonal.base:buffer-text document))
                       (equal '(:bold t)
                              (eikonal.document:node-attributes (first nodes)))
                       (equal '(:bold t)
                              (eikonal.document:node-attributes (car (last nodes)))))
                  (format nil "~s" (mapcar #'eikonal.document:node-attributes nodes)))
           (check "tree editor-edit 保留注解"
                  (= 1 (length (eikonal.document:document-annotations document))))))
       ;; 回归（2026-11-15 第二轮）：REVERT 先读临时缓冲区再整表替换；替换不会
       ;; 自动夹紧 document cursor。重读一个更短的文件后光标必须是合法位置，
       ;; 否则第一次重画/编辑就在 TEXT-DOCUMENT-LINE-COLUMN 里报边界错误。
       (let* ((text (format nil "~{~a~%~}"
                            (loop for index below 40
                                  collect (format nil "line ~d" index))))
              (buffer (eikonal.base:make-text-buffer-from-string text))
              (source (eikonal.base:make-text-buffer-from-string "x")))
         (eikonal.text.editing:move-cursor-to-line
          (eikonal.text.editing:point buffer) 30 2)
         (eikonal.editor.base::%replace-buffer-from-source buffer source)
         (check "revert 到更短文件后光标仍在合法位置"
                (= 0 (eikonal.text.editing:cursor-line-number
                      (eikonal.text.editing:point buffer)))
                (format nil "text=~s" (eikonal.base:buffer-text buffer))))
       (let ((buffer (eikonal.base:make-empty-standard-buffer)))
         (eikonal.editor.base:insert-document
          buffer (list (format nil "one~%two~%three")))
         (eikonal.base:add-decoration buffer 2 0 2 5 (list :ink :blue))
         (check "带装饰的多行替换保留后缀 span"
                (and (string= "one
TWO
three"
                              (eikonal.editor.base::apply-editor-text-edit
                               buffer (format nil "two~%") "TWO
"))
                     (let ((decoration (find 2 (eikonal.base:buffer-decorations buffer)
                                             :key #'eikonal.base:decoration-start-line)))
                       (and decoration
                            (= 0 (eikonal.base:decoration-start-column decoration))
                            (= 5 (eikonal.base:decoration-end-column decoration)))))
                (mapcar (lambda (d)
                          (list (eikonal.base:decoration-start-line d)
                                (eikonal.base:decoration-start-column d)
                                (eikonal.base:decoration-end-line d)
                                (eikonal.base:decoration-end-column d)))
                        (eikonal.base:buffer-decorations buffer))))
       (let ((buffer (eikonal.base:make-empty-standard-buffer)))
         (eikonal.editor.base:insert-document
          buffer (list (format nil "one~%two~%three")))
         (check "无装饰的多行 old 本地替换"
                (string= "one
TWO
three"
                         (eikonal.editor.base::apply-editor-text-edit
                          buffer (format nil "two~%three") "TWO
three"))
                (eikonal.base:buffer-text buffer)))
       (let ((result
               (eikonal.harness.core.tools:tool-runtime-execute
                *registry*
                (list :call-id "editor-tools-probe"
                      :name "editor-read"
                      :arguments (list "buffer" "scratch")
                      :signal *signal*))))
         (check "editor-read 返回未保存的正文"
                (search "unsaved body" (princ-to-string result))
                (princ-to-string result)))
       (let ((result
               (eikonal.harness.core.tools:tool-runtime-execute
                *registry*
                (list :call-id "editor-tools-probe-2"
                      :name "editor-buffers"
                      :arguments (list "filter" "")
                      :signal *signal*))))
         (check "editor-buffers 列出 scratch"
                (search "scratch" (princ-to-string result))
                (princ-to-string result))
         (check "editor-buffers 带 revision"
                (search "r7" (princ-to-string result))
                (princ-to-string result)))
       ;; EDITOR-EDIT：JSON ops 解析成位置表，结果渲染成单字符串。
       (let ((result
               (eikonal.harness.core.tools:tool-runtime-execute
                *registry*
                (list :call-id "editor-tools-probe-edit"
                      :name "editor-edit"
                      :arguments
                      (list "buffer" "scratch"
                            "expect_revision" 7
                            "ops" (vector
                                   (list "op" "insert"
                                         "at" (vector 0 0)
                                         "text" "x")))
                      :signal *signal*))))
         (check "editor-edit 解析 ops 并交给桥"
                (and *last-edit*
                     (equal "scratch" (first *last-edit*))
                     (= 7 (second *last-edit*))
                     (equal '(:op :insert :at (0 0) :text "x")
                            (first (third *last-edit*))))
                (format nil "~s" *last-edit*))
         (check "editor-edit 渲染结果"
                (and (search "1 条 op" (princ-to-string result))
                     (search "insert 0:0" (princ-to-string result))
                     (search "revision 7 → 8" (princ-to-string result)))
                (princ-to-string result)))
       ;; 只读缓冲区：打字/删除被拒，受控写入（override）可通过。
       (let ((buffer (eikonal.base:make-empty-standard-buffer)))
         (eikonal.editor.base:insert-document buffer (list "abc"))
         (setf (eikonal.base:buffer-read-only-p buffer) t)
         (check "只读时打字被拒"
                (handler-case
                    (progn (eikonal.editor.base:insert-characters
                            buffer (eikonal.text.editing:point buffer) "x")
                           nil)
                  (error () t)))
         (check "受控写入绕过只读"
                (let ((eikonal.base:*allow-read-only-edit* t))
                  (eikonal.editor.base:insert-characters
                   buffer (eikonal.text.editing:point buffer) "x")
                  (string= "abcx" (eikonal.base:buffer-text buffer)))
                (eikonal.base:buffer-text buffer)))
       ;; 聊天记录 buffer 化第 1 步：消息 → 缓冲区 + 区间表。
       (let* ((session (eikonal.chat:make-chat-session
                        :anchor (uiop:ensure-directory-pathname "/tmp/audit-chat/")))
              (message (eikonal.chat:chat-append-message session :user "hello"))
              (buffer (eikonal.base:make-text-buffer-from-string ""))
              (intervals (eikonal.editor.base::render-chat-transcript buffer session)))
         (check "聊天记录渲染成只读缓冲区"
                (and (eikonal.base:buffer-read-only-p buffer)
                     (search "hello" (eikonal.base:buffer-text buffer))))
         (check "消息区间能按位置找回"
                (let ((start (getf (first intervals) :start)))
                  (eq message
                      (getf (eikonal.editor.base::chat-message-at-position
                             buffer (first start) (second start))
                            :message))))
         (check "消息文本带 presentation decoration"
                (not (null (find message (eikonal.base:buffer-decorations buffer)
                                 :key (lambda (decoration)
                                        (getf (eikonal.base:decoration-attributes
                                               decoration)
                                              :presentation)))))))
       ;; 跟随刷新不应打断读者光标/选区：只追加时点不在末尾就保持。
       (let ((buffer (eikonal.base:make-empty-standard-buffer)))
         (eikonal.editor.base:insert-document buffer (list "a"))
         (eikonal.text.editing:move-cursor-to-line
          (eikonal.text.editing:point buffer) 0 0)
         (eikonal.editor.base::append-buffer-text buffer "b")
         (check "追加时非末尾光标保持"
                (equal '(0 0 nil)
                       (multiple-value-list
                        (eikonal.editor.base::%transcript-point-location buffer)))))
       ;; 消息 decoration 的 presentation 类型：新 buffer pane 的点击靠它。
       (let ((message (eikonal.chat:make-chat-message :user "click")))
         (check "消息的 presentation 类型是 chat-message-presentation"
                (eq 'eikonal.editor.base::chat-message-presentation
                    (eikonal.editor.base::inline-object-presentation-type message))))
       ;; 模式级只读：enable/disable-minor-mode 直接接线。
       (let ((buffer (eikonal.base:make-empty-standard-buffer)))
         (eikonal.base:enable-minor-mode buffer eikonal.base:read-only-mode)
         (check "READ-ONLY-MODE 打开即只读"
                (eikonal.base:buffer-read-only-p buffer))
         (eikonal.base:disable-minor-mode buffer eikonal.base:read-only-mode)
         (check "READ-ONLY-MODE 关闭即恢复可写"
                (not (eikonal.base:buffer-read-only-p buffer))))
       ;; 多窗口：选择器按会话选桥，NIL 回落全局。
       (let ((a (eikonal.chat:make-editor-bridge
                 :list-buffers (lambda () (list (list :name "A")))))
             (b (eikonal.chat:make-editor-bridge
                 :list-buffers (lambda () (list (list :name "B"))))))
         (setf eikonal.chat:*editor-bridge* a
               eikonal.chat:*editor-bridge-selector*
               (lambda (session) (if (eq session :b) b nil)))
         (check "会话选择器优先"
                (equal "B" (getf (first (eikonal.chat:editor-buffers :b)) :name)))
         (check "选择器 NIL 回落全局"
                (equal "A" (getf (first (eikonal.chat:editor-buffers :a)) :name)))
         (setf eikonal.chat:*editor-bridge-selector* nil)))
  (eikonal.harness.boot.minimal:dispose-tree *ctx* nil)
  (setf eikonal.chat:*editor-bridge* nil))

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.editor.base:insert-document buffer (list "abc" :line "def"))
  (eikonal.editor.base:erase-buffer-document buffer)
  (check "erase-buffer-document 清空并回到开头"
         (and (string= (eikonal.base:buffer-text buffer) "")
              (zerop (eikonal.text.editing:cursor-line-number
                      (eikonal.text.editing:point buffer)))
              (zerop (eikonal.text.editing:cursor-column
                      (eikonal.text.editing:point buffer))))
         (format nil "~s" (eikonal.base:buffer-text buffer))))

;;; 空白命令也走 document 写路径。

(defun buffer-with-text (text)
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer) text)
    buffer))

(let ((buffer (buffer-with-text (format nil "a  ~% b ~%"))))
  (eikonal.editor.base::delete-trailing-whitespace-document buffer)
  (check "delete-trailing-whitespace-document 去掉每行尾空白"
         (string= (eikonal.base:buffer-text buffer) (format nil "a~% b~%"))
         (format nil "~s" (eikonal.base:buffer-text buffer))))

(let ((buffer (buffer-with-text (format nil "foo  ~%  bar"))))
  (eikonal.text.editing:move-cursor-to-line
   (eikonal.text.editing:point buffer) 1 2)
  (eikonal.editor.base::delete-indentation-document buffer)
  (check "delete-indentation-document 合行并补一个空格"
         (and (string= (eikonal.base:buffer-text buffer) "foo bar")
              (= (eikonal.text.editing:cursor-line-number
                  (eikonal.text.editing:point buffer)) 0)
              (= (eikonal.text.editing:cursor-column
                  (eikonal.text.editing:point buffer)) 3))
         (format nil "~s @ ~s" (eikonal.base:buffer-text buffer)
                 (eikonal.text.editing:point buffer))))

(let ((buffer (buffer-with-text (format nil "foo~%"))))
  (eikonal.text.editing:move-cursor-to-line
   (eikonal.text.editing:point buffer) 1 0)
  (eikonal.editor.base::delete-indentation-document buffer)
  (check "delete-indentation-document 合到空行不补空格"
         (string= (eikonal.base:buffer-text buffer) "foo")
         (format nil "~s" (eikonal.base:buffer-text buffer))))

(let ((buffer (buffer-with-text "a   b")))
  (eikonal.text.editing:move-cursor-to-line
   (eikonal.text.editing:point buffer) 0 2)
  (eikonal.editor.base::fixup-whitespace-document buffer)
  (check "fixup-whitespace-document 把一段空白收成一个空格"
         (and (string= (eikonal.base:buffer-text buffer) "a b")
              (= (eikonal.text.editing:cursor-column
                  (eikonal.text.editing:point buffer)) 1))
         (format nil "~s @ ~s" (eikonal.base:buffer-text buffer)
                 (eikonal.text.editing:point buffer))))

(let ((buffer (buffer-with-text "  abc")))
  (eikonal.text.editing:move-cursor-to-line
   (eikonal.text.editing:point buffer) 0 0)
  (eikonal.editor.base::fixup-whitespace-document buffer)
  (check "fixup-whitespace-document 在行首只删空白"
         (and (string= (eikonal.base:buffer-text buffer) "abc")
              (zerop (eikonal.text.editing:cursor-column
                      (eikonal.text.editing:point buffer))))
         (format nil "~s" (eikonal.base:buffer-text buffer))))

;;; 单行替换的装饰与对象身份。

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.editor.base:insert-document buffer (list "abcd"))
  (eikonal.base:add-decoration buffer 0 0 0 4 '(:ink :red))
  (eikonal.editor.base::apply-editor-text-edit buffer "bc" "XY")
  (let ((decoration (first (eikonal.base:buffer-decorations buffer))))
    (check "单行替换保留覆盖区的 decoration"
           (and (string= (eikonal.base:buffer-text buffer) "aXYd")
                decoration
                (= (eikonal.base:decoration-start-column decoration) 0)
                (= (eikonal.base:decoration-end-column decoration) 4))
           (format nil "~s ~s" (eikonal.base:buffer-text buffer)
                   (eikonal.base:buffer-decorations buffer)))))

(let* ((buffer (eikonal.base:make-empty-standard-buffer))
       (object (list :object)))
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point buffer)
   (list #\h #\e #\l #\l #\o object))
  (eikonal.editor.base::apply-editor-text-edit buffer "ell" "ipp")
  (check "对象缓冲区只替换字符段、对象身份不变"
         (and (string= (subseq (eikonal.base:buffer-text buffer) 0 5) "hippo")
              (eq (eikonal.text.editing:buffer-line-item-at buffer 0 5)
                  object))
         (format nil "~s" (eikonal.base:buffer-text buffer))))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%@@@ DONE~%" *checks* *failures*)
(finish-output)
;; 有失败就非零退出：CHECK-ALL 只看退出码。
(uiop:quit (if (zerop *failures*) 0 1))
