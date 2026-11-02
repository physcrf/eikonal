;;; face 的注册/查询、颜色与 text style 换算、用户覆盖。
;;; 结构/条件见 FACES.LISP，内置数据见 FACES-BUILTIN.LISP。
(cl:in-package #:eikonal.theme)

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

