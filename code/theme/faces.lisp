;;; 2026-11-02 LF1：本文件保留 FACE 结构、错误条件、规格规范化与显示条件；
;;; 注册/查询/颜色与覆盖见 FACES-RESOLVE.LISP，内置 face 数据见
;;; FACES-BUILTIN.LISP。
;;; face：有名字的样式集合，以及把 face 规格换算成 CLIM 颜色 / text style。
;;;
;;; face 规格照 Emacs 的形状写：
;;;
;;;   (defface default
;;;     '((((background light)) (:foreground "#1f2328" :background "#ffffff"))
;;;       (((background dark))  (:foreground "#d4d4d4" :background "#1e1e1e")))
;;;     "基本文字。")
;;;
;;; 一个规格是若干条 (条件 . 属性) 的列表。条件 T 表示无条件；否则是一个条件表，
;;; 目前认识 (background light|dark)、(min-colors N)、(class color|mono)、(type
;;; graphic|tty)。主题文件通常不写条件，直接覆盖具体颜色；defface 的默认值用条件
;;; 区分浅色/深色。属性是 plist，认识 :foreground / :background / :family / :face /
;;; :size / :text-style / :inherit，其余原样保留，插件可以自己读。
(cl:in-package #:eikonal.theme)

(defvar *theme-display-background* :light
  "当前按哪种背景挑 face 规格：:LIGHT 或 :DARK。

主题系统不假设窗口一定存在：没有图形界面时用这个变量，有界面时由界面层按当前主题
的背景改它。")
(defvar *theme-display-colors* 16777216
  "显示能力：颜色数。用于 (min-colors N) 条件。")
(defvar *theme-display-type* :graphic
  "显示类型：:GRAPHIC 或 :TTY，用于 (type ...) 条件。")

(defvar *theme-color-cache* (make-hash-table :test #'equal)
  "颜色字符串 → CLIM color；主题切换时不清，颜色对象是不可变的。")

;; FACES.LISP 比 THEME.LISP 先加载；这几个是在主题变化时才用的入口。
(declaim (ftype (function (t) t) theme-face-settings))
(declaim (ftype (function () t) note-theme-change))
(declaim (special *custom-enabled-themes*))

(defstruct (face (:constructor %make-face
                               (&key name default-spec documentation source)))
  "一个命名样式。DEFAULT-SPEC 是 defface 的原样规格（已规范化）。"
  (name "" :read-only t :type string)
  (default-spec '() :read-only t)
  (documentation nil)
  (source nil))

(defvar *faces* (make-hash-table :test #'equalp)
  "face 名（小写字符串）→ FACE。")

(defvar *face-overrides* (make-hash-table :test #'equalp)
  "用户在主题之外直接设的 face 属性；最后叠加，优先于所有主题。")

(defun face-key (name)
  "把 face 的指称（符号、字符串、关键字）化成注册表键。"
  (string-downcase (string name)))
(define-condition face-error (error)
  ((name :initarg :name :reader face-error-name))
  (:report (lambda (condition stream)
             (format stream "face ~a 有问题。" (face-error-name condition)))))

(define-condition unknown-face-error (face-error)
  ()
  (:report (lambda (condition stream)
             (format stream "没有这个 face：~a" (face-error-name condition)))))

;;; ---------------------------------------------------------------------------
;;; 规格规范化
;;; ---------------------------------------------------------------------------

(defun plist-merge (base overlay)
  "把 OVERLAY 叠到 BASE 上；同名键以后者为准，返回新 plist。"
  (let ((result (copy-list base)))
    (loop for (key value) on overlay by #'cddr
          do (let ((cell (member key result :test #'eq)))
               (if cell
                   (setf (second cell) value)
                   (setf result (nconc result (list key value))))))
    result))

(defun plist-without (plist key)
  (loop for (k v) on plist by #'cddr
        unless (eq k key)
          collect k collect v))

(defun %face-attributes-list (attributes)
  "把一条 (条件 . 属性) 的后半段化成 plist。

支持三种常见写法：
  (:foreground \"#fff\" :background \"#000\")
  ((:foreground \"#fff\") (:background \"#000\"))
  (:foreground \"#fff\")"
  (cond
    ((null attributes) '())
    ((keywordp (first attributes)) attributes)
    ((and (listp (first attributes))
          (keywordp (first (first attributes))))
     (loop for plist in attributes
           append plist))
    (t nil)))

(defun normalize-face-entry (entry)
  "把一条 face 规格化成 (条件 属性-plist)。"
  (unless (consp entry)
    (error "face 规格的一项必须是 (条件 . 属性)：~s" entry))
  (let ((conditions (first entry))
        (attributes (%face-attributes-list (rest entry))))
    (unless attributes
      (error "face 规格缺少属性：~s" entry))
    (list conditions attributes)))

(defun normalize-face-spec (spec)
  "把 FACE 规格化成 ((条件 属性) ...)。

SPEC 为 NIL 表示空；以关键字开头表示无条件属性；否则按项列表处理。"
  (cond
    ((null spec) '())
    ((keywordp (first spec))
     (list (normalize-face-entry (cons t spec))))
    ((listp spec)
     (mapcar #'normalize-face-entry spec))
    (t
     (error "face 规格必须是 plist 或 ((条件 . 属性) ...)：~s" spec))))

;;; ---------------------------------------------------------------------------
;;; 显示条件
;;; ---------------------------------------------------------------------------

(defun %condition-key (key)
  (intern (string-upcase (string key)) "KEYWORD"))

(defun %condition-value (value)
  (cond
    ((null value) nil)
    ((symbolp value)
     (intern (string-upcase (string value)) "KEYWORD"))
    (t value)))

(defun face-condition-entry-matches-p (entry)
  "一条 (键 值) 条件是否匹配当前显示。未知条件按不匹配处理。"
  (unless (and (consp entry) (consp (rest entry)))
    (return-from face-condition-entry-matches-p nil))
  (let ((key (%condition-key (first entry)))
        (value (second entry)))
    (case key
      (:background
       (eq (%condition-value value) *theme-display-background*))
      (:min-colors
       (and (numberp value) (>= *theme-display-colors* value)))
      (:class
       (case (%condition-value value)
         (:color (eq *theme-display-type* :graphic))
         (:mono (eq *theme-display-type* :tty))
         (t nil)))
      (:type
       (eq (%condition-value value) *theme-display-type*))
      (otherwise nil))))

(defun face-conditions-match-p (conditions)
  "CONDITIONS 为 T 或条件表；条件表里每一条都要满足。"
  (cond
    ((eq conditions t) t)
    ((null conditions) t)
    ((and (consp conditions)
          (keywordp (first conditions)))
     ;; 允许写 (:background dark) 这种单条 plist。
     (face-condition-entry-matches-p conditions))
    ((listp conditions)
     (every #'face-condition-entry-matches-p conditions))
    (t nil)))

(defun matching-face-attributes (spec)
  "按当前显示从规范化的 SPEC 里挑出**第一个**匹配子句的属性。

这是 Emacs face-spec 的语义：`((background dark) ...)` 后面跟 `(t ...)` 兜底时，
暗色下取前者、不再让无条件的 t 把前者覆盖掉。主题叠加仍在 face-settings 层做。
"
  (loop for (conditions attrs) in (normalize-face-spec spec)
        when (face-conditions-match-p conditions)
          return attrs))

