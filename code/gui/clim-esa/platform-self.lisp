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

(defun platform-eikonal-root ()
  "eikonal 仓库根：从 ASDF 的系统源目录往上三级（clim-esa → gui → code → 根）。"
  (let ((dir (ignore-errors (asdf:system-source-directory "eikonal.editor"))))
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
    (otherwise (error "未知的自举查询：~s" op))))
