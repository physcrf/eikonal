;;; 目录归档冒烟：从 dev/build-package-archive.sh 生成的 archive 安装每个包。
(cl:in-package #:cl-user)
(load (merge-pathnames "bootstrap.lisp"
                       (uiop:pathname-directory-pathname *load-truename*)))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.package"))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(let* ((archive (uiop:getenv "EIKONAL_ARCHIVE"))
       (root (merge-pathnames "dist/package-test/"
                              (uiop:pathname-parent-directory-pathname
                               (uiop:pathname-directory-pathname *load-truename*))))
       (eikonal.package:*package-directory* root)
       (eikonal.package:*package-archives*
         (list (eikonal.package:make-package-archive
                "workspace-archive"
                :locations (list (uiop:ensure-directory-pathname archive))
                :priority 100))))
  (ensure-directories-exist root)
  (eikonal.package:package-initialize :force t)
  (eikonal.package:package-refresh-contents)
  (dolist (name '("markdown" "math" "image" "eikon" "latex" "ebib" "pdf"))
    (handler-case
        (progn
          (eikonal.package:package-install name)
          (check (format nil "归档安装 ~a" name)
                 (eikonal.package:package-installed-p name)))
      (error (condition)
        (check (format nil "归档安装 ~a" name) nil (princ-to-string condition)))))
  (format t "~&@@@ 检查 ~d 项，失败 ~d 项~%" *checks* *failures*)
  (format t "~&@@@ ~:[PACKAGE-ARCHIVE-FAILED~;PACKAGE-ARCHIVE-OK~]~%" (zerop *failures*))
  (finish-output)
  (ignore-errors (uiop:delete-directory-tree root :validate t))
  (uiop:quit (if (zerop *failures*) 0 1)))
