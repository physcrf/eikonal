;;; 审计：G5 第一片——聊天里的块呈现链接（进程内 handle）。
;;;
;;;   sbcl --non-interactive --load check-present-block.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(let* ((calls 0)
       (id (eikonal.editor.base::register-presented-block
            (lambda () (incf calls))))
       (url (format nil "eikonal-block:~d" id)))
  (check "打开呈现链接执行登记的选择闭包"
         (and (eikonal.editor.base:open-link url) (= 1 calls))
         calls)
  (check "再点一次仍执行"
         (and (eikonal.editor.base:open-link url) (= 2 calls))
         calls))

(let ((message (handler-case
                   (progn (eikonal.editor.base:open-link "eikonal-block:999999") nil)
                 (error (condition) (princ-to-string condition)))))
  (check "不存在的呈现 id 不报错、返回 NIL"
         (and (null message)
              (null (eikonal.editor.base:open-link "eikonal-block:999999")))
         message))

(check "present-block 命令已定义"
       (fboundp (find-symbol "PRESENT-BLOCK" :eikonal.editor.base))
       nil)

(check "普通字符串链接仍走原路径（复制到 kill ring）"
       (eikonal.editor.base:open-link "https://example.invalid/x")
       "https")

(report-audit :label "块呈现")
(unless (eq :ok (report-audit :label "块呈现"))
  (uiop:quit 1))
(format t "~&@@@ PRESENT-BLOCK-OK~%")
(finish-output)
