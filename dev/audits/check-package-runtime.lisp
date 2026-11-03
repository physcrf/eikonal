;;; 审计：运行时包清单发现、API 版本、生命周期、加载/卸载与公共 API。
;;;   sbcl --non-interactive --load check-package-runtime.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.package" :silent t)
  (ql:quickload "eikonal.api" :silent t))

;; 包源码已迁到同级 checkout；审计直接把它们当开发目录，而不依赖 builtin-packages。
(load (merge-pathnames "../package-workspace.lisp" *load-truename*))
(setf eikonal.package:*package-directories*
      (append (workspace-package-directories)
              eikonal.package:*package-directories*))
(eikonal.package:package-initialize :force t)
(eikonal.package:package-refresh-contents)
(eikonal.package:discover-packages
 :directories eikonal.package:*package-directories*)

;; 审计进程不要把禁用状态写进用户的 ~/.eikonal.d；落盘测试用自己的临时文件。
(setf eikonal.package:*runtime-package-state-file*
      (merge-pathnames "eikonal-audit-runtime-state.sexp"
                       (uiop:temporary-directory)))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

;;; ---------------------------------------------------------------------------
;;; 1. 内置清单发现
;;; ---------------------------------------------------------------------------

(dolist (case '(("math" . "0.3.0") ("image" . "0.3.0") ("markdown" . "0.3.0")))
  (destructuring-bind (name . version) case
    (let ((record (eikonal.package:find-runtime-package name)))
    (check (format nil "内置包 ~a 被发现" name)
           (and record
                (equal (eikonal.package:package-desc-version record) version)
                ;; 三个包用了 v12 的窗口/缓冲区跟 v13 的模式/surface 原语。
                (= (eikonal.package:package-desc-api-version record) 13)
                (eikonal.package:package-desc-directory record)
                (eq (eikonal.package:package-desc-status record) :declared))
           (and record
                (format nil "version=~a api=~a path=~a status=~a"
                        (eikonal.package:package-desc-version record)
                        (eikonal.package:package-desc-api-version record)
                        (eikonal.package:package-desc-directory record)
                        (eikonal.package:package-desc-status record)))))))

(let* ((path (eikonal.package:package-manifest-path
              (eikonal.package:package-desc-directory
               (eikonal.package:find-runtime-package "markdown"))))
       (manifest (eikonal.package:read-package-descriptor path)))
  (check "清单按数据读、字段规范化"
         (and (equal (eikonal.package:package-desc-name manifest) "markdown")
              (equal (eikonal.package:package-desc-systems manifest)
                     '("eikonal.markdown"))
              (equal (eikonal.package:package-desc-modes manifest)
                     '("markdown-mode"))
              (member "md" (eikonal.package:package-desc-file-types manifest)
                      :test #'equal)))
  (check "清单要求 API 13"
         (= (eikonal.package:package-desc-api-version manifest) 13))
  (check "清单文件名首选 eikonal-package.sexp"
         (string= (file-namestring path) "eikonal-package.sexp")))

;;; ---------------------------------------------------------------------------
;;; 2. 用户包目录：只登记，不加载
;;; ---------------------------------------------------------------------------

(let* ((root (merge-pathnames
              (format nil "eikonal-runtime-package-audit-~a/" (get-universal-time))
              (uiop:temporary-directory)))
       (dir (merge-pathnames "demo/" root))
       (manifest (merge-pathnames "eikonal-package.sexp" dir)))
  (ensure-directories-exist manifest)
  (with-open-file (out manifest :direction :output
                                :if-exists :supersede
                                :if-does-not-exist :create)
    (format out "(:name \"audit-demo\"~%~
                  :version \"9.9.9\"~%~
                  :api-version 1~%~
                  :description \"Audit demo package\"~%~
                  :systems (\"eikonal.audit-demo\")~%~
                  :provides (:modes (\"audit-demo-mode\")~%~
                             :file-types (\"auditdemo\")))~%"))
  (eikonal.package:discover-packages :directories (list root))
  (let ((record (eikonal.package:find-runtime-package "audit-demo")))
    (check "用户目录里的清单被登记"
           (and record
                (equal (eikonal.package:package-desc-version record) "9.9.9")
                (equal (eikonal.package:package-desc-systems record)
                       '("eikonal.audit-demo"))
                (equal (eikonal.package:package-desc-modes record)
                       '("audit-demo-mode"))
                (eq (eikonal.package:package-desc-status record) :declared)))
    (check "发现阶段不加载代码（仍只有 :DECLARED）"
           (not (eikonal.package:package-desc-loaded-p record)))))

;;; ---------------------------------------------------------------------------
;;; 3. 生命周期
;;; ---------------------------------------------------------------------------

(let ((initialized nil)
      (torn-down nil))
  (eikonal.package:define-runtime-package "audit-lifecycle"
      :description "Audit lifecycle"
      :version "1.2.3"
      :api-version 1
      :systems nil)
  (eikonal.package:register-package-lifecycle
   "audit-lifecycle"
   :initialize (lambda (record)
                 (setf initialized (eikonal.package:package-desc-name record)))
   :teardown (lambda (record)
               (setf torn-down (eikonal.package:package-desc-name record))))
  (let ((record (eikonal.package:load-package "audit-lifecycle")))
    (check "加载调用 initialize 并置 :LOADED"
           (and (equal initialized "audit-lifecycle")
                (eq (eikonal.package:package-desc-status record) :loaded)
                (eikonal.package:package-desc-loaded-p record))))
  (eikonal.package:unload-package "audit-lifecycle")
  (let ((record (eikonal.package:find-runtime-package "audit-lifecycle")))
    (check "卸载先调用 teardown，再置 :DISABLED / 未加载"
           (and (equal torn-down "audit-lifecycle")
                (eq (eikonal.package:package-desc-status record) :disabled)
                (not (eikonal.package:package-desc-loaded-p record))
                (not (eikonal.package:package-desc-enabled-p record))))))

;;; ---------------------------------------------------------------------------
;;; 3b. 钩子归属：卸载只摘包新加的回调，不碰用户预先挂的
;;; ---------------------------------------------------------------------------

(eikonal.base:define-hook audit-package-hook)
(defun audit-baseline-hook (&rest arguments)
  (declare (ignore arguments)))
(defun audit-plugin-hook (&rest arguments)
  (declare (ignore arguments)))
(eikonal.base:add-hook 'audit-package-hook 'audit-baseline-hook)

(eikonal.package:define-runtime-package "audit-hooks"
    :description "Hook ownership"
    :version "1.0"
    :api-version 1
    :systems nil
    :hooks ("AUDIT-PACKAGE-HOOK"))
(eikonal.package:register-package-lifecycle
 "audit-hooks"
 :initialize (lambda (record)
               (declare (ignore record))
               (eikonal.base:add-hook 'audit-package-hook 'audit-plugin-hook)))
(eikonal.package:load-package "audit-hooks")
(let ((functions (eikonal.base:hook-functions 'audit-package-hook)))
  (check "加载前用户钩子 + 包钩子都在"
         (and (member 'audit-baseline-hook functions :test #'eq)
              (member 'audit-plugin-hook functions :test #'eq))))
(eikonal.package:unload-package "audit-hooks")
(let ((functions (eikonal.base:hook-functions 'audit-package-hook)))
  (check "卸载只摘包新加的回调"
         (and (member 'audit-baseline-hook functions :test #'eq)
              (not (member 'audit-plugin-hook functions :test #'eq)))
         (format nil "~s" functions)))
(eikonal.base:remove-hook 'audit-package-hook 'audit-baseline-hook)

;;; ---------------------------------------------------------------------------
;;; 3d. 卸载的两个边界：没加载过、加载到一半失败
;;; ---------------------------------------------------------------------------
;;;
;;; 旧实现：RETIRE-PACKAGE 在没有 hook 快照时 CLEAR-HOOK（把用户自己挂的也删了）；
;;; UNLOAD-PACKAGE 只在 LOADED-P 为真时调 teardown（加载中途失败留下的 kind/resolver/
;;; provider 永远撤不掉）。两条都在这里钉住。

(eikonal.base:define-hook audit-unloaded-hook)
(defun audit-user-hook-function (&rest arguments)
  (declare (ignore arguments)))
(eikonal.base:add-hook 'audit-unloaded-hook 'audit-user-hook-function)
(eikonal.package:define-runtime-package "audit-never-loaded"
    :description "Never loaded"
    :version "1.0"
    :api-version 1
    :systems nil
    :hooks ("AUDIT-UNLOADED-HOOK"))
(eikonal.package:unload-package "audit-never-loaded")
(check "从未加载过的包卸载不会清空用户钩子"
       (member 'audit-user-hook-function
               (eikonal.base:hook-functions 'audit-unloaded-hook) :test #'eq)
       (format nil "~s" (eikonal.base:hook-functions 'audit-unloaded-hook)))
(eikonal.base:remove-hook 'audit-unloaded-hook 'audit-user-hook-function)

(defvar *audit-partial-torn-down* nil)
(eikonal.package:define-runtime-package "audit-partial-load"
    :description "Fails mid-load"
    :version "1.0"
    :api-version 1
    :systems nil)
(eikonal.package:register-package-lifecycle
 "audit-partial-load"
 :initialize (lambda (record)
               (declare (ignore record))
               (error "加载到一半失败"))
 :teardown (lambda (record)
             (declare (ignore record))
             (setf *audit-partial-torn-down* t)))
(handler-case (eikonal.package:load-package "audit-partial-load")
  (error () nil))
(check "加载失败后 LOADED-P 是 NIL"
       (not (eikonal.package:package-desc-loaded-p
             (eikonal.package:find-runtime-package "audit-partial-load"))))
(eikonal.package:unload-package "audit-partial-load")
(check "加载失败后卸载仍调用 teardown（清掉半截注册）"
       *audit-partial-torn-down*)

;;; ---------------------------------------------------------------------------
;;; 3c. 禁用状态落盘：文件里禁用的包重新登记时仍是禁用
;;; ---------------------------------------------------------------------------

(let ((file (merge-pathnames "audit-runtime-state.sexp"
                             (uiop:temporary-directory))))
  (unwind-protect
       (progn
         (ensure-directories-exist file)
         (with-open-file (out file :direction :output
                                   :if-exists :supersede
                                   :if-does-not-exist :create)
           (format out "(:format 1 :disabled (\"audit-state\"))~%"))
         (let ((eikonal.package:*runtime-package-state-file* file))
           (eikonal.package:load-runtime-package-state :file file)
           (eikonal.package:register-known-package
            '("audit-state" :description "State persistence" :version "1.0"
              :api-version 1 :systems nil))
           (let ((record (eikonal.package:find-runtime-package "audit-state")))
             (check "状态文件里禁用的包重新登记后仍禁用"
                    (and record
                         (not (eikonal.package:package-desc-enabled-p record)))
                    (format nil "enabled=~s"
                            (and record
                                 (eikonal.package:package-desc-enabled-p record)))))
           (eikonal.package:enable-package "audit-state")
           (check "启用包会从状态文件里移除"
                  (not (eikonal.package:runtime-package-state-disabled-p
                        "audit-state")))
           (eikonal.package:disable-package "audit-state")
           (check "禁用包会写进状态文件"
                  (eikonal.package:runtime-package-state-disabled-p
                   "audit-state"))))
    (ignore-errors (delete-file file))
    (ignore-errors (eikonal.package:load-runtime-package-state))))

;;; ---------------------------------------------------------------------------
;;; 3d. 命令清理：清单里的命令在卸载时从命令表里摘掉
;;; ---------------------------------------------------------------------------

(eikonal.editor.base:define-command
    (com-audit-retire-command :name "Audit retire command"
                              :command-table eikonal.editor.base::global-table)
    ()
  nil)
(defun audit-command-present-p (command)
  (let ((found nil))
    (eikonal.clim:map-over-command-table-commands
     (lambda (name) (when (eq name command) (setf found t)))
     'eikonal.editor.base::global-table)
    found))
(check "命令清理前命令在全局表里"
       (audit-command-present-p 'com-audit-retire-command))
(eikonal.package:define-runtime-package "audit-commands"
    :description "Command cleanup"
    :version "1.0"
    :api-version 1
    :systems nil
    :commands ("COM-AUDIT-RETIRE-COMMAND"))
(eikonal.package:load-package "audit-commands")
(eikonal.package:unload-package "audit-commands")
(check "卸载摘掉清单里的命令"
       (not (audit-command-present-p 'com-audit-retire-command)))

;;; ---------------------------------------------------------------------------
;;; 4. API 版本与失败状态
;;; ---------------------------------------------------------------------------

(eikonal.package:define-runtime-package "audit-bad-api"
    :description "Requires a newer runtime API"
    :version "1.0"
    :api-version 999
    :systems nil)

(let ((condition (handler-case
                     (progn (eikonal.package:load-package "audit-bad-api") nil)
                   (eikonal.package:runtime-api-incompatible-error (c) c))))
  (check "API 版本过高被拒绝"
         (typep condition 'eikonal.package:runtime-api-incompatible-error))
  (let ((record (eikonal.package:find-runtime-package "audit-bad-api")))
    (check "API 拒绝后状态是 :FAILED 且带错误说明"
           (and (eq (eikonal.package:package-desc-status record) :failed)
                (eikonal.package:package-desc-error record)))))

(eikonal.package:define-runtime-package "audit-missing-system"
    :description "Missing ASDF system"
    :version "1.0"
    :api-version 1
    :systems ("eikonal.no.such.system"))

(handler-case
    (eikonal.package:load-package "audit-missing-system")
  (error () nil))
(let ((record (eikonal.package:find-runtime-package "audit-missing-system")))
  (check "加载失败时状态是 :FAILED 且错误可查"
         (and (eq (eikonal.package:package-desc-status record) :failed)
              (eikonal.package:package-desc-error record))))

;;; ---------------------------------------------------------------------------
;;; 5. Markdown 包：加载、模式、文件类型、卸载
;;; ---------------------------------------------------------------------------

(let ((record (eikonal.package:load-package "markdown")))

  (check "Markdown 包加载成功"
         (and (eq (eikonal.package:package-desc-status record) :loaded)
              (eikonal.package:package-desc-loaded-p record))))
(check "Markdown 模式登记了"
       (not (null (eikonal.base:find-mode "markdown-mode"))))
(check "'.md' 自动选 Markdown 模式"
       (eq (eikonal.base:find-mode-for-pathname "/tmp/eikonal-audit.md")
           (eikonal.base:find-mode "markdown-mode")))
(check "'.markdown' 也自动选 Markdown 模式"
       (eq (eikonal.base:find-mode-for-pathname "/tmp/eikonal-audit.markdown")
           (eikonal.base:find-mode "markdown-mode")))

(let ((lines (eikonal.package:runtime-package-summary-lines)))
  (check "运行时包摘要包含 Markdown 且标为 loaded"
         (some (lambda (line)
                 (and (search "markdown" line)
                      (search "loaded" line)))
               lines)))

;; markdown 的两个 hook 是在 **ASDF 加载阶段**挂的（mode.lisp 顶层 add-hook）。
;; 清单只声明 markdown-mode-hook；before-save-hook 是全局 hook，由包自己的 lifecycle
;; teardown 精确摘除。这里验加载时确实挂上了、卸载时确实摘掉了 —— 旧实现「加载之后才
;; 快照」，会把它们当成用户函数留下来。
(flet ((hook-has-p (hook name)
         ;; ADD-HOOK 收到的是 #'FUNCTION（函数对象），不是符号；拿 SYMBOL-FUNCTION
         ;; 那个对象去比。
         (let ((function (and (fboundp name) (symbol-function name))))
           (and function
                (member function (eikonal.base:hook-functions hook)
                        :test #'eq)))))
  (check "markdown 加载时挂了 mode / before-save 两个 hook"
         (and (hook-has-p 'eikonal.markdown::markdown-mode-hook
                          'eikonal.markdown::markdown-mode-enter)
              (hook-has-p 'eikonal.base::before-save-hook
                          'eikonal.markdown::markdown-before-save))
         (format nil "~s / ~s"
                 (eikonal.base:hook-functions 'eikonal.markdown::markdown-mode-hook)
                 (eikonal.base:hook-functions 'eikonal.base::before-save-hook))))

(eikonal.package:unload-package "markdown")
(check "卸载后 Markdown 模式不再登记"
       (null (eikonal.base:find-mode "markdown-mode")))
(check "卸载后 '.md' 不再自动选 Markdown 模式"
       (null (eikonal.base:find-mode-for-pathname "/tmp/eikonal-audit.md")))
(flet ((hook-has-p (hook name)
         (let ((function (and (fboundp name) (symbol-function name))))
           (and function
                (member function (eikonal.base:hook-functions hook)
                        :test #'eq)))))
  (check "卸载摘掉 load 时挂的 hook"
         (and (not (hook-has-p 'eikonal.markdown::markdown-mode-hook
                               'eikonal.markdown::markdown-mode-enter))
              (not (hook-has-p 'eikonal.base::before-save-hook
                               'eikonal.markdown::markdown-before-save)))
         (format nil "~s / ~s"
                 (eikonal.base:hook-functions 'eikonal.markdown::markdown-mode-hook)
                 (eikonal.base:hook-functions 'eikonal.base::before-save-hook))))

;; 卸载摘掉了模式/文件类型，但 ASDF 代码还在。重新 enable + load 必须强制重放系统，
;; 否则模式注册回不来。
(eikonal.package:enable-package "markdown")
(eikonal.package:load-package "markdown")
(check "重新启用并加载后 Markdown 模式回来"
       (and (eikonal.base:find-mode "markdown-mode")
            (eq (eikonal.base:find-mode-for-pathname "/tmp/eikonal-audit.md")
                (eikonal.base:find-mode "markdown-mode"))))

;;; ---------------------------------------------------------------------------
;;; 6. 公共 API 包
;;; ---------------------------------------------------------------------------

(dolist (name '("DEFINE-MODE" "DEFINE-FILE-TYPE" "DEFINE-COMMAND" "BIND-KEY"
                ;; T8d-2：视图渲染器已删除，FUNDAMENTAL-VIEW / TEXT-STYLE-FUNCTION 不再导出。
                "DEFINE-RUNTIME-PACKAGE" "RUNTIME-API-VERSION"
                "REGISTER-PACKAGE-LIFECYCLE" "LIST-RUNTIME-PACKAGES"
                "LOAD-PACKAGE" "UNLOAD-PACKAGE"))
  (multiple-value-bind (symbol status)
      (find-symbol name "EIKONAL.API")
    (check (format nil "eikonal.api 导出 ~a" name)
           (and symbol (eq status :external)))))

(check "API document codec：Markdown parse/serialize"
       (let ((source "**bold**"))
         (string= source
                  (eikonal.api:document-serialize
                   (eikonal.api:document-parse source :markdown)
                   :markdown))))

;;; ---------------------------------------------------------------------------
;;; 7. 界面：M-x 命令与列表正文
;;; ---------------------------------------------------------------------------

(let ((names (eikonal.api:command-line-names-of-table
              'eikonal.api:global-table)))
  (dolist (name '("List themes" "Load theme" "Disable theme" "Describe theme"
                  "List packages" "Install package" "Load package"
                  "Unload package" "Delete package" "Upgrade package"
                  "Describe package" "Set package auto-load mode"))
    (check (format nil "M-x 里有 ~a" name)
           (and (member name names :test #'string=) t))))

(let ((text (format nil "~{~a~%~}"
                      (eikonal.package:package-summary-lines))))
  (check "包摘要正文有表头"
         (and (search "Name" text)
              (search "Version" text)
              (search "Runtime" text))))

;;; ---------------------------------------------------------------------------
;;; 8. 公共 API v3/v4：document、渲染器、face、mode 能力与 session
;;; ---------------------------------------------------------------------------

(check "runtime-api-version 是 13"
       (= (eikonal.package:runtime-api-version) 13))
(let ((missing '()))
  (do-external-symbols (symbol (find-package :eikonal.api))
    (unless (or (fboundp symbol)
                (boundp symbol)
                (find-class symbol nil)
                ;; 命令表指称由 DEFINE-COMMAND-TABLE 登记，不是函数/变量/类。
                (member (symbol-name symbol)
                        '("GLOBAL-TABLE" "FUNDAMENTAL-TABLE"
                          "DOCUMENT-SURFACE-TABLE")
                        :test #'string=))
      (push (symbol-name symbol) missing)))
  (check "API 外部符号都有定义"
         (null missing)
         (format nil "~s" (sort missing #'string<))))

(check "API v11 导出 platform-query"
       (fboundp 'eikonal.api:platform-query))
(check "API v11 导出 platform-command"
       (fboundp 'eikonal.api:platform-command))
(check "API v6 导出 typeset-node / 盒构造"
       (and (fboundp 'eikonal.api:typeset-node)
            (fboundp 'eikonal.api:make-box)
            (fboundp 'eikonal.api:box-width)
            (fboundp 'eikonal.api:text-box-offsets)))

(dolist (name '("MODE-DOCUMENT-CAPABILITIES" "MODE-DOCUMENT-EDITABLE-P"
                "MODE-PARSE-DOCUMENT"
                "MODE-SERIALIZE-DOCUMENT" "MODE-ALLOWS-OPERATION-P"
                "DOCUMENT-OPERATION-CAPABILITY" "DOCUMENT-SESSION"
                "MAKE-DOCUMENT-SESSION" "MAKE-BUFFER-DOCUMENT-SESSION"
                "SESSION-EDIT" "SESSION-UNDO" "SESSION-REDO" "SESSION-PARSE"
                "SESSION-SERIALIZE" "ENSURE-DOCUMENT-OPERATION"
                "MAKE-VIEW-STATE" "VIEW-STATE-MARK" "SESSION-OBJECT-AT"
                "DOCUMENT-OPERATION-READ-ONLY-P"
                "TEXT-MODE" "TEXT-DOCUMENT-HAS-OBJECTS"
                "MARK" "MARK-ACTIVE-P" "SITE"
                "CURSOR-LINE-NUMBER" "CURSOR-COLUMN"
                "TREE-DOCUMENT" "TREE-DOCUMENT-LOAD"
                "REGISTER-DOCUMENT-FORMAT" "DOCUMENT-FORMAT-FOR-PATH"
                "MAKE-BLOCK-PAGE"
                "SESSION-READ-ONLY-P"
                "DOCUMENT-OPERATION-NOT-ALLOWED"
                "DOCUMENT-OPERATION-UNSUPPORTED"))
  (multiple-value-bind (symbol status)
      (find-symbol name "EIKONAL.API")
    (check (format nil "eikonal.api 导出 ~a" name)
           (and symbol (eq status :external)))))

(dolist (name '("DEFFACE" "DEFTHEME" "CUSTOM-THEME-SET-FACES"
                "THEME-FACE-INK" "THEME-FACE-TEXT-STYLE" "LOAD-THEME"))
  (multiple-value-bind (symbol status)
      (find-symbol name "EIKONAL.API")
    (check (format nil "eikonal.api 导出 ~a" name)
           (and symbol (eq status :external)))))

(eikonal.api:defface audit-api-face
  '((t (:foreground "#123456")))
  "API face audit.")
(eikonal.api:set-face-attribute :audit-api-face nil :foreground "#654321")
(check "API v3：包能定义 face、覆盖并取到颜色"
       (and (equal (eikonal.api:face-foreground :audit-api-face) "#654321")
            (eikonal.api:theme-face-ink :audit-api-face)))

(dolist (name '("MAKE-TEXT-RUN"
                "DOCUMENT"
                "DOCUMENT-INSERT"
                "DOCUMENT-DELETE"
                "DOCUMENT-REPLACE"
                "DOCUMENT-FRAGMENT"
                "MAKE-DOCUMENT-FRAGMENT"
                "WITH-DOCUMENT-TRANSACTION"
                "DOCUMENT-UNDO"
                "MAKE-SIMPLE-DOCUMENT"
                "BUFFER-FRAGMENT"
                "INSERT-FRAGMENT"
                "BUFFER-DOCUMENT-POSITION"
                "DOCUMENT-FRAGMENT-ORIGINS"
                "KILL-RING-ORIGIN"
                "KILL-RING-CURRENT-ORIGIN"
                "KILL-RING-ORIGIN-DESCRIPTION"
                "OPEN-KILL-RING-ORIGIN"
                "MESSAGE-NODE"
                "CHAT-SESSION-DOCUMENT"
                "OPEN-DOCUMENT-WINDOW"
                "RENDER-CONTEXT"
                "NODE-METRICS"
                "RENDER-NODE"
                "DOCUMENT-PARSE"
                "DOCUMENT-SERIALIZE"
                "BUFFER-LOCAL-VALUE"
                "RICH-TEXT-OBJECT"
                "DOCUMENT-OBJECT-KIND"
                "DOCUMENT-OBJECT-DETAILS"))
  (multiple-value-bind (symbol status) (find-symbol name "EIKONAL.API")
    (check (format nil "eikonal.api 导出 ~a" name)
           (and symbol (eq status :external)))))

(let ((origin (eikonal.api:make-kill-ring-origin
               :name "source" :mode "markdown"
               :start-line 2 :start-column 4
               :end-line 2 :end-column 9)))
  (check "API kill 来源可构造并描述"
         (search "source" (eikonal.api:kill-ring-origin-description origin))))

(let ((document (eikonal.api:make-text-document "ab")))
  (eikonal.api:document-insert
   document
   (eikonal.api:make-document-position 1 0)
   (list (eikonal.api:make-text-run "c")))
  (let ((fragment (eikonal.api:document-fragment
                   document
                   (eikonal.api:make-document-range
                    (eikonal.api:make-document-position 0 0)
                    (eikonal.api:document-end-position document)))))
    (check "API v2：组装/编辑 document"
           (equal (eikonal.api:document-plain-text document) "abc")
           (eikonal.api:document-plain-text document))
    (check "API v2：切出 fragment 并取纯文本"
           (string= (eikonal.api:document-fragment-plain-text fragment) "abc")
           (eikonal.api:document-fragment-plain-text fragment)))
  (check "API v2：document 级撤销"
         (and (eikonal.api:document-undo document)
              (equal (eikonal.api:document-plain-text document) "ab"))
         (eikonal.api:document-plain-text document)))

(eikonal.package:load-package "image")
(eikonal.package:load-package "math")
(let ((rich (eikonal.rich-text:make-rich-text "x" :ink :red))
      (image (eikonal.image:make-image "missing.png" :alt "alt")))
  (check "富文本对象继承内置 rich-text-object 并回答 :RICH-TEXT"
         (and (typep rich 'eikonal.document:rich-text-object)
              (eq (eikonal.document:document-object-kind rich) :rich-text)))
  (check "图片对象回答 :IMAGE，kind 由 image 包登记"
         (and (eq (eikonal.document:document-object-kind image) :image)
              (eikonal.document:document-object-kind-registered-p :image)
              (string= "eikonal.image"
                       (eikonal.document:document-object-kind-package :image))))
  (let ((formula (make-instance 'eikonal.math:formula)))
    (check "公式对象回答 :MATH-FORMULA，kind 由 math 包登记"
           (and (eq (eikonal.document:document-object-kind formula)
                    :math-formula)
                (eikonal.document:document-object-kind-registered-p
                 :math-formula)
                (string= "eikonal.math"
                         (eikonal.document:document-object-kind-package
                          :math-formula))))))

;;; 扩展协议的内省：文档里装的是 FORMULA（不是 FORMULA-NODE），details 必须在它上面
;;; 命中；platform 的节点摘要要带 :formula-path。以前方法只写在 FORMULA-NODE 上，
;;; 文档里永远拿不到这个字段（check-platform-query 的 fake 方法抓不到）。
(let* ((formula (eikonal.math:make-math-formula '(+ x 1)))
       (document (eikonal.document:make-text-document "ab"))
       (node (eikonal.document:make-inline-object formula)))
  (eikonal.document:document-insert
   document (eikonal.document:make-document-position 1 0) (list node))
  (let ((details (eikonal.document:document-object-details formula :offset 3)))
    (check "formula 对象的 details 带 :formula-path"
           (and (member :formula-path details)
                (getf details :formula-path))
           (format nil "~s" details)))
  (let ((row (eikonal.editor.base::platform-node-at document 1 0)))
    (check "platform-node-at 的公式节点带 :formula-path"
           (member :formula-path row)
           (format nil "~s" row))))

;;; 运行时 API 边界：可安装对象包必须声明 eikonal.api，不得再依赖 editor.base /
;;; eikonal.base 内部系统。rich-text 已入核，不再参与这条检查。
(dolist (name '("eikonal.math" "eikonal.image" "eikonal.markdown"))
  (let ((deps (asdf:system-depends-on (asdf:find-system name))))
    (check (format nil "~a 依赖公共 API" name)
           (member "eikonal.api" deps :test #'string=)
           deps)
    (check (format nil "~a 不依赖编辑器内部系统" name)
           (not (intersection deps '("eikonal.editor.base" "eikonal.base")
                              :test #'string=))
           deps)))

;;; K1c-2b：扩展要能自己造 hbox/vbox（子盒树），几何由 typesetting 算。
(check "API 导出 make-hbox / make-vbox / *-from-boxes"
       (and (fboundp 'eikonal.api:make-hbox)
            (fboundp 'eikonal.api:make-vbox)
            (fboundp 'eikonal.api:hbox-from-boxes)
            (fboundp 'eikonal.api:vbox-from-boxes)))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ DONE~%")
(finish-output)
;; 有失败就非零退出：CHECK-ALL 只看退出码，别让断言悄悄红着。
(uiop:quit (if (zerop *failures*) 0 1))
