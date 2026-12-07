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

;; markdown 用本仓显式 load-asd；bootstrap 已把本仓与同级 checkout 精确注册，
;; 这里不再覆盖 source registry —— (:tree workspace) 会先扫到 .mutation-worktree /
;; dist/ 里的旧 eikonal，2026-11-07 实测会让 markdown 测试读到旧符号。
(asdf:load-asd (merge-pathnames "eikonal.markdown.asd" *repo-directory*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

;; 依赖包（image / math）来自同级 checkout：显式注册。
;; MG1 起 eikonal.image 随 eikonal.eikon 分发，asd 在包目录顶层。
(asdf:load-asd (merge-pathnames "eikonal.eikon/eikonal.image.asd"
                                *workspace*))
(asdf:load-asd (merge-pathnames "eikonal.math/eikonal.math.asd"
                                *workspace*))

(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.image")
  (asdf:load-system "eikonal.math")
  (asdf:load-system "eikonal.markdown"))

(load (merge-pathnames "test-support.lisp"
                            (uiop:pathname-directory-pathname *load-truename*)))

;; 先确认加载的确实是本仓 markdown 与旧内置 image/math，而不是同级迁移仓库。
(check "eikonal.markdown 系统来自本仓库"
       (uiop:pathname-equal
        (asdf:system-source-file (asdf:find-system "eikonal.markdown"))
        (merge-pathnames "eikonal.markdown.asd" *repo-directory*)))
(check "eikonal.image 系统随 eikonal.eikon 分发"
       (uiop:pathname-equal
        (asdf:system-source-file (asdf:find-system "eikonal.image"))
        (merge-pathnames "eikonal.eikon/eikonal.image.asd" *workspace*)))
(check "eikonal.math 系统来自同级 checkout"
       (uiop:pathname-equal
        (asdf:system-source-file (asdf:find-system "eikonal.math"))
        (merge-pathnames "eikonal.math/eikonal.math.asd" *workspace*)))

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
         (not (null (eikonal.editor.api:find-hook "markdown-mode-hook"))))
  (dolist (command (getf manifest :commands))
    (check (format nil "清单命令 ~a 已定义" command)
           (fboundp (find-symbol (string-upcase (string command))
                                 "EIKONAL.MARKDOWN")))))

(dolist (extension '("md" "markdown" "mdown" "mkd"))
  (check (format nil "文件类型 .~a 映射到 markdown-mode" extension)
         (eq (eikonal.editor.api:find-mode-for-pathname
              (format nil "example.~a" extension))
             (eikonal.editor.api:find-mode "markdown-mode"))))

;;; WB1 Stage 3：围栏内的词边界 kind（mode 给意见，core 决定怎么切词）。

(let* ((text (format nil "before~%```~%(code)~%```~%after~%"))
       (mode (eikonal.editor.api:find-mode "markdown-mode"))
       (kind-at (lambda (offset)
                  (eikonal.editor.api:mode-word-boundary-kind mode nil text offset))))
  (check "围栏外的位置 kind 没意见（交给节点类型）"
         (null (funcall kind-at 0)))
  (check "围栏内容行是 :CODE"
         (eq :code (funcall kind-at 12)))
  (check "围栏开/闭行本身不是 :CODE"
         (and (null (funcall kind-at 7))
              (null (funcall kind-at 19)))))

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

(check "模式行短名是 MD"
       (equal (eikonal.editor.api:mode-lighter
               (eikonal.editor.api:find-mode "markdown-mode"))
              "MD"))

(let ((buffer (eikonal.base:make-empty-text-buffer)))
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point buffer) "__bold__")
  (eikonal.editor.api:set-buffer-mode
   buffer (eikonal.editor.api:find-mode "markdown-mode") nil)
  (check "进入 Markdown 模式时缓存解析后的 document"
         (typep (eikonal.markdown::markdown-derivation-document
                 (eikonal.editor.api:buffer-local-value buffer :markdown-derivation))
                'eikonal.markdown:markdown-document))
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point buffer) (format nil "~%more"))
  (eikonal.markdown::markdown-buffer-document buffer)
  (check "正文变化后缓存重新解析"
         (string= (eikonal.markdown::markdown-derivation-source
                   (eikonal.editor.api:buffer-local-value buffer :markdown-derivation))
                  (format nil "__bold__~%more"))
         (format nil "~s" (eikonal.markdown::markdown-derivation-source
                           (eikonal.editor.api:buffer-local-value
                            buffer :markdown-derivation)))))

