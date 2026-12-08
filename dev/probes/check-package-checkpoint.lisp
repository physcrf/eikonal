;;; B6：包安装/配置的回合快照与回滚。
(cl:in-package #:cl-user)
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames "eikonal-package-checkpoint/"
                                   (uiop:temporary-directory))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload (list "eikonal.editor" "eikonal.package") :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&~:[FAIL~;PASS~] ~a~@[  ~a~]~%" ok name detail))
(defun write-text (path text)
  (eikonal.file-io:call-with-atomic-output-file
   path (lambda (out) (write-string text out))))
(defun read-text (path)
  (with-open-file (in path :external-format :utf-8)
    (with-output-to-string (out)
      (let ((chunk (make-string 4096)))
        (loop for count = (read-sequence chunk in)
              while (plusp count)
              do (write-string chunk out :end count))))))

(let* ((root (merge-pathnames "fake-packages/" (uiop:temporary-directory)))
       (selected (merge-pathnames "selected.sexp" root)))
  (ensure-directories-exist selected)
  (write-text selected "(:selected (\"old\"))\n")
  (let ((eikonal.package::*package-directory* root))
    (unwind-protect
         (progn
           (eikonal.editor.platform:begin-source-checkpoint-turn)
           (eikonal.editor.platform:record-package-checkpoint :install)
           (write-text selected "(:selected (\"new\"))\n")
           (eikonal.editor.platform:end-source-checkpoint-turn)
           (eikonal.editor.platform:%revert-last-turn)
           (check "包目录恢复旧 selected"
                  (search "old" (read-text selected))))
         (let ((flag nil))
           (let ((eikonal.package::*package-change-hook*
                   (lambda (action) (setf flag action))))
             (eikonal.package::note-package-change :install))
           (check "package-change hook 可触发" (eq flag :install)))
      (ignore-errors (uiop:delete-directory-tree root :validate t)))))

(format t "~&@@@ B6-PACKAGE-CHECKPOINT checks=~d failures=~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
