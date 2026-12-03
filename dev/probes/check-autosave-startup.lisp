;;; D9 探针：启动只数快照、不读正文；损坏快照只在显式恢复时才报错。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-autosave-startup.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(let* ((root (merge-pathnames "eikonal-autosave-probe/" (uiop:temporary-directory)))
       (directory (merge-pathnames "autosave/" root)))
  (when (uiop:directory-exists-p root)
    (uiop:delete-directory-tree root :validate t))
  (setf (uiop:getenv "EIKONAL_AUTOSAVE_DIR") (namestring root))
  (ensure-directories-exist directory)
  ;; 三份「坏」快照：连文件头都不认识。启动计数不应解析它们。
  (dotimes (index 3)
    (with-open-file (out (merge-pathnames (format nil "bad-~d.autosave" index)
                                          (eikonal.editor.base::autosave-directory))
                         :direction :output :if-exists :supersede
                         :if-does-not-exist :create :external-format :utf-8)
      (write-string "not an autosave" out)))
  (unwind-protect
       (progn
         (format t "~&count=~d~%" (eikonal.editor.base::autosave-pending-count))
         (assert (= 3 (eikonal.editor.base::autosave-pending-count)))
         ;; 显式恢复仍会读正文，所以坏文件在这里报错（不是启动时）。
         (assert (handler-case
                     (progn (eikonal.editor.base::autosave-entries) nil)
                   (error () t))))
    (uiop:delete-directory-tree directory :validate t)))
(format t "~&@@@ D9-AUTOSAVE-PROBE-OK~%")
