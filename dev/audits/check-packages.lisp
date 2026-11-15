;;; 审计：版本/约束、目录归档、依赖顺序、安装/加载/卸载/升级/删除、selected、主题包与回滚。
;;;
;;;   sbcl --non-interactive --load check-packages.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.package" :silent t)
  (ql:quickload "eikonal.theme" :silent t))

(defun make-package-dir (root directory manifest &key asd theme)
  (let ((dir (merge-pathnames (format nil "archive/~a/" directory) root)))
    (ensure-directories-exist (merge-pathnames "eikonal-package.sexp" dir))
    (with-open-file (out (merge-pathnames "eikonal-package.sexp" dir)
                         :direction :output :if-exists :supersede
                         :if-does-not-exist :create)
      (write manifest :stream out :pretty t)
      (terpri out))
    (when asd
      (with-open-file (out (merge-pathnames asd dir)
                           :direction :output :if-exists :supersede
                           :if-does-not-exist :create)
        (format out "(defsystem ~s)~%" (pathname-name asd))))
    (when theme
      (with-open-file (out (merge-pathnames theme dir)
                           :direction :output :if-exists :supersede
                           :if-does-not-exist :create)
        (format out "(in-package #:eikonal.theme)~%~
                     (deftheme audit-packaged-theme \"packaged\")~%~
                     (custom-theme-set-faces 'audit-packaged-theme~%~
                       '(default ((t (:background \"#0a0b0c\")))))~%~
                     (provide-theme 'audit-packaged-theme)~%")))
    dir))

;;; ---------------------------------------------------------------------------
;;; 1. 版本与约束
;;; ---------------------------------------------------------------------------

(check "版本按数值段比较，1.2 < 1.10"
       (eikonal.package:version< "1.2.0" "1.10.0"))
(check "1.2.0 == 1.2"
       (eikonal.package:version= "1.2.0" "1.2"))
(check "预发布版本早于正式版"
       (eikonal.package:version< "1.0.0-rc1" "1.0.0"))
(check "预发布数字后缀参与比较：rc1 < rc2 < release"
       (and (eikonal.package:version< "1.0.0-rc1" "1.0.0-rc2")
            (eikonal.package:version< "1.0.0-rc2" "1.0.0")
            (eikonal.package:version< "1.0.0-rc2" "1.0.0-rc10")))
(check "预发布数字后缀参与比较：beta2 < beta10"
       (eikonal.package:version< "1.0.0-beta2" "1.0.0-beta10"))
(check "约束 >=1.0.0-rc2 拒绝 1.0.0-rc1"
       (not (eikonal.package:version-requirement-satisfied-p
             "1.0.0-rc1" ">=1.0.0-rc2")))
(check "约束 >=1.0 接受 1.2"
       (eikonal.package:version-requirement-satisfied-p "1.2.0" ">=1.0"))
(check "约束 <2.0 拒绝 2.0"
       (not (eikonal.package:version-requirement-satisfied-p "2.0.0" "<2.0")))
(check "约束 <=2.0 接受 2.0，拒绝 2.1"
       (and (eikonal.package:version-requirement-satisfied-p "2.0.0" "<=2.0")
            (not (eikonal.package:version-requirement-satisfied-p
                  "2.1.0" "<=2.0"))))
(check "约束 >1.0 拒绝 1.0"
       (not (eikonal.package:version-requirement-satisfied-p "1.0" ">1.0")))
(check "精确约束"
       (and (eikonal.package:version-requirement-satisfied-p "1.2" "1.2.0")
            (not (eikonal.package:version-requirement-satisfied-p
                  "1.3" "1.2.0"))))

(check "内置归档只扫描 code/themes/"
       (let ((roots (eikonal.package:builtin-package-roots)))
         (and (= 1 (length roots))
              (search "themes" (namestring (first roots))))))
(check "推荐包集是六包"
       (equal eikonal.package:*recommended-packages*
              '("markdown" "math" "image" "link" "smex" "eikon")))

;;; ---------------------------------------------------------------------------
;;; 2. 目录归档与依赖事务
;;; ---------------------------------------------------------------------------

(let* ((root (merge-pathnames
              (format nil "eikonal-package-audit-~a/" (get-universal-time))
              (uiop:temporary-directory)))
       (archive (merge-pathnames "archive/" root))
       (installed (merge-pathnames "installed/" root))
       (eikonal.package:*package-directory* installed)
       (eikonal.package:*package-archives*
         (list (eikonal.package:make-package-archive
                "builtin"
                :locations (eikonal.package:builtin-package-roots))
               (eikonal.package:make-package-archive
                "audit" :locations (list archive))
               (eikonal.package:make-package-archive
                "indexed"
                :locations (list (merge-pathnames "indexed-archive/" root)))))
       (eikonal.package:*package-selected-packages* '()))
  (unwind-protect
       (progn
         (make-package-dir
          root "base-2.0.0"
          '(:name "base" :version "2.0.0" :summary "base 2"
            :systems ("eikonal.audit.base"))
          :asd "eikonal.audit.base.asd")
         (make-package-dir
          root "base-1.0.0"
          '(:name "base" :version "1.0.0" :summary "base 1"
            :systems ("eikonal.audit.base"))
          :asd "eikonal.audit.base.asd")
         (make-package-dir
          root "legacy-1.0.0"
          '(:name "legacy" :version "1.0.0" :summary "legacy"
            :requires (("base" "<2.0"))
            :systems ("eikonal.audit.legacy"))
          :asd "eikonal.audit.legacy.asd")
         (make-package-dir
          root "batch-app-1.0.0"
          '(:name "batch-app" :version "1.0.0" :summary "batch 1"
            :systems ("eikonal.audit.batch"))
          :asd "eikonal.audit.batch.asd")
         (make-package-dir
          root "batch-app-2.0.0"
          '(:name "batch-app" :version "2.0.0" :summary "batch 2"
            :systems ("eikonal.audit.batch"))
          :asd "eikonal.audit.batch.asd")
         (make-package-dir
          root "app-1.0.0"
          '(:name "app" :version "1.0.0" :summary "app 1"
            :requires (("base" ">=1.0"))
            :systems ("eikonal.audit.app"))
          :asd "eikonal.audit.app.asd")
         (make-package-dir
          root "app-2.0.0"
          '(:name "app" :version "2.0.0" :summary "app 2"
            :requires (("base" ">=2.0"))
            :systems ("eikonal.audit.app"))
          :asd "eikonal.audit.app.asd")
         (make-package-dir
          root "audit-theme-1.0.0"
          '(:name "audit-theme" :version "1.0.0" :kind :theme
            :summary "theme package"
            :themes ("audit-packaged-theme"))
          :theme "audit-packaged-theme-theme.lisp")
         (make-package-dir
          root "cycle-a-1.0.0"
          '(:name "cycle-a" :version "1.0.0"
            :requires (("cycle-b" ">=1.0"))))
         (make-package-dir
          root "cycle-b-1.0.0"
          '(:name "cycle-b" :version "1.0.0"
            :requires (("cycle-a" ">=1.0"))))
         (make-package-dir
          root "broken-1.0.0"
          '(:name "broken" :version "1.0.0"
            :requires (("missing" ">=1.0"))))
         ;; 带运行时清单的包：验证安装 → 运行时登记 → 删除禁用 → 重装重新允许。
         (let ((dir (make-package-dir
                     root "runtime-demo-1.0.0"
                     '(:name "runtime-demo" :version "1.0.0"
                       :summary "runtime package demo"
                       :systems ("eikonal.audit.demo"))
                     :asd "eikonal.audit.demo.asd")))
           (with-open-file (out (merge-pathnames "eikonal-package.sexp" dir)
                                :direction :output :if-exists :supersede
                                :if-does-not-exist :create)
             (write '(:name "runtime-demo" :version "1.0.0" :api-version 3
                      :systems ("eikonal.audit.demo"))
                    :stream out :pretty t)))
         ;; 第二个归档只靠 archive-contents.sexp 指路，验证索引路径。
         (let ((dir (merge-pathnames "indexed-archive/indexed-1.0.0/" root)))
           (ensure-directories-exist (merge-pathnames "eikonal-package.sexp" dir))
           (with-open-file (out (merge-pathnames "eikonal-package.sexp" dir)
                                :direction :output :if-exists :supersede
                                :if-does-not-exist :create)
             (write '(:name "indexed" :version "1.0.0" :summary "indexed"
                      :systems ("eikonal.audit.indexed"))
                    :stream out :pretty t))
           (with-open-file (out (merge-pathnames "archive-contents.sexp"
                                                 (merge-pathnames
                                                  "indexed-archive/" root))
                                :direction :output :if-exists :supersede
                                :if-does-not-exist :create)
             (write '(:format 1
                      :packages ((:name "indexed" :version "1.0.0"
                                  :kind :runtime :summary "indexed"
                                  :systems ("eikonal.audit.indexed")
                                  :directory "indexed-1.0.0")))
                    :stream out :pretty t)))

         (check "归档刷新并发现包"
                (let ((count (eikonal.package:package-refresh-contents)))
                  (and (>= count 8)
                       (member "app" (eikonal.package:package-available-names)
                               :test #'equal))))
         (check "archive-contents.sexp 索引也能发现包"
                (not (null (eikonal.package:package-available-package "indexed"))))
         (eikonal.package:package-install "indexed")
         (check "索引里的包能安装"
                (eikonal.package:package-installed-p "indexed" "1.0.0"))
         (check "内置归档也出现在同一张表里"
                (let ((descriptor (eikonal.package:package-available-package
                                   "eikonal-dark")))
                  (and descriptor
                       (eikonal.package:package-desc-builtin-p descriptor))))
         ;; 安装复制跳过版本库/构建缓存/发布产物。
         (let ((dir (make-package-dir
                     root "skip-demo-1.0.0"
                     '(:name "skip-demo" :version "1.0.0" :summary "skip"
                       :systems ("eikonal.audit.skip"))
                     :asd "eikonal.audit.skip.asd")))
           (dolist (sub '(".git/" "_eikonal-fasl/" "dist/"))
             (ensure-directories-exist (merge-pathnames sub dir)))
           (eikonal.package:package-refresh-contents)
           (eikonal.package:package-install "skip-demo")
           (let ((installed (merge-pathnames
                             "skip-demo-1.0.0/"
                             (eikonal.package:package-directory))))
             (check "安装复制跳过 .git/_eikonal-fasl/dist"
                    (and (not (uiop:directory-exists-p
                               (merge-pathnames ".git/" installed)))
                         (not (uiop:directory-exists-p
                               (merge-pathnames "_eikonal-fasl/" installed)))
                         (not (uiop:directory-exists-p
                               (merge-pathnames "dist/" installed)))
                         (probe-file (merge-pathnames
                                      "eikonal-package.sexp" installed))))))

         ;; 旧 builtin-packages 已删除；内置包安装语义在 P3 重新定义。

         (let ((transaction (eikonal.package:package-compute-transaction '("app"))))
           (check "依赖在前：base 先于 app"
                  (equal (mapcar #'eikonal.package:package-desc-name transaction)
                         '("base" "app")))
           (check "依赖解析选最高满足版本（base 2.0.0）"
                  (equal (eikonal.package:package-desc-version (first transaction))
                         "2.0.0")))

         (let* ((candidates (eikonal.package:package-archive-contents "app"))
                (app-1 (find "1.0.0" candidates
                             :key #'eikonal.package:package-desc-version
                             :test #'equal))
                (descriptor (eikonal.package:package-install app-1)))
           (check "安装 app 返回 app 描述符"
                  (and (equal (eikonal.package:package-desc-name descriptor) "app")
                       (equal (eikonal.package:package-desc-version descriptor) "1.0.0")))
           (check "安装返回的是**已装**描述符（不是归档侧那份）"
                  (and (eikonal.package:package-desc-installed-p descriptor)
                       (let ((directory
                               (namestring
                                (eikonal.package:package-desc-directory descriptor)))
                             (root (namestring
                                    (eikonal.package:package-directory))))
                         (and (search root directory)
                              (not (search "archive/" directory)))))
                  (format nil "~s" (eikonal.package:package-desc-directory descriptor))))
         (check "依赖 base 也装上了"
                (eikonal.package:package-installed-p "base" ">=2.0"))
         (check "selected 只记用户显式装的包，依赖不进"
                (and (member "app" eikonal.package:*package-selected-packages*
                             :test #'equal)
                     (member "indexed" eikonal.package:*package-selected-packages*
                             :test #'equal)
                     (not (member "base" eikonal.package:*package-selected-packages*
                                  :test #'equal))))
         (let ((transaction
                 (eikonal.package:package-compute-transaction '("app" "legacy"))))
           (check "依赖冲突时回溯换版本（base 降到 1.0.0）"
                  (let ((base (find "base" transaction
                                    :key #'eikonal.package:package-desc-name
                                    :test #'equal)))
                    (and base
                         (equal (eikonal.package:package-desc-version base)
                                "1.0.0")))))
         (check "已安装目录是 name-version/"
                (let ((dirs (mapcar (lambda (directory)
                                      (car (last (pathname-directory directory))))
                                    (uiop:subdirectories installed))))
                  (and (member "app-1.0.0" dirs :test #'equal)
                       (member "base-2.0.0" dirs :test #'equal))))
         (check "已安装包在摘要里标 installed"
                (some (lambda (line)
                        (and (search "base" line)
                             (search "installed" line)))
                      (eikonal.package:package-summary-lines)))
         (check "摘要同时列出运行时状态"
                (let ((lines (eikonal.package:package-summary-lines)))
                  (and (some (lambda (line) (search "Runtime" line)) lines)
                       (some (lambda (line)
                               (and (search "base" line)
                                    (search "installed" line)))
                             lines))))

         (check "有依赖者时拒绝删除 base"
                (handler-case
                    (progn (eikonal.package:package-delete "base") nil)
                  (eikonal.package:package-delete-error (condition)
                    (member "app"
                            (eikonal.package:package-delete-error-dependents
                             condition)
                            :test #'equal))))

         (check "依赖成环在解析阶段报 CYCLE"
                (handler-case
                    (progn (eikonal.package:package-install "cycle-a") nil)
                  (eikonal.package:package-cycle-error () t)))
         (check "缺依赖在解析阶段报 DEPENDENCY"
                (handler-case
                    (progn (eikonal.package:package-install "broken") nil)
                  (eikonal.package:package-dependency-error () t)))
         (check "失败的安装没有留下半成品"
                (not (uiop:directory-exists-p
                      (merge-pathnames "cycle-a-1.0.0/" installed))))

         (eikonal.package:package-install "runtime-demo")
         (check "安装运行时包后运行时记录被登记且允许加载"
                (and (eikonal.package:find-runtime-package "runtime-demo")
                     (eikonal.package:package-enabled-p "runtime-demo")))
         (eikonal.package:package-delete "runtime-demo")
         (check "删除运行时包后同名运行时记录被禁用"
                (not (eikonal.package:package-enabled-p "runtime-demo")))
         (eikonal.package:package-install "runtime-demo")
         (check "重装运行时包后运行时记录重新允许加载"
                (eikonal.package:package-enabled-p "runtime-demo"))
         (eikonal.package:package-load "runtime-demo")
         (check "PACKAGE-LOAD 加载运行时并标 loaded"
                (and (eikonal.package:package-loaded-p "runtime-demo")
                     (equal (eikonal.package:package-runtime-status "runtime-demo")
                            "loaded")))
         (eikonal.package:package-unload "runtime-demo")
         (check "PACKAGE-UNLOAD 清掉运行时状态"
                (not (eikonal.package:package-loaded-p "runtime-demo")))

         ;; 启动自动加载：selected 里、未禁用的运行时包。
         (eikonal.package:enable-package "runtime-demo")
         (let ((eikonal.package:*package-selected-packages* '("runtime-demo")))
           (check "自动加载 selected 运行时包"
                  (progn
                    (eikonal.package:package-auto-load :mode :selected)
                    (eikonal.package:package-loaded-p "runtime-demo"))))
         (eikonal.package:enable-package "runtime-demo")
         (let ((eikonal.package:*package-selected-packages* '("runtime-demo")))
           (check "PACKAGE-STARTUP 初始化并按 selected 激活"
                  (progn
                    (eikonal.package:package-startup)
                    (eikonal.package:package-loaded-p "runtime-demo"))))
         (eikonal.package:package-unload "runtime-demo")

         ;; 包菜单：标记安装/删除，execute 批量执行。
         (let ((buffer (eikonal.base:make-empty-standard-buffer)))
           (eikonal.editor.base:set-buffer-mode
            buffer eikonal.editor.base::package-menu-mode nil)
           (eikonal.editor.base::package-menu-render buffer)
           (check "包菜单列出 runtime-demo"
                  (search "runtime-demo" (eikonal.base:buffer-text buffer)))
           (let ((eikonal.editor.base::*package-menu-message-function*
                   (lambda (&rest arguments)
                     (declare (ignore arguments))
                     nil)))
             (flet ((goto (name)
                      (let* ((names (eikonal.editor.base::package-menu-names buffer))
                             (position (position name names :test #'equal)))
                        (when position
                          (eikonal.text.editing:move-cursor-to-line
                           (eikonal.text.editing:point buffer)
                           (1+ position) 0))
                        position)))
               (check "包菜单能找到 runtime-demo 行"
                      (not (null (goto "runtime-demo"))))
               (eikonal.editor.base::package-menu-mark :install buffer)
               (check "包菜单行首显示 install 标记"
                      (search "i" (eikonal.base:buffer-text buffer)))
               (eikonal.editor.base::package-menu-execute-current buffer)
               (check "包菜单批量安装 runtime-demo"
                      (eikonal.package:package-installed-p "runtime-demo"))
               (goto "runtime-demo")
               (eikonal.editor.base::package-menu-mark :delete buffer)
               (eikonal.editor.base::package-menu-execute-current buffer)
               (check "包菜单批量删除 runtime-demo"
                      (not (eikonal.package:package-installed-p "runtime-demo"))))))

         (eikonal.package:package-install "audit-theme")
         (check "主题包安装后主题加载器能看见它"
                (member "audit-packaged-theme"
                        (eikonal.theme:available-theme-names) :test #'equal))
         (check "主题包不会被误登记成运行时包"
                (null (eikonal.package:find-runtime-package "audit-theme")))
         (eikonal.theme:load-theme :audit-packaged-theme)
         (check "从已安装主题包加载并覆盖 default"
                (equal (eikonal.theme:face-background :default) "#0a0b0c"))
         (eikonal.theme:disable-theme :audit-packaged-theme)

         (let ((upgraded (eikonal.package:package-upgrade "app")))
           (check "升级 app 到 2.0.0"
                  (and upgraded
                       (equal (eikonal.package:package-desc-version upgraded)
                              "2.0.0")))
           (check "升级后已装表是 2.0.0"
                  (eikonal.package:package-installed-p "app" "2.0.0"))
           (check "旧 app-1.0.0 目录被清掉"
                  (not (uiop:directory-exists-p
                        (merge-pathnames "app-1.0.0/" installed)))))

         ;; 包菜单批量升级：先装 batch-app 1.0.0，再把所有 newer 标成升级。
         (let ((old (find "1.0.0" (eikonal.package:package-archive-contents "batch-app")
                          :key #'eikonal.package:package-desc-version
                          :test #'equal)))
           (eikonal.package:package-install old))
         (let ((buffer (eikonal.base:make-empty-standard-buffer)))
           (eikonal.editor.base:set-buffer-mode
            buffer eikonal.editor.base::package-menu-mode nil)
           (eikonal.editor.base::package-menu-render buffer)
           (let ((eikonal.editor.base::*package-menu-message-function*
                   (lambda (&rest arguments)
                     (declare (ignore arguments))
                     nil)))
             (eikonal.editor.base::package-menu-mark-all-upgrades buffer)
             (check "包菜单标记所有可升级包"
                    (eq (gethash "batch-app"
                                 (eikonal.editor.base::package-menu-marks buffer))
                        :upgrade))
             (eikonal.editor.base::package-menu-execute-current buffer)
             (check "包菜单批量升级 batch-app 到 2.0.0"
                    (eikonal.package:package-installed-p "batch-app" "2.0.0"))))
         (eikonal.package:package-delete "batch-app")

         (eikonal.package:package-delete "app")
         (check "删除 app 后 base 也可以删"
                (progn (eikonal.package:package-delete "base")
                       (not (eikonal.package:package-installed-p "base"))))
         (check "selected 随删除更新"
                (not (member "app" eikonal.package:*package-selected-packages*
                             :test #'equal))))
    (ignore-errors (uiop:delete-directory-tree root :validate t))))

;;; ---------------------------------------------------------------------------
;;; 安装目录的路径消毒
;;; ---------------------------------------------------------------------------

(check "包名不能逃出安装目录"
       (handler-case
           (progn
             (eikonal.package::%final-directory
              (eikonal.package::%make-package-desc
               :name "../evil" :version "1.0"))
             nil)
         (error () t)))

(check "版本不能含路径分隔符"
       (handler-case
           (progn
             (eikonal.package::%installed-version-directory
              "app" "1.0/../../evil")
             nil)
         (error () t)))

(check "正常名字/版本仍拼出预期目录"
       (search "app-1.0.0"
               (namestring
                (eikonal.package::%installed-version-directory "app" "1.0.0"))))

(unless (report-audit :label "包管理检查")
  (uiop:quit 1))
