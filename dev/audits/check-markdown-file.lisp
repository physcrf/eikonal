;;; 审计：`.md` 作为**可编辑树文档**打开/保存（UD1 Stage 4.4）。
;;;
;;; 验的是文件格式登记那条链路：读源文本 → 树 → session 编辑 → 最小重写落盘 →
;;; 撤销后再保存逐字节回原文；未编辑的文档保存前后字节不变。
;;;
;;;   sbcl --non-interactive --load check-markdown-file.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.markdown" :silent t))

(defparameter *audit-root*
  (merge-pathnames "../../" *load-truename*))

(defparameter *source*
  (format nil "# H~%~%para~%~%```~%(a)~%```~%"))

(defun read-text (path)
  (with-open-file (in path :external-format :utf-8)
    (let ((out (make-string (file-length in))))
      (read-sequence out in)
      out)))

(defun write-text (path text)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create :external-format :utf-8)
    (write-string text out))
  path)

(let* ((path (merge-pathnames "dev/audits/.tmp-markdown-file.md" *audit-root*))
       (text *source*))
  (unwind-protect
       (progn
         (write-text path text)
         (let ((format (eikonal.base:document-format-for-path path)))
           (check "`.md` 有登记的文件格式"
                  (and format
                       (string= "markdown-tree"
                                (eikonal.base:document-format-name format)))
                  (format nil "~s" (and format
                                        (eikonal.base:document-format-name format))))
           (check "`.markdown` 也走同一格式"
                  (let ((other (merge-pathnames "x.markdown" *audit-root*)))
                    (string= "markdown-tree"
                             (eikonal.base:document-format-name
                              (eikonal.base:document-format-for-path other))))))
         (let* ((document (eikonal.base:tree-document-load path))
                (session (eikonal.base:make-document-session
                          document
                          :mode (eikonal.api:find-mode "markdown-mode")
                          :backend :tree)))
           (check "载入成树文档"
                  (typep document 'eikonal.markdown::markdown-tree-document)
                  (format nil "~s" (type-of document)))
           (check "载入未编辑时逐字节回原文"
                  (string= text (eikonal.document:document-serialize
                                 document :markdown))
                  (format nil "~s" (eikonal.document:document-serialize
                                    document :markdown)))
           ;; 段落 run 是顶层节点：光标进第一个字符后面打字。
           (let ((run-index (position-if
                             (lambda (node)
                               (and (eq (eikonal.document:node-kind node) :text)
                                    (string= "para"
                                             (eikonal.document:node-text node))))
                             (eikonal.document:document-nodes document))))
             (setf (eikonal.base:view-state-caret
                    (eikonal.base:session-view-state session))
                   (eikonal.document:make-document-position run-index 2))
             (eikonal.base:session-edit session :insert-text :nodes "X")
             (eikonal.base:tree-document-save document)
             (check "编辑后保存：只有这一处变了"
                    (string= (format nil "# H~%~%paXra~%~%```~%(a)~%```~%")
                             (read-text path))
                    (format nil "~s" (read-text path)))
             (check "保存后再载入仍是树且内容一致"
                    (string= (eikonal.document:document-serialize
                              (eikonal.base:tree-document-load path) :markdown)
                             (read-text path)))
             (eikonal.base:session-undo session)
             (eikonal.base:tree-document-save document)
             (check "撤销后保存：逐字节回原文"
                    (string= text (read-text path))
                    (format nil "~s" (read-text path)))
             ;; C-x C-w：树文档也能另存（按后缀选格式），原文件不动。
             (let ((other (merge-pathnames "dev/audits/.tmp-markdown-copy.md"
                                           *audit-root*)))
               (unwind-protect
                    (progn
                      (setf (eikonal.base:view-state-caret
                             (eikonal.base:session-view-state session))
                            (eikonal.document:make-document-position
                             run-index 3))
                      (eikonal.base:session-edit session :insert-text :nodes "Y")
                      (check "树文档另存：写到新路径"
                             (and (eikonal.editor.base:document-surface-write-file
                                   session other)
                                  (search
                                   "parYa"
                                   (eikonal.document:document-serialize
                                    (eikonal.base:tree-document-load other)
                                    :markdown))))
                      (check "树文档另存：原文件不动"
                             (string= text (read-text path))))
                 (ignore-errors (delete-file other)))))))
    (ignore-errors (delete-file path))))

(unless (report-audit :label "Markdown 文件格式检查") (uiop:quit 1))
(format t "@@@ MARKDOWN-FILE-OK~%")
(finish-output)
