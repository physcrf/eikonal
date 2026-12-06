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

(defparameter *platform-image-loads-limit* 64
  "Keep this many load records; generation can exceed it (then the recipe is
truncated and must not be presented as complete).")

(defvar *platform-image-loads* '()
  "装过什么，最新的在前：(:generation N :kind :system/:file :name \"...\")。")

(defvar *platform-image-file-times* (make-hash-table :test #'equal)
  "已成功装过的文件 → 装载时的 file-write-date；LISP-STALE 用它找过期定义。")

(defvar *platform-image-state-lock*
  (sb-thread:make-mutex :name "eikonal image state")
  "Guards the generation counter, the load list and the stale table.

Loads run on the caller's thread (worker, frame or the socket thread) while
LISP-STALE reads the hash table from another one.  SBCL hash tables tolerate
concurrent readers but not a writer; two overlapping loads could corrupt the
table or leave a half-updated recipe.")

(defun platform-image-generation ()
  "这个 image 走到第几代：(:generation N :cold-p 布尔 :truncated 布尔 :loads ...)。

COLD-P 为真表示还没装过任何东西——这个 image 就是源码那一代。  LOADS is
newest-first and bounded by *PLATFORM-IMAGE-LOADS-LIMIT*; TRUNCATED says older
entries were dropped, so the recipe cannot be trusted to reach generation 0."
  (sb-thread:with-mutex (*platform-image-state-lock*)
    (list :generation *platform-image-generation*
          :cold-p (zerop *platform-image-generation*)
          :truncated (> *platform-image-generation*
                         (length *platform-image-loads*))
          ;; Copy the spine: the caller reads this without the lock.
          :loads (copy-list *platform-image-loads*))))

(defun platform-note-image-load (kind name)
  "记一次装载，返回新的代数。KIND 是 :system 或 :file，NAME 是系统名/文件路径。"
  (sb-thread:with-mutex (*platform-image-state-lock*)
    (incf *platform-image-generation*)
    (when (and (eq kind :file)
               (not (search "（失败）" name)))
      (let ((date (ignore-errors (file-write-date name))))
        (when date
          (setf (gethash name *platform-image-file-times*) date))))
    (push (list :generation *platform-image-generation*
                :kind kind
                :name name)
          *platform-image-loads*)
    (when (> (length *platform-image-loads*) *platform-image-loads-limit*)
      (setf *platform-image-loads*
            (subseq *platform-image-loads* 0 *platform-image-loads-limit*)))
    *platform-image-generation*))

(defun platform-image-checkpoint ()
  "Current generation plus an ordered recipe from cold to it.

The recipe is load order only: it does not restore global variables, open
buffers or evaluation results.  A truncated recipe (:TRUNCATED T) starts too
late; the answer says to rebuild from a restart instead.  RESTART is a human
hint, never an executed command."
  (let* ((generation (platform-image-generation))
         (loads (getf generation :loads))
         (recipe (loop for load in (reverse loads)
                       collect (list :kind (getf load :kind)
                                     :name (getf load :name)))))
    (append generation
            (list :recipe recipe
                  :restart "EIKONAL_RUN=0 ./run.sh"))))

(defun platform-image-stale-files ()
  "Loaded files whose on-disk mtime is newer than the mtime at load time.

This is deliberately narrow: it answers \"which kept definitions may be older
than the file\", not \"is every source file loaded\".  A restart clears the
table; a file loaded through LISP-LOAD-FILE / LISP-COMPILE-LOAD / replace-form's
LOAD is recorded by PLATFORM-NOTE-IMAGE-LOAD."
  (let ((rows '()))
    (sb-thread:with-mutex (*platform-image-state-lock*)
      (maphash
       (lambda (file loaded-at)
         (let ((current (ignore-errors (file-write-date file))))
           (when (or (null current) (> current loaded-at))
             (push (list :file file
                         :loaded-at loaded-at
                         :current-at (or current 0)
                         :status (if current :stale :missing))
                   rows))))
       *platform-image-file-times*))
    (sort rows #'string< :key (lambda (row) (getf row :file)))))

(defun platform-eikonal-root ()
  "eikonal 仓库根：从 ASDF 的系统源目录往上三级（clim-esa → gui → code → 根）。"
  (let ((dir (with-noted-errors () (asdf:system-source-directory "eikonal.editor"))))
    (when dir
      (uiop:pathname-parent-directory-pathname
       (uiop:pathname-parent-directory-pathname
        (uiop:pathname-parent-directory-pathname dir))))))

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
    (:lisp-generation (platform-image-generation))
    (:lisp-checkpoint (platform-image-checkpoint))
    (:lisp-stale (platform-image-stale-files))
    (otherwise (error "未知的自举查询：~s" op))))
