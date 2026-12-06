;;; platform-self.lisp --- 自举：在**一次性子进程**里构建，不在当前 image 里编译（E6）
;;;
;;; 为什么不在 image 内编译：不兼容的宏/类重定义会把当前 image 永久弄坏（见规划 §7
;;; 与 E4a 的破坏性演练）。自举的固定路径是：
;;;   1. 子进程 cold build（本文件）——失败只影响子进程；
;;;   2. 成功后由 LISP-LOAD-SYSTEM（E4a，审批）决定要不要装进当前 image；
;;;   3. 装不进就丢掉，重新 cold build，绝不在当前 image 里反复 compile。
;;;
;;; 本文件只提供第 1 步与一个 image 代际计数；第 2 步复用 platform-write.lisp。

(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; image 代际
;;; ---------------------------------------------------------------------------
;;;
;;; 「一代」= 冷启动之后往这个 image 里装过一次东西（load-system / load-file）。
;;; 0 表示 image 与源码一致；>0 表示内存里比盘上多走了一步——重启就回到 0。
;;; 它**不是快照、不能回退**：回退只有重启一条路（见文件头的三条路）。给 agent 看这个
;;; 数，是为了让它知道「我现在跑的这一代已经不是盘上那一代了」。

(defvar *platform-image-generation* 0
  "冷启动后装进这个 image 的次数。")

;;; U3: one world write lock for live image mutations.
;;;
;;; Sessions have their own locks, and bookkeeping has one; without a world lock
;;; two conversations (or a frame probe next to a worker load) can change the
;;; same generic/package concurrently and the result is undefined.  The order is
;;; fixed: session -> image -> bookkeeping.  Never call the frame/display while
;;; holding this lock.
;;;
;;; SBCL mutexes are not recursive, so the owner/depth pair implements recursion
;;; and lets nested load/eval calls (run-test, revert reload) work.  A waiter
;;; uses GRAB-MUTEX :TIMEOUT and signals IMAGE-BUSY instead of waiting forever;
;;; the frame thread in particular must never block without a bound.

(define-condition image-busy (error)
  ((owner :initarg :owner :initform nil :reader image-busy-owner)
   (waited :initarg :waited :initform nil :reader image-busy-waited))
  (:report
   (lambda (condition stream)
     (format stream "IMAGE_BUSY: 另一个会话正在写这个 image（~a 秒内没拿到锁，可重试）"
             (or (image-busy-waited condition) "?"))))
  (:documentation
   "Retryable: another thread owns the live-image write lock.  The frame thread
must answer this instead of waiting without a bound."))

(defparameter *platform-image-write-timeout* 5
  "Default seconds a live write waits for the world lock before IMAGE-BUSY.")

(defparameter *platform-image-write-frame-timeout* 1
  "Frame-thread wait; a frame probe must not freeze the window behind a load.")

(defvar *platform-image-write-mutex*
  (sb-thread:make-mutex :name "eikonal image write"))

(defvar *platform-image-write-owner* nil
  "Current owner thread, or NIL.  Only written while the mutex is held.")

(defvar *platform-image-write-depth* 0
  "Recursion depth for the owner thread; only the owner touches it.")

(defun platform-image-write-owner ()
  *platform-image-write-owner*)

(defun call-with-image-write (thunk &key timeout)
  "Run THUNK with the world write lock held; signal IMAGE-BUSY on timeout.

Recursive for the owning thread.  TIMEOUT is seconds (default
*PLATFORM-IMAGE-WRITE-TIMEOUT*); NIL waits without a bound, which only
non-frame internal paths should do."
  (let ((me sb-thread:*current-thread*)
        (budget (or timeout *platform-image-write-timeout*)))
    (if (eq *platform-image-write-owner* me)
        (progn
          (incf *platform-image-write-depth*)
          (unwind-protect (funcall thunk)
            (decf *platform-image-write-depth*)))
        (let ((acquired (if budget
                            (sb-thread:grab-mutex *platform-image-write-mutex*
                                                  :timeout budget)
                            (progn (sb-thread:grab-mutex *platform-image-write-mutex*)
                                   t))))
          (unless acquired
            (error 'image-busy :owner *platform-image-write-owner* :waited budget))
          (setf *platform-image-write-owner* me
                *platform-image-write-depth* 1)
          (unwind-protect (funcall thunk)
            (setf *platform-image-write-depth* 0
                  *platform-image-write-owner* nil)
            (sb-thread:release-mutex *platform-image-write-mutex*))))))

(defmacro with-image-write ((&key timeout) &body body)
  "Evaluate BODY with the live-image world write lock; see CALL-WITH-IMAGE-WRITE."
  `(call-with-image-write (lambda () ,@body) :timeout ,timeout))

;;; U0: one identity for every observation.
;;;
;;; Before this, an eval result carried only a generation counter and three NIL
;;; placeholders; an agent could not tell whether the image was restored from a
;;; core, which checkout it was, or whether an eval had changed it.  These
;;; fields are cheap to read on every eval: the expensive whole-tree hash is
;;; computed on demand by IMAGE-STATUS and cached here, never per eval.

(defparameter *platform-image-boot-time* (get-universal-time)
  "When this process booted; also the IMAGE-ID's time part.")

(defparameter *platform-image-boot-mode*
  (if (equal (uiop:getenv "EIKONAL_LAUNCH_CORE") "1") :core :source)
  "How this process started: :CORE (restored from the dumped core) or :SOURCE.
RUN.SH sets EIKONAL_LAUNCH_CORE=1/0 explicitly; anything else is treated as
source, which is the conservative answer (a source boot is never mistaken for
a core one).")

(defparameter *platform-image-profile* :live
  "The identity profile this process reports: :LIVE or :CHILD.

A child image runs the same code but is not the image the agent edits; the
child reports :CHILD so a result cannot be mistaken for a live mutation.")

(defparameter *platform-image-id*
  (format nil "boot-~d-~6,'0x" *platform-image-boot-time*
          (random (expt 16 6)))
  "Stable per-process id; a restart changes it.  Not a content hash.")

(defparameter *platform-image-loads-limit* 64
  "Keep this many load records; generation can exceed it (then the recipe is
truncated and must not be presented as complete).")

(defvar *platform-image-loads* '()
  "装过什么，最新的在前：(:generation N :kind :system/:file :name \"...\")。")

(defvar *platform-image-mutation-generation* 0
  "Live definition/state changes since boot.

Separate from *PLATFORM-IMAGE-GENERATION*: a load is a known file/system event,
while a mutation is a definition evaluated in this image (compile, eval of a
DEFUN, session replay).  Both are wiped by a restart; neither is a snapshot.")

(defparameter *platform-image-mutations-limit* 64
  "Bounded mutation history; the counter can exceed it (then history is partial).")

(defvar *platform-image-mutations* '()
  "Newest-first (:mutation N :kind :compile/:eval :name \"...\" :at TIME).")

(defvar *platform-image-drift* :none
  "Why this image is no longer the cold source image.

One of :NONE :LOADS :EVALS :TESTS :REPLAY :REVERTED :UNKNOWN.  It is a reason,
not a verdict: :EVALS just means some code ran here, and any code can have side
effects.  Only :NONE (with generation 0/0) means \"cold source image\".")

(defvar *platform-image-suspect* nil
  "NIL or (:reason \"...\" :at TIME) for a timeout/cancel/partial load.

Sticky until restart: a half-finished mutation cannot be detected reliably, so
the image keeps advertising that it may be inconsistent.  It does not block
writing (this repository has no gates); it makes the next load/eval result say
\"restart recommended\".")

(defvar *platform-image-source-hash* :unknown
  "Cached content hash of the source tree, or :UNKNOWN.

IMAGE-STATUS computes it on demand and stores it here.  Evals read the cache
only, so a per-eval result never pays for `git hash-object` over the whole
checkout.  A load or an explicit invalidation makes it :UNKNOWN again.")

(defvar *platform-image-file-hashes* (make-hash-table :test #'equal)
  "已成功装过的文件 → (:hash fnv1a-64 :loaded-at TIME)。

U5: content hash, not mtime.  Same-second rewrites and files touched without a
content change are handled correctly; LISP-STALE reads this table.")

(defvar *platform-image-state-lock*
  (sb-thread:make-mutex :name "eikonal image state")
  "Guards the generation counter, the load list and the stale table.

Loads run on the caller's thread (worker, frame or the socket thread) while
LISP-STALE reads the hash table from another one.  SBCL hash tables tolerate
concurrent readers but not a writer; two overlapping loads could corrupt the
table or leave a half-updated recipe.")

(defun platform-image-state ()
  "Snapshot of counters, drift, suspect and bounded load/mutation history.

Answers one plist under the bookkeeping lock; callers must not call this while
holding a session/image lock in the opposite order (see the lock order comment
in U3)."
  (sb-thread:with-mutex (*platform-image-state-lock*)
    (list :load-generation *platform-image-generation*
          :mutation-generation *platform-image-mutation-generation*
          :drift *platform-image-drift*
          :suspect (copy-tree *platform-image-suspect*)
          :loads (copy-list *platform-image-loads*)
          :mutation-history (copy-list *platform-image-mutations*))))

;;; U4: trust mode for agent runtime writes.
;;;
;;; TRUSTED (default) keeps today's behavior: live eval/load are allowed after
;;; the deployment gate + approval, and the agent is the OS user.  GUARDED is an
;;; opt-in for sessions that should not evaluate arbitrary code in the editor
;;; image: LISP-EVAL is routed to a child image and live loads ask every time
;;; (the harness gate reads PLATFORM-AGENT-GUARDED-P).  This is a routing and
;;; approval policy, not a sandbox: a live load still runs at OS-user rights.

(defparameter +platform-agent-trust-values+ '(:trusted :guarded))

(defun platform-agent-trust ()
  "EIKONAL_AGENT_TRUST as :TRUSTED (default) or :GUARDED.

An unknown value is an error, not a silent fallback: a typo must not turn a
guarded deployment into a trusted one."
  (let ((value (uiop:getenv "EIKONAL_AGENT_TRUST")))
    (cond ((or (null value) (zerop (length value))) :trusted)
          ((string-equal value "trusted") :trusted)
          ((string-equal value "guarded") :guarded)
          (t (error "EIKONAL_AGENT_TRUST=~s 不是 ~s 里的值。"
                    value +platform-agent-trust-values+)))))

(defun platform-agent-guarded-p ()
  "True when this deployment routes agent eval to a child and asks for loads."
  (eq (platform-agent-trust) :guarded))

(defun platform-image-generation ()
  "这个 image 走到第几代：(:generation N :cold-p 布尔 :truncated 布尔 :loads ...)。

COLD-P 为真表示还没装过任何东西——这个 image 就是源码那一代。  LOADS is
newest-first and bounded by *PLATFORM-IMAGE-LOADS-LIMIT*; TRUNCATED says older
entries were dropped, so the recipe cannot be trusted to reach generation 0.

The plist also carries the U0/U1 view: :MUTATION-GENERATION counts live
definition changes, :DRIFT says why this is no longer the cold source image,
and :SUSPECT is sticky after a timeout/cancel/partial load."
  (let ((state (platform-image-state)))
    (list :generation (getf state :load-generation)
          :cold-p (zerop (getf state :load-generation))
          :truncated (> (getf state :load-generation)
                        (length (getf state :loads)))
          :mutation-generation (getf state :mutation-generation)
          :drift (getf state :drift)
          :suspect (getf state :suspect)
          :mutation-history-count (length (getf state :mutation-history))
          ;; Copy the spine: the caller reads this without the lock.
          :loads (getf state :loads))))

(defun %platform-file-content-hash (path)
  "FNV-1a-64 hex of PATH's UTF-8 contents, or NIL when unreadable."
  (when (and path (probe-file path))
    (handler-case
        (eikonal.util:fnv1a-64-hex
         (uiop:read-file-string path :external-format :utf-8))
      (error () nil))))

(defun %platform-system-component-files (system-name)
  "Every .lisp component file ASDF loaded for SYSTEM-NAME, as namestrings.

This is what makes a system load visible to LISP-STALE: before U5 only the
system name was recorded, so a changed component could not be reported."
  (handler-case
      (let ((system (asdf:find-system system-name nil)))
        (when system
          (let ((paths '()))
            (let ((asd (ignore-errors (asdf:system-source-file system))))
              (when asd (push (namestring asd) paths)))
            (dolist (component (asdf:required-components system))
              (let ((path (ignore-errors (asdf:component-pathname component))))
                (when (and path
                           (string-equal "lisp" (or (pathname-type path) ""))
                           (probe-file path))
                  (push (namestring (probe-file path)) paths))))
            (remove-duplicates paths :test #'equal))))
    (error () nil)))

(defun %platform-record-loaded-file (file hash)
  (setf (gethash file *platform-image-file-hashes*)
        (list :hash hash :loaded-at (get-universal-time))))

(defun platform-note-image-load (kind name)
  "记一次装载，返回新的代数。KIND 是 :system 或 :file，NAME 是系统名/文件路径。

U5: also records a content hash per loaded .lisp, and for a system load every
ASDF component (.lisp) it covers.  Hashing happens before the bookkeeping lock
so a large load does not hold the table while reading files."
  (let ((records
          (unless (search "（失败）" name)
            (case kind
              (:file
               (let ((hash (%platform-file-content-hash name)))
                 (and hash (list (cons (namestring (or (probe-file name) name))
                                       hash)))))
              (:system
               (loop for file in (%platform-system-component-files name)
                     for hash = (%platform-file-content-hash file)
                     when hash collect (cons file hash)))
              (t nil)))))
    (sb-thread:with-mutex (*platform-image-state-lock*)
      (incf *platform-image-generation*)
      (setf *platform-image-drift* :loads)
      (dolist (record records)
        (%platform-record-loaded-file (car record) (cdr record)))
      (push (list :generation *platform-image-generation*
                  :kind kind
                  :name name)
            *platform-image-loads*)
      (when (> (length *platform-image-loads*) *platform-image-loads-limit*)
        (setf *platform-image-loads*
              (subseq *platform-image-loads* 0 *platform-image-loads-limit*)))
      *platform-image-generation*)))

(defun platform-note-image-drift (kind)
  "Record that the image deviated for KIND (:evals/:tests/:replay/:reverted).

Cheap and conservative: a drift value is a reason to distrust \"cold image\",
not an error.  The last reason wins; the counters say how much happened."
  (sb-thread:with-mutex (*platform-image-state-lock*)
    (setf *platform-image-drift* kind))
  kind)

(defun platform-note-image-mutation (kind name &key suspect)
  "Record a live definition/state change, answer the new mutation generation.

KIND is :compile or :eval; NAME is a definition name or a short description.
Any mutation also sets DRIFT :EVALS.  SUSPECT, when given, is a one-line reason
(a timeout/cancel/partial load) and is sticky until restart."
  (sb-thread:with-mutex (*platform-image-state-lock*)
    (incf *platform-image-mutation-generation*)
    (setf *platform-image-drift* :evals)
    (push (list :mutation *platform-image-mutation-generation*
                :kind kind
                :name name
                :at (get-universal-time))
          *platform-image-mutations*)
    (when (> (length *platform-image-mutations*)
             *platform-image-mutations-limit*)
      (setf *platform-image-mutations*
            (subseq *platform-image-mutations* 0
                    *platform-image-mutations-limit*)))
    (when suspect
      (unless *platform-image-suspect*
        (setf *platform-image-suspect*
              (list :reason (princ-to-string suspect)
                    :at (get-universal-time)))))
    *platform-image-mutation-generation*))

(defun platform-note-image-suspect (reason)
  "Keep one sticky SUSPECT reason; later reasons do not overwrite the first.

Answers the suspect plist (existing or new).  Nothing is reset here; a restart
is the only clear."
  (sb-thread:with-mutex (*platform-image-state-lock*)
    (unless *platform-image-suspect*
      (setf *platform-image-suspect*
            (list :reason (princ-to-string reason)
                  :at (get-universal-time))))
    *platform-image-suspect*))

;;; U0: core-vs-source identity, cheap enough for an eval result.
;;;
;;; The whole-tree hash is *not* computed here.  IMAGE-STATUS computes it and
;;; calls PLATFORM-NOTE-IMAGE-SOURCE-HASH; an eval result then reads the cache.
;;; Before the first IMAGE-STATUS the answer is :UNKNOWN, which is honest.

(defun %platform-image-core-paths ()
  "Answer (VALUES CORE META) under the eikonal checkout, or NIL/NIL."
  (let ((root (ignore-errors (platform-eikonal-root))))
    (when root
      (let ((fasl (merge-pathnames "_eikonal-fasl/" root)))
        (values (merge-pathnames "eikonal.core" fasl)
                (merge-pathnames "eikonal.core.meta" fasl))))))

(defun %platform-image-read-core-meta (path)
  (when (and path (probe-file path))
    (handler-case
        (with-open-file (in path :direction :input :external-format :utf-8)
          (let ((*read-eval* nil))
            (read in nil nil)))
      (error () nil))))

(defun platform-image-source-hash ()
  "The cached whole-tree source hash, or :UNKNOWN (see *...-SOURCE-HASH*)."
  *platform-image-source-hash*)

(defun platform-note-image-source-hash (hash)
  "Cache HASH (a string or :UNKNOWN) for later eval-result identities."
  (setf *platform-image-source-hash* (or hash :unknown)))

(defun platform-invalidate-image-source-hash ()
  "Forget the cached whole-tree hash; the next identity reports :UNKNOWN."
  (setf *platform-image-source-hash* :unknown))

(defun image-identity (&key (profile *platform-image-profile*))
  "One plist describing this image, shared by eval/load/test observations.

Cheap fields only: boot mode, per-process id, root, profile, counters, drift,
suspect, core presence and the *cached* source hash.  The full source hash is
computed on demand by IMAGE-STATUS; here it may be :UNKNOWN.

Compatibility: :GENERATION, :LOADED-SYSTEMS and :COLD-P keep their old meaning
for one cycle; new callers should use :LOAD-GENERATION / :LOADED.
"
  (multiple-value-bind (core meta-path) (%platform-image-core-paths)
    (let* ((root (ignore-errors (platform-eikonal-root)))
           (state (platform-image-state))
           (load-generation (getf state :load-generation))
           (loads (getf state :loads))
           (core-exists (and core (not (null (probe-file core)))))
           (meta (and core-exists (%platform-image-read-core-meta meta-path)))
           (source-hash *platform-image-source-hash*)
           (core-stale
             (cond ((not core-exists) t)
                   ((null meta) t)
                   ((eq source-hash :unknown) :unknown)
                   (t (not (equal (getf meta :source-hash) source-hash)))))
           (core-reason
             (cond ((not core-exists) "core 不存在")
                   ((null meta) "core 没有元数据（旧 core 或没写 meta）")
                   ((eq source-hash :unknown) "还没算源码内容哈希")
                   ((not (equal (getf meta :source-hash) source-hash))
                    "core 的源码内容哈希与工作树不同")
                   (t nil))))
      (list :boot-mode *platform-image-boot-mode*
            :image-id *platform-image-id*
            :root (and root (namestring root))
            :profile profile
            :source-hash source-hash
            :core-exists-p (and core-exists t)
            :core-stale-p core-stale
            :core-stale-reason core-reason
            :load-generation load-generation
            :mutation-generation (getf state :mutation-generation)
            :drift (getf state :drift)
            :suspect (getf state :suspect)
            :recipe-truncated-p (> load-generation (length loads))
            :loaded (loop for load in loads
                          collect (list :kind (getf load :kind)
                                        :name (getf load :name)
                                        :generation (getf load :generation)))
            ;; Deprecated compatibility keys (one cycle).
            :generation load-generation
            :cold-p (zerop load-generation)
            :loaded-systems (loop for load in loads
                                  when (eq (getf load :kind) :system)
                                    collect (getf load :name))
            :loaded-files (loop for load in loads
                                when (eq (getf load :kind) :file)
                                  collect (getf load :name))))))


(defun platform-image-checkpoint ()
  "Current generation plus an ordered recipe from cold to it.

The recipe is load order only: it does not restore global variables, open
buffers or evaluation results.  A truncated recipe (:TRUNCATED T) starts too
late; the answer says to rebuild from a restart instead.  RESTART is a human
hint, never an executed command.

U1: the answer is explicitly a :LOAD-RECIPE with :RESTORES all NIL, so it can
no longer be read as an in-image state snapshot.  Mutation history is counted
separately; it is information, not something this recipe can replay."
  (let* ((generation (platform-image-generation))
         (loads (getf generation :loads))
         (recipe (loop for load in (reverse loads)
                       collect (list :kind (getf load :kind)
                                     :name (getf load :name)))))
    (append generation
            (list :kind :load-recipe
                  :restores (list :definitions nil :globals nil :buffers nil)
                  :recipe recipe
                  :image (image-identity)
                  :restart "EIKONAL_RUN=0 ./run.sh"))))

(defun platform-image-loaded-file-names ()
  "Namestrings of files recorded as loaded into this image.

Used by REVERT-LAST-TURN to decide whether restoring a source file has to be
followed by a reload; it is the same table LISP-STALE reads."
  (sb-thread:with-mutex (*platform-image-state-lock*)
    (loop for file being the hash-keys of *platform-image-file-hashes*
          collect file)))

(defun platform-image-stale-files ()
  "Loaded files whose on-disk CONTENT hash no longer matches the loaded hash.

U5: content hash, not mtime, so a same-second rewrite is caught and a file that
was merely touched (same bytes) is not.  Answers only the stale/missing rows:
(:file :loaded-hash :current-hash :loaded-at :status).  A restart clears the
table; a system load records every ASDF .lisp component."
  (let ((rows '()))
    (sb-thread:with-mutex (*platform-image-state-lock*)
      (maphash
       (lambda (file record)
         (let* ((loaded-hash (getf record :hash))
                (exists (not (null (probe-file file))))
                (current (and exists (%platform-file-content-hash file))))
           (cond
             ((not exists)
              (push (list :file file
                          :loaded-hash loaded-hash
                          :current-hash nil
                          :loaded-at (getf record :loaded-at)
                          :status :missing)
                    rows))
             ((not (equal loaded-hash current))
              (push (list :file file
                          :loaded-hash loaded-hash
                          :current-hash current
                          :loaded-at (getf record :loaded-at)
                          :status :stale)
                    rows)))))
       *platform-image-file-hashes*))
    (sort rows #'string< :key (lambda (row) (getf row :file)))))

(defun platform-eikonal-root ()
  "eikonal 仓库根：从 ASDF 的系统源目录往上三级（clim-esa → gui → code → 根）。"
  (let ((dir (with-noted-errors () (asdf:system-source-directory "eikonal.editor"))))
    (when dir
      (uiop:pathname-parent-directory-pathname
       (uiop:pathname-parent-directory-pathname
        (uiop:pathname-parent-directory-pathname dir))))))

(defun platform-workspace-root ()
  "The workspace beside this checkout (eikonal.clim / eikonal.harness live there).

EIKONAL_WORKSPACE overrides it, matching DEV/BOOTSTRAP-BODY.LISP's *WORKSPACE*.
U8 uses this to let LISP-LOAD / compile-file reach sibling checkouts, the same
scope LISP-SOURCE already has, instead of refusing a file the agent just edited."
  (let ((override (uiop:getenv "EIKONAL_WORKSPACE")))
    (handler-case
        (if (and override (plusp (length override)))
            (uiop:ensure-directory-pathname
             (uiop:parse-native-namestring override))
            (uiop:pathname-parent-directory-pathname (platform-eikonal-root)))
      (error () nil))))

(defun platform-lisp-build-system (system &key force)
  "在一次性 SBCL 进程里编译 SYSTEM，返回 (:ok :output :errors)。

只允许 eikonal* 系统；不加载进当前 image。"
  (unless (and (stringp system)
               (let ((name (string-downcase system)))
                 (and (>= (length name) 7)
                      (string= "eikonal" name :end2 7))))
    (error "RUNTIME_COMPILE_REFUSED: 只允许构建 eikonal* 系统，收到 ~s" system))
  (let* ((root (platform-eikonal-root))
         (bootstrap (merge-pathnames "dev/bootstrap.lisp" root))
         (compile-form (format nil "(asdf:compile-system ~s~@[ :force t~])"
                               system (and force t)))
         (command (list "sbcl" "--non-interactive"
                        "--eval" (format nil "(load ~s)" (namestring bootstrap))
                        "--eval" compile-form)))
    (multiple-value-bind (output error-output code)
        (uiop:run-program command
                          :directory root
                          :output :string
                          :error-output :string
                          :ignore-error-status t)
      (let* ((text (concatenate 'string (or output "") (or error-output "")))
             (failed (or (and (integerp code) (not (zerop code)))
                         (search "compilation unit aborted" text)
                         (search "Unhandled " text))))
        (list :system system
              :ok (not failed)
              :exit code
              :output (platform-runtime-truncate text 4000))))))

(defun platform-self-query (op args)
  (case op
    (:lisp-build (platform-lisp-build-system (getf args :system)
                                             :force (getf args :force)))
    (:lisp-generation (append (platform-image-generation)
                              (list :image (image-identity))))
    (:lisp-checkpoint (platform-image-checkpoint))
    (:lisp-stale (platform-image-stale-files))
    (otherwise (error "未知的自举查询：~s" op))))
