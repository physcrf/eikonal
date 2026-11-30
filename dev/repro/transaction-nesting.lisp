;;; GT1.7 复现：事务嵌套与跨 document。
;;;
;;;   sbcl --non-interactive --load dev/repro/transaction-nesting.lisp
;;;
;;; 验三件事：
;;;   1. 跨 document 嵌套开事务报 DOCUMENT-TRANSACTION-ERROR，报告带事务栈深度；
;;;   2. `CALL-WITH-DOCUMENT-TRANSACTION-SUSPENDED` 能让派生/另一个 document 的编辑
;;;      在外层事务里安全跑完；
;;;   3. 同一 document 的嵌套事务并联，栈深 = 2。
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

(defun insert! (document text)
  (eikonal.document:document-insert
   document (eikonal.document:document-end-position document)
   (list (eikonal.document:make-text-run text))))

(let ((a (text-document "a"))
      (b (text-document "b")))
  ;; 1. 跨 document 嵌套：报错，带栈深。
  (let ((report
          (handler-case
              (eikonal.document:with-document-transaction (a)
                (eikonal.document:with-document-transaction (b)
                  (insert! b "x")))
            (eikonal.document:document-transaction-error (condition)
              (princ-to-string condition)))))
    (check "跨 document 嵌套报 DOCUMENT-TRANSACTION-ERROR" (not (null report)))
    (check "报告带事务栈深度" (and report (search "栈深 1" report)))
    (check "跨 document 失败后 a 仍是原样"
           (equal "a" (eikonal.document:document-plain-text a)))
    (check "跨 document 失败后 b 仍是原样"
           (equal "b" (eikonal.document:document-plain-text b))))

  ;; 2. suspended 让另一个 document 的编辑安全跑完。
  (eikonal.document:with-document-transaction (a)
    (eikonal.document:call-with-document-transaction-suspended
        (lambda ()
          (eikonal.document:with-document-transaction (b)
            (insert! b "x")))))
  (check "suspended 后 a 的编辑" (equal "a" (eikonal.document:document-plain-text a)))
  (check "suspended 后 b 的编辑" (equal "bx" (eikonal.document:document-plain-text b)))

  ;; 3. 同一 document 的嵌套并联，栈深 2。
  (eikonal.document:with-document-transaction (a)
    (check "外层事务栈深 1"
           (= 1 (eikonal.document:document-transaction-depth)))
    (eikonal.document:with-document-transaction (a)
      (check "内层事务栈深 2"
             (= 2 (eikonal.document:document-transaction-depth)))
      (insert! a "1")))
  (check "嵌套编辑合成一次 revision"
         (= (eikonal.document:document-revision a) 1))
  (check "嵌套编辑正文" (equal "a1" (eikonal.document:document-plain-text a))))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ TRANSACTION-NESTING-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ TRANSACTION-NESTING-FAILED~%") (uiop:quit 1)))
