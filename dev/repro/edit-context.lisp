;;; GT1.7 复现：编辑入口的事务上下文。
;;;
;;;   sbcl --non-interactive --load dev/repro/edit-context.lisp
;;;
;;; 验三件事：
;;;   1. `*strict-document-transactions*` 打开时，事务外调 DOCUMENT-INSERT 报
;;;      DOCUMENT-EDIT-OUTSIDE-TRANSACTION，报告带 document 类型、revision、调用点；
;;;   2. 事务里编辑照常生效、revision 推进；
;;;   3. 越界位置的 DOCUMENT-BOUNDARY-ERROR 报告带 revision。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.document" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~%" ok name))

(defun text-document (text)
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.document:make-text-run text))))
(defun pos (index offset)
  (eikonal.document:make-document-position index offset))

(let ((document (text-document "ab")))
  ;; 1. 事务外（严格模式）必须报错，且报告带上下文。
  (let ((report
          (handler-case
              (let ((eikonal.document:*strict-document-transactions* t))
                (eikonal.document:document-insert
                 document (pos 0 1)
                 (list (eikonal.document:make-text-run "x")))
                nil)
            (eikonal.document:document-edit-outside-transaction (condition)
              (princ-to-string condition)))))
    (check "事务外调用报 DOCUMENT-EDIT-OUTSIDE-TRANSACTION" (not (null report)))
    (check "报告带 document 类型" (and report (search "SIMPLE-DOCUMENT" report)))
    (check "报告带 revision" (and report (search "revision 0" report)))
    (check "报告带调用点" (and report (search "调用点" report))))

  ;; 2. 事务里编辑照常生效。
  (eikonal.document:with-document-transaction (document)
    (eikonal.document:document-insert
     document (pos 0 1)
     (list (eikonal.document:make-text-run "x"))))
  (check "事务内编辑生效"
         (equal "axb" (eikonal.document:document-plain-text document)))
  (check "revision 推进" (= 1 (eikonal.document:document-revision document))))

;; 3. 越界位置的报告带 revision。
(let* ((document (text-document "ab"))
       (report (handler-case
                   (eikonal.document:document-insert
                    document (pos 99 0)
                    (list (eikonal.document:make-text-run "x")))
                 (eikonal.document:document-boundary-error (condition)
                   (princ-to-string condition)))))
  (check "越界位置报 DOCUMENT-BOUNDARY-ERROR" (not (null report)))
  (check "越界报告带 revision" (and report (search "revision 0" report))))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ EDIT-CONTEXT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ EDIT-CONTEXT-FAILED~%") (uiop:quit 1)))
