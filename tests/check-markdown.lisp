;;; 审计：Markdown 包的行分类、行样式与模式/文件类型接线。
;;;   sbcl --non-interactive --load tests/check-markdown.lisp
;;;
;;; 这是独立仓库里的测试：路径从本文件（tests/）算，markdown 用仓库根的 .asd
;;; 显式注册后加载，不再走 eikonal.package:load-package。image/math 的 resolver
;;; 仍在旧 checkout 里，也显式 load-asd，保证加载顺序确定。
(cl:in-package #:cl-user)

(load (merge-pathnames "../../eikonal/dev/bootstrap.lisp" *load-truename*))

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *repo-directory*
  (uiop:pathname-parent-directory-pathname *tests-directory*))
(defparameter *workspace*
  (uiop:pathname-parent-directory-pathname *repo-directory*))
(defparameter *eikonal-directory*
  (merge-pathnames "eikonal/" *workspace*))

;; 其它迁移窗口已经在 ../eikonal.image、../eikonal.math 放了同名系统。ASDF 3.3
;; 的源码树搜索会按目录顺序抢占显式 load-asd，所以先排除这两个同级目录，只让
;; 旧内置 checkout 提供 image/math；本仓 markdown 仍由下面的 load-asd 注册。
(asdf:initialize-source-registry
 `(:source-registry
   (:exclude "eikonal.image" "eikonal.math")
   (:tree ,*workspace*)
   :inherit-configuration))

;; 先注册本仓 .asd，确保 "eikonal.markdown" 指向这份 checkout，而不是旧
;; eikonal/code/builtin-packages/markdown。
(asdf:load-asd (merge-pathnames "eikonal.markdown.asd" *repo-directory*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

;; 依赖包（image / math）的 .asd 仍位于旧 checkout：显式注册，避免源码树搜索
;; 同名系统时的不确定性。
(asdf:load-asd (merge-pathnames
                "code/builtin-packages/image/eikonal.image.asd"
                *eikonal-directory*))
(asdf:load-asd (merge-pathnames
                "code/builtin-packages/math/eikonal.math.asd"
                *eikonal-directory*))

(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.image")
  (asdf:load-system "eikonal.math")
  (asdf:load-system "eikonal.markdown"))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

;; 先确认加载的确实是本仓 markdown 与旧内置 image/math，而不是同级迁移仓库。
(check "eikonal.markdown 系统来自本仓库"
       (uiop:pathname-equal
        (asdf:system-source-file (asdf:find-system "eikonal.markdown"))
        (merge-pathnames "eikonal.markdown.asd" *repo-directory*)))
(check "eikonal.image 系统来自旧内置目录"
       (uiop:pathname-equal
        (asdf:system-source-file (asdf:find-system "eikonal.image"))
        (merge-pathnames "code/builtin-packages/image/eikonal.image.asd"
                         *eikonal-directory*)))
(check "eikonal.math 系统来自旧内置目录"
       (uiop:pathname-equal
        (asdf:system-source-file (asdf:find-system "eikonal.math"))
        (merge-pathnames "code/builtin-packages/math/eikonal.math.asd"
                         *eikonal-directory*)))

;; 清单与源码/注册表互相核对：命令都能解析，钩子已登记。
(let ((manifest
        (with-open-file (in (merge-pathnames "eikonal-package.sexp"
                                             *repo-directory*))
          (let ((*package* (find-package "KEYWORD"))
                (*read-eval* nil))
            (read in)))))
  (check "清单 :hooks 是 markdown-mode-hook"
         (equal (mapcar (lambda (hook) (string-upcase (string hook)))
                        (getf manifest :hooks))
                '("MARKDOWN-MODE-HOOK")))
  (check "markdown-mode-hook 已登记"
         (not (null (eikonal.base:find-hook "markdown-mode-hook"))))
  (dolist (command (getf manifest :commands))
    (check (format nil "清单命令 ~a 已定义" command)
           (fboundp (find-symbol (string-upcase (string command))
                                 "EIKONAL.MARKDOWN")))))

(dolist (extension '("md" "markdown" "mdown" "mkd"))
  (check (format nil "文件类型 .~a 映射到 markdown-mode" extension)
         (eq (eikonal.base:find-mode-for-pathname
              (format nil "example.~a" extension))
             (eikonal.base:find-mode "markdown-mode"))))

(defun kind-of (text)
  (eikonal.markdown:markdown-line-kind text))

(check "ATX 标题识别" (eq (kind-of "# Heading") :heading))
(check "六级标题识别" (eq (kind-of "###### Heading") :heading))
(check "七个 # 不算标题" (eq (kind-of "####### nope") :body))
(check "引用识别" (eq (kind-of "> quote") :blockquote))
(check "无序列表识别" (eq (kind-of "- item") :list))
(check "有序列表识别" (eq (kind-of "12. item") :list))
(check "围栏识别" (eq (kind-of "```lisp") :code-fence))
(check "分隔线识别" (eq (kind-of "---") :rule))
(check "普通正文" (eq (kind-of "plain text") :body))

(check "标题级别 1"
       (= 1 (eikonal.markdown::markdown-heading-level "# one")))
(check "标题级别 6"
       (= 6 (eikonal.markdown::markdown-heading-level "###### six")))

(let* ((heading (eikonal.markdown:markdown-line-text-style
                 0 (coerce "# heading" 'vector)))
       (body (eikonal.markdown:markdown-line-text-style
              0 (coerce "body" 'vector))))
  (check "标题与正文拿到不同的 text style"
         (and heading body
              (not (eql (eikonal.clim:text-style-size heading)
                        (eikonal.clim:text-style-size body))))
         (format nil "heading=~s body=~s"
                 (eikonal.clim:text-style-size heading)
                 (eikonal.clim:text-style-size body))))

(let* ((buffer (eikonal.base:make-empty-standard-buffer))
       (view (eikonal.editor.base:make-view-for-buffer buffer)))
  (eikonal.editor.base:set-buffer-mode
   buffer (eikonal.base:find-mode "markdown-mode") nil)
  (setf view (eikonal.editor.base:make-view-for-buffer buffer))
  (check "Markdown 缓冲区拿到 Markdown 语法视图"
         (typep view 'eikonal.markdown:markdown-syntax-view)
         (format nil "~s" (type-of view))))

(check "模式行短名是 MD"
       (equal (eikonal.base:mode-lighter
               (eikonal.base:find-mode "markdown-mode"))
              "MD"))

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point buffer) "__bold__")
  (eikonal.editor.base:set-buffer-mode
   buffer (eikonal.base:find-mode "markdown-mode") nil)
  (check "进入 Markdown 模式时缓存解析后的 document"
         (typep (eikonal.base:buffer-local-value buffer :markdown-document)
                'eikonal.chat:markdown-document))
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point buffer) (format nil "~%more"))
  (eikonal.markdown::markdown-buffer-document buffer)
  (check "正文变化后缓存重新解析"
         (string= (eikonal.base:buffer-local-value buffer :markdown-source)
                  (format nil "__bold__~%more"))
         (format nil "~s" (eikonal.base:buffer-local-value
                           buffer :markdown-source))))

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point buffer) "__bold__")
  (eikonal.editor.base:set-buffer-mode
   buffer (eikonal.base:find-mode "markdown-mode") nil)
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point buffer) " tail")
  (eikonal.base::run-hook-for-buffer eikonal.base:before-save-hook buffer buffer nil)
  (check "保存前钩子刷新 Markdown 缓存"
         (string= (eikonal.base:buffer-local-value buffer :markdown-source)
                  "__bold__ tail")
         (format nil "~s" (eikonal.base:buffer-local-value
                           buffer :markdown-source))))

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point buffer)
   "**bold** *it* `code` [l](u)")
  (eikonal.editor.base:set-buffer-mode
   buffer (eikonal.base:find-mode "markdown-mode") nil)
  (let* ((decorations (eikonal.base::decorations buffer))
         (faces (mapcar (lambda (decoration)
                          (getf (eikonal.base:decoration-attributes decoration)
                                :face))
                        decorations)))
    (check "Markdown 行内标记落成带 :FACE 的 decoration"
           (and (member :markdown-strong faces)
                (member :markdown-emphasis faces)
                (member :markdown-code-inline faces)
                (member :markdown-link faces))
           (format nil "~d decorations faces=~s" (length decorations) faces))))

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point buffer) "**bold**")
  (eikonal.editor.base:set-buffer-mode
   buffer (eikonal.base:find-mode "markdown-mode") nil)
  (let ((annotations (eikonal.document:document-annotations buffer)))
    (check "Markdown decoration 也投影成 document annotation"
           (find-if (lambda (annotation)
                      (eq :markdown-strong
                          (getf (eikonal.document:annotation-attributes annotation)
                                :face)))
                    annotations)
           (format nil "~d annotations" (length annotations)))))

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point buffer) (format nil "__bold__~%plain"))
  (eikonal.editor.base:set-buffer-mode
   buffer (eikonal.base:find-mode "markdown-mode") nil)
  (eikonal.document:document-insert
   buffer
   (eikonal.document:make-document-position 0 2)
   (list (eikonal.document:make-text-run "x")))
  (let* ((document (eikonal.base:buffer-local-value buffer :markdown-document))
         (blocks (eikonal.chat:markdown-document-blocks document)))
    (check "编辑到的块自动标 :EDITED"
           (and (getf (first blocks) :edited)
                (not (getf (second blocks) :edited)))
           (format nil "listener=~s blocks=~s source=~s"
                   (eikonal.base:buffer-local-value buffer :markdown-change-listener)
                   (mapcar (lambda (block)
                             (list (getf block :source)
                                   (getf block :source-start)
                                   (getf block :source-end)
                                   (getf block :edited)))
                           blocks)
                   (eikonal.base:buffer-local-value buffer :markdown-source)))
    (check "编辑块保留原标记，未编辑块原样"
           (string= (eikonal.document:document-serialize document :markdown)
                    (format nil "__xbold__~%plain"))
           (eikonal.document:document-serialize document :markdown))
    (eikonal.base::run-hook-for-buffer eikonal.base:before-save-hook
                                       buffer buffer nil)
    (check "保存钩子把源文本写回缓冲区"
           (string= (eikonal.base:buffer-text buffer)
                    (format nil "__xbold__~%plain"))
           (eikonal.base:buffer-text buffer))))

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point buffer) "__bold__")
  (let ((text (eikonal.document:document-plain-text
               (eikonal.markdown::markdown-preview-document buffer))))
    (check "preview builder 每次从当前缓冲区解析"
           (and (search "bold" text)
                (not (search "__" text)))
           (format nil "~s" text))))

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point buffer) "- [ ] task")
  (eikonal.editor.base:set-buffer-mode
   buffer (eikonal.base:find-mode "markdown-mode") nil)
  (eikonal.markdown::markdown-toggle-task buffer)
  (check "toggle task 把 [ ] 变 [x]"
         (string= (eikonal.base:buffer-text buffer) "- [x] task")
         (eikonal.base:buffer-text buffer))
  (eikonal.markdown::markdown-toggle-task buffer)
  (check "toggle task 再切回 [ ]"
         (string= (eikonal.base:buffer-text buffer) "- [ ] task")
         (eikonal.base:buffer-text buffer)))

