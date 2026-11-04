;;; 审计：包锁文件 package-lock.sexp 的格式、原子写、启动检查与安装联动。
;;;
;;;   sbcl --non-interactive --load check-package-lock.lisp
;;;
;;; 覆盖：空锁/round-trip、排序稳定、原子写失败保留旧文件、版本/依赖/系统漂移、
;;; 缺包、锁里缺记录、禁用包、安装/升级/删除自动刷新、启动时只警告不阻断。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.package" :silent t)
  (ql:quickload "bordeaux-threads" :silent t))

;;; ---------------------------------------------------------------------------
;;; 测试数据与读取工具
;;; ---------------------------------------------------------------------------

(defun make-package-dir (root directory manifest &key asd)
  (let ((dir (merge-pathnames (format nil "archive/~a/" directory) root)))
    (ensure-directories-exist (merge-pathnames "eikonal-package.sexp" dir))
    (with-open-file (out (merge-pathnames "eikonal-package.sexp" dir)
                         :direction :output :if-exists :supersede
                         :if-does-not-exist :create
                         :external-format :utf-8)
      (write manifest :stream out :pretty t)
      (terpri out))
    (when asd
      (with-open-file (out (merge-pathnames asd dir)
                           :direction :output :if-exists :supersede
                           :if-does-not-exist :create
                           :external-format :utf-8)
        (format out "(defsystem ~s)~%" (pathname-name asd))))
    dir))

