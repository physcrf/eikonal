;;;; metrics.lisp -- fill in the Computer Modern metrics the engine lacks.
;;;;
;;;; The typesetting engine carries real CM metrics, but only for the glyphs its
;;;; own tests use: its cmsy10 table stops at codes 0-18, 49, 112 and 126, so
;;;; most of the symbols a formula needs -- <= is cmsy 20, in is cmsy 50, -> is
;;;; cmsy 33 -- have no metrics at all, and the engine typesets *nothing* for
;;;; them (fetch fails, the noad contributes no box).  The same is true of the
;;;; cmr accent slots (the macron of \bar is cmr 22, absent from the engine's
;;;; table) and of a few cmmi letters.
;;;;
;;;; CM-METRICS.LISP (generated from the real TFMs by
;;;; eikonal/dev/tools/generate-cm-metrics.py) has every glyph, and
;;;; INSTALL-CM-METRICS adds only the codes the engine does not already have:
;;;; wherever the engine has data, its numbers still win.  Every formula this
;;;; extension builds uses (CM-FONTS), one shared patched font vector.
;;;;
;;;; The fonts are shared: a formula's box and the glyphs the draw path emits
;;;; must come from the same vector.  :CHAR nodes carry no width/height/depth in
;;;; the box, so DRAW-TEX-BOX resolves them through FORMULA-BOX-WIDTH/-HEIGHT/
;;;; -DEPTH, which ask the same font vector; any draw path for a patched formula
;;;; therefore has to use (CM-FONTS), not (MAKE-DEFAULT-FONTS).

