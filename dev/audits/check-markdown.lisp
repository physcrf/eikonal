;;; 审计：Markdown 包的行分类、行样式与模式/文件类型接线。
;;;   sbcl --non-interactive --load check-markdown.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.package" :silent t))

;; Separate top-level form: the package has to exist before the reader sees the
;; qualified symbol.
(handler-bind ((warning #'muffle-warning))
  (eikonal.package:load-package "markdown")
  (eikonal.package:load-package "image")
  (eikonal.package:load-package "math"))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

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

(let ((path (merge-pathnames "../../_eikonal-fasl/md-image.png"
                             (uiop:getcwd))))
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create)
    (write-string "not-a-real-png" out))
  (check "image 包注册 Markdown 图片 resolver"
         (typep (funcall eikonal.chat:*markdown-image-resolver*
                         (namestring path) "alt")
                'eikonal.image:image-object))
  (ignore-errors (delete-file path)))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ DONE~%")
(finish-output)
