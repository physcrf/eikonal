;;; E6 闭环演练：改动 → 一次性子进程 cold build → 装进当前 image → 回归 → 还原。
;;;
;;; 改的是 dev 里一个可丢弃的小函数；源文件在 unwind-protect 里还原，演练不改变仓库。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))

(defparameter *target*
  (merge-pathnames "../../code/gui/clim-esa/platform-self.lisp" *load-truename*))

(defparameter *original* (uiop:read-file-string *target*))
(defparameter *original-date* (file-write-date *target*)
  "还原时把 mtime 一起放回去：否则源码看起来比 fasl 新，后续审计会重编译它。")

(defun append-drill ()
  (with-open-file (out *target* :direction :output
                                :if-exists :append
                                :if-does-not-exist :error)
    (format out "~%(defun platform-self-drill () :drill-ok)~%")))

(unwind-protect
     (progn
       (append-drill)
       (let ((build (eikonal.editor.base::platform-lisp-build-system "eikonal.editor")))
         (check "改动后 cold build 成功"
                (getf build :ok)
                (getf build :output)))
       (check "改动装进当前 image"
              (progn
                (load *target*)
                (and (fboundp 'eikonal.editor.base::platform-self-drill)
                     (eq :drill-ok (eikonal.editor.base::platform-self-drill)))))
       (multiple-value-bind (out err code)
           (uiop:run-program (list "make" "check")
                             :directory (namestring (eikonal.editor.base::platform-eikonal-root))
                             :output :string :error-output :string
                             :ignore-error-status t)
         (check "回归：make check 通过" (eql 0 code)
                (format nil "exit=~a~%out=~a~%err=~a" code out err))))
  (with-open-file (out *target* :direction :output :if-exists :supersede)
    (write-string *original* out))
  ;; SB-POSIX:UTIME 收的是 epoch 秒；FILE-WRITE-DATE 是 universal time。
  (let ((epoch (- *original-date* 2208988800)))
    (sb-posix:utime *target* epoch epoch)))

(unless (report-audit :label "自举闭环")
  (uiop:quit 1))
(format t "~&@@@ SELF-HOSTING-OK~%")
(finish-output)
(uiop:quit 0)