(cl:in-package #:eikonal.math)

(defun install-cm-metrics (&optional (fonts (tex:make-default-fonts)))
  "Add what the TFMs have and FONTS does not, in place.  Returns FONTS.

Three tables, because a character's TFM entry is three things: its metrics, the
next larger design of the same glyph (NEXTLARGER), and, for the extensible
ones, the pieces it is assembled from.  The engine's own tables stop after the
parentheses -- cmex 0 -> 16 -> 18 -- so a \\left[ around a two-row matrix had no
18pt bracket to grow into and stayed at 12pt, and \\left| could not be built
out of bar pieces at all; the real chains are the ones the TFMs declare.

Where the engine already has data the engine's numbers still win and the links
are merged over its own, which for the parentheses and the big operators are the
same numbers anyway (cmex 0 -> 16 -> 18 is what cmex10.tfm says)."
  (loop for (slot . entries) in *cm-metrics*
        for font = (and (< slot (length fonts)) (aref fonts slot))
        when font
          do (loop for (code width height depth italic) in entries
                   ;; The engine's make-cmex-font installs the cmex10 design into
                   ;; slots 7/11.  The MF2 baseline (LaTeX default) uses cmex7
                   ;; for script and cmex7@5pt for scriptscript, so those slots
                   ;; must take the generated cmex7 metrics even where the engine
                   ;; already has a char.  Other families keep the rule that the
                   ;; engine's own data wins.
                   when (or (member slot '(7 11))
                            (not (eikonal.math.typesetting::math-font-char-exists-p font code)))
                   do (setf (gethash code (eikonal.math.typesetting::math-font-chars font))
                            (list width height depth italic))))
  (loop for (slot . links) in *cm-larger-variants*
        for font = (and (< slot (length fonts)) (aref fonts slot))
        when font
          do (loop for (code . larger) in links
                   do (eikonal.math.typesetting::math-font-set-larger-variant
                       font code larger)))
  (loop for (slot code top mid bottom repeat) in *cm-extensible*
        for font = (and (< slot (length fonts)) (aref fonts slot))
        when font
          do (eikonal.math.typesetting::math-font-set-extensible-parts
              font code top mid bottom repeat))
  fonts)

(defparameter *math-x-height-scale* 1.2
  "公式字号相对所在正文的放大倍数：让数学小写字母与正文 x 高一致。

正文族（:PROSE：Noto Sans CJK SC 的 x 高 543/1000 em，用户配置的 HarmonyOS
Sans SC 519/1000）比 Computer Modern / Latin Modern Math 的数学斜体（x 高
431/1000 em）高出一截，同样名义字号下公式小写字母显得偏小。LaTeX 里正文是
CM Roman、数学是 CM Math Italic，两者 x 高相同，PDF 里一样大。519/431 ≈ 1.2
取自 HarmonyOS Sans SC 与 latinmodern-math.otf 实测：用户 2026-12-17 对比
LaTeX PDF 报“数学公式字体应该更大一点，小写字母与正文同等大小”。

数字不跟这个系数走，见 *MATH-DIGIT-SCALE*。")

(defparameter *math-digit-scale* 1.12
  "数学公式里数字相对正文数字的放大倍数。

公式数字用 Computer Modern Roman（普通 cmr，10pt 设计），它的数字墨迹高
0.666em（latinmodern-math.otf 的 '0'/'1'）；正文族 HarmonyOS Sans SC 与
Noto Sans CJK SC 的数字墨迹高约 0.745em（'0'）/0.733em（'1'）。
0.745/0.666 ≈ 1.12：数字按这个比例放大才与正文数字齐高。之前把公式整体按
x 高放大 1.2 倍，数字因此比正文大（用户 2026-12-17 报数字大小不应直接缩放）。

实现上不是再乘一次公式 scale：CM-FONTS 里的数字 family 字体预先按
*MATH-DIGIT-SCALE* / *MATH-X-HEIGHT-SCALE* 缩小，流的 1.2 倍全局 scale
再把它乘回来，于是公式数字落在 *MATH-DIGIT-SCALE*。显式 SCALE 的公式用
原样数字字体（CM-FONTS-UNSCALED-DIGITS），保持原有的数字比例。")

(defparameter *math-operator-scale* (/ *math-digit-scale* *math-x-height-scale*)
  "数学里加减运算符（+, −, ±, ∓）相对 CM 设计字号的绘制倍数：与数字同一个比例。

公式整体按 *MATH-X-HEIGHT-SCALE*（1.2）放大，让小写字母与正文 x 高一致；数字以
数字 family 预缩放到 *MATH-DIGIT-SCALE*（1.12），而 + − ± ∓ 仍取 10pt 的 cmr/cmsy
设计，跟着放大到 1.2 倍，比旁边的数字显大（用户 2026-12-17 报「加减号也应该缩小
一点，和数字大小对应」）。按 1.12/1.2 = 14/15 把它们的绘制字号缩回去即可对齐。
显式 SCALE 的公式用原样数字字体，不缩（见 FORMULA.LISP DRAW-INLINE-OBJECT）。")

(defparameter *operator-glyph-size-factor* nil
  "Non-NIL when DRAW-CHAR shrinks the arithmetic operator glyphs (+, −, ±, ∓)
by this factor.

Defined here, before FORMULA.LISP, so FORMULA.LISP's
DRAW-INLINE-OBJECT compiles its LET as a dynamic binding.  When this was a
DEFPARAMETER in FORMULA-DRAW.LISP (loaded after FORMULA.LISP), the LET was
lexical and DRAW-CHAR read the global NIL instead (MF1 §2.2).

The stream formula's scale carries *MATH-X-HEIGHT-SCALE* (1.2) so lowercase
letters match the prose x-height; the digits come from a family pre-scaled by
*MATH-DIGIT-SCALE*/*MATH-X-HEIGHT-SCALE*, but +/−/±/∓ still come from the 10pt
cmr/cmsy designs full size and look bigger than the digits beside them (user
2026-12-17).  Bound to *MATH-OPERATOR-SCALE* while a stream-scale formula is
drawn; an explicit-SCALE formula keeps the unscaled digit fonts and leaves
this NIL.")

(defparameter *cm-fonts-unscaled-digits* nil
  "安装好 CM 度量/Unicode 回退的字体向量，数字 family 是原样 cmr 副本。

显式 SCALE 的公式没有流的 x-height 放大，必须用这一份，数字才和旧公式一致。")

(defun cm-fonts-unscaled-digits ()
  "数字不按正文高度标定的 CM 字体向量（显式 SCALE 公式用）。"
  (or *cm-fonts-unscaled-digits*
      (setf *cm-fonts-unscaled-digits*
            (install-unicode-glyphs (install-cm-metrics)))))

(defparameter *cm-fonts* nil
  "共享的公式字体向量：CM 度量 + Unicode 回退 + 按正文数字高度标定的数字 family。

NIL 表示还没建；第一次 CM-FONTS 时从 CM-FONTS-UNSCALED-DIGITS 复制一份再
替换数字 family。")

(defun cm-fonts ()
  "公式排版用的字体向量。

除 TeX 自己使用的 cmr/cmmi/cmsy/cmex 外，数字 family 的字体按
*MATH-DIGIT-SCALE* / *MATH-X-HEIGHT-SCALE* 预缩放，使流公式在全局
*MATH-X-HEIGHT-SCALE* 放大之后数字正好是正文数字的高度；不预缩放时数字会
跟着小写字母一起被 1.2 倍放大。"
  (or *cm-fonts*
      (let ((fonts (copy-seq (cm-fonts-unscaled-digits))))
        (tex:install-digit-fonts
         fonts
         :scale (/ *math-digit-scale* *math-x-height-scale*))
        (setf *cm-fonts* fonts))))
