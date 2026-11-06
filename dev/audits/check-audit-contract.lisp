;;; 审计：每个审计脚本都必须「有失败就非零退出」，且每个门禁审计都在
;;; `manifest.sexp` 里有一个位置（映射了路径，或显式列在 :unmapped）。
;;;
;;;   sbcl --non-interactive --load check-audit-contract.lisp
;;;
;;; CHECK-ALL 只看进程退出码。脚本自己打印「失败数 = 2」却正常退出时，整条门禁仍然
;;; 是绿的 —— `check-package-runtime` 的 API 版本断言就这样红了一阵子没人发现。
;;; 这里静态扫 dev/audits/check-*.lisp：结尾必须有显式的失败退出（UIOP:QUIT /
;;; SB-EXT:EXIT），或者把 REPORT-AUDIT 的返回值用在 UNLESS/IF/WHEN 里。
;;;
;;; 第二段查 `dev/audits/manifest.sexp`：`--changed` 的审计选择靠它，漏登记会让
;;; 改一处代码悄悄少跑审计，所以新增审计必须显式进 :audits 或 :unmapped。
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

;;; --- manifest 覆盖：--changed 的选择表不能漏掉门禁里的审计 ---------------

(defun gate-audit-names ()
  "从 check-all.sh 的 `run_audit <name> ...` 行取审计名（与 bash 的 grep 同源）。"
  (with-open-file (stream (merge-pathnames "../check-all.sh" *load-truename*))
    (loop for line = (read-line stream nil nil)
          while line
          for trimmed = (string-left-trim '(#\Space #\Tab) line)
          when (and (> (length trimmed) 10)
                    (string= "run_audit " trimmed :end2 10))
            collect (subseq trimmed 10 (position #\Space trimmed :start 10)))))

(defun read-manifest ()
  (with-open-file (stream (merge-pathnames "manifest.sexp" *load-truename*))
    (read stream)))

(let* ((gate (remove-duplicates (gate-audit-names) :test #'string=))
       (manifest (ignore-errors (read-manifest)))
       (format-ok (and manifest (eql 1 (getf manifest :format))))
       (entries (when manifest (getf manifest :audits)))
       (mapped (mapcar (lambda (entry)
                         (string-downcase (symbol-name (getf entry :name))))
                       entries))
       (unmapped (mapcar (lambda (name) (string-downcase (symbol-name name)))
                         (getf manifest :unmapped)))
       (known (append mapped unmapped))
       (missing (set-difference gate known :test #'string=))
       (extra (set-difference known gate :test #'string=)))
  (check "manifest.sexp 存在且 :format = 1" (and manifest format-ok))
  (check "manifest 覆盖每个门禁审计" (null missing)
         (format nil "~{~a~^, ~}" missing))
  (check "manifest 没有门禁里已不存在的审计" (null extra)
         (format nil "~{~a~^, ~}" extra))
  (check "manifest 映射了 ≥ 10 个承重审计" (>= (length mapped) 10)
         (format nil "~d" (length mapped)))
  (check "每个映射条目都有 :paths"
         (every (lambda (entry) (getf entry :paths)) entries)))

(unless (report-audit :label "审计脚本契约")
  (uiop:quit 1))
(format t "~&@@@ AUDIT-CONTRACT-OK~%")
(finish-output)
