;;; 审计：每个审计脚本都必须「有失败就非零退出」。
;;;
;;;   sbcl --non-interactive --load check-audit-contract.lisp
;;;
;;; CHECK-ALL 只看进程退出码。脚本自己打印「失败数 = 2」却正常退出时，整条门禁仍然
;;; 是绿的 —— `check-package-runtime` 的 API 版本断言就这样红了一阵子没人发现。
;;; 这里静态扫 dev/audits/check-*.lisp：结尾必须有显式的失败退出（UIOP:QUIT /
;;; SB-EXT:EXIT），或者把 REPORT-AUDIT 的返回值用在 UNLESS/IF/WHEN 里。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(defun script-files ()
  (append (directory (merge-pathnames "check-*.lisp" *load-truename*))
          (directory (merge-pathnames "check-*.sh" *load-truename*))))

(defun explicit-exit-p (text &key shell)
  (if shell
      (search "exit 1" text)
      (or (search "(uiop:quit" text)
          (search "(sb-ext:exit" text)
          (search "(eikonal.clim.sys:quit" text)
          ;; REPORT-AUDIT 的返回值被消费：失败时脚本自己退出。
          (search "(unless (report-audit" text))))

(loop with total = 0 with bad = '() with no-at = '() with no-assert = '()
      for path in (script-files)
      for name = (file-namestring path)
      unless (string= name "check-audit-contract.lisp")
        do (incf total)
           (let* ((text (uiop:read-file-string path))
                  (shell (search ".sh" name :from-end t)))
             (unless (or (explicit-exit-p text :shell shell)
                         (search "(when (report-audit" text)
                         (search "(if (report-audit" text))
               (push name bad))
             (unless (or (search "@@@" text)
                         (search "report-audit" text))
               (push name no-at))
             (unless (or shell
                         (search "(check " text)
                         (search "(check
" text)
                         (search "report-audit" text))
               (push name no-assert)))
      finally
         (check "审计脚本数 ≥ 80" (>= total 80) (format nil "~d" total))
         (check "每个审计脚本都有失败退出路径"
                (null bad)
                (format nil "~{~a~^, ~}" (reverse bad)))
         (check "每个审计脚本都打印 @@@ 结论"
                (null no-at)
                (format nil "~{~a~^, ~}" (reverse no-at)))
         (check "每个 Lisp 审计都有 check 调用"
                (null no-assert)
                (format nil "~{~a~^, ~}" (reverse no-assert))))

(unless (report-audit :label "审计脚本契约")
  (uiop:quit 1))
(format t "~&@@@ AUDIT-CONTRACT-OK~%")
(finish-output)
