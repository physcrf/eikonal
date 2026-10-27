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

(defun normalize-face-name (name)
  (face-key name))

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
  "按当前显示从规范化的 SPEC 里挑出匹配项，按出现顺序叠加。"
  (let ((attributes '()))
    (dolist (entry (normalize-face-spec spec) attributes)
      (destructuring-bind (conditions attrs) entry
        (when (face-conditions-match-p conditions)
          (setf attributes (plist-merge attributes attrs)))))))

;;; ---------------------------------------------------------------------------
;;; 注册与查询
;;; ---------------------------------------------------------------------------

(defun register-face (name spec documentation source)
  "登记或重定义一个 face，返回它。重定义保留用户对它的直接覆盖。"
  (let* ((key (face-key name))
         (face (%make-face :name key
                           :default-spec (normalize-face-spec spec)
                           :documentation documentation
                           :source source)))
    (setf (gethash key *faces*) face)
    face))

(defmacro defface (name spec &optional documentation &rest options)
  "定义 FACE NAME 的默认规格 SPEC。

OPTIONS 目前只接受并忽略 :group（照 Emacs 的写法，留出兼容位置）。"
  (declare (ignore options))
  `(register-face ',name ,spec ,documentation
                  (or *compile-file-truename* *load-truename*)))

(defun find-face (name &key errorp)
  "按名字找 face；没有就 NIL（ERRORP 为真时报 UNKNOWN-FACE-ERROR）。"
  (or (gethash (face-key name) *faces*)
      (when errorp
        (error 'unknown-face-error :name name))))

(defun all-faces ()
  "所有已登记的 face，按名字排序。"
  (sort (loop for face being the hash-values of *faces* collect face)
        #'string-lessp :key #'face-name))

(defun face-settings (name)
  "FACE NAME 的当前有效属性：默认规格 + 已启用主题 + 用户覆盖。"
  (let ((face (find-face name :errorp t))
        (attributes '()))
    (setf attributes
          (plist-merge attributes (matching-face-attributes
                                  (face-default-spec face))))
    (dolist (theme *custom-enabled-themes* attributes)
      (let ((spec (gethash (face-key name) (theme-face-settings theme))))
        (when spec
          (setf attributes
                (plist-merge attributes (matching-face-attributes spec))))))
    (let ((override (gethash (face-key name) *face-overrides*)))
      (when override
        (setf attributes (plist-merge attributes override))))
    attributes))

(defun resolve-face-settings (name &optional (seen '()))
  "算出 FACE NAME 的属性，展开 :INHERIT；环按「已经展开过」处理。"
  (let* ((key (face-key name))
         (attributes (face-settings key))
         (inherit (getf attributes :inherit)))
    (if (or (null inherit) (member key seen :test #'equal))
        (plist-without attributes :inherit)
        (let* ((parents (if (listp inherit) inherit (list inherit)))
               (parent-attributes '()))
          (dolist (parent parents)
            (setf parent-attributes
                  (plist-merge parent-attributes
                               (resolve-face-settings parent (cons key seen)))))
          (plist-merge parent-attributes
                       (plist-without attributes :inherit))))))

(defun face-attribute (name attribute &optional default)
  "取 FACE NAME 的 ATTRIBUTE，没有就 DEFAULT。"
  (getf (resolve-face-settings name) attribute default))

(defun face-foreground (name &optional default)
  (face-attribute name :foreground default))

(defun face-background (name &optional default)
  (face-attribute name :background default))

;;; ---------------------------------------------------------------------------
;;; 颜色与 text style
;;; ---------------------------------------------------------------------------

(defun %parse-hex-color (string)
  (let ((hex (if (and (plusp (length string))
                      (char= (char string 0) #\#))
                 (subseq string 1)
                 string)))
    (flet ((component (start end)
             (/ (parse-integer hex :start start :end end :radix 16) 255.0)))
      (ecase (length hex)
        (3
         (let ((r (component 0 1))
               (g (component 1 2))
               (b (component 2 3)))
           (clim:make-rgb-color r g b)))
        (6
         (clim:make-rgb-color (component 0 2)
                              (component 2 4)
                              (component 4 6)))))))

(defun theme-color (value)
  "把主题里的颜色值化成 CLIM color。

认识 #RGB / #RRGGBB、(:R :G :B) 浮点三元组、:WHITE / :BLACK，以及已经是 CLIM
颜色对象的值。"
  (typecase value
    (string
     (or (gethash value *theme-color-cache*)
         (setf (gethash value *theme-color-cache*)
               (handler-case (%parse-hex-color value)
                 (error ()
                   (error "无法解析颜色 ~s；主题里请写 #RRGGBB。" value))))))
    (cons
     (destructuring-bind (red green blue &optional (alpha 1.0)) value
       (declare (ignore alpha))
       (clim:make-rgb-color red green blue)))
    (symbol
     (case (%condition-value value)
       (:white clim:+white+)
       (:black clim:+black+)
       (otherwise
        (error "不认识的颜色名 ~s；请写 #RRGGBB。" value))))
    (t
     (if (typep value 'clim:color)
         value
         (error "不是颜色：~s" value)))))

(defun face-ink (name &optional (attribute :foreground) default)
  "FACE NAME 的 :FOREGROUND 或 :BACKGROUND 颜色；没有就 DEFAULT。"
  (let ((value (face-attribute name attribute nil)))
    (if value
        (theme-color value)
        default)))

(defun face-background-ink (name &optional default)
  (face-ink name :background default))

(defun %face-text-style-face (attributes base)
  (or (getf attributes :face)
      (let ((weight (%condition-value (getf attributes :weight)))
            (slant (%condition-value (getf attributes :slant))))
        (cond
          ((and (eq weight :bold) (eq slant :italic)) :bold-italic)
          ((eq weight :bold) :bold)
          ((eq slant :italic) :italic)
          ((or weight slant) :roman)
          (t (and base (clim:text-style-face base)))))))

(defun face-text-style (name &optional base)
  "把 FACE NAME 化成 CLIM text style。

BASE 是没被 face 指定的部分（通常是窗格当前字体）的回落；缺省用 :FIX / :ROMAN /
:NORMAL。这样主题只改颜色时不会把字号也一起改掉。"
  (let* ((attributes (resolve-face-settings name))
         (direct (getf attributes :text-style)))
    (if direct
        direct
        (clim:make-text-style
         (or (getf attributes :family)
             (and base (clim:text-style-family base))
             :fix)
         (or (%face-text-style-face attributes base)
             :roman)
         (or (getf attributes :size)
             (and base (clim:text-style-size base))
             :normal)))))

(defun theme-face-text-style (name &optional base)
  "FACE-TEXT-STYLE 的别名；插件在 API 里看到的是这个名字。"
  (face-text-style name base))

(defun theme-face-ink (name &optional (attribute :foreground) default)
  (face-ink name attribute default))

(defun theme-face-background-ink (name &optional default)
  (face-ink name :background default))

;;; ---------------------------------------------------------------------------
;;; 用户直接覆盖
;;; ---------------------------------------------------------------------------

(defun set-face-attribute (name frame &rest attributes)
  "给 FACE NAME 直接设属性，覆盖所有主题。

FRAME 参数照 Emacs 的形状保留，目前忽略（eikonal 只有一套全局 face）。"
  (declare (ignore frame))
  (find-face name :errorp t)
  (let* ((key (face-key name))
         (current (gethash key *face-overrides*)))
    (setf (gethash key *face-overrides*)
          (plist-merge current attributes))
    (note-theme-change)
    name))

(defun custom-set-faces (&rest specs)
  "用户初始化文件里的 (custom-set-faces '(default ((t (:foreground ...)))) ...)。

每项是 (face 规格)；规格按当前显示挑出属性后无条件覆盖主题。"
  (dolist (spec specs)
    (destructuring-bind (name face-spec) spec
      (set-face-attribute name nil
                          (matching-face-attributes
                           (normalize-face-spec face-spec)))))
  nil)

(defun reset-face (name)
  "去掉 FACE NAME 的用户覆盖与主题设置之外的临时状态。"
  (remhash (face-key name) *face-overrides*)
  (note-theme-change)
  name)

;;; ---------------------------------------------------------------------------
;;; 内置 face
;;; ---------------------------------------------------------------------------

(defface default
  '((((background light)) (:foreground "#1f2328" :background "#ffffff"))
    (((background dark))  (:foreground "#d4d4d4" :background "#1e1e1e"))
    (t (:foreground "#1f2328" :background "#ffffff")))
  "基本文字：正文前景与窗口底色。")

(defface cursor
  '((t (:foreground "#ffffff" :background "#4778ff")))
  "块光标：背景是光标块，前景是光标下反白文字。")

(defface region
  '((t (:foreground nil :background "#cfe2ff")))
  "选区底色。")

(defface shadow
  '((((background light)) (:foreground "#8a8a8a"))
    (((background dark))  (:foreground "#8a8a8a"))
    (t (:foreground "#8a8a8a")))
  "次要文字：空缓冲区提示、折叠预览。")

(defface help-title
  '((t (:inherit markdown-heading)))
  "帮助页标题：与 Markdown 标题共用同一套字体，不再单列一份样式表。")

(defface link
  '((((background light)) (:foreground "#0550ae" :underline t))
    (((background dark))  (:foreground "#4fc1ff" :underline t))
    (t (:foreground "#0550ae" :underline t)))
  "可点链接。")

(defface highlight
  '((((background light)) (:background "#fff3b0"))
    (((background dark))  (:background "#4a3f00"))
    (t (:background "#fff3b0")))
  "高亮行 / 当前匹配。")

(defface isearch
  '((t (:inherit highlight)))
  "增量搜索的当前匹配。")

(defface isearch-fail
  '((((background light)) (:background "#ffd7d5"))
    (((background dark))  (:background "#5a1d1d"))
    (t (:background "#ffd7d5")))
  "增量搜索失败时的高亮。")

(defface minibuffer-prompt
  '((t (:foreground "#0550ae" :face :bold)))
  "迷你缓冲的提示文字。")

(defface mode-line
  '((((background light)) (:foreground "#333333" :background "#e8e8e8"))
    (((background dark))  (:foreground "#d4d4d4" :background "#2d2d2d"))
    (t (:foreground "#333333" :background "#e8e8e8")))
  "模式行。")

(defface mode-line-inactive
  '((((background light)) (:foreground "#777777" :background "#f4f4f4"))
    (((background dark))  (:foreground "#8a8a8a" :background "#252525"))
    (t (:foreground "#777777" :background "#f4f4f4")))
  "非当前窗口的模式行。")

(defface warning
  '((t (:foreground "#9a6700" :face :bold)))
  "警告。")

(defface error
  '((t (:foreground "#cf222e" :face :bold)))
  "错误。")

(defface success
  '((t (:foreground "#1a7f37" :face :bold)))
  "成功提示。")

(defface completion-overlay
  '((t (:foreground "#1f2328" :background "#fdfdf4")))
  "补全浮层底色与文字。")

(defface completion-overlay-selected
  '((t (:foreground "#1f2328" :background "#dbe9ff")))
  "补全浮层的当前候选。")

(defface completion-overlay-border
  '((t (:foreground "#1f2328")))
  "补全浮层边框。")

(defface markdown-heading
  '((t (:family :sans-serif :face :bold :size :large)))
  "Markdown 标题行。")

(defface markdown-code
  '((t (:family :fix :face :roman :size :small)))
  "Markdown 围栏行。")

(defface markdown-blockquote
  '((t (:family :serif :face :italic :size :normal)))
  "Markdown 引用行。")

(defface markdown-body
  '((t (:family :fix :face :roman :size :normal)))
  "Markdown 正文行。")

(defface markdown-strong
  '((t (:face :bold)))
  "Markdown 粗体。")

(defface markdown-emphasis
  '((t (:face :italic)))
  "Markdown 斜体。")

(defface markdown-code-inline
  '((t (:family :fix)))
  "Markdown 行内代码。")

(defface markdown-link
  '((((background light)) (:foreground "#0550ae" :underline t))
    (((background dark))  (:foreground "#4fc1ff" :underline t))
    (t (:foreground "#0550ae" :underline t)))
  "Markdown 链接。")

(defface formula
  '((t (:foreground "#4778ff")))
  "公式对象的编辑框与默认 ink。")

(defface chat-user
  '((t (:foreground "#1f2328" :background "#edf4ff")))
  "聊天里的用户消息。")

(defface chat-assistant
  '((t (:foreground "#1f2328")))
  "聊天里的助手消息。")

(defface chat-code
  '((t (:foreground "#1f2328" :background "#f3f3f3")))
  "聊天里的代码块。")

(defface chat-code-header
  '((((background light)) (:background "#ebebeb"))
    (((background dark))  (:background "#333333"))
    (t (:background "#ebebeb")))
  "聊天代码块的标题条。")

(defface chat-code-border
  '((((background light)) (:foreground "#e0e0e0"))
    (((background dark))  (:foreground "#3a3a3a"))
    (t (:foreground "#e0e0e0")))
  "聊天代码块的边框。")

(defface chat-table-header
  '((((background light)) (:background "#f2f2f2"))
    (((background dark))  (:background "#2d2d2d"))
    (t (:background "#f2f2f2")))
  "聊天 Markdown 表格的表头。")

(defface chat-table-border
  '((((background light)) (:foreground "#c7c7c7"))
    (((background dark))  (:foreground "#555555"))
    (t (:foreground "#c7c7c7")))
  "聊天 Markdown 表格的外框。")

(defface chat-composer-border
  '((((background light)) (:foreground "#c2c2c2"))
    (((background dark))  (:foreground "#3a3a3a"))
    (t (:foreground "#c2c2c2")))
  "聊天输入框的边框。")
