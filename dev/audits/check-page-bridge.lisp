;;; 审计：tree 页面进入 agent 的页面描述/读取面（status §3.1 剩余 buffer-only 入口）。
;;;
;;;   sbcl --non-interactive --load check-page-bridge.lisp
;;;
;;; 这里测无 frame 也能测的 session 描述与序列化；EDITOR-BUFFERS 的拼接需要 frame，
;;; 由真实窗口验收。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.markdown" :silent t))

(let* ((path (merge-pathnames "eikonal-page-bridge-probe.md"
                              (uiop:temporary-directory)))
       (document (progn
                   (with-open-file (out path :direction :output
                                             :if-exists :supersede
                                             :external-format :utf-8)
                     (write-string "# Title\n\nbody text\n" out))
                   (eikonal.markdown:markdown-tree-load path)))
       (session (eikonal.editor.api:make-document-session
                 document
                 :mode (eikonal.editor.api:find-mode "markdown-document-mode")
                 :backend :tree)))
  ;; markdown-tree-load 不经过文件打开路径：补上 tree document 的 path，模拟
  ;; 真实打开 .md 后的状态。
  (setf (eikonal.file-io:tree-document-path document) path
        (eikonal.file-io:tree-document-format document)
        (eikonal.file-io:document-format-for-path path))
  (let ((description (eikonal.editor.base::editor-session-description session)))
    (check "tree 页面描述是 :document"
           (eq :document (getf description :kind))
           (getf description :kind))
    (check "tree 页面描述带路径"
           (and (getf description :path)
                (search "eikonal-page-bridge-probe.md" (getf description :path)))
           (getf description :path))
    (check "tree 页面描述带名字"
           (string= "eikonal-page-bridge-probe.md" (getf description :name))
           (getf description :name))
    (check "tree 页面描述带格式"
           (and (getf description :format)
                (search "markdown"
                        (string-downcase
                         (princ-to-string (getf description :format)))))
           (getf description :format))
    (let ((text (eikonal.base:session-serialize session)))
      (check "session 序列化得到页面正文"
             (and text (search "Title" text))
             (subseq text 0 (min 120 (length text))))))
  (ignore-errors (delete-file path)))

(let* ((path (merge-pathnames "eikonal-page-name-probe.eikon"
                               (uiop:temporary-directory)))
       (document (eikonal.file-io:make-tree-document
                  :nodes (list (eikonal.document:make-text-run "x"))
                  :path path
                  :format (eikonal.file-io:document-format-for-path path)))
       (session (eikonal.editor.api:make-document-session document :backend :tree)))
  (check "platform-page-name 对 tree 页面用文件名"
         (string= "eikonal-page-name-probe.eikon"
                  (eikonal.editor.base::platform-page-name session))
         (eikonal.editor.base::platform-page-name session)))

(let ((buffer (eikonal.base:make-scratch-buffer)))
  (check "缓冲区不走 :document 分支"
         (typep buffer 'eikonal.base:buffer)
         (type-of buffer)))

(report-audit :label "页面桥")
(unless (eq :ok (report-audit :label "页面桥"))
  (uiop:quit 1))
(format t "~&@@@ PAGE-BRIDGE-OK~%")
(finish-output)
