;;; 审计：face 注册表、主题加载/启用/停用、继承、变量、用户覆盖与内置主题。
;;;
;;; 回答的问题：
;;;   * 三个内置主题能被发现、加载、停用；
;;;   * 主题按启用顺序叠加，停用后回落到下一层/默认 face；
;;;   * :INHERIT 与 custom-theme-set-variables 生效并能恢复；
;;;   * 用户 set-face-attribute 覆盖主题，reset-face 能撤销；
;;;   * 主题文件按 :*-theme.lisp 发现，坏文件报 theme-load-error；
;;;   * 主题应用到真实窗格时底色的确变了（离屏窗口）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-theme.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.theme" :silent t))

(defun theme-rgb (ink)
  (multiple-value-list (eikonal.clim:color-rgb ink)))

(defun close-frame (frame)
  (ignore-errors (eikonal.clim:frame-exit frame)))

(defun disable-all-themes ()
  (dolist (name (eikonal.theme:custom-enabled-themes))
    (eikonal.theme:disable-theme name)))

;;; ---------------------------------------------------------------------------
;;; 1. 内置主题与查找
;;; ---------------------------------------------------------------------------

(let ((names (eikonal.theme:available-theme-names)))
  (dolist (name '("eikonal-light" "eikonal-dark" "eikonal-contrast"))
    (check (format nil "内置主题 ~a 被发现" name)
           (member name names :test #'equal)
           (format nil "names=~s" names)))
  (check "主题列表有表头与状态"
         (let ((lines (eikonal.theme:theme-summary-lines)))
           (and (search "Name" (first lines))
                (some (lambda (line) (search "available" line)) lines)))))

(check "默认 face 已登记且前景是颜色字符串"
       (let ((face (eikonal.theme:find-face :default)))
         (and face
              (equal (eikonal.theme:face-foreground :default) "#1f2328"))))

;;; ---------------------------------------------------------------------------
;;; 2. 加载 / 叠加 / 停用
;;; ---------------------------------------------------------------------------

(disable-all-themes)
(eikonal.theme:load-theme :eikonal-light)
(check "加载浅色主题"
       (and (eikonal.theme:theme-enabled-p :eikonal-light)
            (equal (eikonal.theme:face-foreground :default) "#1f2328")
            (equal (eikonal.theme:face-background :default) "#ffffff")))
(check "光标 face 来自主题"
       (equal (eikonal.theme:face-background :cursor) "#4778ff"))

;; 三个内置主题的 CUSTOM-THEME-SET-FACES 曾经在 CHAT-CODE 那行提前闭合，后面的
;; CHAT-CODE-HEADER / CHAT-TABLE-* 只是顶层引号表、根本没注册；这里钉住它。
(check "聊天代码卡标题 face 真的注册"
       (equal (eikonal.theme:face-background :chat-code-header) "#ebebeb"))
(check "聊天表格边框 face 真的注册"
       (equal (eikonal.theme:face-foreground :chat-table-border) "#c7c7c7"))

;; 聊天外观是独立主题：只设 presentation，不碰配色；可叠在任何配色主题上。
(eikonal.theme:load-theme :eikonal-chat-dsh)
(check "加载 eikonal-chat-dsh 后有 presentation"
       (and eikonal.chat:*chat-presentation*
            (eikonal.chat:chat-presentation-right-time-p)
            (null (eikonal.chat:chat-presentation-role-header-p :user :text))))
(eikonal.theme:disable-theme :eikonal-chat-dsh)
(check "停用 eikonal-chat-dsh 后回到纯文本"
       (null eikonal.chat:*chat-presentation*))

(eikonal.theme:load-theme :eikonal-dark)
(check "后启用的深色主题覆盖浅色"
       (and (equal (eikonal.theme:face-foreground :default) "#d4d4d4")
            (equal (eikonal.theme:face-background :default) "#1e1e1e")
            (equal (eikonal.theme:custom-enabled-themes)
                   '("eikonal-light" "eikonal-dark"))))

(eikonal.theme:disable-theme :eikonal-dark)
(check "停用深色后回落到浅色"
       (and (equal (eikonal.theme:face-foreground :default) "#1f2328")
            (equal (eikonal.theme:custom-enabled-themes)
                   '("eikonal-light"))))

(disable-all-themes)
(check "全部停用后回到 defface 默认"
       (and (null (eikonal.theme:custom-enabled-themes))
            (equal (eikonal.theme:face-foreground :default) "#1f2328")))

;;; ---------------------------------------------------------------------------
;;; 3. face 继承与变量
;;; ---------------------------------------------------------------------------

(eikonal.theme:defface theme-audit-parent
  '((t (:foreground "#112233")))
  "审计用父 face。")
(eikonal.theme:defface theme-audit-child
  '((t (:inherit theme-audit-parent)))
  "审计用子 face。")
(eikonal.theme:deftheme theme-audit "审计主题。")
(eikonal.theme:custom-theme-set-faces
 'theme-audit
 '(theme-audit-parent ((t (:foreground "#445566")))))
(defvar *theme-audit-variable* 1)
(eikonal.theme:custom-theme-set-variables
 'theme-audit '(*theme-audit-variable* 42))
(eikonal.theme:load-theme :theme-audit)
(check "face :inherit 取到主题里的父 face 颜色"
       (equal (eikonal.theme:face-foreground :theme-audit-child) "#445566"))
(check "主题变量生效"
       (= *theme-audit-variable* 42))
(eikonal.theme:disable-theme :theme-audit)
(check "停用主题后变量恢复到原值"
       (= *theme-audit-variable* 1))

;;; ---------------------------------------------------------------------------
;;; 4. 用户覆盖
;;; ---------------------------------------------------------------------------

(eikonal.theme:set-face-attribute :default nil :foreground "#abcdef")
(check "set-face-attribute 覆盖主题/default"
       (equal (eikonal.theme:face-foreground :default) "#abcdef"))
(eikonal.theme:reset-face :default)
(check "reset-face 撤销用户覆盖"
       (equal (eikonal.theme:face-foreground :default) "#1f2328"))

;;; ---------------------------------------------------------------------------
;;; 5. 主题文件发现与错误
;;; ---------------------------------------------------------------------------

(let* ((root (merge-pathnames
              (format nil "eikonal-theme-audit-~a/" (get-universal-time))
              (uiop:temporary-directory)))
       (path (merge-pathnames "audit-custom-theme.lisp" root))
       (eikonal.theme:*theme-load-path* (list root)))
  (ensure-directories-exist path)
  (with-open-file (out path :direction :output
                            :if-exists :supersede
                            :if-does-not-exist :create)
    (format out "(in-package #:eikonal.theme)~%~
                 (deftheme audit-custom \"审计自定义主题。\")~%~
                 (custom-theme-set-faces 'audit-custom~%~
                   '(default ((t (:background \"#010203\")))))~%~
                 (provide-theme 'audit-custom)~%"))
  (check "自定义主题文件出现在可用列表里"
         (member "audit-custom" (eikonal.theme:available-theme-names)
                 :test #'equal))
  (eikonal.theme:load-theme :audit-custom)
  (check "自定义主题文件加载并覆盖 default"
         (and (eikonal.theme:theme-enabled-p :audit-custom)
              (equal (eikonal.theme:face-background :default) "#010203")))
  (eikonal.theme:disable-theme :audit-custom)

  (let ((bad (merge-pathnames "audit-bad-theme.lisp" root)))
    (with-open-file (out bad :direction :output
                              :if-exists :supersede
                              :if-does-not-exist :create)
      (format out "(in-package #:eikonal.theme)~%(error \"boom\")~%"))
    (check "坏主题文件在 NOERROR 下返回 NIL"
           (null (eikonal.theme:load-theme :audit-bad :noerror t)))
    (check "坏主题文件不带 NOERROR 时报 THEME-LOAD-ERROR"
           (handler-case
               (progn (eikonal.theme:load-theme :audit-bad) nil)
             (eikonal.theme:theme-load-error () t))))
  (ignore-errors (uiop:delete-directory-tree root :validate t)))

;;; ---------------------------------------------------------------------------
;;; 6. 应用到真实窗格（离屏）
;;; ---------------------------------------------------------------------------

(check "主题刷新依赖的布局失效函数已定义"
       (fboundp 'eikonal.editor.base::document-surface-invalidate-layout))

(disable-all-themes)
(let* ((document (eikonal.document:make-text-document "theme"))
       (frame (eikonal.editor.base::open-document-window document)))
  (unwind-protect
       (progn
         (loop repeat 1000
               until (and (eikonal.editor.base::document-window-document-pane frame)
                          (eikonal.editor.base::theme-frame-panes frame))
               do (sleep 0.01))
         (eikonal.theme:load-theme :eikonal-dark)
         (eikonal.editor.base::apply-theme-to-frame frame)
         (check "深色主题把窗格底色换成 #1e1e1e"
                (equal (theme-rgb (eikonal.clim:pane-background
                                   (eikonal.editor.base::document-window-document-pane
                                    frame)))
                       (theme-rgb (eikonal.clim:make-rgb-color
                                   (/ 30 255.0) (/ 30 255.0) (/ 30 255.0))))
                (format nil "~s" (theme-rgb (eikonal.clim:pane-background
                                            (eikonal.editor.base::document-window-document-pane
                                             frame))))))
    (disable-all-themes)
    (close-frame frame)
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------
;;; 7. 聊天绘制点接 face
;;; ---------------------------------------------------------------------------

(disable-all-themes)
(unwind-protect
     (progn
       (eikonal.theme:set-face-attribute :region nil :background "#123456")
       (check "聊天选区底色跟 region face"
              (equal (theme-rgb (eikonal.editor.base::chat-transcript-selection-ink))
                     (theme-rgb (eikonal.clim:make-rgb-color
                                 (/ #x12 255.0) (/ #x34 255.0) (/ #x56 255.0))))
              (format nil "~s" (theme-rgb
                                (eikonal.editor.base::chat-transcript-selection-ink))))
       (eikonal.theme:set-face-attribute :chat-user nil :background "#654321")
       (check "用户消息气泡跟 chat-user face"
              (equal (theme-rgb (eikonal.editor.base::chat-user-message-fill-ink))
                     (theme-rgb (eikonal.clim:make-rgb-color
                                 (/ #x65 255.0) (/ #x43 255.0) (/ #x21 255.0)))))
       (eikonal.theme:set-face-attribute :chat-code nil :background "#abcdef")
       (check "代码块底色跟 chat-code face"
              (equal (theme-rgb (eikonal.editor.base::chat-code-block-ink))
                     (theme-rgb (eikonal.clim:make-rgb-color
                                 (/ #xab 255.0) (/ #xcd 255.0) (/ #xef 255.0)))))
       (eikonal.theme:set-face-attribute :shadow nil :foreground "#111213")
       (check "折叠灰跟 shadow face"
              (equal (theme-rgb (eikonal.editor.base::chat-fold-ink))
                     (theme-rgb (eikonal.clim:make-rgb-color
                                 (/ #x11 255.0) (/ #x12 255.0) (/ #x13 255.0)))))
       (eikonal.theme:set-face-attribute :cursor nil :background "#0f0e0d")
       (check "聊天光标跟 cursor face"
              (equal (theme-rgb (eikonal.editor.base::chat-transcript-cursor-ink))
                     (theme-rgb (eikonal.clim:make-rgb-color
                                 (/ #x0f 255.0) (/ #x0e 255.0) (/ #x0d 255.0)))))
       ;; M-x 浮层的 face 检查随 smex 包迁到 ../eikonal.smex/tests/；
       ;; 核心审计不再加载 smex，也不引用它的内部符号。
       (eikonal.theme:set-face-attribute :error nil :foreground "#0a0b0c")
       (check "缺包对象占位跟 error face"
              (equal (theme-rgb (eikonal.editor.base:foreign-object-ink))
                     (theme-rgb (eikonal.clim:make-rgb-color
                                 (/ #x0a 255.0) (/ #x0b 255.0) (/ #x0c 255.0))))
              (format nil "~s" (theme-rgb (eikonal.editor.base:foreign-object-ink))))
       (eikonal.theme:set-face-attribute :chat-code-border nil :foreground "#010203")
       (check "代码块边框跟 chat-code-border face"
              (equal (theme-rgb (eikonal.editor.base::chat-code-block-border-ink))
                     (theme-rgb (eikonal.clim:make-rgb-color
                                 (/ #x01 255.0) (/ #x02 255.0) (/ #x03 255.0)))))
       (eikonal.theme:set-face-attribute :chat-code-header nil :background "#040506")
       (check "代码块标题条跟 chat-code-header face"
              (equal (theme-rgb (eikonal.editor.base::chat-code-block-header-ink))
                     (theme-rgb (eikonal.clim:make-rgb-color
                                 (/ #x04 255.0) (/ #x05 255.0) (/ #x06 255.0)))))
       (eikonal.theme:set-face-attribute :chat-table-header nil :background "#070809")
       (check "表格表头跟 chat-table-header face"
              (equal (theme-rgb (eikonal.editor.base::chat-table-header-ink))
                     (theme-rgb (eikonal.clim:make-rgb-color
                                 (/ #x07 255.0) (/ #x08 255.0) (/ #x09 255.0)))))
       (eikonal.theme:set-face-attribute :chat-table-border nil :foreground "#0a0b0c")
       (check "表格外框跟 chat-table-border face"
              (equal (theme-rgb (eikonal.editor.base::chat-table-outer-border-ink))
                     (theme-rgb (eikonal.clim:make-rgb-color
                                 (/ #x0a 255.0) (/ #x0b 255.0) (/ #x0c 255.0)))))
       (eikonal.theme:set-face-attribute :chat-composer-border nil :foreground "#0d0e0f")
       (check "输入框边框跟 chat-composer-border face"
              (equal (theme-rgb (eikonal.editor.base::chat-composer-border-ink))
                     (theme-rgb (eikonal.clim:make-rgb-color
                                 (/ #x0d 255.0) (/ #x0e 255.0) (/ #x0f 255.0)))))
       (eikonal.theme:set-face-attribute :error nil :foreground "#112233")
       (check "聊天报错跟 error face"
              (equal (theme-rgb (eikonal.editor.base::chat-error-ink))
                     (theme-rgb (eikonal.clim:make-rgb-color
                                 (/ #x11 255.0) (/ #x22 255.0) (/ #x33 255.0))))))
  (dolist (face '(:region :chat-user :chat-code :shadow :cursor
                              :completion-overlay-border :completion-overlay-selected
                              :chat-code-border :chat-code-header :chat-table-header
                              :chat-table-border :chat-composer-border :error))
    (eikonal.theme:reset-face face))
  (disable-all-themes))

;;; 底部/顶部 info 条走 `mode-line` face，而不是正文的 `default`。
(let ((pane (make-instance 'eikonal.editor.base::info-pane)))
  (check "info-pane 被识别为 mode line"
         (eikonal.editor.base::theme-pane-mode-line-p pane)))

;;; ---------------------------------------------------------------------------
;;; 主题列表改成 read-only document session（Phase G）
;;; ---------------------------------------------------------------------------

(let ((frame (eikonal.editor.base::show-theme-list-window)))
  (unwind-protect
       (progn
         (wait-until (lambda ()
                       (and frame
                            (eikonal.editor.base:document-surface-pane-of-frame
                             frame)
                            (plusp
                             (eikonal.editor.base:document-surface-content-height
                              (eikonal.editor.base:document-surface-pane-of-frame
                               frame))))))
         (check "主题列表窗口是 document surface"
                (typep frame 'eikonal.editor.base::document-editor))
         (let* ((pane (eikonal.editor.base:document-surface-pane-of-frame frame))
                (session (eikonal.editor.base:document-surface-session pane))
                (document (eikonal.base:session-document session)))
           (check "主题列表 session 是只读"
                  (eikonal.base:session-read-only-p session))
           (check "主题列表 mode 是 read-only-document-mode"
                  (eq (eikonal.base:session-mode session)
                      (eikonal.base:find-mode "read-only-document-mode")))
           (check "主题列表 frame 用只读命令表"
                  (eq (eikonal.clim:frame-command-table frame)
                      'eikonal.editor.base::document-surface-table))
           (check "主题列表 document 里有主题名"
                  (search "eikonal-light"
                          (eikonal.document:document-plain-text document)))
           (check "只读主题列表拒绝编辑"
                  (handler-case
                      (progn
                        (eikonal.base:session-edit
                         session :insert-text
                         :range (eikonal.document:make-document-range
                                 (eikonal.document:make-document-position 0 0)
                                 (eikonal.document:make-document-position 0 0))
                         :nodes "X")
                        nil)
                    (eikonal.base:document-operation-not-allowed () t)))))
    (close-frame frame)
    (sleep 0.5)))

;; 2026-11-16：defface 的条件子句是「第一个匹配」而不是「全部合并」。旧实现
;; 把所有匹配子句 plist-merge，末尾的 (t ...) 兜底会把 (background dark) 覆盖掉，
;; 内置 default / mode-line / chat-table-* 的 dark 子句全是死代码。
(let ((spec '((((:background dark)) (:foreground "#dddddd" :background "#111111"))
              (t (:foreground "#222222" :background "#ffffff")))))
  (let ((eikonal.theme::*theme-display-background* :dark))
    (let ((attrs (eikonal.theme::matching-face-attributes spec)))
      (check "defface 暗色子句优先于末尾 t 兜底"
             (and (string= (getf attrs :foreground) "#dddddd")
                  (string= (getf attrs :background) "#111111"))
             (format nil "~s" attrs))))
  (let ((eikonal.theme::*theme-display-background* :light))
    (let ((attrs (eikonal.theme::matching-face-attributes spec)))
      (check "defface 亮色下取 t 兜底"
             (and (string= (getf attrs :foreground) "#222222")
                  (string= (getf attrs :background) "#ffffff"))
             (format nil "~s" attrs)))))

;; 2026-11-16：`<name>.lisp` 也能被发现；主题文件改过再 load-theme 会重读。
(let* ((dir (merge-pathnames "eikonal-theme-audit/" (uiop:temporary-directory)))
       (file (merge-pathnames "foo.lisp" dir))
       (old-path eikonal.theme:*theme-load-path*))
  (ensure-directories-exist file)
  (labels ((write-theme (color)
             (with-open-file (out file :direction :output :if-exists :supersede
                                       :if-does-not-exist :create
                                       :external-format :utf-8)
               (format out "(in-package #:eikonal.theme)~%")
               (format out "(deftheme foo \"audit theme\")~%")
               (format out "(custom-theme-set-faces 'foo '(demo-face ((t (:foreground \"~a\")))))~%"
                       color)
               (format out "(provide-theme 'foo)~%"))))
    (unwind-protect
         (progn
           (write-theme "#112233")
           (setf eikonal.theme:*theme-load-path* (list dir))
           (check "M-x list-themes 认得 <name>.lisp"
                  (member "foo" (eikonal.theme:available-theme-names)
                          :test #'string=)
                  (format nil "~s" (eikonal.theme:available-theme-names)))
           (eikonal.theme:load-theme "foo")
           (check "首次加载：颜色是 #112233"
                  (equal (eikonal.theme:face-attribute 'demo-face :foreground)
                         "#112233"))
           (sleep 1.1)                  ; file-write-date 的 1 秒粒度
           (write-theme "#445566")
           (eikonal.theme:load-theme "foo")
           (check "主题文件改过再 load-theme：重读成 #445566"
                  (equal (eikonal.theme:face-attribute 'demo-face :foreground)
                         "#445566")
                  (format nil "~s" (eikonal.theme:face-attribute 'demo-face :foreground))))
      (ignore-errors (eikonal.theme:disable-theme "foo"))
      (setf eikonal.theme:*theme-load-path* old-path)
      (ignore-errors
       (uiop:delete-directory-tree dir :validate t :if-does-not-exist :ignore)))))

(unless (report-audit :label "主题检查")
  (uiop:quit 1))