(let ((buffer (eikonal.base:make-empty-text-buffer)))
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point buffer) "__bold__")
  (eikonal.editor.api:set-buffer-mode
   buffer (eikonal.editor.api:find-mode "markdown-mode") nil)
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point buffer) " tail")
  (eikonal.editor.api:run-hook-for-buffer eikonal.editor.api:before-save-hook buffer buffer nil)
  ;; UD1 Stage 2.4：块不是内容真相，保存前不再把块序列化写回缓冲区。
  (check "保存钩子不改缓冲区正文"
         (string= (eikonal.editor.api:buffer-text buffer) "__bold__ tail")
         (format nil "~s" (eikonal.editor.api:buffer-text buffer))))

(let ((buffer (eikonal.base:make-empty-text-buffer)))
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point buffer)
   "**bold** *it* `code` [l](u)")
  (eikonal.editor.api:set-buffer-mode
   buffer (eikonal.editor.api:find-mode "markdown-mode") nil)
  (let* ((decorations (eikonal.editor.api:buffer-decorations buffer))
         (faces (mapcar (lambda (decoration)
                          (getf (eikonal.editor.api:decoration-attributes decoration)
                                :face))
                        decorations)))
    (check "Markdown 行内标记落成带 :FACE 的 decoration"
           (and (member :markdown-strong faces)
                (member :markdown-emphasis faces)
                (member :markdown-code-inline faces)
                (member :markdown-link faces))
           (format nil "~d decorations faces=~s" (length decorations) faces))))

(let ((buffer (eikonal.base:make-empty-text-buffer)))
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point buffer) "**bold**")
  (eikonal.editor.api:set-buffer-mode
   buffer (eikonal.editor.api:find-mode "markdown-mode") nil)
  (let ((annotations (eikonal.document:document-annotations buffer)))
    (check "Markdown decoration 也投影成 document annotation"
           (find-if (lambda (annotation)
                      (eq :markdown-strong
                          (getf (eikonal.document:annotation-attributes annotation)
                                :face)))
                    annotations)
           (format nil "~d annotations" (length annotations)))))

(let ((buffer (eikonal.base:make-empty-text-buffer)))
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point buffer) (format nil "__bold__~%plain"))
  (eikonal.editor.api:set-buffer-mode
   buffer (eikonal.editor.api:find-mode "markdown-mode") nil)
  (let ((before (eikonal.markdown::markdown-buffer-blocks buffer)))
    (eikonal.document:document-insert
     buffer
     (eikonal.document:make-document-position 0 2)
     (list (eikonal.document:make-text-run "x")))
    (let ((after (eikonal.markdown::markdown-buffer-blocks buffer)))
      (check "正文变化后解析块缓存失效并重解析"
             (and (= 2 (length before))
                  (= 2 (length after))
                  (string= "__xbold__" (getf (first after) :source))
                  (string= "plain" (getf (second after) :source)))
             (format nil "blocks=~s"
                     (mapcar (lambda (block) (getf block :source)) after)))))
  ;; 保存写的就是缓冲区正文：不再有「块序列化写回」。
  (eikonal.editor.api:run-hook-for-buffer eikonal.editor.api:before-save-hook buffer buffer nil)
  (check "保存钩子不改缓冲区正文"
         (string= (eikonal.editor.api:buffer-text buffer) (format nil "__xbold__~%plain"))
         (eikonal.editor.api:buffer-text buffer)))

