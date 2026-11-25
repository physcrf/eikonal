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

;;; 跨进程 URL：路径编码/解码与 local: 回退。
(let ((url (eikonal.editor.base::presented-block-url
            #P"/tmp/a b#c.eikon" 3)))
  (check "持久呈现 URL 编码路径"
         (string= "eikonal-block:/tmp/a%20b%23c.eikon#3" url)
         url)
  (multiple-value-bind (kind path index)
      (eikonal.editor.base::%presented-block-url-parts url)
    (check "持久 URL 解析回路径/块下标"
           (and (eq kind :path)
                (string= "/tmp/a b#c.eikon" path)
                (eql 3 index))
           (list kind path index))))

(let ((url (eikonal.editor.base::presented-block-url #P"/tmp/x.eikon" 0)))
  (check "presented-block-url 是 eikonal-block: scheme"
         (string= "eikonal-block" (eikonal.editor.base::%link-url-scheme url))
         url))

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
