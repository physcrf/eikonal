;;; 审计：插件清单发现、API 版本、生命周期、加载/卸载与公共 API。
;;;   sbcl --non-interactive --load check-plugins.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.extensions" :silent t)
  (ql:quickload "eikonal.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

;;; ---------------------------------------------------------------------------
;;; 1. 内置清单发现
;;; ---------------------------------------------------------------------------

(dolist (name '("math" "rich-text" "image" "markdown"))
  (let ((extension (eikonal.base:find-extension name)))
    (check (format nil "内置插件 ~a 被发现" name)
           (and extension
                (equal (eikonal.base:extension-version extension) "0.1.0")
                (= (eikonal.base:extension-api-version extension) 2)
                (eikonal.base:extension-path extension)
                (eq (eikonal.base:extension-status extension) :declared))
           (and extension
                (format nil "version=~a api=~a path=~a status=~a"
                        (eikonal.base:extension-version extension)
                        (eikonal.base:extension-api-version extension)
                        (eikonal.base:extension-path extension)
                        (eikonal.base:extension-status extension))))))

(let* ((path (eikonal.extensions:plugin-manifest-path
              (eikonal.base:extension-path
               (eikonal.base:find-extension "markdown"))))
       (manifest (eikonal.extensions:read-plugin-manifest path)))
  (check "清单按数据读、字段规范化"
         (and (equal (getf manifest :name) "markdown")
              (equal (getf manifest :systems) '("eikonal.markdown"))
              (equal (getf manifest :modes) '("markdown-mode"))
              (member "md" (getf manifest :file-types) :test #'equal)))
  (check "清单要求 API 2"
         (= (getf manifest :api-version) 2)))

;;; ---------------------------------------------------------------------------
;;; 2. 用户插件目录：只登记，不加载
;;; ---------------------------------------------------------------------------

(let* ((root (merge-pathnames
              (format nil "eikonal-plugin-audit-~a/" (get-universal-time))
              (uiop:temporary-directory)))
       (dir (merge-pathnames "demo/" root))
       (manifest (merge-pathnames "eikonal-plugin.sexp" dir)))
  (ensure-directories-exist manifest)
  (with-open-file (out manifest :direction :output
                                :if-exists :supersede
                                :if-does-not-exist :create)
    (format out "(:name \"audit-demo\"~%~
                  :version \"9.9.9\"~%~
                  :api-version 1~%~
                  :description \"Audit demo plugin\"~%~
                  :systems (\"eikonal.audit-demo\")~%~
                  :provides (:modes (\"audit-demo-mode\")~%~
                             :file-types (\"auditdemo\")))~%"))
  (eikonal.extensions:discover-plugins :directories (list root))
  (let ((extension (eikonal.base:find-extension "audit-demo")))
    (check "用户目录里的清单被登记"
           (and extension
                (equal (eikonal.base:extension-version extension) "9.9.9")
                (equal (eikonal.base:extension-systems extension)
                       '("eikonal.audit-demo"))
                (equal (eikonal.base:extension-modes extension)
                       '("audit-demo-mode"))
                (eq (eikonal.base:extension-status extension) :declared)))
    (check "发现阶段不加载代码（仍只有 :DECLARED）"
           (not (eikonal.base:extension-loaded-p extension)))))

;;; ---------------------------------------------------------------------------
;;; 3. 生命周期
;;; ---------------------------------------------------------------------------

(let ((initialized nil)
      (torn-down nil))
  (eikonal.base:define-extension "audit-lifecycle"
      :description "Audit lifecycle"
      :version "1.2.3"
      :api-version 1
      :systems nil)
  (eikonal.extensions:register-plugin-lifecycle
   "audit-lifecycle"
   :initialize (lambda (extension)
                 (setf initialized (eikonal.base:extension-name extension)))
   :teardown (lambda (extension)
               (setf torn-down (eikonal.base:extension-name extension))))
  (let ((extension (eikonal.extensions:load-plugin "audit-lifecycle")))
    (check "加载调用 initialize 并置 :LOADED"
           (and (equal initialized "audit-lifecycle")
                (eq (eikonal.base:extension-status extension) :loaded)
                (eikonal.base:extension-loaded-p extension))))
  (eikonal.extensions:unload-plugin "audit-lifecycle")
  (let ((extension (eikonal.base:find-extension "audit-lifecycle")))
    (check "卸载先调用 teardown，再置 :DISABLED / 未加载"
           (and (equal torn-down "audit-lifecycle")
                (eq (eikonal.base:extension-status extension) :disabled)
                (not (eikonal.base:extension-loaded-p extension))
                (not (eikonal.base:extension-enabled-p extension))))))

;;; ---------------------------------------------------------------------------
;;; 4. API 版本与失败状态
;;; ---------------------------------------------------------------------------

(eikonal.base:define-extension "audit-bad-api"
    :description "Requires a newer plugin API"
    :api-version 999
    :systems nil)

(let ((condition (handler-case
                     (progn (eikonal.extensions:load-plugin "audit-bad-api") nil)
                   (eikonal.extensions:plugin-api-incompatible-error (c) c))))
  (check "API 版本过高被拒绝"
         (typep condition 'eikonal.extensions:plugin-api-incompatible-error))
  (let ((extension (eikonal.base:find-extension "audit-bad-api")))
    (check "API 拒绝后状态是 :FAILED 且带错误说明"
           (and (eq (eikonal.base:extension-status extension) :failed)
                (eikonal.base:extension-error extension)))))

(eikonal.base:define-extension "audit-missing-system"
    :description "Missing ASDF system"
    :api-version 1
    :systems ("eikonal.no.such.system"))

(handler-case
    (eikonal.extensions:load-plugin "audit-missing-system")
  (error () nil))
(let ((extension (eikonal.base:find-extension "audit-missing-system")))
  (check "加载失败时状态是 :FAILED 且错误可查"
         (and (eq (eikonal.base:extension-status extension) :failed)
              (eikonal.base:extension-error extension))))

;;; ---------------------------------------------------------------------------
;;; 5. Markdown 插件：加载、模式、文件类型、卸载
;;; ---------------------------------------------------------------------------

(let ((extension (eikonal.extensions:load-plugin "markdown")))
  (check "Markdown 插件加载成功"
         (and (eq (eikonal.base:extension-status extension) :loaded)
              (eikonal.base:extension-loaded-p extension))))
(check "Markdown 模式登记了"
       (not (null (eikonal.base:find-mode "markdown-mode"))))
(check "'.md' 自动选 Markdown 模式"
       (eq (eikonal.base:find-mode-for-pathname "/tmp/eikonal-audit.md")
           (eikonal.base:find-mode "markdown-mode")))
(check "'.markdown' 也自动选 Markdown 模式"
       (eq (eikonal.base:find-mode-for-pathname "/tmp/eikonal-audit.markdown")
           (eikonal.base:find-mode "markdown-mode")))

(let ((lines (eikonal.extensions:plugin-summary-lines)))
  (check "插件摘要包含 Markdown 且标为 loaded"
         (some (lambda (line)
                 (and (search "markdown" line)
                      (search "loaded" line)))
               lines)))

(eikonal.extensions:unload-plugin "markdown")
(check "卸载后 Markdown 模式不再登记"
       (null (eikonal.base:find-mode "markdown-mode")))
(check "卸载后 '.md' 不再自动选 Markdown 模式"
       (null (eikonal.base:find-mode-for-pathname "/tmp/eikonal-audit.md")))

;; 卸载摘掉了模式/文件类型，但 ASDF 代码还在。重新 enable + load 必须强制重放系统，
;; 否则模式注册回不来。
(eikonal.extensions:enable-extension "markdown")
(eikonal.extensions:load-plugin "markdown")
(check "重新启用并加载后 Markdown 模式回来"
       (and (eikonal.base:find-mode "markdown-mode")
            (eq (eikonal.base:find-mode-for-pathname "/tmp/eikonal-audit.md")
                (eikonal.base:find-mode "markdown-mode"))))

;;; ---------------------------------------------------------------------------
;;; 6. 公共 API 包
;;; ---------------------------------------------------------------------------

(dolist (name '("DEFINE-MODE" "DEFINE-FILE-TYPE" "DEFINE-COMMAND" "BIND-KEY"
                "FUNDAMENTAL-VIEW" "TEXT-STYLE-FUNCTION" "REGISTER-PLUGIN-LIFECYCLE"
                "LOAD-PLUGIN" "UNLOAD-PLUGIN"))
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

(let ((names (eikonal.editor.base::command-line-names-of-table
              'eikonal.editor.base::global-table)))
  (dolist (name '("List plugins" "Load plugin" "Unload plugin"))
    (check (format nil "M-x 里有 ~a" name)
           (and (member name names :test #'string=) t))))

(let ((text (eikonal.editor.base::plugin-list-text)))
  (check "插件列表正文有表头与 Markdown"
         (and (search "Name" text)
              (search "markdown" text)
              (search "Version" text))))

(let ((document (eikonal.editor.base::plugin-list-document)))
  (check "插件列表是一个 document（节点序列）"
         (typep document 'eikonal.document:simple-document))
  (check "插件列表的表头行在节点上带样式"
         (let ((first (eikonal.document:document-node-at document 0)))
           (and (eq (eikonal.document:node-kind first) :text)
                (not (null (getf (eikonal.document:node-attributes first)
                                 :text-style))))))
  (check "列表的纯文本就是 document 的投影"
         (string= (eikonal.document:document-plain-text document)
                  (eikonal.editor.base::plugin-list-text))))

;;; ---------------------------------------------------------------------------
;;; 8. 公共 API v2：document 与渲染器
;;; ---------------------------------------------------------------------------

(check "plugin-api-version 是 2"
       (= (eikonal.extensions:plugin-api-version) 2))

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
                "DRAW-DOCUMENT"
                "DOCUMENT-PARSE"
                "DOCUMENT-SERIALIZE"
                "BUFFER-LOCAL-VALUE"
                "RICH-TEXT-OBJECT"
                "MATH-FORMULA-OBJECT"
                "IMAGE-OBJECT"
                "DOCUMENT-OBJECT-KIND"))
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

(eikonal.extensions:load-plugin "rich-text")
(eikonal.extensions:load-plugin "image")
(eikonal.extensions:load-plugin "math")
(let ((rich (eikonal.rich-text:make-rich-text "x" :ink :red))
      (image (eikonal.image:make-image "missing.png" :alt "alt")))
  (check "富文本对象继承内置 rich-text-object 并回答 :RICH-TEXT"
         (and (typep rich 'eikonal.document:rich-text-object)
              (eq (eikonal.document:document-object-kind rich) :rich-text)))
  (check "图片对象继承内置 image-object 并回答 :IMAGE"
         (and (typep image 'eikonal.document:image-object)
              (eq (eikonal.document:document-object-kind image) :image)))
  (let ((formula (make-instance 'eikonal.math:formula)))
    (check "公式对象继承内置 math-formula-object 并回答 :MATH-FORMULA"
           (and (typep formula 'eikonal.document:math-formula-object)
                (eq (eikonal.document:document-object-kind formula)
                    :math-formula)))))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ DONE~%")
(finish-output)
