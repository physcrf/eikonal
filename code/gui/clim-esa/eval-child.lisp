;;; EVAL-CHILD --- fresh-child eval, audit and test runners (EP1/RP1).
(cl:in-package #:eikonal.editor.platform)

;;; ---------------------------------------------------------------------------
;;; In-flight child registry (RP1 A5 :cancel)
;;;
;;; The socket can kill a runaway child from another connection.  Only requests
;;; that carry an id are registered; ordinary agent/human evals stay anonymous.
;;; ---------------------------------------------------------------------------

(defvar *eval-child-inflight* (make-hash-table :test #'equal)
  "Request id -> child process, for CANCEL-EVAL-CHILD.")

(defvar *eval-child-inflight-lock* (bt:make-lock "eikonal eval child registry")
  "护 IN-FLIGHT 表：EVAL 线程写、socket 的 :CANCEL 线程读，SBCL 哈希表不能裸并发。")

(defvar *eval-child-request-id* nil
  "Dynamic request id; bind it around %EVAL-IN-CHILD to make it cancellable.")

(defvar *eval-child-auto-id* 0
  "Auto id counter for evals that did not bring a request id.

B1：agent/human 的 child eval 以前是匿名的，`M-x eikonal.editor.platform:stop-all` 找不到它们；现在每个
child 都在在飞表里有一个 id，全局 Stop 能按表杀。")

(defun %eval-child-auto-request-id ()
  (bt:with-lock-held (*eval-child-inflight-lock*)
    (format nil "auto-~d" (incf *eval-child-auto-id*))))

(defun cancel-all-eval-children ()
  "Kill every in-flight child eval; answer how many were registered.

B1 的「中断 eval」只覆盖 child（SIGKILL 一个独立进程）。:FRAME/:WORKER 里的
Lisp 死循环不能这样杀，见 B4；这里不假装能停它们。"
  (let ((processes (bt:with-lock-held (*eval-child-inflight-lock*)
                     (loop for process being the hash-values of *eval-child-inflight*
                           collect process))))
    (dolist (process processes)
      (handler-case (sb-ext:process-kill process 9)
        (error () nil)))
    (length processes)))

(defun cancel-eval-child (id)
  "Kill the child registered under ID; answers ID when one was killed.

SBCL's PROCESS-KILL takes a signal number, not :SIGKILL; the old :SIGKILL calls
were silently swallowed by WITH-OPTIONAL-VALUE, so timeouts/cancels never
actually killed anything."
  (let ((process (and id
                      (bt:with-lock-held (*eval-child-inflight-lock*)
                        (gethash id *eval-child-inflight*)))))
    (when process
      (handler-case (sb-ext:process-kill process 9)
        (error () nil))
      id)))

;;; ---------------------------------------------------------------------------
;;; Child image (RP1 A1, first slice)
;;;
;;; A child is a fresh SBCL process that reads one request, optionally loads the
;;; workspace, evaluates one form and writes an EVAL-RESULT plist.  It is an
;;; image boundary, not an OS sandbox: files, network and subprocesses keep the
;;; same trust model as the agent's shell tool.
;;; ---------------------------------------------------------------------------

(defun %eval-child-root ()
  (or (base:with-optional-value (eikonal.editor.platform:platform-eikonal-root))
      (error "Cannot locate the eikonal checkout for child eval.")))

(defun %eval-child-script ()
  (merge-pathnames "dev/eval-child.lisp" (%eval-child-root)))

(defun %eval-core-path ()
  "The dumped editor core, or NIL when disabled/stale/missing.

EIKONAL_CORE=0 disables it; any other non-empty value is a path override.
A core older than EVAL.LISP is refused until REBUILD (make-core.lisp); source
is the truth, the core is a cache."
  (let ((value (uiop:getenv "EIKONAL_CORE")))
    (cond
      ((and value (string= value "0")) nil)
      ((and value (plusp (length value))) value)
      (t
       (let* ((root (eikonal.editor.platform:platform-eikonal-root))
              (path (merge-pathnames "eikonal.core"
                                     (merge-pathnames "_eikonal-fasl/" root))))
         (when (probe-file path)
           (handler-case
               (if (fboundp 'eikonal.editor.platform:image-status)
                   ;; Full metadata/source-hash check when IMAGE.LISP is loaded.
                   (unless (getf (eikonal.editor.platform:image-status) :stale) path)
                   ;; Old core/image: fall back to the cheap mtime check.
                   (let ((core-date (file-write-date path))
                         (source-date (file-write-date
                                       (merge-pathnames
                                        "code/gui/clim-esa/eval.lisp" root))))
                     (and core-date source-date
                          (>= core-date source-date)
                          path)))
             (error () nil))))))))

(defun %eval-child-directory ()
  (let ((directory (merge-pathnames "eval-child/"
                                    (merge-pathnames "_eikonal-fasl/"
                                                     (%eval-child-root)))))
    (ensure-directories-exist directory)
    directory))

(defun %eval-child-path (prefix)
  (merge-pathnames (format nil "~a-~a-~a"
                           prefix (get-universal-time) (random 1000000))
                   (%eval-child-directory)))

(defun %eval-file-text (path)
  (if (probe-file path)
      (with-open-file (in path :direction :input :external-format :utf-8)
        (with-output-to-string (out)
          (loop for character = (read-char in nil nil)
                while character
                do (write-char character out))))
      ""))

(defun %write-eval-child-request (path form package profile restart
                                  replay-forms replay-stop-on-error)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (let ((*print-circle* t)
          (*print-readably* t)
          (*print-pretty* nil))
      ;; The form travels as text: the child reads it only after the workspace
      ;; packages exist.  Reading a package-qualified form in a bare CL-USER
      ;; image would fail before QUICKLOAD even starts.  Replay forms travel the
      ;; same way, in transcript order.
      (write (list :form-text (with-output-to-string (form-out)
                                (write form :stream form-out))
                   :package (package-name (or (find-package package) *package*))
                   :profile profile
                   :restart restart
                   :replay-forms replay-forms
                   :replay-stop-on-error (and replay-stop-on-error t))
             :stream out)
      (terpri out))
    path))

(defun %read-eval-child-response (path)
  (when (probe-file path)
    (with-open-file (in path :direction :input :external-format :utf-8)
      (let ((*read-eval* nil))
        (read in nil nil)))))

(defun %wait-eval-child (process timeout)
  (let ((deadline (+ (get-internal-real-time)
                     (* timeout internal-time-units-per-second))))
    (loop
      (unless (sb-ext:process-alive-p process)
        (return :done))
      (when (> (get-internal-real-time) deadline)
        (base:with-optional-value (sb-ext:process-kill process 9))
        (return :timeout))
      (sleep 0.01))))

(defun %eval-result-from-child (plist form source start profile)
  (let ((image (copy-list (or (getf plist :image) '()))))
    ;; U0: the child's identity is its own; PROFILE here is the workspace/core
    ;; target, not how to label the image.  Keep both, but never call a child
    ;; image :LIVE.
    (setf (getf image :profile) :child
          (getf image :target-profile) profile)
    (%make-eval-result
   :status (or (getf plist :status) :failed)
   :values nil
   :printed (or (getf plist :printed) "")
   :output (or (getf plist :output) "")
   :condition (getf plist :condition)
   :restarts (getf plist :restarts)
   :backtrace (getf plist :backtrace)
   :warnings (getf plist :warnings)
   :image image
   :duration (or (getf plist :duration-ms) (- (%eval-now-ms) start))
   :source source
   :form form
   :package (getf plist :package)
   :replay (getf plist :replay))))

(defun %eval-in-child (form &key (source :child) (package *package*)
                            (profile :workspace) (timeout 15) (check nil)
                            (restart nil) (replay-forms nil)
                            (replay-stop-on-error t))
  "Internal EVAL-IN-CHILD with the :RESTART keyword.

EVAL-IN-CHILD is exported in the API surface; keeping this plumbing here leaves
its signature alone.  EVAL-FORM uses this one so :RESTART reaches the child."
  (let ((start (%eval-now-ms))
        (request (%eval-child-path "request"))
        (response (%eval-child-path "response"))
        (stdout (%eval-child-path "stdout"))
        (stderr (%eval-child-path "stderr"))
        (process nil)
        (timed-out-p nil)
        ;; B1：没有带 request id 的调用也给一个，于是每个 child 都在在飞表里，
        ;; M-X STOP-ALL / cancel-all-eval-children 找得到。
        (*eval-child-request-id* (or *eval-child-request-id*
                                     (%eval-child-auto-request-id))))
    (let ((timeout (or timeout 15)))
      (unwind-protect
           (progn
             (handler-case
                 (progn
                   (when check
                     (funcall check form)
                     ;; Replay forms are read and gated here too: the child must
                     ;; not become a side door around the symbol check.
                     (dolist (entry replay-forms)
                       (let ((*read-eval* nil))
                         (funcall check (read-from-string (getf entry :form))))))
                   (%write-eval-child-request request form package profile restart
                                              replay-forms replay-stop-on-error))
             (error (condition)
               (return-from %eval-in-child
                 (%eval-failure condition :form form :source source :start start))))
           (handler-case
               (setf process
                 (let ((core (and (eq profile :workspace) (%eval-core-path))))
                   (sb-ext:run-program "sbcl"
                                       (append
                                        (when core
                                          (list "--core" (namestring core)))
                                        (list "--non-interactive" "--load"
                                              (namestring (%eval-child-script))))
                                       :wait nil
                                       :search t
                                       :input nil
                                       :output (namestring stdout)
                                       :error (namestring stderr)
                                       :environment
                                       (append
                                        (list
                                         (format nil "EIKONAL_EVAL_REQUEST=~a"
                                                 (namestring request))
                                         (format nil "EIKONAL_EVAL_RESPONSE=~a"
                                                 (namestring response)))
                                        (remove-if
                                         (lambda (entry)
                                           (or (search "EIKONAL_EVAL_REQUEST=" entry)
                                               (search "EIKONAL_EVAL_RESPONSE=" entry)))
                                         (sb-ext:posix-environ))))))
             (error (condition)
               (return-from %eval-in-child
                 (%eval-failure condition :form form :source source :start start))))
           (when (and process *eval-child-request-id*)
             (bt:with-lock-held (*eval-child-inflight-lock*)
               (setf (gethash *eval-child-request-id* *eval-child-inflight*) process)))
           (setf timed-out-p (eq :timeout (%wait-eval-child process timeout)))
           (base:with-optional-value (sb-ext:process-wait process))
           (cond
             (timed-out-p
              (%eval-failure (make-condition 'eval-timeout)
                             :form form :source source :start start
                             :output (%eval-file-text stdout)))
             (t
              (let ((plist (%read-eval-child-response response)))
                (if plist
                    (%eval-result-from-child plist form source start profile)
                    (%eval-failure
                     (make-condition
                      'eval-child-error
                      :message (format nil "exit ~a; no response"
                                       (base:with-optional-value
                                         (sb-ext:process-exit-code process))))
                     :form form :source source :start start
                     :output (concatenate 'string
                                          (%eval-file-text stdout)
                                          (%eval-file-text stderr))))))))
      (when *eval-child-request-id*
        (bt:with-lock-held (*eval-child-inflight-lock*)
          (remhash *eval-child-request-id* *eval-child-inflight*)))
      (when process
        (base:with-optional-value (sb-ext:process-kill process 9)))
      (dolist (path (list request response stdout stderr))
        (base:with-optional-value (delete-file path)))))))

(defun eval-in-child (form &key (source :child) (package *package*)
                           (profile :workspace) (timeout 15) (check nil))
  "Evaluate FORM in a fresh SBCL process and answer an EVAL-RESULT.

PROFILE is :WORKSPACE (load eikonal.editor before eval) or :CORE (bare CL).
The check function runs in this image before the process is spawned, so the
symbol gate is not delegated to the child."
  (%eval-in-child form :source source :package package :profile profile
                  :timeout timeout :check check :restart nil))

;;; ---------------------------------------------------------------------------
;;; Audit runner (RP1 A1)
;;;
;;; Audits are still plain scripts that print @@@ lines.  The agent should not
;;; parse that prose, so RUN-AUDIT spawns the script in a child SBCL and turns
;;; the @@@ lines into :checks / :failures / :failed-names.  The log stays on
;;; disk for a human or a follow-up read.
;;; ---------------------------------------------------------------------------

(defun %audit-script-path (name)
  (unless (and (stringp name)
               (plusp (length name))
               (every (lambda (character)
                        (or (alphanumericp character) (char= character #\-)))
                      name))
    (error "AUDIT_NAME_INVALID: ~s" name))
  (let* ((root (eikonal.editor.platform:platform-eikonal-root))
         (candidates (mapcar (lambda (directory)
                               (merge-pathnames
                                (format nil "~acheck-~a.lisp" directory name)
                                root))
                             '("dev/checks/" "dev/probes/")))
         (path (find-if #'probe-file candidates)))
    (unless path
      (error "AUDIT_NOT_FOUND: ~{~a~^ 或 ~}" candidates))
    path))

(defun %verification-path (stamp kind)
  (merge-pathnames (format nil "verify-~a-~a/" kind stamp)
                   (merge-pathnames "eikonal/" (uiop:temporary-directory))))

(defun %verification-directories (stamp)
  "Fresh (FASL STATE) directories for one cold verification child.

The child must not share the live image's FASL cache or user state: an old
same-second fasl is exactly what made SE1 source look untested.  The caller
deletes both after the process exits.
"
  (let* ((fasl (%verification-path stamp "fasl"))
         (state (%verification-path stamp "state")))
    (ensure-directories-exist (merge-pathnames "dummy" fasl))
    (ensure-directories-exist (merge-pathnames "dummy" state))
    (values fasl state)))

(defun %verification-environment (stamp base)
  "BASE environment with isolated EIKONAL_FASL_DIR/EIKONAL_STATE_DIR."
  (multiple-value-bind (fasl state) (%verification-directories stamp)
    (append
     (list (format nil "EIKONAL_FASL_DIR=~a" (namestring fasl))
           (format nil "EIKONAL_STATE_DIR=~a" (namestring state))
           "EIKONAL_RUN=0")
     (remove-if
      (lambda (entry)
        (or (search "EIKONAL_FASL_DIR=" entry)
            (search "EIKONAL_STATE_DIR=" entry)
            (search "EIKONAL_RUN=" entry)))
      base))))

(defun %verification-identity ()
  "SE1.2 provenance carried by every cold audit/test result."
  ; swallow-debt: 验证证据的 provenance/source-hash 缺失，不能静默；需要报告/失败
  (list :provenance (ignore-errors (eikonal.selfmod:selfmod-provenance-text))
        ; swallow-debt: 验证证据的 provenance/source-hash 缺失，不能静默；需要报告/失败
        :source-hash (ignore-errors
                       (getf (eikonal.editor.platform:image-identity) :source-hash))))

(defun %audit-log-directory ()
  (let ((directory (merge-pathnames "eval-audit/"
                                    (merge-pathnames "_eikonal-fasl/"
                                                     (eikonal.editor.platform:platform-eikonal-root)))))
    (ensure-directories-exist directory)
    directory))

(defun %parse-audit-log (text)
  (let ((checks 0)
        (failures 0)
        (failed '()))
    (with-input-from-string (in text)
      (loop for line = (read-line in nil nil)
            while line
            do (cond
                 ((search "@@@ 通过 " line)
                  (incf checks))
                 ((search "@@@ 失败 " line)
                  (incf checks)
                  (incf failures)
                  (push (string-trim '(#\Space #\Tab #\Return)
                                     (subseq line (length "@@@ 失败 ")))
                        failed)))))
    (values checks failures (nreverse failed))))

(defun run-audit (name &key (timeout 180))
  "Run DEV/AUDITS/CHECK-<NAME>.LISP in a child SBCL; answer a structured plist."
  (let* ((timeout (or timeout 180))
         (start (%eval-now-ms))
         (script (%audit-script-path name))
         (stamp (format nil "~a-~a" name (get-universal-time)))
         (directory (%audit-log-directory))
         (log (merge-pathnames (format nil "~a.log" stamp) directory))
         (error-log (merge-pathnames (format nil "~a.err" stamp) directory))
         (process nil)
         (timed-out-p nil))
    (unwind-protect
         (progn
           (setf process
                 (let ((core (%eval-core-path)))
                   (sb-ext:run-program
                    "sbcl"
                    (append
                     (when core
                       (list "--core" (namestring core)))
                     (list "--non-interactive" "--load" (namestring script)))
                    :wait nil
                    :search t
                    :input nil
                    :output (namestring log)
                    :error (namestring error-log)
                    :environment
                    (%verification-environment
                     stamp
                     (append
                      (when core
                        (list (format nil "EIKONAL_CORE=~a" (namestring core))))
                      (remove-if
                       (lambda (entry) (search "EIKONAL_CORE=" entry))
                       (sb-ext:posix-environ)))))))
           (setf timed-out-p (eq :timeout (%wait-eval-child process timeout)))
           (base:with-optional-value (sb-ext:process-wait process))
           (let* ((text (concatenate 'string
                                     (%eval-file-text log)
                                     (%eval-file-text error-log)))
                  (exit (and (not timed-out-p)
                             (base:with-optional-value
                               (sb-ext:process-exit-code process)))))
             (multiple-value-bind (checks failures failed-names)
                 (%parse-audit-log text)
               (list :name name
                     :status (if (and (not timed-out-p)
                                      (zerop failures)
                                      (plusp checks)
                                      exit
                                      (zerop exit))
                                 :ok
                                 :failed)
                     :checks checks
                     :failures failures
                     :failed-names failed-names
                     :duration-ms (- (%eval-now-ms) start)
                     :exit exit
                     :log-path (namestring log)
                     :error-path (namestring error-log)
                     :timed-out timed-out-p
                     :provenance (getf (%verification-identity) :provenance)
                     :source-hash (getf (%verification-identity) :source-hash)))))
      (when process
        (base:with-optional-value (sb-ext:process-kill process 9)))
      (dolist (kind '("fasl" "state"))
        ; swallow-ok: cold audit 的临时目录清理；审计结果/条件已在别处报告
        (ignore-errors
          (uiop:delete-directory-tree (%verification-path stamp kind)
                                      :validate t))))))


;;; ---------------------------------------------------------------------------
;;; Test runner (RP1 A1)
;;;
;;; RUN-AUDIT covers dev/checks / dev/probes scripts.  RUN-TEST covers FiveAM suites in a
;;; named system; the child loads the system, runs the suite and writes a
;;; structured result (tests / failures / failed names).  Keeping the two
;;; separate matters: an audit checks the built editor, a test checks a unit
;;; layer without a frame.
;;; ---------------------------------------------------------------------------

(defun %test-child-script ()
  (merge-pathnames "dev/test-child.lisp" (eikonal.editor.platform:platform-eikonal-root)))

(defun %test-log-directory ()
  (let ((directory (merge-pathnames "eval-test/"
                                    (merge-pathnames "_eikonal-fasl/"
                                                     (eikonal.editor.platform:platform-eikonal-root)))))
    (ensure-directories-exist directory)
    directory))

(defvar *test-stamp-counter* 0
  "Resets with the image; PID + counter keep RUN-TEST files unique even when two
calls (or two concurrent images) land in the same second.")

(defun %test-stamp (system)
  "Unique basename for one RUN-TEST child.

Must not collide: the log path goes to SB-EXT:RUN-PROGRAM with :IF-EXISTS
:ERROR, so a second RUN-TEST in the same second used to die with FILE-EXISTS
and, worse, overwrite the first call's request/response.  System name + second
is not enough; add PID and a per-image counter."
  (format nil "~a-~a-~a-~a"
          (substitute #\- #\/ system)
          (get-universal-time)
          (sb-posix:getpid)
          (incf *test-stamp-counter*)))

(defun %write-test-request (path system suite package)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (let ((*print-circle* t)
          (*print-readably* t))
      (write (list :system system :suite suite :package package) :stream out)
      (terpri out))
    path))

(defun run-test (system &key suite package (timeout 120))
  "Run a FiveAM SUITE from SYSTEM in a child SBCL; answer a structured plist."
  (unless (and (stringp system)
               (plusp (length system))
               (string-equal "eikonal" system :end2 (min 7 (length system))))
    (error "TEST_SYSTEM_REFUSED: ~s" system))
  (let* ((timeout (or timeout 120))
         (start (%eval-now-ms))
         (stamp (%test-stamp system))
         (directory (%test-log-directory))
         (request (merge-pathnames (format nil "~a.req" stamp) directory))
         (response (merge-pathnames (format nil "~a.res" stamp) directory))
         (log (merge-pathnames (format nil "~a.log" stamp) directory))
         (error-log (merge-pathnames (format nil "~a.err" stamp) directory))
         (process nil)
         (timed-out-p nil))
    (unwind-protect
         (progn
           (%write-test-request request system suite package)
           (setf process
                 (let ((core (%eval-core-path)))
                   (sb-ext:run-program "sbcl"
                                     (append
                                      (when core
                                        (list "--core" (namestring core)))
                                      (list "--non-interactive" "--load"
                                            (namestring (%test-child-script))))
                                     :wait nil
                                     :search t
                                     :input nil
                                     :output (namestring log)
                                     :error (namestring error-log)
                                     :environment
                                     (%verification-environment
                                      stamp
                                      (append
                                       (list (format nil "EIKONAL_TEST_REQUEST=~a"
                                                     (namestring request))
                                             (format nil "EIKONAL_TEST_RESPONSE=~a"
                                                     (namestring response)))
                                       (remove-if
                                        (lambda (entry)
                                          (or (search "EIKONAL_TEST_REQUEST=" entry)
                                              (search "EIKONAL_TEST_RESPONSE=" entry)))
                                        (sb-ext:posix-environ)))))))
           (setf timed-out-p (eq :timeout (%wait-eval-child process timeout)))
           (base:with-optional-value (sb-ext:process-wait process))
           (let* ((plist (%read-eval-child-response response))
                  (exit (and (not timed-out-p)
                             (base:with-optional-value
                               (sb-ext:process-exit-code process)))))
             (cond
               (timed-out-p
                (append
                 (list :system system :suite suite :status :failed
                       :tests 0 :failures 0 :failed-names nil
                       :duration-ms (- (%eval-now-ms) start)
                       :timed-out t :exit exit
                       :log-path (namestring log)
                       :error-path (namestring error-log))
                 (%verification-identity)))
               (plist
                (let ((clean (copy-list plist)))
                  (setf (getf clean :duration-ms) (- (%eval-now-ms) start)
                        (getf clean :exit) exit
                        (getf clean :log-path) (namestring log)
                        (getf clean :error-path) (namestring error-log)
                        (getf clean :provenance)
                        (getf (%verification-identity) :provenance)
                        (getf clean :source-hash)
                        (getf (%verification-identity) :source-hash))
                  clean))
               (t
                (append
                 (list :system system :suite suite :status :failed
                       :tests 0 :failures 0 :failed-names nil
                       :duration-ms (- (%eval-now-ms) start)
                       :exit exit
                       :log-path (namestring log)
                       :error-path (namestring error-log)
                       :output (concatenate 'string
                                            (%eval-file-text log)
                                            (%eval-file-text error-log)))
                 (%verification-identity))))))
      (when process
        (base:with-optional-value (sb-ext:process-kill process 9)))
      (dolist (kind '("fasl" "state"))
        ; swallow-ok: cold test 的临时目录清理；测试结果/条件已在别处报告
        (ignore-errors
          (uiop:delete-directory-tree (%verification-path stamp kind)
                                      :validate t))))))

;;; ---------------------------------------------------------------------------
;;; Public entry points
