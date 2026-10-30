;;; 审计：最小 Info 阅读器（A2）。
;;;
;;;   sbcl --non-interactive --load check-info.lisp
;;;
;;; 用临时目录里的假 .info 文件验「找得到、读得了、列得出」；不碰系统 Info。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defun make-fixture (directory name body)
  (let ((path (merge-pathnames (format nil "~a.info" name) directory)))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :if-does-not-exist :create :external-format :utf-8)
      (write-string body out))
    path))

(let* ((directory (uiop:ensure-directory-pathname
                   (format nil "/tmp/eikonal-info-audit-~a/" (get-universal-time))))
       (eikonal.editor.base::*info-directory-list* (list directory)))
  (ensure-directories-exist (merge-pathnames "x" directory))
  (unwind-protect
       (progn
         (make-fixture directory "alpha"
                       (format nil "File: alpha.info, Node: Top~%~%Alpha body.~%"))
         (make-fixture directory "beta"
                       (format nil "File: beta.info, Node: Top~%~%Beta body.~%"))
         (let ((files (eikonal.editor.base::info-manual-files)))
           (check "扫到两本手册" (= 2 (length files))
                  (format nil "~s" (mapcar #'car files)))
           (check "按名字排序" (equal (mapcar #'car files) '("alpha" "beta")))
           (let ((text (eikonal.editor.base::info-listing-text files)))
             (check "目录文本列出名字"
                    (and (search "alpha" text) (search "beta" text)))))
         (let ((text (eikonal.editor.base::info-file-text
                      (cdr (assoc "alpha" (eikonal.editor.base::info-manual-files)
                                  :test #'string=)))))
           (check "正文读得出来" (search "Alpha body." text) (format nil "~s" text)))
         (check "com-info 已定义（C-h i 的命令）"
                (fboundp 'eikonal.editor.base::com-info)))
    (ignore-errors (uiop:delete-directory-tree directory :validate t))))

(unless (report-audit :label "Info 阅读器检查") (uiop:quit 1))
(format t "~&@@@ INFO-OK~%")
(finish-output)
