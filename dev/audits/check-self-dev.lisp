;;; 一轮式人机结对自修改的机械件审计。
;;;
;;; 不碰模型：`--dry-run` 不启动 sbcl 回合，只验 dev/self-dev.sh 的一轮、门禁、
;;; 失败留档/回滚、脏树与参数。没有「代/自动回代」——通过后的改动必须留在工作树里
;;; 等人 review。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(defparameter *script* (merge-pathnames "../self-dev.sh" *load-truename*))
(defparameter *root* (merge-pathnames "self-dev-audit/" (uiop:temporary-directory)))
(defparameter *repo* (merge-pathnames "repo/" *root*))
(defparameter *state* (merge-pathnames "state/" *root*))
(defparameter *prompt* (merge-pathnames "prompt.md" *root*))

(defun run (command &key directory)
  "跑一条命令，返回 (values 输出 退出码)；stdout 与 stderr 接在一起。"
  (multiple-value-bind (out error code)
      (uiop:run-program command
                        :directory (and directory (namestring directory))
                        :output :string
                        :error-output :string
                        :ignore-error-status t)
    (values (concatenate 'string (or out "") (or error "")) code)))

(defun run-script (&rest args)
  (run (cons (namestring *script*) args)))

(defun git (&rest args)
  (run (cons "git" (append (list "-C" (namestring *repo*)) args))))

(defun git-line (&rest args)
  (multiple-value-bind (out code) (apply #'git args)
    (and (zerop code)
         (string-trim '(#\Space #\Tab #\Newline #\Return) out))))

(defun read-text (path)
  (when (and path (probe-file path)) (uiop:read-file-string path)))

(defun reset-repo ()
  (run (list "git" "-C" (namestring *repo*) "reset" "--hard" "HEAD"))
  (run (list "git" "-C" (namestring *repo*) "clean" "-fd")))

(defun failed-refs ()
  (git-line "for-each-ref" "--format=%(refname)" "refs/self-dev/failed"))

;;; ---------------------------------------------------------------------------
;;; 一次性仓库
;;; ---------------------------------------------------------------------------

(ignore-errors (uiop:delete-directory-tree *root* :validate t))
(ensure-directories-exist *repo*)
(ensure-directories-exist *state*)
(with-open-file (out *prompt* :direction :output :if-exists :supersede
                            :if-does-not-exist :create)
  (write-string "（审计用；dry-run 不会真跑这一轮）" out))
(with-open-file (out (merge-pathnames "a.txt" *repo*) :direction :output
                                               :if-exists :supersede
                                               :if-does-not-exist :create)
  (write-string "hi" out)
  (terpri out))

(check "工作仓库初始化"
       (zerop (nth-value 1 (run (list "git" "init" "-q") :directory *repo*))))
(check "add 成功"
       (zerop (nth-value 1
                        (run (list "git" "-c" "user.email=audit@example.invalid"
                                   "-c" "user.name=audit" "add" "-A")
                             :directory *repo*))))
(check "初始提交落盘"
       (zerop (nth-value 1
                        (run (list "git" "-c" "user.email=audit@example.invalid"
                                   "-c" "user.name=audit" "commit" "-qm" "base")
                             :directory *repo*))))

(defparameter *base* (git-line "rev-parse" "HEAD"))

;;; ---------------------------------------------------------------------------
;;; 1. 门禁通过：只留候选，不自动提交
;;; ---------------------------------------------------------------------------

(multiple-value-bind (out code)
    (run-script "--prompt" (namestring *prompt*)
                "--workspace" (namestring *repo*)
                "--state" (namestring *state*)
                "--gate" "echo x >> a.txt" "--dry-run")
  (check "通过的一轮退出 0" (zerop code) out)
  (check "通过后 HEAD 不动" (string= *base* (git-line "rev-parse" "HEAD")))
  (check "通过后改动留在工作树"
         (let ((text (read-text (merge-pathnames "a.txt" *repo*))))
           (and text (search "x" text)))
         (read-text (merge-pathnames "a.txt" *repo*)))
  (check "不写 generations.log"
         (not (probe-file (merge-pathnames "generations.log" *state*)))))

(reset-repo)
(check "重置回基线" (string= *base* (git-line "rev-parse" "HEAD")))

;;; ---------------------------------------------------------------------------
;;; 2. 门禁失败：尝试留档，工作树回到基线，留下 last-rollback
;;; ---------------------------------------------------------------------------

(multiple-value-bind (out code)
    (run-script "--prompt" (namestring *prompt*)
                "--workspace" (namestring *repo*)
                "--state" (namestring *state*)
                "--gate" "sh -c 'echo junk >> a.txt; false'" "--dry-run")
  (check "门禁失败退出非 0" (not (zerop code)) out)
  (check "失败后 HEAD 不动" (string= *base* (git-line "rev-parse" "HEAD")))
  (check "失败改动被还原"
         (string= "hi
" (read-text (merge-pathnames "a.txt" *repo*)))
         (read-text (merge-pathnames "a.txt" *repo*)))
  (check "失败尝试留在旁支 ref"
         (let ((refs (failed-refs)))
           (and refs (search "refs/self-dev/failed/" refs)))
         (failed-refs))
  (check "留下 last-rollback"
         (string= *base*
                  (string-trim '(#\Space #\Tab #\Newline #\Return)
                               (read-text (merge-pathnames "last-rollback" *state*))))))

;;; ---------------------------------------------------------------------------
;;; 3. 脏树与参数
;;; ---------------------------------------------------------------------------

(with-open-file (out (merge-pathnames "untracked.txt" *repo*) :direction :output
                                                          :if-exists :supersede
                                                          :if-does-not-exist :create)
  (write-string "x" out))

(multiple-value-bind (out code)
    (run-script "--prompt" (namestring *prompt*)
                "--workspace" (namestring *repo*)
                "--state" (namestring *state*)
                "--gate" "true" "--dry-run")
  (check "脏树被拒（退出 2）" (= code 2) out)
  (check "脏树的提示" (and out (search "工作树不干净" out))))

(ignore-errors (delete-file (merge-pathnames "untracked.txt" *repo*)))

(multiple-value-bind (out code)
    (run-script "--workspace" (namestring *repo*) "--state" (namestring *state*)
                "--gate" "true" "--dry-run")
  (declare (ignore out))
  (check "缺 --prompt 被拒（退出 2）" (= code 2)))

(multiple-value-bind (out code)
    (run-script "--prompt" (namestring *prompt*)
                "--workspace" (namestring *repo*)
                "--state" (namestring *state*)
                "--gate" "" "--dry-run")
  (check "空 gate 跳过门禁，退出 0" (zerop code) out))

(ignore-errors (uiop:delete-directory-tree *root* :validate t))

(unless (report-audit :label "自修改轮次")
  (sb-ext:exit :code 1))
(format t "~&@@@ SELF-DEV-OK~%")
(finish-output)
(sb-ext:exit :code 0)
