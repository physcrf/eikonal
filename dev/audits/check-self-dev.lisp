;;; 自修改循环的机械件审计：代、门禁失败回滚、失败尝试留档、列代/回代、脏树与参数。
;;;
;;; 不碰模型：`--dry-run` 不启动 sbcl 回合，只验 dev/self-dev.sh 的循环、提交、回滚与
;;; 记代。被验的是「自修改循环自己」这条链：它坏了，自举就只是「让模型改文件」，没有
;;; 可以退回的代。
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
  "跑 dev/self-dev.sh；返回 (values 输出 退出码)。"
  (run (cons (namestring *script*) args)))

(defun git (&rest args)
  (run (cons "git" (append (list "-C" (namestring *repo*)) args))))

(defun git-line (&rest args)
  "跑一条 git 命令，输出去掉首尾空白；失败给 NIL。"
  (multiple-value-bind (out code) (apply #'git args)
    (and (zerop code) (string-trim '(#\Space #\Tab #\Newline #\Return) out))))

(defun read-text (path)
  (when (and path (probe-file path)) (uiop:read-file-string path)))

(defun generations ()
  "generations.log 的每一行按制表符拆开。"
  (let ((text (read-text (merge-pathnames "generations.log" *state*))))
    (when text
      (loop for line in (uiop:split-string text :separator '(#\Newline))
            when (plusp (length line))
              collect (uiop:split-string line :separator '(#\Tab))))))

(defun field (row n) (nth (1- n) row))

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
       (zerop (nth-value 1 (run (list "git" "-c" "user.email=audit@example.invalid"
                                      "-c" "user.name=audit" "add" "-A")
                                :directory *repo*))))
(check "初始提交落盘"
       (zerop (nth-value 1 (run (list "git" "-c" "user.email=audit@example.invalid"
                                      "-c" "user.name=audit" "commit" "-qm" "base")
                                :directory *repo*))))

;;; ---------------------------------------------------------------------------
;;; 1. 两轮通过：每轮提交成一代，基线逐轮前移
;;; ---------------------------------------------------------------------------

(multiple-value-bind (out code)
    (run-script "--prompt" (namestring *prompt*)
                "--workspace" (namestring *repo*)
                "--state" (namestring *state*)
                "--gate" "echo x >> a.txt" "--iterations" "2" "--commit" "--dry-run")
  (check "两轮 dry-run 退出 0" (zerop code) (and (not (zerop code)) out))
  (check "每轮各提交一次（base + 2）"
         (string= "3" (git-line "rev-list" "--count" "HEAD"))
         (git-line "rev-list" "--count" "HEAD"))
  (check "a.txt 有两轮追加"
         (string= "hi
x
x
" (read-text (merge-pathnames "a.txt" *repo*)))
         (format nil "~s" (read-text (merge-pathnames "a.txt" *repo*))))
  (check "记了两代，都是通过"
         (let ((rows (generations)))
           (and rows
                (= 2 (length rows))
                (every (lambda (row) (string= "通过" (field row 3))) rows)))
         (generations)))

;;; ---------------------------------------------------------------------------
;;; 2. 门禁失败：尝试提交到旁支 ref 留档，工作树回到本轮基线
;;; ---------------------------------------------------------------------------

(defparameter *head-before* (git-line "rev-parse" "HEAD"))

(multiple-value-bind (out code)
    (run-script "--prompt" (namestring *prompt*)
                "--workspace" (namestring *repo*)
                "--state" (namestring *state*)
                "--gate" "sh -c 'echo junk >> a.txt; false'" "--dry-run")
  (check "门禁失败退出非 0" (not (zerop code)) out)
  (check "失败后 HEAD 不动"
         (string= *head-before* (git-line "rev-parse" "HEAD"))
         (git-line "rev-parse" "HEAD"))
  (check "失败改动被还原"
         (string= "hi
x
x
" (read-text (merge-pathnames "a.txt" *repo*)))
         (read-text (merge-pathnames "a.txt" *repo*)))
  (check "失败尝试留在旁支 ref"
         (let ((sha (git-line "rev-parse" "refs/self-dev/failed/1")))
           (and sha
                (string= "hi
x
x
junk" (git-line "show" (format nil "~a:a.txt" sha))))))
  (check "记了一代失败，带尝试哈希"
         (let ((rows (generations)))
           (and (= 3 (length rows))
                (string= "失败" (field (car (last rows)) 3))
                (not (string= "-" (field (car (last rows)) 6))))))
  (check "留下 last-rollback"
         (string= *head-before*
                  (string-trim '(#\Space #\Tab #\Newline #\Return)
                               (read-text (merge-pathnames "last-rollback" *state*))))))

;;; ---------------------------------------------------------------------------
;;; 3. 列代 / 回代
;;; ---------------------------------------------------------------------------

(multiple-value-bind (out code)
    (run-script "--state" (namestring *state*) "--list-generations")
  (check "列代退出 0" (zerop code))
  (check "列代有三行记录"
         (and out
              (let ((lines (remove "" (uiop:split-string
                                       out :separator '(#\Newline)) :test #'string=)))
                (>= (length lines) 4)))))

(let* ((first (first (generations)))
       (first-commit (field first 4)))
  (multiple-value-bind (out code)
      (run-script "--workspace" (namestring *repo*) "--state" (namestring *state*)
                  "--rollback-to" "1")
    (check "回代退出 0" (zerop code) out)
    (check "回代后 HEAD 是第 1 代的提交"
           (string= first-commit (git-line "rev-parse" "HEAD"))
           (format nil "~a vs ~a" first-commit (git-line "rev-parse" "HEAD")))
    (check "回代后 a.txt 只剩第 1 轮那次追加"
           (string= "hi
x
" (read-text (merge-pathnames "a.txt" *repo*)))
           (read-text (merge-pathnames "a.txt" *repo*)))))

;;; ---------------------------------------------------------------------------
;;; 4. 脏树与参数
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

;;; ---------------------------------------------------------------------------
;;; 5. 默认不提交：通过也只记「通过（未提交）」，等 review
;;; ---------------------------------------------------------------------------

(defparameter *head-nocommit* (git-line "rev-parse" "HEAD"))

(multiple-value-bind (out code)
    (run-script "--prompt" (namestring *prompt*)
                "--workspace" (namestring *repo*)
                "--state" (namestring *state*)
                "--gate" "echo y >> a.txt" "--dry-run")
  (check "默认不提交：退出 0" (zerop code) out)
  (check "默认不提交：HEAD 不动"
         (string= *head-nocommit* (git-line "rev-parse" "HEAD"))
         (git-line "rev-parse" "HEAD"))
  (check "默认不提交：改动留在工作树"
         (let ((text (read-text (merge-pathnames "a.txt" *repo*))))
           (and text (search "y" text)))
         (read-text (merge-pathnames "a.txt" *repo*)))
  (check "默认不提交：代记录写「ok（未提交）」"
         (let ((row (car (last (generations)))))
           (and row (search "未提交" (field row 3))))
         (generations)))

(multiple-value-bind (out code)
    (run-script "--prompt" (namestring *prompt*)
                "--workspace" (namestring *repo*)
                "--state" (namestring *state*)
                "--gate" "true" "--iterations" "2" "--dry-run")
  (declare (ignore out))
  (check "不提交模式下多轮被拒（退出 2）" (= code 2)))

(ignore-errors (uiop:delete-directory-tree *root* :validate t))

(unless (report-audit :label "自修改循环")
  (uiop:quit 1))
(format t "~&@@@ SELF-DEV-OK~%")
(finish-output)
(uiop:quit 0)
