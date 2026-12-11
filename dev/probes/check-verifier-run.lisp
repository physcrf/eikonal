;;; check-verifier-run.lisp --- VR1: the verifier can read git and run parent probes.
;;;
;;;   sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-verifier-run.lisp
;;;
;;;   VERIFIER_RUN_SKIP_WORKTREES=1 ...   # quick run: S1 only
;;;
;;; The verifier child was strictly read-only but had no git and no way to run a
;;; probe on the parent commit, so the most important evidence line ("parent
;;; red") was always CANNOT_CHECK.  This probe checks the two capabilities that
;;; changed that:
;;;   S1  lisp-inspect {op:"git"} (show/log/diff/rev-parse/status/ls-tree),
;;;       whitelisted and bounded; checkout & friends are refused.
;;;   S2  run-probe {rev:"<parent>"} builds a detached worktree under the state
;;;       dir, copies the current probe in, runs it against the parent source,
;;;       and removes the worktree.  The RK1 probe is the known case: exit 1 on
;;;       its parent, exit 0 on HEAD.
;;;
;;; S2 builds two cold checkouts (up to 10 minutes each), so it is skipped with
;;; VERIFIER_RUN_SKIP_WORKTREES=1.  The probe is manual, not part of make test.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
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

(defun shell-git (&rest args)
  (string-trim
   '(#\Space #\Tab #\Newline #\Return)
   (or (uiop:run-program
        (append (list "git" "-C"
                      (namestring (eikonal.chat.harness::%probe-checkout-root)))
                args)
        :output '(:string :stripped t) :ignore-error-status t)
       "")))

(defun probe-exit (text)
  (let ((position (search "@@@ EXIT:" text)))
    (and position (parse-integer text :start (+ position (length "@@@ EXIT:")) :junk-allowed t))))

;;; --- S1: read-only git ------------------------------------------------------

(let ((diff (eikonal.chat.harness::%run-git-query
             "diff" "HEAD^" "code/gui/clim-esa/platform-ui.lisp" nil 40))
      (rev (eikonal.chat.harness::%run-git-query "rev-parse" "HEAD" nil nil nil))
      (status (eikonal.chat.harness::%run-git-query "status" nil nil nil nil)))
  (check "git diff 能读父提交与 HEAD 的差异"
         (and diff (search "diff --git a/code/gui/clim-esa/platform-ui.lisp" diff))
         (and diff (subseq diff 0 (min 120 (length diff)))))
  (check "git rev-parse 只回短哈希"
         (and rev (plusp (length rev)) (every (lambda (char) (digit-char-p char 16))
                                              (subseq rev 0 (min 7 (length rev)))))
         rev)
  (check "git status 不把未跟踪文件算进来"
         (or (string= "" status) (not (search "??" status)))
         status))

(handler-case
    (progn
      (eikonal.chat.harness::%run-git-query "checkout" "HEAD" nil nil nil)
      (check "git checkout 被拒" nil "no error"))
  (error (condition)
    (check "git checkout 被拒"
           (search "GIT_OP_REFUSED" (princ-to-string condition))
           (princ-to-string condition))))

;;; --- S2: parent probe in a detached worktree --------------------------------

(let* ((probe "check-record-reuse-equivalence.lisp")
       (fix (shell-git "log" "-1" "--format=%H" "--"
                       (format nil "dev/probes/~a" probe)))
       (parent (and (plusp (length fix)) (shell-git "rev-parse" (format nil "~a^" fix)))))
  (check "找到 RK1 探针的引入提交" (plusp (length fix)) fix)
  (check "能解析父提交" (plusp (length parent)) parent)
  (if (string= "1" (or (uiop:getenv "VERIFIER_RUN_SKIP_WORKTREES") ""))
      (format t "~&@@@ SKIP S2 worktrees (VERIFIER_RUN_SKIP_WORKTREES=1)~%")
      (when (and (plusp (length fix)) (plusp (length parent)))
        (format t "~&@@@ 正在构建父提交 worktree（冷构建，可能几分钟）…~%")
        (let* ((parent-out (eikonal.chat.harness::%run-dev-probe
                            probe nil nil :rev parent))
               (head-out (eikonal.chat.harness::%run-dev-probe
                          probe nil nil :rev "HEAD"))
               (parent-exit (probe-exit parent-out))
               (head-exit (probe-exit head-out)))
          (check "父提交上同一探针 exit 1"
                 (eql parent-exit 1)
                 (format nil "exit=~a~%~a" parent-exit parent-out))
          (check "HEAD 上同一探针 exit 0"
                 (eql head-exit 0)
                 (format nil "exit=~a~%~a" head-exit head-out))
          (check "两次结果里都有 worktree/built 成本"
                 (and (search "built-p" parent-out)
                      (search "built-p" head-out))
                 (format nil "parent=~a head=~a"
                         (search "worktree" parent-out)
                         (search "worktree" head-out)))))))

(format t "~&@@@ VERIFIER-RUN：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ VERIFIER-RUN-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ VERIFIER-RUN-FAILED~%") (uiop:quit 1)))
