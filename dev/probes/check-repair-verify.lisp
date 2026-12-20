;;; check-repair-verify.lisp --- EM3 S2: one-call acceptance loop + worktree evidence.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-repair-verify.lisp
;;;
;;; EM3 把「HEAD 绿 / 父提交红 / 回归绿」合成一次 `repair-verify` 调用；同一切片把
;;; `editor finish` 的证据目录从 `.git/eikonal-evidence` 改成 git 的 common dir，否则
;;; 在链接工作树里 `.git` 是文件，证据写不出去。
;;;
;;; 这个探针验证的是**工具本身**，不是某个用户 bug：
;;;   - 探针判定（@@@ EXIT:0 + 无失败行）与失败行的有界渲染；
;;;   - repair-verify 注册在 :repair 允许集、不在 runtime-dev；
;;;   - `repair-verify` 真跑一个快探针（parent_rev=none / skip_tests=true）；
;;;   - `%git-common-directory` 在主 checkout 与链接工作树里都指向同一个 .git；
;;;   - finish 的证据目录跟着 common dir，不再假设 `.git` 是目录。
;;;
;;; 手动探针，不进 `make test`。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defparameter *root*
  (merge-pathnames "../../" (uiop:pathname-directory-pathname *load-truename*)))
(defparameter *state*
  (merge-pathnames "eikonal-repair-verify-probe/" (uiop:temporary-directory)))
(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *state*)

;;; --- probe verdict parsing ------------------------------------------------
(let ((pass (format nil "probe x.lisp (timeout 300s)~%  @@@ 通过 a~%  @@@ EXIT:0~%"))
      (fail (format nil "probe x.lisp (timeout 300s)~%  @@@ 失败 b  detail~%  @@@ EXIT:1~%")))
  (check "探针判定：EXIT:0 且无失败行 = 通过"
         (eikonal.chat.harness::%probe-pass-p pass))
  (check "探针判定：@@@ 失败 = 失败"
         (not (eikonal.chat.harness::%probe-pass-p fail)))
  (check "探针判定：没有 EXIT 行 = 不通过"
         (not (eikonal.chat.harness::%probe-pass-p "  @@@ 通过 a~%")))
  (check "失败行渲染只取 @@@ 行"
         (let ((lines (eikonal.chat.harness::%verify-probe-failure-lines fail)))
           (and (= 2 (length lines))
                (every (lambda (line) (search "@@@" line)) lines) t))))

;;; --- registration / allow lists -------------------------------------------
(let* ((definition (eikonal.chat.harness::%editor-tool-repair-verify-definition))
       (fields (eikonal.harness.native.tools::schema-of definition t)))
  (check "repair-verify 工具有名字"
         (equal "repair-verify" (getf fields :name))
         (format nil "~s" (getf fields :name))))
