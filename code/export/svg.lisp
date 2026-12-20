;;;; SVG 后端：矢量 painter（EX1.3）。
;;;;
;;;; 与 PNG 共用 `PAINT-TYPESET-LAYOUT` 的遍历与盒几何；SVG-PAINTER 只特化叶子
;;;; （文字、行内对象、块框），所以不会出现「导出另写一套外观」。坐标沿用排版
;;;; 的 y-down 页面坐标，SVG 的 y 也是向下 —— 不需要再翻转。
(cl:in-package #:eikonal.export)

;;; ---------------------------------------------------------------------------
;;; Canvas
;;; ---------------------------------------------------------------------------

(defstruct (svg-canvas (:constructor make-svg-canvas))
  (width 595 :type real)
  (height 842 :type real)
  (out nil)
  (background :white))

(defun svg-escape (string)
  (with-output-to-string (out)
    (loop for character across (string string)
          do (case character
               (#\< (write-string "&lt;" out))
               (#\> (write-string "&gt;" out))
               (#\& (write-string "&amp;" out))
               (#\" (write-string "&quot;" out))
               (#\' (write-string "&apos;" out))
               (t (write-char character out))))))

(defun svg-number (number)
  (let ((number (coerce number 'double-float)))
    (if (= number (fround number))
        (format nil "~d" (round number))
        (format nil "~,3f" number))))

(defun css-color (ink)
  "CLIM ink → CSS rgba()；拿不到颜色（pattern/compositum）时给 none。"
  (handler-case
      (multiple-value-bind (red green blue alpha)
          (clime:color-rgba ink)
        (format nil "rgba(~d,~d,~d,~,3f)"
                (round (* 255 red)) (round (* 255 green))
                (round (* 255 blue)) (coerce (or alpha 1) 'double-float)))
    (error () "none")))

(defvar *svg-font-port* nil
  "解析 TEXT-STYLE → 实际字族名用的端口（导出时绑一台小 raster 设备）。

SVG 只是把字族名写进 font-family，由渲染器自己挑字体；而排版用的是 TTF 映射挑出
的字体。两边一旦不是同一族，字形宽度和墨量就对不上——实测布局的无衬线是
DejaVu Sans，而写死的 fallback 让 rsvg 挑了 Noto Sans（2026-11-27：墨量差 1.5×、
行宽差 5%）。所以能问到就用问到的名字。")

(defparameter +svg-default-text-style+
  (clim:make-text-style :sans-serif :roman 12)
  "没有显式 style 的盒（公式号等）用什么样式；正常导出会被 *SVG-BASE-TEXT-STYLE* 覆盖。")

(defvar *svg-base-text-style* nil
  "一段导出里「没有显式 style 的文字」的基准样式。

排版里公式号（`%MAKE-TEXT-BOX ... nil ...`）的 TEXT-BOX-STYLE 是 NIL：GUI 的
RENDER-TEXT 会退到 medium 的 text style。导出必须做同一件事——窗格导出传窗格的
medium text style（例如 :FIX :ROMAN 18），A4 导出用文档基准。")

(defvar *svg-text-as-paths* t
  "普通文字是否优先写字形轮廓 <path>（与窗口同源）；NIL 时写 <text>（可选中）。")

(defun svg-text-style (style)
  (or style *svg-base-text-style* +svg-default-text-style+))

(defun svg-text-style-mapping (style)
  "把 TEXT-STYLE 映射到一个**带 zpb-ttf 轮廓**的字体。

GUI 的普通文字走 freetype 后端（CJK/CFF 需要它），字体对象只有 FT_Face SAP，
没有 SVG 轮廓需要的 loader。这里先问 freetype 拿到**窗口真正用的字体文件与字号**，
再用同一文件建一份 zpb-ttf 字体取轮廓：轮廓 advance 与窗格 layout 的度量同源，
不会因为换成另一份字体而把公式/词距拉宽。CFF（Noto CJK 等）zpb 打不开时，退回
标准的 `*FAMILIES/FACES*` TrueType 映射（字族可能略有差别，但仍有轮廓）。"
  (when *svg-font-port*
    (let* ((port *svg-font-port*)
           ; swallow-ok: SVG 字体映射回落另一字体/默认 family；导出继续
           (gui-font (ignore-errors (clim:text-style-mapping port style)))
           (zpb-font
             (when (typep gui-font 'eikonal.clim.truetype::freetype-font)
               ; swallow-ok: SVG 字体映射回落另一字体/默认 family；导出继续
               (let ((path (ignore-errors
                             (eikonal.clim.truetype::freetype-font-path gui-font)))
                     ; swallow-ok: SVG 字体映射回落另一字体/默认 family；导出继续
                     (size (ignore-errors
                             (eikonal.clim.truetype::font-size gui-font))))
                 (when (and path size)
                   ; swallow-ok: SVG 字体映射回落另一字体/默认 family；导出继续
                   (let ((font (ignore-errors
                                 (eikonal.clim.truetype::ensure-truetype-font
                                  port path path size))))
                     (when (and font
                                ; swallow-ok: SVG 字体映射回落另一字体/默认 family；导出继续
                                (ignore-errors
                                  (eikonal.clim.truetype::zpb-ttf-font-loader font)))
                       font)))))))
      (cond
        (zpb-font zpb-font)
        ;; CFF faces (Noto CJK etc.) have no zpb loader.  Keep the FreeType
        ;; font itself: EX3.1's FONT-GLYPH-OUTLINE reads its outline directly,
        ;; instead of falling back to a different TrueType family.
        ((typep gui-font 'eikonal.clim.truetype::freetype-font) gui-font)
        (t
         (let ((eikonal.clim.truetype::*freetype-families/faces* nil))
           ; swallow-ok: SVG 字体映射回落另一字体/默认 family；导出继续
           (ignore-errors (clim:text-style-mapping port style))))))))

(defun freetype-family-name (font)
  "FREETYPE-FONT 的家族名（FT_FaceRec.family_name）；拿不到给 NIL。

GUI 的普通文字映射到 freetype 字体（例如 Noto Sans CJK）；字体对象里没有 CLIM
的 FONT-FAMILY 对象，只有 FT_Face SAP，所以直接读 FreeType 的 family_name 写进
SVG 的 font-family，让 rsvg 挑回同一家族。"
  ; swallow-ok: SVG 字体家族名探测是可选元数据
  (let ((face (ignore-errors
                (eikonal.clim.truetype::freetype-font-face font))))
    (when (and face (not (cffi:null-pointer-p face)))
      ; swallow-ok: SVG 字体家族名探测是可选元数据
      (ignore-errors
        (cffi:foreign-string-to-lisp
         (cffi:foreign-slot-value
          face '(:struct eikonal.clim.truetype::ft-face-rec)
          'eikonal.clim.truetype::family-name))))))

(defun resolved-font-family (style)
  (let ((style (svg-text-style style)))
    (when *svg-font-port*
    ; swallow-ok: SVG font-family 解析回落默认 CSS family
    (ignore-errors
      (let* ((font (svg-text-style-mapping style))
             (family
               (typecase font
                 (eikonal.clim.truetype::freetype-font
                  (freetype-family-name font))
                 (t
                  ;; FACE 槽的 reader 在 TRUETYPE 包里；字体类一换写法就得跟着换，
                  ;; 所以按槽名取，取不到就当没解析出来（回退到写死的 fallback）。
                  ; swallow-ok: SVG font-family 解析回落默认 CSS family
                  (let ((face (and font (ignore-errors
                                          (slot-value font 'eikonal.clim.truetype::face)))))
                    (and face (climi::font-family-name
                               (climi::font-face-family face))))))))
        family)))))

(defun css-font-family (style)
  (let ((style (svg-text-style style)))
    (or (resolved-font-family style)
        (case (clim:text-style-family style)
          (:fix "DejaVu Sans Mono, Menlo, monospace")
          (:serif "DejaVu Serif, Noto Serif, serif")
          (t "Noto Sans, DejaVu Sans, sans-serif")))))

(defun css-font-style (style)
  (let ((style (svg-text-style style)))
    (if (member (clim:text-style-face style) '(:italic :bold-italic) :test #'eq)
        "italic" "normal")))

(defun css-font-weight (style)
  (let ((style (svg-text-style style)))
    (if (member (clim:text-style-face style) '(:bold :bold-italic) :test #'eq)
        "bold" "normal")))

(defun css-font-size (style)
  (let* ((style (svg-text-style style))
         (size (clim:text-style-size style)))
    (if (and (numberp size) (plusp size)) size 12)))

;;; ---------------------------------------------------------------------------
;;; Primitive writers
;;; ---------------------------------------------------------------------------

(defun svg-write (canvas control &rest args)
  (apply #'format (svg-canvas-out canvas) control args))

(defun svg-rect (canvas x1 y1 x2 y2 &key (fill "none") (stroke "none")
                                       (stroke-width 1) rx)
  (svg-write canvas "<rect x=\"~a\" y=\"~a\" width=\"~a\" height=\"~a\"~@[ rx=\"~a\"~] fill=\"~a\""
             (svg-number x1) (svg-number y1)
             (svg-number (- x2 x1)) (svg-number (- y2 y1))
             (and rx (plusp rx) (svg-number rx))
             fill)
  (unless (string= stroke "none")
    (svg-write canvas " stroke=\"~a\" stroke-width=\"~a\""
               stroke (svg-number stroke-width)))
  (svg-write canvas "/>"))

(defun svg-line (canvas x1 y1 x2 y2 &key (stroke "#000") (stroke-width 1) dash)
  (svg-write canvas "<line x1=\"~a\" y1=\"~a\" x2=\"~a\" y2=\"~a\" stroke=\"~a\" stroke-width=\"~a\""
             (svg-number x1) (svg-number y1)
             (svg-number x2) (svg-number y2)
             stroke (svg-number stroke-width))
  (when dash
    (svg-write canvas " stroke-dasharray=\"~a\"" dash))
  (svg-write canvas "/>"))

;;; ---------------------------------------------------------------------------
;;; Glyph outlines (the reason this backend prints, not just "looks like")
;;; ---------------------------------------------------------------------------
;;;
;;; `<text>` 让渲染器自己挑字体：同一份 SVG 在 rsvg / 浏览器 / Illustrator 里字重
;;; 和字宽都不一样，于是"导出"与窗口永远差一层（实测墨量 1.8×、竖笔画 4px vs 2px，
;;; 2026-11-27）。这里改成把 TTF 轮廓直接写成 <path>：几何来自排版真正用的那份字体，
;;; 与 GUI 光栅化同源，字体匹配不再参与。

(defun svg-resolved-font (style)
  "TEXT-STYLE → (values 字体 加载器 单位换算)；拿不到给 NIL。

加载器非 NIL 时是 zpb-ttf 路径；加载器 NIL 但字体是 FREETYPE-FONT 时走
FONT-GLYPH-OUTLINE（CFF），此时坐标已经是页面像素。
"
  (let ((style (svg-text-style style)))
    (when *svg-font-port*
    ; swallow-ok: SVG 字形字体解析回落另一字体/默认字体；导出继续
    (ignore-errors
      (let ((font (svg-text-style-mapping style)))
        (when font
          (cond
            ((typep font 'eikonal.clim.truetype::freetype-font)
             (values font nil 1.0))
            (t
             ; swallow-ok: SVG 字形字体解析回落另一字体/默认字体；导出继续
             (let* ((face (ignore-errors
                            (slot-value font 'eikonal.clim.truetype::face)))
                    ; swallow-ok: SVG 字形字体解析回落另一字体/默认字体；导出继续
                    (loader (and face (ignore-errors
                                        (eikonal.clim.truetype::zpb-ttf-font-loader
                                         face))))
                    ; swallow-ok: SVG 字形字体解析回落另一字体/默认字体；导出继续
                    (units (ignore-errors
                             (eikonal.clim.truetype::zpb-ttf-font-units->pixels
                              font))))
               (and loader units (values font loader units)))))))))))

(defun svg-glyph-path-data (glyph units x baseline)
  "GLYPH 的轮廓 → SVG path 的 d 属性。

字体坐标 y 向上、字形原点在基线上；页面坐标 y 向下，所以纵向要取负。二次曲线
直接写 Q（不折线化），文件小且缩放不失真。"
  (with-output-to-string (out)
    (zpb-ttf:do-contours (contour glyph)
      (let ((first-p t))
        (zpb-ttf:do-contour-segments (p0 p1 p2) contour
          (flet ((emit (p)
                   (format out "~a ~a"
                           (svg-number (+ x (* units (zpb-ttf:x p))))
                           (svg-number (- baseline (* units (zpb-ttf:y p)))))))
            (when first-p
              (write-string "M " out) (emit p0) (setf first-p nil))
            (if (null p1)
                (progn (write-string " L " out) (emit p2))
                (progn (write-string " Q " out) (emit p1)
                       (write-string " " out) (emit p2)))))
        (write-string " Z " out)))))

(defun svg-outline-path-data (segments x baseline)
  "FONT-GLYPH-OUTLINE 的 segments → SVG path 的 d 属性；坐标是页面像素、y 向上。"
  (with-output-to-string (out)
    (dolist (segment segments)
      (let ((kind (first segment))
            (coords (rest segment)))
        (labels ((emit-point (index)
                   (format out "~a ~a"
                           (svg-number (+ x (nth index coords)))
                           (svg-number (- baseline (nth (1+ index) coords))))))
          (case kind
            (:move (write-string "M " out) (emit-point 0))
            (:line (write-string " L " out) (emit-point 0))
            (:quad (write-string " Q " out) (emit-point 0)
                   (write-string " " out) (emit-point 2))
            (:cubic (write-string " C " out) (emit-point 0)
                    (write-string " " out) (emit-point 2)
                    (write-string " " out) (emit-point 4))
            (:close (write-string " Z " out))))))))

(defun svg-freetype-glyph-run (canvas string x baseline font ink &optional offsets)
  "CFF/FreeType 的逐字形 <path>；FONT-GLYPH-OUTLINE 给轮廓与 advance。"
  (let ((cursor (float x 1d0))
        (colour (css-color ink))
        (drew nil))
    (dotimes (index (length string) drew)
      (let ((character (char string index)))
        (when (and offsets (< index (length offsets)))
          (setf cursor (float (+ x (aref offsets index)) 1d0)))
        (multiple-value-bind (segments advance)
            (eikonal.clim.truetype:font-glyph-outline font character)
          (when segments
            (let ((data (svg-outline-path-data segments cursor baseline)))
              (when (plusp (length data))
                (svg-write canvas "<path d=\"~a\" fill=\"~a\"/>"
                           data colour))))
          (when (or segments (and advance (plusp advance)))
            (setf drew t))
          (unless offsets
            (incf cursor (or advance 0))))))))

(defun svg-glyph-run (canvas string x baseline style ink &optional offsets)
  "把 STRING 逐字形写成 <path>；成功返回 T（调用方据此跳过 <text> 回退）。

OFFSETS（text-box 的逐字符 x 偏移）给出时，字形原点直接用排版量出的位置：
窗格 layout 用 freetype 度量，SVG 轮廓来自 zpb-ttf，两套 advance 不完全相同；
逐字对齐后词/行的起点与窗口一致，只差字形内部宽度。没有 OFFSETS 时退回
字体自己的 advance + kerning。"
  (multiple-value-bind (font loader units) (svg-resolved-font style)
    (when (and font (null loader) (plusp (length string)))
      (return-from svg-glyph-run
        (and (typep font 'eikonal.clim.truetype::freetype-font)
             (svg-freetype-glyph-run canvas string x baseline font ink offsets))))
    (when (and loader units (plusp (length string)))
      (let ((cursor (float x 1d0))
            (colour (css-color ink))
            (drew nil))
        (dotimes (index (length string) drew)
          (let ((character (char string index))
                ; swallow-ok: SVG 字形查找/kerning 回落；导出继续
                (glyph (ignore-errors
                         (zpb-ttf:find-glyph (char string index) loader))))
            (when (and offsets (< index (length offsets)))
              (setf cursor (float (+ x (aref offsets index)) 1d0)))
            (when (and glyph (null offsets) (plusp index))
              (incf cursor
                    (* units
                       ; swallow-ok: SVG 字形查找/kerning 回落；导出继续
                       (or (ignore-errors
                             (zpb-ttf:kerning-offset
                              (char string (1- index)) character font))
                           0))))
            (when glyph
              (let ((data (svg-glyph-path-data glyph units cursor baseline)))
                (when (plusp (length data))
                  (svg-write canvas "<path d=\"~a\" fill=\"~a\"/>"
                             data colour))
                ;; A space has a glyph/advance but no contour; it still counts
                ;; as handled, so the run does not fall back to <text>.
                (setf drew t))
              (unless offsets
                (incf cursor (* units (zpb-ttf:advance-width glyph)))))))))))

(defun svg-text (canvas string x baseline style ink &optional offsets)
  "一段文字：*SVG-TEXT-AS-PATHS* 时优先字形轮廓 <path>，否则写 <text>。"
  (let ((style (svg-text-style style)))
    (unless (and *svg-text-as-paths*
                 (svg-glyph-run canvas string x baseline style ink offsets))
      (svg-write canvas "<text x=\"~a\" y=\"~a\" xml:space=\"preserve\" font-family=\"~a\" font-size=\"~a\" font-style=\"~a\" font-weight=\"~a\" fill=\"~a\">~a</text>"
                 (svg-number x) (svg-number baseline)
                 (css-font-family style) (svg-number (css-font-size style))
                 (css-font-style style) (css-font-weight style)
                 (css-color ink) (svg-escape string)))))

;;; ---------------------------------------------------------------------------
;;; Base64 + embedded images
;;; ---------------------------------------------------------------------------

(defparameter +base64-alphabet+
  "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/")

(defun base64-encode (bytes)
  (with-output-to-string (out)
    (loop for index from 0 below (length bytes) by 3
          for b0 = (aref bytes index)
          for b1 = (if (< (1+ index) (length bytes)) (aref bytes (1+ index)) 0)
          for b2 = (if (< (+ index 2) (length bytes)) (aref bytes (+ index 2)) 0)
          for word = (logior (ash b0 16) (ash b1 8) b2)
          do (write-char (char +base64-alphabet+ (ldb (byte 6 18) word)) out)
             (write-char (char +base64-alphabet+ (ldb (byte 6 12) word)) out)
             (write-char (if (< (1+ index) (length bytes))
                             (char +base64-alphabet+ (ldb (byte 6 6) word))
                             #\=)
                         out)
             (write-char (if (< (+ index 2) (length bytes))
                             (char +base64-alphabet+ (ldb (byte 6 0) word))
                             #\=)
                         out))))

(defun read-file-bytes (pathname)
  (with-open-file (stream pathname :direction :input
                                   :element-type '(unsigned-byte 8))
    (let ((bytes (make-array (file-length stream)
                             :element-type '(unsigned-byte 8))))
      (read-sequence bytes stream)
      bytes)))

(defun pattern-png-bytes (pattern)
  "把 CLIM pattern 编码成 PNG 字节（第一版：整图重编码，不嵌入原始文件字节）。"
  (let* ((array (clime:pattern-array pattern))
         (image (make-instance 'clime:image-pattern :array array)))
    (uiop:with-temporary-file (:pathname pathname :type "png" :keep nil)
      (climi::write-bitmap-file image pathname :format :png)
      (read-file-bytes pathname))))

(defun svg-write-image (canvas pattern x y width height)
  (let ((bytes (pattern-png-bytes pattern)))
    (svg-write canvas "<image x=\"~a\" y=\"~a\" width=\"~a\" height=\"~a\" xlink:href=\"data:image/png;base64,~a\"/>"
               (svg-number x) (svg-number y)
               (svg-number width) (svg-number height)
               (base64-encode bytes))))

;;; ---------------------------------------------------------------------------
;;; SVG painter
;;; ---------------------------------------------------------------------------

(defclass svg-painter (export-painter tsclim:typeset-painter)
  ((canvas :initarg :canvas :reader svg-painter-canvas))
  (:documentation "把排版盒画成 SVG 元素；遍历与几何来自 EIKONAL.TYPESETTING.CLIM。"))

(defmethod tsclim:typeset-painter-subpainter
    ((painter svg-painter) &key (x (tsclim:typeset-painter-x painter))
                             (y (tsclim:typeset-painter-y painter))
                             (baseline (tsclim:typeset-painter-baseline painter)))
  (make-instance 'svg-painter
                 :canvas (svg-painter-canvas painter)
                 :x x :y y :baseline baseline))

(defmethod tsclim:paint-typeset-text
    ((painter svg-painter) (box ts:text-box) x baseline)
  (let* ((canvas (svg-painter-canvas painter))
         (context (ts:text-box-context box))
         (string (ts:text-box-string box))
         (style (ts:text-box-style box))
         (ink (or (ts:text-box-ink box) (getf context :ink) clim:+black+))
         (width (ts:box-width box))
         (rise (ts:text-box-rise box))
         (ascent (ts:text-box-ascent box))
         (descent (ts:text-box-descent box))
         (baseline (- baseline rise))
         (inline-code (and (getf context :code)
                           (not (getf context :code-block)))))
    ;; 行内代码 chip：与 GUI 的 render-text 同几何（略矮、圆角）。
    (when (and inline-code (getf context :background-ink))
      (let* ((inset (max 3 (round (max 1 (+ ascent descent)) 14))))
        (svg-rect canvas x (+ (- baseline ascent) inset)
                  (+ x width) (- (+ baseline descent) inset)
                  :fill (css-color (getf context :background-ink))
                  :rx (max 3 (round (+ ascent descent) 6)))))
    (svg-text canvas string x baseline style ink (ts:text-box-offsets box))
    (when (getf context :underline)
      (let ((line-y (+ baseline (max 1 (round (max 1 descent) 4)))))
        (svg-line canvas x line-y (+ x width) line-y
                  :stroke (css-color ink))))
    (when (getf context :strikethrough)
      (let ((line-y (- baseline (round ascent 2))))
        (svg-line canvas x line-y (+ x width) line-y
                  :stroke (css-color ink))))
    box))

;;; ---------------------------------------------------------------------------
;;; Inline objects: record once on an offscreen stream, then emit the records
;;; ---------------------------------------------------------------------------
;;;
;;; 公式画成什么样（字形多大、抬多高、撇号剪切多少）全在 eikonal.math 的
;;; formula-draw.lisp 里定：*PRIME-SIZE-FACTOR* / *PRIME-DROP* / *PRIME-DX* /
;;; *PRIME-SHEAR* 都在绘制时生效。导出层**不重算这些几何**——那会立刻和 GUI 分家。
;;; 这里让同一份绘制代码画到一块离屏 raster sheet 的**记录流**上：每次 draw-text*
;;; 连同当时的 transformation 落成 output record，再把 record 翻成
;;; <text>/<line>/<path>。于是 SVG 里的撇号是一个带 matrix() 的 <text>，与窗口里
;;; 那一次 draw-text* 逐参对应。
;;;
;;; 记录流要一台 raster 设备，是因为记录时 CLIM 仍要量文字（TEXT-METRICS）——
;;; 那是唯一懂字体度量的离屏介质；画出来的位图丢掉，只用它的度量。

(defvar *inline-object-device* nil
  "记录行内对象用的离屏设备（每页复用一台，避免每条公式开一个端口）。")

(defun call-with-inline-object-device (width height thunk)
  (let ((existing *inline-object-device*))
    (if existing
        (funcall thunk existing)
        (let ((device (eikonal.clim.raster-image:make-raster-device
                       :width (max 16 (ceiling width))
                       :height (max 16 (ceiling height))
                       :scale 1)))
          (unwind-protect
               (let ((*inline-object-device* device))
                 (funcall thunk device))
            ; swallow-ok: 内联对象导出 device 关闭清理
            (ignore-errors (clim:device-end device)))))))

(defun svg-transformation-matrix (transformation)
  "2×3 仿射变换 → SVG 的 matrix(a b c d e f)（SVG 与 CLIM 都是 y 向下）。

TRANSFORM-POSITION 给的是**变换后**的点，所以线性部分要把平移减掉：
加 0.16 的撇号剪切出来是 c = 0.16，a = d = 1。忘了这一步会把绝对坐标当成
a/b/c/d（撇号的 matrix 变成 167.876 … 那种数），图形整个飞掉。"
  (multiple-value-bind (x10 y10) (clim:transform-position transformation 1 0)
    (multiple-value-bind (x01 y01) (clim:transform-position transformation 0 1)
      (multiple-value-bind (e f) (clim:transform-position transformation 0 0)
        (format nil "matrix(~a ~a ~a ~a ~a ~a)"
                (svg-number (- x10 e)) (svg-number (- y10 f))
                (svg-number (- x01 e)) (svg-number (- y01 f))
                (svg-number e) (svg-number f))))))

(defun svg-font-size (style)
  (let ((size (and style (clim:text-style-size style))))
    (and size (svg-number size))))

(defun svg-emit-text-record (canvas record)
  "一条 draw-text record → 字形轮廓 <path>（外层的 matrix 带撇号的剪切）。

record 里的 origin 是**用户坐标**、transformation 是当时的 medium 矩阵，所以轮廓按
(origin-x, origin-y) 画在 <g transform=matrix> 里：字形位置与 GUI 的 draw-text* 逐参一致。
字体解析不出来才退回 <text>。"
  (let* ((string (slot-value record 'climi::string))
         (style (slot-value record 'climi::text-style))
         ; swallow-ok: SVG 文本记录 ink/transformation 探测回落
         (ink (ignore-errors (climi::graphics-state-ink record)))
         ; swallow-ok: SVG 文本记录 ink/transformation 探测回落
         (transformation (ignore-errors
                           (climi::graphics-state-transformation record)))
         (x (slot-value record 'climi::origin-x))
         (y (slot-value record 'climi::origin-y))
         (colour (if ink (css-color ink) "rgba(0,0,0,1.000)")))
    (when (and (stringp string) (plusp (length string)))
      (svg-write canvas "<g~@[ transform=\"~a\"~]>"
                 (and transformation (svg-transformation-matrix transformation)))
      (unless (svg-glyph-run canvas string x y style ink)
        (svg-write canvas "<text x=\"~a\" y=\"~a\" font-family=\"~a\" font-size=\"~a\" font-style=\"~a\" font-weight=\"~a\" fill=\"~a\">~a</text>"
                   (svg-number x) (svg-number y)
                   (css-font-family style) (or (svg-font-size style) "12")
                   (css-font-style style) (css-font-weight style)
                   colour (svg-escape string)))
      (svg-write canvas "</g>"))))

(defun svg-emit-line-record (canvas record)
  ; swallow-ok: SVG 线记录 ink 探测回落
  (let ((ink (ignore-errors (climi::graphics-state-ink record))))
    (svg-write canvas "<line x1=\"~a\" y1=\"~a\" x2=\"~a\" y2=\"~a\" stroke=\"~a\" stroke-width=\"1\"/>"
               (svg-number (slot-value record 'climi::point-x1))
               (svg-number (slot-value record 'climi::point-y1))
               (svg-number (slot-value record 'climi::point-x2))
               (svg-number (slot-value record 'climi::point-y2))
               (if ink (css-color ink) "rgba(0,0,0,1.000)"))))

(defun svg-emit-polygon-record (canvas record)
  "多边形：填充的就是公式的分数线/根号/大括号轮廓，未填充的描边。"
  (let* ((coords (slot-value record 'climi::coord-seq))
         (filled (slot-value record 'climi::filled))
         ; swallow-ok: SVG 多边形记录 ink 探测回落
         (ink (ignore-errors (climi::graphics-state-ink record)))
         (color (if ink (css-color ink) "rgba(0,0,0,1.000)")))
    (when (plusp (length coords))
      (let ((path (with-output-to-string (out)
                    (loop for i from 0 below (length coords) by 2
                          do (format out "~:[M ~;L ~]~a ~a "
                                     (plusp i)
                                     (svg-number (aref coords i))
                                     (svg-number (aref coords (1+ i))))
                          finally (when filled (write-string "Z" out))))))
        (svg-write canvas "<path d=\"~a\" fill=\"~a\"~:[ stroke=\"~a\"~;~] stroke-width=\"1\"/>"
                   (string-trim '(#\Space) path)
                   (if filled color "none")
                   filled
                   color)))))

(defun svg-emit-rectangle-record (canvas record)
  "矩形记录：公式的分数线/根号横线走的就是这条（draw-rectangle*）。"
  ; swallow-ok: SVG 矩形记录 ink 探测回落
  (let ((ink (ignore-errors (climi::graphics-state-ink record))))
    (svg-rect canvas
              (slot-value record 'climi::left) (slot-value record 'climi::top)
              (slot-value record 'climi::right) (slot-value record 'climi::bottom)
              :fill (if (slot-value record 'climi::filled)
                        (if ink (css-color ink) "rgba(0,0,0,1.000)")
                        "none")
              :stroke (if ink (css-color ink) "rgba(0,0,0,1.000)"))))

(defun outline-contours-output-record-contours (record)
  "CONTOURS of EIKONAL.MATH's outline-contours record, or NIL.

The export system deliberately does not depend on eikonal.math: it only looks
the class and its reader up when the package is present.  Formula glyphs on a
recording stream are stored as this custom record (one record for a whole
multi-contour glyph); without this translation SVG export drops every formula
glyph and leaves only the rules.  See FORMULA-DRAW.LISP's
MEDIUM-DRAW-POLYGON-CONTOURS*."
  (let* ((package (find-package "EIKONAL.MATH"))
         (class-symbol (and package (find-symbol "OUTLINE-CONTOURS-OUTPUT-RECORD" package)))
         (class (and class-symbol (find-class class-symbol nil))))
    (when (and class (typep record class))
      (let ((reader (find-symbol "OUTLINE-CONTOURS-OUTPUT-RECORD-CONTOURS" package)))
        (and reader (funcall (fdefinition reader) record))))))

(defun svg-emit-outline-contours-record (canvas record contours)
  "One record holding all contours of a glyph -> one filled SVG path.

The contours are already in the recording stream's user coordinates (the
record's MEDIUM-DRAW-POLYGON-CONTOURS* method applies the medium transform
before recording), so no extra transform is needed here."
  ; swallow-ok: SVG 轮廓记录 ink 探测回落
  (let* ((ink (ignore-errors (climi::graphics-state-ink record)))
         (color (if ink (css-color ink) "rgba(0,0,0,1.000)")))
    (let ((path (with-output-to-string (out)
                  (dolist (contour contours)
                    (loop for index from 0 below (length contour) by 2
                          do (format out "~:[M ~;L ~]~a ~a "
                                     (plusp index)
                                     (svg-number (aref contour index))
                                     (svg-number (aref contour (1+ index))))
                          finally (write-string "Z " out))))))
      (svg-write canvas "<path d=\"~a\" fill=\"~a\" fill-rule=\"nonzero\"/>"
                 (string-trim '(#\Space) path) color))))

(defun svg-emit-record (canvas record)
  "把一个 output record（含复合记录）翻成 SVG 元素。"
  (typecase record
    (climi::draw-text-output-record (svg-emit-text-record canvas record))
    (climi::draw-line-output-record (svg-emit-line-record canvas record))
    (climi::draw-polygon-output-record (svg-emit-polygon-record canvas record))
    (climi::draw-rectangle-output-record (svg-emit-rectangle-record canvas record))
    (t (let ((contours (outline-contours-output-record-contours record)))
         (if contours
             (svg-emit-outline-contours-record canvas record contours)
             (clim:map-over-output-records
              (lambda (child) (svg-emit-record canvas child))
              record))))))

(defun svg-emit-inline-object (canvas object x baseline width height depth ascent)
  "OBJECT 在 (X, BASELINE) 处的矢量绘制。

先在离屏记录流上按 GUI 的调用画一遍（`DRAW-TYPESET-INLINE-OBJECT`，与
paint-boxes.lisp 的默认方法逐参相同），再把记录平移到位后输出。

先写进临时画布再整体包进 <g>：中途出错时不能留下半个 <g>，那会让整个 SVG
变成不合法的 XML（rsvg-convert 直接拒收）。"
  (call-with-inline-object-device
   (+ width 8) (+ height depth 8)
   (lambda (device)
     (let* ((stream (clim:medium-sheet (clim:device-medium device)))
            (pad 4)
            (buffer (make-svg-canvas :width width :height (+ height depth)
                                     :out (make-string-output-stream)
                                     :background :transparent)))
       (handler-case
           ;; 记录流上要先有一个**真的**正文文本样式：引用对象按
           ;; (MEDIUM-TEXT-STYLE stream) 量文字、画文字，离屏设备的默认样式里
           ;; SIZE 是 :NORMAL（不是数）→ stream-string-width 直接报
           ;; "The value :NORMAL is not of type REAL"（2026-11-27）。
           (let* ((body-style (clim:make-text-style
                               :sans-serif :roman
                               (or (and (boundp 'tsclim:*typeset-base-font-size*)
                                        tsclim:*typeset-base-font-size*)
                                   12)))
                  (record (clim:with-drawing-options (stream :text-style body-style)
                            (clim:with-output-to-output-record (stream)
                              (tsclim:draw-typeset-inline-object
                               object stream pad (+ pad height) ascent)))))
             (svg-emit-record buffer record)
             (svg-write canvas "<g transform=\"translate(~a ~a) translate(~a ~a)\">~a</g>"
                        (svg-number x) (svg-number baseline)
                        (svg-number (- pad)) (svg-number (- (+ pad height)))
                        (get-output-stream-string (svg-canvas-out buffer))))
         (error (condition)
           (svg-write canvas "<!-- inline object failed: ~a: ~a -->"
                      (svg-escape (princ-to-string (type-of object)))
                      (svg-escape (princ-to-string condition)))))))))

(defmethod tsclim:paint-typeset-object
    ((painter svg-painter) (box tsclim:typeset-object-box) x baseline)
  (let* ((object (tsclim:typeset-object-box-object box))
         (canvas (svg-painter-canvas painter))
         (height (ts:box-height box))
         (depth (ts:box-depth box)))
    (cond
      ((typep object 'clime:pattern)
       (svg-write-image canvas object
                        x (- baseline height)
                        (ts:box-width box)
                        (+ height depth)))
      (t
       (svg-emit-inline-object canvas object x baseline
                               (ts:box-width box) height depth height)))
    box))

(defmethod tsclim:paint-typeset-piece
    ((painter svg-painter) (box tsclim:typeset-object-piece-box) x baseline)
  (let ((object (tsclim:typeset-object-piece-box-object box)))
    (if (typep object 'clime:pattern)
        (tsclim:paint-typeset-object painter box x baseline)
        ;; 断点单元（L5）默认关闭；开了以后按 piece 的几何记录同一套绘制。
        (clim:map-over-output-records
         (lambda (child) (declare (ignore child)) nil)
         box))
    box))

;;; ---------------------------------------------------------------------------
;;; Block frames (same appearance as the CLIM implementation)
;;; ---------------------------------------------------------------------------

(defun svg-table-row-header-p (box)
  (and (typep box 'ts:block-box)
       (ts::block-box-table-header-p box)))

(defmethod ts:paint-block-frame
    ((painter svg-painter) (box ts:block-box))
  (let* ((canvas (svg-painter-canvas painter))
         (x1 (tsclim:typeset-painter-x painter))
         (y1 (tsclim:typeset-painter-y painter))
         (width (ts:box-width box))
         (height (+ (ts:box-height box) (ts:box-depth box)))
         (x2 (+ x1 width))
         (y2 (+ y1 height))
         (kind (ts:block-box-kind box))
         (radius 6)
         (ink (lambda (face attribute fallback)
                (tsclim:block-frame-ink face attribute fallback))))
    (when (and (plusp width) (plusp height))
      (case kind
        (:code
         (svg-rect canvas x1 y1 x2 y2
                   :fill (css-color (funcall ink :chat-code :background
                                             (clim:make-gray-color 0.955)))
                   :rx radius)
         (let ((language (ts:block-box-language box)))
           (when language
             (let ((header-height (min height 18)))
               (svg-rect canvas x1 y1 x2 (+ y1 header-height)
                         :fill (css-color (funcall ink :chat-code-header :background
                                                   (clim:make-gray-color 0.92))))
               (svg-text canvas (string-downcase (string language))
                         (+ x1 8) (+ y1 (- header-height 5))
                         (clim:make-text-style :fix :roman 11)
                         (funcall ink :shadow :foreground
                                  (clim:make-gray-color 0.45))))))
         (svg-rect canvas x1 y1 x2 y2
                   :fill "none"
                   :stroke (css-color (funcall ink :chat-code-border :foreground
                                               (clim:make-gray-color 0.88)))
                   :stroke-width 1 :rx radius))
        (:quote
         (svg-rect canvas x1 y1 (+ x1 2) y2
                   :fill (css-color (funcall ink :chat-table-accent :foreground
                                             (clim:make-rgb-color 0.72 0.79 0.91)))))
        (:rule
         (let ((y (+ y1 (/ height 2))))
           (svg-line canvas x1 y x2 y
                     :stroke (css-color (funcall ink :chat-table-border :foreground
                                                 (clim:make-gray-color 0.78))))))
        (:table-row
         (when (svg-table-row-header-p box)
           (svg-rect canvas x1 y1 x2 y2
                     :fill (css-color (funcall ink :chat-table-header :background
                                               (clim:make-gray-color 0.95))))))
        (:table
         (when (> (- y2 y1) (* 2 radius))
           (svg-rect canvas (+ x1 1) (+ y1 radius) (+ x1 3) (- y2 radius)
                     :fill (css-color (funcall ink :chat-table-accent :foreground
                                               (clim:make-rgb-color 0.72 0.79 0.91)))))
         (svg-rect canvas x1 y1 x2 y2
                   :fill "none"
                   :stroke (css-color (funcall ink :chat-table-border :foreground
                                               (clim:make-gray-color 0.78)))
                   :stroke-width 1 :rx radius))
        (t nil)))
    box))

;;; ---------------------------------------------------------------------------
;;; Page → file
;;; ---------------------------------------------------------------------------

(defun svg-for-page (page &key (background :white) base-text-style
                                 (text-as-paths t))
  "把 PAGE 渲染成 SVG 字符串。

BASE-TEXT-STYLE 给没有显式 style 的盒（公式号）用；窗格导出传窗格的 medium
text style，A4 导出用文档基准。TEXT-AS-PATHS 为 NIL 时普通文字写 <text>
（可选中），为 T 时写字形轮廓（与窗口同源）。"
  (let* ((*svg-text-as-paths* text-as-paths)
         (*svg-base-text-style* (or base-text-style
                                    +svg-default-text-style+))
         ; swallow-ok: SVG 导出字体 device 创建/清理的可选回退
         (font-device (ignore-errors
                        (eikonal.clim.raster-image:make-raster-device
                         :width 32 :height 32 :scale 1)))
         (*svg-font-port* (and font-device
                               (clim:port (clim:device-medium font-device))))
         (canvas (make-svg-canvas :width (page-width page)
                                  :height (page-height page)
                                  :out (make-string-output-stream)
                                  :background background))
         (painter (make-instance 'svg-painter :canvas canvas))
         (x (page-content-x page))
         (y (- (page-content-y page) (page-y0 page))))
    (unwind-protect
         (progn
           (svg-write canvas "<?xml version=\"1.0\" encoding=\"UTF-8\"?>~%")
           (svg-write canvas "<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:xlink=\"http://www.w3.org/1999/xlink\" width=\"~apt\" height=\"~apt\" viewBox=\"0 0 ~a ~a\">~%"
                      (svg-number (page-width page)) (svg-number (page-height page))
                      (svg-number (page-width page)) (svg-number (page-height page)))
           (unless (eq background :transparent)
             (svg-rect canvas 0 0 (page-width page) (page-height page)
                       :fill (css-color (background-ink background))))
           (tsclim:paint-typeset-layout (page-layout page) nil
                                        :painter painter
                                        :x x :y y
                                        :clip-y0 (page-y0 page)
                                        :clip-y1 (page-y1 page))
           (svg-write canvas "</svg>~%")
           (get-output-stream-string (svg-canvas-out canvas)))
      (when font-device
        ; swallow-ok: SVG 导出字体 device 创建/清理的可选回退
        (ignore-errors (clim:device-end font-device))))))

(defun render-page-svg (page pathname &key (background :white) base-text-style
                                          (text-as-paths t))
  (let ((pathname (pathname pathname)))
    (ensure-directories-exist pathname)
    (with-open-file (stream pathname :direction :output :if-exists :supersede
                                       :if-does-not-exist :create
                                       :external-format :utf-8)
      (write-string (svg-for-page page
                                  :background background
                                  :base-text-style base-text-style
                                  :text-as-paths text-as-paths)
                    stream))
    pathname))

(defclass svg-backend (export-backend)
  ()
  (:default-initargs :name :svg)
  (:documentation "SVG：每页一个矢量文件（文字是可选的 <text>）。"))

(defmethod backend-page ((backend svg-backend) page pathname
                         &key (background :white) base-text-style
                           (text-as-paths t) &allow-other-keys)
  (declare (ignore backend))
  (render-page-svg page pathname
                   :background background
                   :base-text-style base-text-style
                   :text-as-paths text-as-paths))

;;; ---------------------------------------------------------------------------
;;; Registration
;;; ---------------------------------------------------------------------------

(register-export-backend (make-instance 'png-backend :name :png))
(register-export-backend (make-instance 'svg-backend :name :svg))
