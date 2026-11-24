;;; DI1：document 不变量与 5 秒 fuzz（不是门禁）。
;;;
;;;   sbcl --non-interactive --load check-document-invariants.lisp
;;;
;;; 10k 随机 insert/delete/replace/undo/redo/annotation，每一步都查结构/position/
;;; annotation/revision；再验证严格模式下 session-edit 会跑行索引检查。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

;;; 1. 10000 步 fuzz（默认 text-document，含文本内部 gap）。
(let ((result (eikonal.document:run-document-fuzz
               :operations 10000 :seconds nil
               :check (lambda (document)
                        (eikonal.base:check-document-line-index document)))))
  (check "10k 步 random 操作全部通过不变量"
         (>= (getf result :operations) 10000)
         (format nil "~s" result))
  (check "fuzz 后 revision 单调且非负"
         (not (minusp (getf result :revision)))
         (format nil "~s" result)))

;;; 2. 结构检查能抓到坏 annotation（反向 span）。
(let* ((document (eikonal.document:make-text-document "abc"))
       (p1 (eikonal.document:make-document-position 0 0))
       (p2 (eikonal.document:make-document-position 0 2))
       (bad (eikonal.document:make-annotation p2 p1 '(:bad t))))
  (setf (eikonal.document:document-annotations document) (list bad))
  (check "坏 annotation 被 check-document-invariants 拒绝"
         (handler-case
             (progn (eikonal.document:check-document-invariants document) nil)
           (eikonal.document:document-invariant-error (condition)
             (search "annotation" (princ-to-string condition))))))

;;; 3. 行索引：text-document 的行数/行文本与 plain text 一致。
(let ((document (eikonal.base:make-text-document-from-string
                 (format nil "one~%two~%~%four"))))
  (check "text-document 行索引检查通过"
         (eikonal.base:check-document-line-index document))
  (check "行数是 newline+1"
         (= (eikonal.base:text-document-line-count document) 4)))

;;; 4. 严格模式：session-edit 后自动跑结构 + 行索引检查。
(let* ((buffer (eikonal.base:make-text-buffer-from-string "abc"))
       (session (eikonal.base:make-document-session buffer :backend :buffer)))
  (let ((eikonal.document:*eikonal-strict* t))
    (check "严格模式下 session-edit 成功且不变量通过"
           (eikonal.base:session-edit
            session :insert-text
            :range (eikonal.document:make-document-range
                    (eikonal.document:make-document-position 0 0)
                    (eikonal.document:make-document-position 0 0))
            :nodes (list (eikonal.document:make-text-run "X"))))
    (check "严格模式编辑后正文正确"
           (string= "Xabc" (eikonal.base:buffer-text buffer)))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
