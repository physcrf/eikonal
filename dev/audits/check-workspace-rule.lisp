;;; 审计：工作区规则 —— `~/.quicklisp/local-projects' 永远是工作区。
;;;
;;;   sbcl --non-interactive --load dev/audits/check-workspace-rule.lisp
;;;
;;; 页面开在论文目录、笔记目录还是别的地方，agent 都要能改自己在用的编辑器；
;;; 规则落在 harness.driver.config 的 `:EXTRA-ROOTS'（沙箱策略侧见 eikonal.harness
;;; 的 WRITABLE-ROOTS）。这里只验 eikonal 这一半：默认值、显式覆盖、以及工作区
;;; 已经在常驻目录里时不去重复；但工作区只是常驻根的子目录时，父目录仍要给
;;; （Quicklisp 要写 local-projects/system-index.txt，这条曾经漏掉）。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))

(defun standard-config (options)
  (eikonal.chat.harness::harness.driver.config :standard options))

(defparameter *paper-workspace* "/home/crf/Projects/gtempo/paper13/draft")

(let* ((standing (eikonal.chat.harness::standing-write-roots))
       (config (standard-config (list :workspace *paper-workspace*)))
       (extra (getf config :extra-roots))
       (subdir (standard-config
                (list :workspace "/home/crf/.quicklisp/local-projects/eikonal")))
       (same (standard-config
              (list :workspace "/home/crf/.quicklisp/local-projects")))
       (nested (standard-config
                (list :workspace "/home/crf/.quicklisp/local-projects/eikonal/code")))
       (stated (standard-config
                (list :workspace *paper-workspace*
                      :config-overrides (list :extra-roots (list "/tmp/only/this"))))))
  (check "常驻目录解析出来是绝对路径、无结尾分隔符"
         (and standing
              (every (lambda (root)
                       (and (char= #\/ (char root 0))
                            (not (char= #\/ (char root (1- (length root)))))))
                     standing))
         standing)
  (check "默认就有 ~/.quicklisp/local-projects"
         (some (lambda (root)
                 (string= root "/home/crf/.quicklisp/local-projects"))
               standing)
         standing)
  (check "默认也包含 SBCL/ASDF 的 fasl 缓存"
         (some (lambda (root)
                 (string= root "/home/crf/.cache/common-lisp"))
               standing)
         standing)
  (check "别的目录当工作区时，它进 :EXTRA-ROOTS"
         (equal standing extra)
         extra)
  (check "驱动配置的工作区没被改写"
         (string= (getf config :workspace) *paper-workspace*)
         (getf config :workspace))
  (check "工作区是常驻根的子目录：父目录仍进 :EXTRA-ROOTS"
         (equal standing (getf subdir :extra-roots))
         (getf subdir :extra-roots))
  (check "工作区就是 local-projects：不重复给它，但保留 fasl 缓存根"
         (equal (remove "/home/crf/.quicklisp/local-projects" standing
                        :test #'string=)
                (getf same :extra-roots))
         (getf same :extra-roots))
  (check "更深的工作区也仍给常驻根"
         (equal standing (getf nested :extra-roots))
         (getf nested :extra-roots))
  (check "调用方显式给了 :EXTRA-ROOTS 就按调用方的来"
         (equal (getf stated :extra-roots) '("/tmp/only/this"))
         (getf stated :extra-roots)))

(unless (report-audit :label "workspace rule")
  (uiop:quit 1))
(format t "~&@@@ WORKSPACE-RULE-OK~%")
(finish-output)
