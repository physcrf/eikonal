;;; 审计：审计脚本的静态契约，以及几份清单的一致性。
;;;
;;;   sbcl --non-interactive --load check-audit-contract.lisp
;;;
;;; 第一段静态扫 dev/audits/check-*.lisp / .sh：
;;;
;;;   * CHECK-ALL 只看进程退出码。脚本自己打印「失败数 = 2」却正常退出时，整条门禁
;;;     仍然是绿的 —— `check-package-runtime` 的 API 版本断言就这样红了一阵子没人
;;;     发现。所以每个脚本结尾必须有显式的失败退出（UIOP:QUIT / SB-EXT:EXIT），或者
;;;     把 REPORT-AUDIT 的返回值用在 UNLESS/IF/WHEN 里。
;;;
;;; 第二段查清单：**门禁是唯一注册表**（`dev/check-all.sh` 的 run_audit 行）。其余
;;; 几份清单都是它的视图，任何一份漂了都红：
;;;
;;;   * `dev/audits/README.md` 的索引必须覆盖每个门禁审计；
;;;   * `dev/audits/groups.sexp` 的成员必须是门禁审计，且文件真的存在；
;;;   * `dev/audits/manifest.sexp` 的 `:paths` 只能映射门禁里的审计（没映射的审计
;;;     自动算「未映射」，`--changed` 会回落 `--full`，不再维护一份 :unmapped 名单）。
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

;;; --- 清单一致性：门禁是注册表，README / groups / manifest 是视图 -----------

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

(defun readme-audit-names ()
  "README 索引表里的审计名（去掉 `check-` 前缀与 .lisp / .sh 后缀）。"
  (with-open-file (stream (merge-pathnames "README.md" *load-truename*))
    (loop for line = (read-line stream nil nil)
          while line
          when (and (>= (length line) 4)
                    (string= line "| `" :end1 3))
            collect (let* ((raw (subseq line 3 (position #\` line :start 3)))
                           (dot (position #\. raw :from-end t))
                           (name (if (and dot
                                          (member (subseq raw dot)
                                                  '(".lisp" ".sh")
                                                  :test #'string=))
                                     (subseq raw 0 dot)
                                     raw)))
                      (if (and (>= (length name) 6)
                               (string= name "check-" :end1 6))
                          (subseq name 6)
                          name)))))

(defun read-groups ()
  (with-open-file (stream (merge-pathnames "groups.sexp" *load-truename*))
    (read stream)))

(defun group-files (groups)
  (loop for group in (getf groups :groups)
        append (getf group :audits)))

(defun audit-name-from-file (file)
  (let ((base (pathname-name file)))
    (if (and (>= (length base) 6)
             (string= base "check-" :end1 6))
        (subseq base 6)
        base)))

(let* ((gate (remove-duplicates (gate-audit-names) :test #'string=))
       (manifest (ignore-errors (read-manifest)))
       (format-ok (and manifest (eql 1 (getf manifest :format))))
       (entries (when manifest (getf manifest :audits)))
       (mapped (mapcar (lambda (entry)
                         (string-downcase (symbol-name (getf entry :name))))
                       entries))
       (extra (set-difference mapped gate :test #'string=))
       (readme (remove-duplicates (readme-audit-names) :test #'string=))
       (scripts (remove-duplicates
                 (mapcar (lambda (path)
                           (audit-name-from-file (file-namestring path)))
                         (script-files))
                 :test #'string=))
       (missing-readme (set-difference gate readme :test #'string=))
       (stale-readme (set-difference readme scripts :test #'string=))
       (groups (ignore-errors (read-groups)))
       (files (and groups (group-files groups)))
       (unknown-group (set-difference (mapcar #'audit-name-from-file files)
                                      gate :test #'string=))
       (missing-files (remove-if (lambda (file)
                                   (probe-file (merge-pathnames
                                                file *load-truename*)))
                                 files)))
  (check "manifest.sexp 存在且 :format = 1" (and manifest format-ok))
  (check "manifest 的映射都在门禁里" (null extra)
         (format nil "~{~a~^, ~}" extra))
  (check "manifest 映射了 ≥ 10 个承重审计" (>= (length mapped) 10)
         (format nil "~d" (length mapped)))
  (check "每个映射条目都有 :paths"
         (every (lambda (entry) (getf entry :paths)) entries))
  (check "README 索引覆盖每个门禁审计" (null missing-readme)
         (format nil "~{~a~^, ~}" missing-readme))
  (check "README 没有指向已删除脚本的行" (null stale-readme)
         (format nil "~{~a~^, ~}" stale-readme))
  (check "groups.sexp 的成员都在门禁里" (null unknown-group)
         (format nil "~{~a~^, ~}" unknown-group))
  (check "groups.sexp 的成员文件都存在" (null missing-files)
         (format nil "~{~a~^, ~}" missing-files)))

(unless (report-audit :label "审计脚本契约")
  (uiop:quit 1))
(format t "~&@@@ AUDIT-CONTRACT-OK~%")
(finish-output)
