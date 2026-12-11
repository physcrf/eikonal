;;; check-repair-bash-gate.lisp --- EM3 S3: REPAIR mode rejects read-only bash.
;;;
;;;   sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-repair-bash-gate.lisp
;;;
;;; S5 对照里 eikonal 的前 60 次调用有大量 `cat`/`sed`/`grep`/`ls` 巡检；S3 在
;;; `:repair` 的 tools/pre-execute 上把「第一段是只读巡检命令」的 bash 拒掉，并提示
;;; 换 read/grep/editor。这个探针只测分类器，不建窗口、不连模型：
;;;   - git / make / sbcl 探针 / 进程控制 / `cd` 前缀 / 管道过滤 放行；
;;;   - cat/ls/sed/head/tail/grep/find/wc 以及 `cd … && cat …`、`;` 串联 拒绝；
;;;   - 空命令放行（参数读不到时不硬卡）。
;;;
;;; 手动探针，不进 `make test`。
(cl:in-package #:cl-user)

(setf (uiop:getenv "EIKONAL_RUN") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun allowed-p (command)
  (eikonal.chat.harness::%repair-bash-command-allowed-p command))

(defun denied-p (command)
  (multiple-value-bind (allowed reason) (allowed-p command)
    (and (not allowed) reason)))

(dolist (command '("git status --porcelain"
                   "git -C /repo log --oneline -3"
                   "git diff HEAD^ -- code/x.lisp"
                   "make test"
                   "make test-fast"
                   "sbcl --non-interactive --load dev/probes/check-util.lisp"
                   "SDL_VIDEODRIVER=offscreen timeout 300 sbcl --non-interactive --disable-debugger --load dev/probes/x.lisp"
                   "cd /repo && sbcl --non-interactive --load x.lisp"
                   "cd /repo && git status"
                   "sbcl --non-interactive --load x.lisp 2>&1 | grep @@@"
                   "pkill -f sbcl"
                   "bash dev/agent-lock.sh status"
                   "echo hi"
                   ""))
  (check (format nil "放行：~s" command)
         (multiple-value-bind (allowed reason) (allowed-p command)
           (and allowed (null reason))))
  )

(dolist (command '("cat code/x.lisp"
                   "ls -la code/"
                   "grep -n foo code/x.lisp"
                   "sed -n '1,20p' code/x.lisp"
                   "head -40 driver.log"
                   "tail -20 driver.log"
                   "find . -name '*.lisp'"
                   "wc -l code/x.lisp"
                   "cd /repo && cat code/x.lisp"
                   "git status; cat code/x.lisp"
                   "git status && sed -n 1p code/x.lisp"
                   "timeout 5 grep foo code/x.lisp"
                   "env FOO=1 head -3 code/x.lisp"
                   "grep foo *.lisp | head -3"
                   "awk '{print $1}' code/x.lisp"))
  (check (format nil "拒绝：~s" command)
         (let ((reason (denied-p command)))
           (and reason (search "REPAIR_BASH_INSPECTION" reason) t))
         (denied-p command)))

(format t "~&@@@ REPAIR-BASH-GATE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
