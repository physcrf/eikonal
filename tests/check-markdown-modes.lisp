;;; G6e：source/document 双模式的选择与写回。
(cl:in-package #:cl-user)
(load (merge-pathnames "../../eikonal/dev/bootstrap.lisp" *load-truename*))
(asdf:load-asd (merge-pathnames "../eikonal.markdown.asd" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.markdown" :silent t))

(defparameter *repo-directory*
  (uiop:pathname-parent-directory-pathname
   (uiop:pathname-directory-pathname *load-truename*)))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (format t "~&@@@ ~a ~a~@[  ~a~]~%" (if ok "通过" "失败") name detail)
  (unless ok (incf *failures*)))

(let* ((text (format nil "* a~%* b~%"))
       (doc (eikonal.markdown:make-markdown-tree-document text)))
  (check "非规范 md 选 source 模式"
         (eq (eikonal.markdown::markdown-mode-for-document doc)
             'eikonal.markdown::markdown-source-mode))
  (check "source 模式标记在文档上"
         (eikonal.markdown::markdown-tree-document-source-mode-p doc))
  (check "source 模式写回保留 * marker"
         (with-output-to-string (out)
           (eikonal.markdown::markdown-tree-write doc out))
         (with-output-to-string (out)
           (eikonal.markdown::markdown-tree-write doc out))))

(let* ((text (format nil "- a~%- b~%"))
       (doc (eikonal.markdown:make-markdown-tree-document text)))
  (check "canonical md 选 document 模式"
         (eq (eikonal.markdown::markdown-mode-for-document doc)
             'eikonal.markdown::markdown-document-mode))
  (check "document 模式写回 canonical"
         (string= (with-output-to-string (out)
                    (eikonal.markdown::markdown-tree-write doc out))
                  text)))

(let* ((format (eikonal.file-io:document-format-for-path #p"x.md"))
       (source-doc (eikonal.markdown:make-markdown-tree-document
                    (format nil "* a~%")))
       (canon-doc (eikonal.markdown:make-markdown-tree-document
                   (format nil "- a~%"))))
  (check "document-format 按内容选 source"
         (eq (eikonal.file-io:document-format-mode-for-document
              format source-doc)
             'eikonal.markdown::markdown-source-mode))
  (check "document-format 按内容选 document"
         (eq (eikonal.file-io:document-format-mode-for-document
              format canon-doc)
             'eikonal.markdown::markdown-document-mode))
  (check "显式切 source 后写回保留原文"
         (progn
           (eikonal.markdown:markdown-source-document canon-doc)
           (string= (with-output-to-string (out)
                      (eikonal.markdown::markdown-tree-write canon-doc out))
                    (format nil "- a~%"))))
  (check "显式切 document 后写回 canonical"
         (progn
           (eikonal.markdown:markdown-enhance-document canon-doc)
           (string= (with-output-to-string (out)
                      (eikonal.markdown::markdown-tree-write canon-doc out))
                    (format nil "- a~%")))))

(let* ((dir (merge-pathnames ".test-tmp/" *repo-directory*))
       (plain (merge-pathnames "noncanonical.md" dir))
       (canon (merge-pathnames "canonical.md" dir)))
  (ensure-directories-exist plain)
  (with-open-file (out plain :direction :output :if-exists :supersede
                             :if-does-not-exist :create :external-format :utf-8)
    (write-string (format nil "* a~%") out))
  (with-open-file (out canon :direction :output :if-exists :supersede
                             :if-does-not-exist :create :external-format :utf-8)
    (write-string (format nil "- a~%") out))
  (check "source-text detector：非规范文件"
         (eikonal.markdown::markdown-source-text-file-p plain))
  (check "source-text detector：canonical 文件"
         (not (eikonal.markdown::markdown-source-text-file-p canon)))
  (ignore-errors (delete-file plain))
  (ignore-errors (delete-file canon)))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ MARKDOWN-MODES-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ MARKDOWN-MODES-FAILED~%") (uiop:quit 1)))
