;;;; 共享样式上下文：属性 → text style / ink / 行高。
;;;;
;;;; EX1.1 从 `document-surface-layout.lisp` 下沉。GUI 的 document surface 与
;;;; 导出层都调 `CLIM-STYLE-CONTEXT`，于是标题字号、行内代码底色、代码块行高在
;;;; 屏幕与 PNG/SVG 上是同一套规则（否则「排版一次、导出另一种外观」）。
;;;;
;;;; 这里不持有动态变量：STREAM 是显示的文本流（GUI 是窗格，导出是离屏设备），
;;;; 由调用方显式传入；GUI 的 `*DOCUMENT-SURFACE-STYLE-*` 绑定留在 GUI。
(cl:in-package #:eikonal.typesetting.clim)

(defparameter +code-block-line-height-ratio+ 0.78
  "代码块行高相对字体 ascent+descent 的倍数。

等宽字体的 ascent 把行距全吃进去（26pt 的 fix 字体 ascent≈26、descent=0），
同样字号下代码行看起来比正文松一大截。0.78 是下限：再低头部/带 descender 的行
会碰在一起（g/p/q 实测行间只剩 1px）。正文不动。")

(defvar *typeset-base-font-size* 26
  "流的 medium 字号不是数字时，正文基准字号用它（导出层也走这个默认）。")

(defun clim-base-text-style (stream &optional (base-font-size *typeset-base-font-size*))
  "正文的基准 text style：流的 medium 族/面 + 一个**数字**字号。

数字字号是标题缩放的前提（`TEXT-STYLE-SIZE` 给 :NORMAL 时算不出 1.18 倍），
所以 medium 的大小不是数字就退到 BASE-FONT-SIZE。"
  (let* ((medium (clim:medium-text-style stream))
         (size (clim:text-style-size medium))
         (size (if (numberp size) size base-font-size)))
    (clim:make-text-style
     (clim:text-style-family medium)
     (clim:text-style-face medium)
     size)))

(defun %face-decoration-attributes (face base-style)
  "把一个 `:face` 名字展开成属性表（`:text-style` / `:ink` / `:background-ink` /
`:underline`）；未知 face 原样忽略（NIL），其它错误照常抛。

`text-attributes-text-style` / `-ink` 只认显式属性，不认 `:face`；解析放在
`CLIM-STYLE-CONTEXT` 这一个入口，GUI 与导出层因此同源（V1）。"
  (handler-case
      (list :text-style (theme:face-text-style face base-style)
            :ink (theme:face-ink face :foreground nil)
            :background-ink (theme:face-background-ink face nil)
            :underline (theme:face-attribute face :underline nil))
    (theme:unknown-face-error () nil)))

(defun %with-face-decoration (attributes base-style)
  "把 ATTRIBUTES 里 `:face` 展开的装饰并进去；显式给出的键优先。

只补缺的键：调用方/节点上已经写明的 `:text-style` / `:ink` / `:underline` 不会被
face 覆盖。"
  (let* ((face (getf attributes :face))
         (decoration (and face (%face-decoration-attributes face base-style))))
    (if (null decoration)
        attributes
        (let ((extra '()))
          (loop for (key value) on decoration by #'cddr
                unless (loop for (present nil) on attributes by #'cddr
                             thereis (eq present key))
                  do (setf extra (list* key value extra)))
          (append attributes extra)))))

(defun text-attributes-script-rise (attributes style
                                    &optional base-style
                                      (fallback-size *typeset-base-font-size*))
  "正文上下标相对基线的抬升：:SUPER 为正、:SUB 为负，否则 0。

STYLE 是已经按 `+SCRIPT-SIZE-RATIO+` 缩过的最终 text style；抬升按**未缩**的
正文尺度算（先除回去），所以标题里的上标也跟着标题字号走。"
  (let ((script (getf attributes :script)))
    (if (member script '(:super :sub))
        (let* ((resolved (clim:text-style-size style))
               (size (cond
                       ((and (numberp resolved) (plusp resolved))
                        (/ resolved +script-size-ratio+))
                       ((and base-style
                             (numberp (clim:text-style-size base-style)))
                        (clim:text-style-size base-style))
                       (t fallback-size))))
          (case script
            (:super (* +script-super-rise+ size))
            (:sub (- (* +script-sub-rise+ size)))))
        0.0)))

(defun clim-style-context (node start end attributes
                           &key stream base-context
                             (base-font-size *typeset-base-font-size*))
  "TYPESET 的 STYLE-CONTEXT：把合并后的 ATTRIBUTES 解成 :TEXT-STYLE / :INK。

NODE/START/END 只为签名保留；规则在 TEXT-ATTRIBUTES-TEXT-STYLE / -INK，和
文本/对象绘制原语共用，两条路不会再各长一套。属性里的 `:face` 在这里展开
（V1：isearch / font-lock / eval 高亮写的是 `:face`，以前被静默丢掉）。"
  (declare (ignore node start end))
  (let* ((base-context
           (or base-context
               (make-render-context
                :text-style (clim-base-text-style stream base-font-size))))
         (base-style (or (render-context-text-style base-context)
                         (clim-base-text-style stream base-font-size)))
         (attributes (%with-face-decoration attributes base-style))
         (style (text-attributes-text-style attributes base-context stream))
         (script-rise (text-attributes-script-rise
                       attributes style base-style base-font-size))
         (line-metrics (and (getf attributes :code-block)
                            (with-noted-errors ()
                              (+ (clim:text-style-ascent style stream)
                                 (clim:text-style-descent style stream)))))
         ;; 行内代码铺一层很淡的底色：dsh web 的行内代码是 chip，不是只换等宽字体。
         ;; 块级代码不铺（它有自己的卡底色），否则卡片里再叠一层。
         (background (or (getf attributes :background-ink)
                         (when (and (getf attributes :code)
                                    (not (getf attributes :code-block)))
                           ;; 主题没加载（离屏导出常见）时也给一个浅灰 chip；GUI 里
                           ;; 主题值优先，外观不变。
                           (or (handler-case
                                   (theme:face-ink :markdown-code-inline :background nil)
                                 (error () nil))
                               (clim:make-gray-color 0.96)))))
         (line-height (and line-metrics
                           (plusp line-metrics)
                           (round (* line-metrics
                                     +code-block-line-height-ratio+))))
         ;; 整行底色（清单的一行铺满可用宽）：底色属于这一行，不属于某个字。
         ;; `:row-background-face` 在这里先按主题解析成墨，绘制层只认 ink。
         (row-background-face (getf attributes :row-background-face))
         (row-background-ink
           (or (getf attributes :row-background-ink)
               (and row-background-face
                    (with-noted-errors ()
                      (theme:face-background-ink row-background-face nil))))))
    (list* :text-style style
           :ink (text-attributes-ink attributes base-context)
           :background-ink background
           :background-radius (getf attributes :background-radius)
           :background-inset (getf attributes :background-inset)
           :row-background-ink row-background-ink
           :row-background-radius (getf attributes :row-background-radius)
           :row-background-inset (getf attributes :row-background-inset)
           :line-height line-height
           :underline (text-attributes-underline-p attributes)
           :script-rise script-rise
           attributes)))