(check "repair 允许 repair-verify"
       (member "repair-verify"
               (eikonal.chat.harness::action-space-allowed-tools :repair)
               :test #'equal))
(check "runtime-dev 含 repair-verify（自开发验收闭环）"
       (member "repair-verify"
               (eikonal.chat.harness::action-space-allowed-tools :runtime-dev)
               :test #'equal))
(check "repair-verify 免逐次审批（例行验证）"
       (member "repair-verify"
               eikonal.chat.harness::+no-approval-agent-tools+
               :test #'equal))

;;; --- real child run of a fast probe --------------------------------------
(let ((text (eikonal.chat.harness::%repair-verify-text
             (list "probe" "check-util.lisp"
                   "parent_rev" "none"
                   "skip_tests" t)
             nil)))
  (check "repair-verify 真跑快探针得到 PASS"
         (and (search "VERIFY: PASS" text)
              (search "HEAD: PASS" text)
              (search "PARENT: SKIPPED" text)
              (search "TESTS: SKIPPED" text)
              t)
         (format nil "~s" text))
  (check "PASS 的 NEXT 指向 ledger/commit/finish"
         (and (search "update documentation/tasks/bugs/" text)
              (search "editor-finish" text) t))
  (check "repair-verify 摘要带探针来源与哈希"
         (and (search "PROBE-SOURCE:" text)
              (search "sha256=" text)
              (search "evidence-class=" text)
              t)))

;;; --- bad probe names never run a child -----------------------------------
(check "非法探针名在起进程前被拒"
       (handler-case
           (progn (eikonal.chat.harness::%repair-verify-text
                   (list "probe" "../check-util.lisp") nil)
                  nil)
         (error () t)))

;;; --- git common dir: main checkout and a linked worktree ------------------
(let* ((root (uiop:ensure-directory-pathname *root*))
       (main-git (eikonal.chat.harness::%git-common-directory root))
       (main-truename (and main-git (ignore-errors (truename main-git)))))
  (check "主 checkout 的 common dir 是 <root>/.git"
         (and main-truename
              (equal main-truename
                     (truename (merge-pathnames ".git/" root))))
         (format nil "~s" main-git))
  (check "finish 证据目录跟着 common dir"
         (let ((dir (eikonal.chat.harness::%finish-evidence-directory)))
           (and dir
                (string= (namestring (uiop:ensure-directory-pathname dir))
                         (namestring (merge-pathnames "eikonal-evidence/"
                                                      main-truename)))
                t))
         (format nil "~s" (eikonal.chat.harness::%finish-evidence-directory)))
  (let* ((worktree (merge-pathnames "linked/" *state*))
         (add (uiop:run-program
               (list "git" "-C" (namestring root) "worktree" "add" "--detach"
                     (namestring (uiop:ensure-directory-pathname worktree)) "HEAD")
               :output '(:string :stripped t)
               :error-output :output
               :ignore-error-status t)))
    (declare (ignore add))
    (unwind-protect
         (progn
           (check "链接工作树的 .git 是文件"
                  (let ((dot-git (merge-pathnames ".git" worktree)))
                    (and (probe-file dot-git) (null (uiop:directory-exists-p dot-git)) t))
                  (format nil "~s" (merge-pathnames ".git" worktree)))
           (let ((linked-git (eikonal.chat.harness::%git-common-directory
                              (uiop:ensure-directory-pathname worktree))))
             (check "链接工作树的 common dir 指回主 .git"
                    (and linked-git main-truename
                         (equal (ignore-errors (truename linked-git)) main-truename))
                    (format nil "~s" linked-git))))
      (ignore-errors
        (uiop:run-program
         (list "git" "-C" (namestring root)
               "worktree" "remove" "--force"
               (namestring (uiop:ensure-directory-pathname worktree)))
         :output '(:string :stripped t)
         :error-output :output
         :ignore-error-status t))
      (ignore-errors
        (uiop:run-program (list "git" "-C" (namestring root) "worktree" "prune")
                          :output '(:string :stripped t)
                          :ignore-error-status t)))))

;;; --- run-test line rendering ---------------------------------------------
(check "TESTS 行带计数与耗时"
       (string= "TESTS: PASS image 383 tests / 0 failures (2100ms)"
                (eikonal.chat.harness::%verify-test-line
                 '(:status :ok :mode :image :tests 383 :failures 0 :duration-ms 2100)
                 nil)))
(check "TESTS CANNOT_CHECK 带原因"
       (search "CANNOT_CHECK  runtime gate off"
               (eikonal.chat.harness::%verify-test-line
                nil "runtime gate off")))
(check "TESTS 失败时带失败名（先看是不是无关既有失败）"
       (string= "TESTS: FAIL image 383 tests / 2 failures (10ms) [check-api-surface, check-x]"
                (eikonal.chat.harness::%verify-test-line
                 '(:status :failed :mode :image :tests 383 :failures 2
                   :failed-names ("check-api-surface" "check-x") :duration-ms 10)
                 nil)))

;;; --- finish:true claim fields (EM4 S3) -----------------------------------
(defun claim-field (claim key)
  (nth-value 0 (eikonal.harness.util.json:json-object-field claim key)))

(let ((claim (eikonal.chat.harness::%repair-finish-args
              (list "bug" "b" "kind" "pure" "level" "L1"
                    "reproduced" "r" "before" "b" "after" "a")
              "check-util.lisp" "HEAD^" nil)))
  (check "finish claim 填了 probe_name"
         (equal "check-util.lisp" (claim-field claim "probe_name")))
  (check "finish claim 填了 probe_parent（父提交红）"
         (search "fail on HEAD^" (claim-field claim "probe_parent")))
  (check "finish claim 填了 probe_head=pass"
         (equal "pass" (claim-field claim "probe_head")))
  (check "finish claim 保留 model 的 bug/before/after"
         (and (equal "b" (claim-field claim "bug"))
              (equal "b" (claim-field claim "before"))
              (equal "a" (claim-field claim "after")))))

(let ((text (eikonal.chat.harness::%repair-verify-text
             (list "probe" "check-util.lisp"
                   "parent_rev" "none"
                   "skip_tests" t
                   "finish" t)
             nil)))
  (check "finish:true 缺字段时 NOT ACCEPTED（不写证据）"
         (and (search "FINISH: NOT ACCEPTED" text)
              (search "missing:" text)
              (search "do not claim fixed yet" text)
              t)
         (format nil "~s" text)))

(ignore-errors (uiop:delete-directory-tree *state* :validate t))

(format t "~&@@@ REPAIR-VERIFY：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
