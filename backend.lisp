;;;; 后端协议与登记表。
;;;;
;;;; 一个后端只回答两件事：把一页写到文件、把一个文档（多页/单文件）写到目录。
;;;; 页面模型与排版在上游共用，后端不重新排版外观。
(cl:in-package #:eikonal.export)

(defclass export-backend ()
  ((name :initarg :name :reader export-backend-name))
  (:documentation "文件格式后端；NAME 是 :PNG / :SVG / :LATEX 这样的关键字。"))

(defgeneric backend-page (backend page pathname &key &allow-other-keys)
  (:documentation "把一页写成 PATHNAME；返回写出的 pathname。"))

(defgeneric backend-document (backend pages directory
                              &key document basename &allow-other-keys)
  (:documentation
   "把 PAGES（已选中的页）写进 DIRECTORY；默认每页一个文件。

单文件格式（LaTeX）特化这个方法，自己决定文件名。返回写出的 pathname 列表。")
  (:method ((backend export-backend) pages directory
            &key document basename &allow-other-keys)
    (declare (ignore document))
    (let* ((extension (string-downcase (symbol-name (export-backend-name backend))))
           (total (length pages))
           (pathnames '()))
      (dolist (page pages (nreverse pathnames))
        (let ((pathname (export-page-filename directory basename
                                              (page-index page) extension total)))
          (push (backend-page backend page pathname) pathnames))))))

(defun register-export-backend (backend)
  "登记 BACKEND；同名后端替换旧的。返回 BACKEND。"
  (setf (gethash (export-backend-name backend) *export-backends*) backend)
  backend)

(defun find-export-backend (format &key (errorp t))
  "按 FORMAT 找后端；没有且 ERRORP 时发 EXPORT-UNSUPPORTED-FORMAT。"
  (let* ((format (normalize-export-format format))
         (backend (gethash format *export-backends*)))
    (cond (backend backend)
          (errorp (error 'export-unsupported-format :format format))
          (t nil))))

(defun render-page-to-file (backend page pathname &rest options)
  (apply #'backend-page backend page pathname options))

(defun export-page-filename (directory basename index extension total)
  "`<directory>/<basename>-<page>.<extension>`；页码补零到总页数的宽度。"
  (let* ((basename (or basename "page"))
         (width (max 1 (length (princ-to-string (max 1 total)))))
         (padded (format nil "~v,'0d" width index))
         (name (format nil "~a-~a.~a" basename padded extension))
         (pathname (merge-pathnames name (uiop:ensure-directory-pathname directory))))
    (ensure-directories-exist pathname)
    pathname))