(defun read-lock-form ()
  (eikonal.package::read-sexp-data
   (eikonal.package:package-lock-file)
   :package (find-package '#:cl-user)))

(defun lock-views ()
  "锁记录化成可 EQUAL 比较的视图；用于 round-trip 与排序检查。"
  (mapcar (lambda (entry)
            (list (eikonal.package:package-lock-entry-name entry)
                  (eikonal.package:package-lock-entry-version entry)
                  (eikonal.package:package-lock-entry-systems entry)
                  (mapcar (lambda (requirement)
                            (list
                             (eikonal.package:package-requirement-name requirement)
                             (eikonal.package:normalize-version-requirement
                              (eikonal.package:package-requirement-version
                               requirement))))
                          (eikonal.package:package-lock-entry-requires entry))))
          (eikonal.package:package-lock-entries
           (eikonal.package:package-read-lock))))

(defun lock-entry-view (name)
  (find name (lock-views) :key #'first :test #'string=))

(defun issue-with-p (report kind name)
  (find-if (lambda (issue)
             (and (eq (eikonal.package:package-lock-issue-kind issue) kind)
                  (string= (eikonal.package:package-lock-issue-name issue)
                           name)))
           (eikonal.package:package-lock-report-issues report)))

(defun write-lock-form (form)
  (eikonal.package::%write-sexp-data-atomically
   (eikonal.package:package-lock-file) form))

(defun modify-lock-entry (name mutator)
  (let* ((form (read-lock-form))
         (packages (mapcar (lambda (entry)
                             (if (string= name (getf entry :name))
                                 (funcall mutator (copy-list entry))
                                 entry))
                           (getf form :packages))))
    (write-lock-form
     (list :format (getf form :format)
           :generated (getf form :generated)
           :packages packages))))

(defun startup-output ()
  "跑一次 PACKAGE-STARTUP（:none），返回输出的字符串与捕获的 warning。"
  (let ((stream (make-string-output-stream))
        (warnings '()))
    (handler-bind ((warning (lambda (condition)
                              (push (princ-to-string condition) warnings)
                              (muffle-warning condition))))
      (let ((eikonal.package::*package-startup-done-p* nil)
            (eikonal.package:*package-auto-load-mode* :none)
            (eikonal.package::*package-auto-load-state-loaded-p* t)
            (*standard-output* stream))
        (eikonal.package:package-startup)))
    (values (get-output-stream-string stream) warnings)))

(defun file-text (path)
  (uiop:read-file-string path :external-format :utf-8))

;;; ---------------------------------------------------------------------------
;;; 临时安装目录
;;; ---------------------------------------------------------------------------

(let* ((root (merge-pathnames
              (format nil "eikonal-package-lock-audit-~a/" (get-universal-time))
              (uiop:temporary-directory)))
       (archive (merge-pathnames "archive/" root))
       (installed (merge-pathnames "installed/" root))
       (eikonal.package:*package-directory* installed)
       (eikonal.package:*package-directories* (list installed))
       (eikonal.package:*package-archives*
         (list (eikonal.package:make-package-archive
                "audit" :locations (list archive))))
       (eikonal.package:*package-selected-packages* '())
       (eikonal.package:*runtime-package-state-file*
         (merge-pathnames "runtime-packages.sexp" root))
       (eikonal.package::*package-lock-clock*
         (lambda () (encode-universal-time 0 0 12 1 1 2026 0))))
  (unwind-protect
       (progn
         (make-package-dir
          root "base-2.0.0"
          '(:name "base" :version "2.0.0" :summary "base"
            :systems ("eikonal.audit.lock.base"))
          :asd "eikonal.audit.lock.base.asd")
         (make-package-dir
          root "app-1.0.0"
          '(:name "app" :version "1.0.0" :summary "app 1"
            :requires (("base" ">=1.0"))
            :systems ("eikonal.audit.lock.app"))
          :asd "eikonal.audit.lock.app.asd")
         (make-package-dir
          root "app-2.0.0"
          '(:name "app" :version "2.0.0" :summary "app 2"
            :requires (("base" ">=2.0"))
            :systems ("eikonal.audit.lock.app"))
          :asd "eikonal.audit.lock.app.asd")
         (make-package-dir
          root "alpha-1.0.0"
          '(:name "alpha" :version "1.0.0" :summary "alpha"
            :systems ("eikonal.audit.lock.alpha"))
          :asd "eikonal.audit.lock.alpha.asd")
         (make-package-dir
          root "zeta-1.0.0"
          '(:name "zeta" :version "1.0.0" :summary "zeta"
            :systems ("eikonal.audit.lock.zeta"))
          :asd "eikonal.audit.lock.zeta.asd")
         (make-package-dir
          root "lock-runtime-1.0.0"
          '(:name "lock-runtime" :version "1.0.0" :api-version 5
            :summary "runtime package for lock audit"
            :systems ("eikonal.audit.lock.runtime"))
          :asd "eikonal.audit.lock.runtime.asd")

         (eikonal.package:package-initialize :force t)
         (eikonal.package:package-refresh-contents)
         (eikonal.package:discover-packages)

         ;; 1. 缺锁文件：检查不报错，启动提示「未生成」。
         (let* ((stream (make-string-output-stream))
                (report (eikonal.package:package-check-lock :stream stream))
                (text (get-output-stream-string stream)))
           (check "缺锁文件时 VERIFY 返回 :MISSING"
                  (eq (eikonal.package:package-lock-report-status report)
                      :missing))
           (check "缺锁文件时启动只提示未生成"
                  (and (search "未生成锁文件" text)
                       (not (search "WARNING" text)))))

         ;; 2. 空安装表的锁：格式、时间、round-trip。
         (eikonal.package:package-write-lock)
         (check "WRITE-LOCK 写出 package-lock.sexp"
                (probe-file (eikonal.package:package-lock-file)))
         (let* ((lock (eikonal.package:package-read-lock))
                (form (read-lock-form)))
           (check "锁文件 :FORMAT 是 1"
                  (eql (eikonal.package:package-lock-format lock) 1))
           (check "锁文件有字符串生成时间"
                  (and (stringp (eikonal.package:package-lock-generated lock))
                       (plusp (length (eikonal.package:package-lock-generated
                                       lock)))))
           (check "空安装表写 :PACKAGES NIL 且读得回来"
                  (and (null (eikonal.package:package-lock-entries lock))
                       (null (getf form :packages)))))
         (check "空锁 VERIFY 是 :OK"
                (eq (eikonal.package:package-lock-report-status
                     (eikonal.package:package-verify-lock))
                    :ok))

         ;; 3. 安装后自动写锁，记录按包名排序且有 systems/requires。
         (let ((app-1 (find "1.0.0"
                            (eikonal.package:package-archive-contents "app")
                            :key #'eikonal.package:package-desc-version
                            :test #'equal)))
           (eikonal.package:package-install app-1))
         (eikonal.package:package-install "alpha")
         (eikonal.package:package-install "zeta")
         (let* ((views (lock-views))
                (names (mapcar #'first views))
                (app (lock-entry-view "app")))
           (check "安装后锁文件自动出现 app/base/alpha/zeta"
                  (equal names '("alpha" "app" "base" "zeta")))
           (check "锁记录按包名排序稳定"
                  (equal names (sort (copy-list names) #'string-lessp)))
           (check "app 记录含版本/系统/依赖"
                  (and app
                       (equal (second app) "1.0.0")
                       (equal (third app) '("eikonal.audit.lock.app"))
                       (equal (fourth app) '(("base" ">=1.0"))))))
         (check "安装后 VERIFY 是 :OK"
                (eq (eikonal.package:package-lock-report-status
                     (eikonal.package:package-verify-lock))
                    :ok))

         ;; 4. round-trip 与字节稳定：固定时钟后两次写应完全一致。
         (let ((before (lock-views))
               (text (file-text (eikonal.package:package-lock-file))))
           (eikonal.package:package-write-lock)
           (check "锁文件 round-trip 保持记录"
                  (equal before (lock-views)))
           (check "固定时钟后两次写字节稳定（排序稳定）"
                  (string= text (file-text (eikonal.package:package-lock-file)))))
         (check "写锁后没有遗留临时文件"
                (null (directory (merge-pathnames
                                  ".package-lock-*.tmp" installed))))

         ;; 5. 原子写：注入 rename 前失败，旧文件不动、临时文件清掉。
         (let* ((path (merge-pathnames "atomic-test.sexp" installed))
                (original '(:format 1 :generated "x" :packages ())))
           (eikonal.package::%write-sexp-data-atomically path original)
           (let ((failed
                   (handler-case
                       (progn
                         (eikonal.package::%write-sexp-data-atomically
                          path
                          '(:format 1 :generated "y" :packages ())
                          :before-rename
                          (lambda (temporary)
                            (declare (ignore temporary))
                            (error "audit injected failure")))
                         nil)
                     (error () t))))
             (check "原子写失败时旧锁原样保留"
                    (and failed
                         (equal (eikonal.package::read-sexp-data
                                 path :package (find-package '#:cl-user))
                                original)))
             (check "原子写失败不留临时文件"
                    (null (directory (merge-pathnames
                                      ".atomic-test-*.tmp" installed))))))

         ;; 6. 版本/依赖/系统漂移：stale，且报告具体 issue。
         (modify-lock-entry "app" (lambda (entry)
                                     (setf (getf entry :version) "9.9.9")
                                     entry))
         (let ((report (eikonal.package:package-verify-lock)))
           (check "版本与锁不一致 → :STALE"
                  (eq (eikonal.package:package-lock-report-status report)
                      :stale))
           (check "报告版本不一致 issue"
                  (not (null (issue-with-p report :version-mismatch "app")))))
         (eikonal.package:package-write-lock)

         (modify-lock-entry "app"
                            (lambda (entry)
                              (setf (getf entry :requires) '(("base" ">=9.0")))
                              entry))
         (let ((report (eikonal.package:package-verify-lock)))
           (check "依赖与锁不一致 → :STALE"
                  (not (null (issue-with-p report :requires-mismatch "app")))))
         (eikonal.package:package-write-lock)

         (modify-lock-entry "app"
                            (lambda (entry)
                              (setf (getf entry :systems)
                                    '("eikonal.audit.lock.other"))
                              entry))
         (let ((report (eikonal.package:package-verify-lock)))
           (check "系统与锁不一致 → :STALE"
                  (not (null (issue-with-p report :systems-mismatch "app")))))
         (eikonal.package:package-write-lock)

         ;; 7. 缺包：锁里有、安装目录里没有；启动报告要点名，不静默。
         (let* ((form (read-lock-form))
                (ghost '(:name "ghost" :version "0.1.0"
                         :systems ("eikonal.audit.lock.ghost")
                         :requires ())))
           (write-lock-form
            (list :format (getf form :format)
                  :generated (getf form :generated)
                  :packages (append (getf form :packages) (list ghost)))))
         (let* ((report (eikonal.package:package-verify-lock))
                (stream (make-string-output-stream))
                (startup (let ((*standard-output* stream))
                           (eikonal.package:package-check-lock))))
           (declare (ignore startup))
           (check "锁里有但未安装 → 缺包 issue"
                  (not (null (issue-with-p report :missing-package "ghost"))))
           (check "启动报告明确点名缺包"
                  (let ((text (get-output-stream-string stream)))
                    (and (search "WARNING" text)
                         (search "缺包" text)
                         (search "ghost" text)))))
         (eikonal.package:package-write-lock)

         ;; 8. 锁里缺记录：已安装、锁里没有。
         (let* ((form (read-lock-form))
                (packages (remove-if (lambda (entry)
                                       (string= "zeta" (getf entry :name)))
                                     (getf form :packages))))
           (write-lock-form
            (list :format (getf form :format)
                  :generated (getf form :generated)
                  :packages packages)))
         (let ((report (eikonal.package:package-verify-lock)))
           (check "已安装但锁里没有 → 缺记录 issue"
                  (not (null (issue-with-p report :missing-lock-entry "zeta")))))
         (eikonal.package:package-write-lock)

         ;; 9. 禁用包：锁里有、状态被禁用，启动报告要点名。
         (eikonal.package:package-install "lock-runtime")
         (check "运行时包安装后进入锁"
                (not (null (lock-entry-view "lock-runtime"))))
         (eikonal.package:disable-package "lock-runtime")
         (let* ((report (eikonal.package:package-verify-lock))
                (stream (make-string-output-stream)))
           (eikonal.package:package-check-lock :stream stream)
           (check "禁用包 → 禁用 issue"
                  (not (null (issue-with-p report :disabled-package
                                           "lock-runtime"))))
           (check "启动报告明确点名禁用包"
                  (let ((text (get-output-stream-string stream)))
                    (and (search "WARNING" text)
                         (search "禁用包" text)
                         (search "lock-runtime" text)))))
         (eikonal.package:enable-package "lock-runtime")
         (check "重新启用后 VERIFY 恢复 :OK"
                (eq (eikonal.package:package-lock-report-status
                     (eikonal.package:package-verify-lock))
                    :ok))

         ;; 10. 启动接线：正常锁输出 ok；缺锁输出未生成；都不阻断。
         (let ((text (startup-output)))
           (check "启动检查正常锁输出 status=ok"
                  (search "PACKAGE-LOCK status=ok" text)))
         (ignore-errors (delete-file (eikonal.package:package-lock-file)))
         (let ((text (startup-output)))
           (check "启动检查缺锁只输出未生成"
                  (and (search "status=missing" text)
                       (search "未生成锁文件" text))))
         (eikonal.package:package-write-lock)

         ;; 11. 坏格式：:INVALID，不崩、不阻断。
         (write-lock-form '(:format 99 :generated "x" :packages ()))
         (let* ((report (eikonal.package:package-verify-lock))
                (stream (make-string-output-stream)))
           (eikonal.package:package-check-lock :stream stream)
           (check "不支持的格式 → :INVALID"
                  (eq (eikonal.package:package-lock-report-status report)
                      :invalid))
           (check "坏锁启动只警告"
                  (search "WARNING" (get-output-stream-string stream))))
         (eikonal.package:package-write-lock)

         ;; 12. 升级/删除自动刷新锁。
         (eikonal.package:package-upgrade "app")
         (check "升级后锁记录版本同步"
                (equal (second (lock-entry-view "app")) "2.0.0"))
         (check "升级后 VERIFY 是 :OK"
                (eq (eikonal.package:package-lock-report-status
                     (eikonal.package:package-verify-lock))
                    :ok))
         (eikonal.package:package-delete "app")
         (check "删除后锁里移除 app"
                (null (lock-entry-view "app")))
         (check "删除后 VERIFY 是 :OK"
                (eq (eikonal.package:package-lock-report-status
                     (eikonal.package:package-verify-lock))
                    :ok))

         ;; 14. 并发写：两个线程同时写不同的锁内容，最终文件必须是其中一份完整数据。
         ;; 同目录临时文件 + rename 保证不会出现半截文件；20 轮里读到任何第三种内容
         ;; 都算「原子性没有兑现」。
         (let* ((path (merge-pathnames "concurrent-lock.sexp" installed))
                (data-a '(:format 1 :generated "a" :packages (("a" "1" nil nil))))
                (data-b '(:format 1 :generated "b" :packages (("b" "2" nil nil))))
                (ok t))
           (eikonal.package::%write-sexp-data-atomically path data-a)
           (dotimes (round 20)
             (declare (ignore round))
             (mapc #'bt:join-thread
                   (list (bt:make-thread
                          (lambda ()
                            (eikonal.package::%write-sexp-data-atomically path data-a)))
                         (bt:make-thread
                          (lambda ()
                            (eikonal.package::%write-sexp-data-atomically path data-b)))))
             (let ((value (eikonal.package::read-sexp-data
                           path :package (find-package '#:cl-user))))
               (unless (or (equal value data-a) (equal value data-b))
                 (setf ok nil))))
           (check "两个线程并发写锁：最终文件总是完整的一份（20 轮）" ok)
           (check "并发写不遗留临时文件"
                  (null (directory (merge-pathnames ".concurrent-lock-*.tmp" installed)))))

         ;; 13. M-x 入口存在。
         (check "M-x package-write-lock 命令存在"
                (fboundp (find-symbol "PACKAGE-WRITE-LOCK"
                                      "EIKONAL.EDITOR.BASE")))
         (check "M-x package-verify-lock 命令存在"
                (fboundp (find-symbol "PACKAGE-VERIFY-LOCK"
                                      "EIKONAL.EDITOR.BASE"))))
    (report-audit :label "包锁检查")
    (ignore-errors (uiop:delete-directory-tree root :validate t))
    (uiop:quit (if (zerop *failures*) 0 1))))