(let ((buffer (eikonal.base:make-empty-text-buffer)))
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point buffer) "__bold__")
  (let ((text (eikonal.document:document-plain-text
               (eikonal.markdown::markdown-preview-document buffer))))
    (check "preview builder 每次从当前缓冲区解析"
           (and (search "bold" text)
                (not (search "__" text)))
           (format nil "~s" text))))

(let ((buffer (eikonal.base:make-empty-text-buffer)))
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point buffer) "- [ ] task")
  (eikonal.editor.api:set-buffer-mode
   buffer (eikonal.editor.api:find-mode "markdown-mode") nil)
  (eikonal.markdown::markdown-toggle-task buffer)
  (check "toggle task 把 [ ] 变 [x]"
         (string= (eikonal.editor.api:buffer-text buffer) "- [x] task")
         (eikonal.editor.api:buffer-text buffer))
  (eikonal.markdown::markdown-toggle-task buffer)
  (check "toggle task 再切回 [ ]"
         (string= (eikonal.editor.api:buffer-text buffer) "- [ ] task")
         (eikonal.editor.api:buffer-text buffer)))

;; 2026-12-05：Math 包按 LaTeX 重新注册了 :math resolver（用户报聊天里 `$\hat{X}$`
;; 原样露出反斜杠命令、戴帽的字母只好像 `X^`）。这条原来锁的是 2026-11-29 删掉
;; quoted-list 之后「$...$ 按普通文本」的状态；现在锁新契约：LaTeX 片段 -> 行内公式对象。
(check "Math 包把 $...$ 解析成行内公式对象"
       (let* ((document (eikonal.editor.api:document-parse "$\\hat{x}$" :markdown))
              (node (find-if (lambda (node)
                               (typep node 'eikonal.document:inline-object))
                             (eikonal.document:document-nodes document))))
         (and node
              (search "\\hat{x}"
                      (eikonal.document:document-object-plain-text
                       (eikonal.document:node-object node))))))

;; 解析不了的写法仍退回普通文本（不能因为 resolver 在就把整段吃掉）。
(check "Math resolver 解析失败时 $...$ 退回文本"
       (let* ((document (eikonal.editor.api:document-parse "$\\nosuch{x}$" :markdown))
              (node (find-if (lambda (node)
                               (typep node 'eikonal.document:inline-object))
                             (eikonal.document:document-nodes document))))
         (null node)))

(check "M-x preview 命令存在"
       (fboundp 'eikonal.markdown::com-markdown-preview))

(check "Markdown document 渲染文本不含标记"
       (let* ((document (eikonal.editor.api:document-parse "__bold__" :markdown))
              (text (eikonal.document:document-plain-text document)))
         (and (search "bold" text)
              (not (search "__" text)))))

(check "M-x normalize 命令存在"
       (fboundp 'eikonal.markdown::com-markdown-normalize-buffer))

(check "M-x format 命令存在"
       (fboundp 'eikonal.markdown::markdown-format-buffer))

(let ((buffer (eikonal.base:make-empty-text-buffer)))
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point buffer) "__bold__")
  (eikonal.markdown::markdown-normalize-buffer buffer)
  (check "Markdown 缓冲区规范化为 **bold**"
         (string= (eikonal.editor.api:buffer-text buffer) "**bold**")
         (eikonal.editor.api:buffer-text buffer)))

(let* ((directory (merge-pathnames ".test-tmp/" *repo-directory*))
       (path (merge-pathnames "md-image.png" directory)))
  (ensure-directories-exist path)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create)
    (write-string "not-a-real-png" out))
  (check "image 包注册 Markdown 图片 resolver"
         (let ((resolver (eikonal.document:inline-resolver :image)))
           (and resolver
                (typep (funcall resolver
                                (list :url (namestring path) :alt "alt")
                                nil)
                       'eikonal.image:image-object))))
  (ignore-errors (delete-file path)))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ MARKDOWN-OK~%")
           (finish-output)
           (uiop:quit 0))
    (progn (format t "~&@@@ MARKDOWN-FAILED~%")
           (finish-output)
           (uiop:quit 1)))