(check "Math 包注册 $...$ resolver"
       (let* ((document (eikonal.api:document-parse "$(= x 1)$" :markdown))
              (node (find-if (lambda (node)
                               (typep node 'eikonal.document:inline-object))
                             (eikonal.document:document-nodes document))))
         (and node
              (typep (eikonal.document:node-object node)
                     'eikonal.math:formula))))

(check "M-x preview 命令存在"
       (fboundp 'eikonal.markdown::com-markdown-preview))

(check "Markdown document 渲染文本不含标记"
       (let* ((document (eikonal.api:document-parse "__bold__" :markdown))
              (text (eikonal.document:document-plain-text document)))
         (and (search "bold" text)
              (not (search "__" text)))))

(check "M-x normalize 命令存在"
       (fboundp 'eikonal.markdown::com-markdown-normalize-buffer))

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point buffer) "__bold__")
  (eikonal.markdown::markdown-normalize-buffer buffer)
  (check "Markdown 缓冲区规范化为 **bold**"
         (string= (eikonal.base:buffer-text buffer) "**bold**")
         (eikonal.base:buffer-text buffer)))

(let* ((directory (merge-pathnames ".test-tmp/" *repo-directory*))
       (path (merge-pathnames "md-image.png" directory)))
  (ensure-directories-exist path)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create)
    (write-string "not-a-real-png" out))
  (check "image 包注册 Markdown 图片 resolver"
         (typep (funcall eikonal.chat:*markdown-image-resolver*
                         (namestring path) "alt")
                'eikonal.image:image-object))
  (ignore-errors (delete-file path)))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ MARKDOWN-OK~%")
           (finish-output)
           (uiop:quit 0))
    (progn (format t "~&@@@ MARKDOWN-FAILED~%")
           (finish-output)
           (uiop:quit 1)))
