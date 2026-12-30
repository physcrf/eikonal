;;;; 公式的 TeX 盒 → CLIM 绘制。
;;;;
;;;; 从 FORMULA.LISP 拆出：盒遍历、字形 Unicode/字体选择、CM 轮廓（fence/
;;;; 大根号）、规则线与 DRAW-TEX-BOX。纯绘制代码，不读编辑状态；编辑态的选区/
;;;; 焦点/caret 仍由 FORMULA.LISP 的 DRAW-INLINE-OBJECT 负责。

(in-package #:eikonal.math)

;;; Walking the box.

;;; Drawing a character needs a Unicode codepoint, but a TeX box only carries
;;; the font and the font's slot.  The symbol table (SYMBOLS.LISP) knows
;;; the codepoint of every TeXmacs symbol, so the table below turns the pairs
;;; the formulas actually use back into characters; for everything else the
;;; typesetting library's own CM preview mapping is the fallback.  Slots that
;;; TeX does not put in a font (the big integral signs of cmex, say) are listed
;;; by hand.

(defparameter *ink-boxes*
  (let ((table (make-hash-table)))
    (loop for (code top bottom) in *glyph-ink-box*
          do (setf (gethash code table) (list top bottom)))
    table)
  "Unicode codepoint -> (top bottom) of the glyph's ink, in 1/1000 em, for the
designs that are drawn scaled to fill a TeX box (see SYMBOLS-UNICODE.LISP,
where the numbers come from the display fonts' glyf tables).")

(defparameter *ink-boxes-by-code* (make-hash-table :test #'equal)
  "(\"family\" . slot) -> (top bottom), for a glyph whose scaling depends on the
font *slot* rather than on the character.  U+2192 is the awkward one: it is both
\\vec (cmr 23) and \\to (cmsy 33).  \\vec is an accent and has to be *scaled into
its TeX box* -- an accent's box is a small mark's box while the display font's
arrow is a wide glyph at mid-height, so drawn plain it lands ON the letter
instead of above it.  \\to is a relation, drawn at its own size like any other
symbol, and scaling it into a relation's box shrank it to a few pixels -- the
arrow simply vanished.  One table keyed by codepoint cannot say both, so the
accent's numbers live here, under its slot.

The two numbers are picked for the result rather than copied from the glyph:
SIZE comes from the ink's height (TOP - BOTTOM) and the y from TOP, so TOP = 250
keeps the arrow's ink top at the box's top, and BOTTOM = -750 (a difference of a
whole em) makes it small enough that its stroke is thin -- with -250 the arrow
came out twice as big and too heavy.")
(setf (gethash (cons "cmr" 23) *ink-boxes-by-code*) '(250 -750))

(defparameter *glyph-family* (make-hash-table :test #'equal)
  "(\"cmr\" . slot) -> the text family to draw a fallback glyph with, when the
default serif does not have it (see UNICODE.LISP).")

(defun script-capital-symbol-p (name)
  "True for the script capitals (cal-A / b-cal-A, \\mathcal / \\mathcal-bold).

Latin Modern Math carries the Computer Modern calligraphic designs at those
codepoints; FreeSerif draws a different cursive hand (user: \\mathcal 的花体和
LaTeX 差别大), so these glyphs must not be routed to the free-serif fallback."
  (let ((start (cond ((uiop:string-prefix-p "b-cal-" name) 6)
                     ((uiop:string-prefix-p "cal-" name) 4))))
    (and start
         (= (length name) (1+ start))
         (upper-case-p (char name start)))))

(defun cmex-larger-chain (code)
  "CODE and, following cmex10's NEXTLARGER links, every larger design of the
same glyph.  A big operator grows along this chain in display style, and the box
then carries the *grown* slot (\\sum is 80, its display design 88; \\bigcup is
83, its display design 91), so every slot has to answer with the same shape."
  (let ((links (cdr (assoc 3 *cm-larger-variants*))))
    (loop for slot = code then (cdr (assoc slot links))
          while slot
          collect slot)))

(defparameter *glyph-unicode*
  (let ((table (make-hash-table :test #'equal)))
    ;; cmr and cmmi carry ASCII where ASCII says it is; the cmmi letters are
    ;; the slanted math variables, which DRAW-CHAR asks CLIM to slant.
    (loop for code from 32 below 127
          do (setf (gethash (cons "cmr" code) table) code)
             (setf (gethash (cons "cmmi" code) table) code))
    ;; **cmmi 的槽位不是 ASCII**：58 是句点、59 是逗号、60-63 是 < / > *。
    ;; 上面那一遍把 cmmi 的槽位号当码位用了，于是公式末尾的逗号（cmmi 59）画成
    ;; ASCII 59 的分号、句点（cmmi 58）画成 ASCII 58 的冒号 —— 用户看到的是
    ;; "(1) …," 显示成 "(1) …;"。cmr 那边是另一回事：OT1 的标点确实在 ASCII 位
    ;; 置上，所以那半边不动。
    (setf (gethash (cons "cmmi" 58) table) #x002E)   ; 句点
    (setf (gethash (cons "cmmi" 59) table) #x002C)   ; 逗号
    (setf (gethash (cons "cmmi" 60) table) #x003C)   ; <
    (setf (gethash (cons "cmmi" 61) table) #x002F)   ; /
    (setf (gethash (cons "cmmi" 62) table) #x003E)   ; >
    (setf (gethash (cons "cmmi" 63) table) #x002A)   ; *
    (loop for (name unicode class family code) in *symbols*
          for font = (aref #("cmr" "cmmi" "cmsy" "cmex") family)
          do (setf (gethash (cons font code) table) unicode))
    ;; Symbols CM has no glyph for are drawn as their Unicode character out of
    ;; the text font (code = codepoint, see UNICODE.LISP).
    (loop for (name unicode source) in *symbols-unicode*
          do (setf (gethash (cons "cmr" unicode) table) unicode)
             ;; and some of them need the second font: the families are
             ;; remembered per glyph.
             (when (and (or (fourth (assoc name *symbols-unicode* :test #'string=))
                            ;; Blackboard bold: the AMS papers use the msbm
                            ;; design, whose serifed letters FreeSerif
                            ;; reproduces closely.  LM Math's blackboard is a
                            ;; different, sans-like design (\mathbb{I} is a
                            ;; plain hollow rectangle), so prefer the AMS-like
                            ;; fallback when it is installed.
                            (uiop:string-prefix-p "bbb-" name))
                        (fallback-font-available-p)
                        (not (script-capital-symbol-p name)))
               (setf (gethash (cons "cmr" unicode) *glyph-family*)
                     +fallback-family+)))
    ;; The cmr accent slots ((accent NAME x), see MATH-OBJECTS.LISP): plain.tex's
    ;; \mathaccent codes 18..23 and 92/94/95/126.  They are NOT ASCII -- drawing
    ;; them by their code asks the text font for a control character (a .notdef
    ;; box), and the ones that happen to land inside 32..126 come out as the
    ;; ASCII character that shares the code (a backslash for \ddot, an
    ;; underscore for \dot), which only looks right for \hat and \tilde by
    ;; accident.  Map them to the spacing modifier marks the text font has.
    (setf (gethash (cons "cmr" 18) table) #x0060)    ; \grave `
    (setf (gethash (cons "cmr" 19) table) #x00B4)    ; \acute ´
    (setf (gethash (cons "cmr" 20) table) #x02C7)    ; \check ˇ
    (setf (gethash (cons "cmr" 21) table) #x02D8)    ; \breve ˘
    (setf (gethash (cons "cmr" 22) table) #x00AF)    ; \bar   ¯
    (setf (gethash (cons "cmr" 23) table) #x2192)    ; \vec   →（U+20D7 那张组合箭头
                                                     ; DejaVu 与 FreeSerif 都没有，画出来是空框）
    (setf (gethash (cons "cmr" 92) table) #x00A8)    ; \ddot  ¨
    (setf (gethash (cons "cmr" 94) table) #x02C6)    ; \hat   ˆ
    (setf (gethash (cons "cmr" 95) table) #x02D9)    ; \dot   ˙
    (setf (gethash (cons "cmr" 126) table) #x02DC)   ; \tilde ˜
    ;; The big operators of cmex: LaTeX's \sum, \prod, \int, \oint and the
    ;; n-ary ones.  Most come from the symbol table above (TeXmacs spells them
    ;; <big-sum>, <big-cap>, ...); the two integrals have no TeXmacs symbol
    ;; name, so they are listed here.  Each base slot stands for its whole
    ;; NEXTLARGER chain: in display style the box carries the *grown* slot, and
    ;; those are not in *SYMBOLS* at all.  Without this the lookup fell through
    ;; to the typesetting renderer's *CMEX-GLYPH-UNICODE*, whose 88..95 entries
    ;; assume one shape per slot -- it drew \bigcup as an integral (91) and
    ;; \bigcap as a summation (92), and the slots it did not list (73 \oint,
    ;; 75 \odot, 77 \oplus, 79 \otimes, 97 \coprod) came out as the ASCII
    ;; character with that code ('I', 'K', 'M', 'O', 'a').
    (loop for (name unicode class family code) in *symbols*
          when (= family 3)
            do (dolist (slot (cmex-larger-chain code))
                 (setf (gethash (cons "cmex" slot) table) unicode)))
    (dolist (base '((82 . #x222B) (72 . #x222E)))   ; \int, \oint
      (dolist (slot (cmex-larger-chain (car base)))
        (setf (gethash (cons "cmex" slot) table) (cdr base))))
    table)
  "(\"family\" . slot) -> Unicode codepoint, for the glyphs formulas draw.")

(defun glyph-unicode (font code)
  "The Unicode codepoint to draw for CODE of FONT, or NIL when unmapped.

NIL means “draw a missing-glyph box”: cmsy/cmmi/cmex slot numbers are not
codepoints, so the old `code` fallback turned cmsy 34 (\uparrow) into `#`.
"
  (or (gethash (cons (tex:math-font-name font) code) *glyph-unicode*)
      (eikonal.math.typesetting::cm-glyph-code font code)))

(defun glyph-ink-box (font code character)
  "The (top bottom) ink box that scales FONT's CODE -- CHARACTER -- into its TeX
box, or NIL when the glyph is drawn at its own size.  A slot-specific entry wins
over the codepoint one, which is what keeps \\vec's arrow small while \\to's
stays a relation (see *INK-BOXES-BY-CODE*)."
  (or (gethash (cons (tex:math-font-name font) code) *ink-boxes-by-code*)
      (gethash character *ink-boxes*)))

(defun cmmi-letter-p (font character)
  "True when FONT is the math italic font and CHARACTER is a letter: TeX's
math variables are slanted, its digits and punctuation are not."
  (and (equal (tex:math-font-name font) "cmmi")
       (alpha-char-p character)))

(defparameter +greek-math-italic-codepoints+
  ;; Greek -> Mathematical Italic (U+1D6E2 uppercase / U+1D6FC lowercase).
  ;; The old draw used LM Roman Italic, whose Greek is a text design: alpha
  ;; came out as a Latin "a", gamma as "y".  LM Math's italic block has the
  ;; shapes TeX uses (same shapes as cmmi, drawn by the same font family).
  (let ((table (make-hash-table)))
    (loop for (from to) in
          '((#x0391 #x1D6E2) (#x0392 #x1D6E3) (#x0393 #x1D6E4) (#x0394 #x1D6E5)
            (#x0395 #x1D6E6) (#x0396 #x1D6E7) (#x0397 #x1D6E8) (#x0398 #x1D6E9)
            (#x0399 #x1D6EA) (#x039A #x1D6EB) (#x039B #x1D6EC) (#x039C #x1D6ED)
            (#x039D #x1D6EE) (#x039E #x1D6EF) (#x039F #x1D6F0) (#x03A0 #x1D6F1)
            (#x03A1 #x1D6F2) (#x03A3 #x1D6F4) (#x03A4 #x1D6F5) (#x03A5 #x1D6F6)
            (#x03A6 #x1D6F7) (#x03A7 #x1D6F8) (#x03A8 #x1D6F9) (#x03A9 #x1D6FA)
            (#x03B1 #x1D6FC) (#x03B2 #x1D6FD) (#x03B3 #x1D6FE) (#x03B4 #x1D6FF)
            (#x03B5 #x1D700) (#x03B6 #x1D701) (#x03B7 #x1D702) (#x03B8 #x1D703)
            (#x03B9 #x1D704) (#x03BA #x1D705) (#x03BB #x1D706) (#x03BC #x1D707)
            (#x03BD #x1D708) (#x03BE #x1D709) (#x03BF #x1D70A) (#x03C0 #x1D70B)
            (#x03C1 #x1D70C) (#x03C2 #x1D70D) (#x03C3 #x1D70E) (#x03C4 #x1D70F)
            (#x03C5 #x1D710) (#x03C6 #x1D711) (#x03C7 #x1D712) (#x03C8 #x1D713)
            (#x03C9 #x1D714) (#x03D1 #x1D717) (#x03D5 #x1D719) (#x03D6 #x1D71B)
            ;; µ（U+00B5 微符号）是 "mu" 的旧码点（TeXmacs 旧写法，cmmi 槽位
            ;; 22）；2026-12-29 起 mu 也登记希腊区的 U+03BC（规范码点，已在上面的
            ;; 希腊区表里）。这里保留 U+00B5 的映射：漏了它旧文档里的 µ 不会被
            ;; 认成希腊字母，会落到 LM Math 请求 U+00B5 这个 LM Math 里没有的
            ;; 字形，FreeType 报 "can't load #\MICRO_SIGN"，绘制退回替代字面——
            ;; 用户 2026-12-05 看到的「mnd.eikon 里 µ 显示风格和别的不一样」就是它。
            ;; ϱ/ϰ（U+03F1/U+03F0）同理：希腊区里，但数学斜体区在 U+1D71A/U+1D718。
            (#x00B5 #x1D707) (#x03F0 #x1D718) (#x03F1 #x1D71A) (#x03F5 #x1D716))
          do (setf (gethash from table) to))
    table)
  "Greek codepoint -> LM Math Mathematical Italic codepoint.")

(defun greek-math-italic-character (character)
  (and character (gethash (char-code character) +greek-math-italic-codepoints+)))

(defun rule-width (rule box)
  (if (tex:is-running (tex:n-width rule)) (tex:n-width box) (tex:n-width rule)))

(defun rule-height (rule box)
  (if (tex:is-running (tex:n-height rule)) (tex:n-height box) (tex:n-height rule)))

(defun rule-depth (rule box)
  (if (tex:is-running (tex:n-depth rule)) (tex:n-depth box) (tex:n-depth rule)))

(defun draw-rule (stream x baseline width height depth)
  "A rule sits on the baseline: HEIGHT above it, DEPTH below it.  The ink is
the stream's, so that a formula drawn in a colour draws its rules in it too."
  (eikonal.clim:draw-rectangle* stream
                        x (- baseline height)
                        (+ x width) (+ baseline depth)
                        :filled t))

;;; ---------------------------------------------------------------------------
;;; Fences and grown radicals: Computer Modern's own outlines
;;; ---------------------------------------------------------------------------
;;; A delimiter is the one place where the text font's glyph will not do.  CM
;;; keeps a separate *design* per size, and its tall fences grow in height
;;; without growing in width: the 24pt brace is 7.5pt wide, exactly as wide as
;;; the 10pt one, while the text font's brace drawn at 24pt is twice that.
;;; Scaled into the box it came out too fat and overhung the formula's edge, so
;;; a fence is drawn from its outline instead, mapped onto the TeX box -- the
;;; same thing the SVG renderer does (TYPESETTING/SRC/RENDER.LISP,
;;; SVG-DRAW-GLYPH-PATH), and the same designs Latin Modern Math ships.
;;;
;;; A grown radical is the same story: cmex 112..115 are the 12/18/24/30pt
;;; designs of the surd, and the display font's U+221A scaled into a 24pt box is
;;; a fat hook.  Drawing the design's outline keeps the stroke the width CM
;;; drew it.  The extensible pieces (116..118) are listed too: a radicand too
;;; tall for the largest design is assembled out of them, and they are outlines
;;; for the same reason.
;;;
;;; Only the *grown* cmex designs are listed.  Their sizes are CM's 12/18/24/30
;;; pt -- the NEXTLARGER chain CM-METRICS.LISP installs -- and LM numbers the
;;; same designs .v2/.v4/.v6/.v7, so cmex 2/104/20/34 are the four sizes of the
;;; bracket.  The 10pt designs stay with the text font: there the substitution
;;; is cosmetic and LM's 10pt brace is the *text* brace, not cmsy's -- and the
;;; 10pt surd (cmsy 112) is drawn at its own size anyway, since a small box is
;;; what it was designed for.
(defparameter *cmex-outline-glyph-names*
  '((0 . "parenleft.v2") (16 . "parenleft.v4") (18 . "parenleft.v6")
    (32 . "parenleft.v7")
    (1 . "parenright.v2") (17 . "parenright.v4") (19 . "parenright.v6")
    (33 . "parenright.v7")
    (2 . "bracketleft.v2") (104 . "bracketleft.v4") (20 . "bracketleft.v6")
    (34 . "bracketleft.v7")
    (3 . "bracketright.v2") (105 . "bracketright.v4") (21 . "bracketright.v6")
    (35 . "bracketright.v7")
    (8 . "braceleft.v2") (110 . "braceleft.v4") (26 . "braceleft.v6")
    (9 . "braceright.v2") (111 . "braceright.v4") (27 . "braceright.v6")
    (4 . "uni230A.v2") (106 . "uni230A.v4") (22 . "uni230A.v6")
    (36 . "uni230A.v7")
    (5 . "uni230B.v2") (107 . "uni230B.v4") (23 . "uni230B.v6")
    (37 . "uni230B.v7")
    (6 . "uni2308.v2") (108 . "uni2308.v4") (24 . "uni2308.v6")
    (38 . "uni2308.v7")
    (7 . "uni2309.v2") (109 . "uni2309.v4") (25 . "uni2309.v6")
    (39 . "uni2309.v7")
    (10 . "uni27E8.v2") (68 . "uni27E8.v4") (28 . "uni27E8.v6")
    (42 . "uni27E8.v7")
    (11 . "uni27E9.v2") (69 . "uni27E9.v4") (29 . "uni27E9.v6")
    (43 . "uni27E9.v7")
    ;; Extensible-delimiter pieces (cmex 48..67).  A fence taller than the
    ;; largest design -- the brace of a two-row case split, a \left[\right]
    ;; around a matrix -- is assembled by VAR-DELIMITER out of these pieces
    ;; (CM-EXTENSIBLE in CM-METRICS.LISP), not out of a single glyph.  They had
    ;; no entry here, so DRAW-GLYPH-OUTLINE declined them and the codepoint
    ;; lookup, which has none for a cmex slot, declined them too: every piece
    ;; became a missing-glyph box, i.e. a column of "?" where the case brace
    ;; should be.  LM Math keeps the pieces under the Unicode MATH-pieces block
    ;; (U+239B..U+23AD) and uses BRACELEFT.EX / BRACERIGHT.EX as the brace
    ;; extenders (they are assembly parts, so GLYPH-PATHS.LISP has them all).
    ;; 48/49 top, 64/65 bottom, 66/67 extender of the two parentheses;
    ;; 50..55 the same three for the brackets; 56..63 top/middle/bottom/extender
    ;; of the braces.
    (48 . "uni239B") (49 . "uni239E") (64 . "uni239D") (65 . "uni23A0")
    (66 . "uni239C") (67 . "uni239F")
    (50 . "uni23A1") (51 . "uni23A4") (52 . "uni23A3") (53 . "uni23A6")
    (54 . "uni23A2") (55 . "uni23A5")
    (56 . "uni23A7") (57 . "uni23AB") (58 . "uni23A9") (59 . "uni23AD")
    (60 . "uni23A8") (61 . "uni23AC") (62 . "braceleft.ex")
    (63 . "braceright.ex")
    ;; radicals: 112..115 = 12/18/24/30pt designs, 116/117/118 the extensible
    ;; pieces (bottom hook, extension, top).
    ;; Big operators: base design and its display design (the NEXTLARGER
    ;; chain).  These were missing here while the typesetting renderer had
    ;; them, so a display \int fell through to the text font and was scaled
    ;; with the ink-box heuristic -- 45% too tall against LaTeX.
    (80 . "summation") (88 . "summation.v1")
    (81 . "product") (89 . "product.v1")
    (82 . "integral") (90 . "integral.v1")
    (83 . "uni22C3") (91 . "uni22C3.v1")
    (84 . "uni22C2") (92 . "uni22C2.v1")
    (85 . "uni2A04") (93 . "uni2A04.v1")
    (86 . "uni22C0") (94 . "uni22C0.v1")
    (87 . "uni22C1") (95 . "uni22C1.v1")
    (70 . "uni2A06") (71 . "uni2A06.v1")
    (74 . "uni2A00") (75 . "uni2A00.v1")
    (76 . "uni2A01") (77 . "uni2A01.v1")
    (78 . "uni2A02") (79 . "uni2A02.v1")
    (96 . "uni2210") (97 . "uni2210.v1")
    ;; radicals: 112..115 = 12/18/24/30pt designs, 116/117/118 the extensible
    ;; pieces (bottom hook, extension, top).
    (112 . "radical.v1") (113 . "radical.v2")
    (114 . "radical.v3") (115 . "radical.v4")
    (116 . "uni23B7") (117 . "radical.ex") (118 . "radical.tp")
    ;; The n-ary operators whose glyph the display font does not have.  Their
    ;; Unicode is in the Supplementary block (U+2A00..) or one DejaVu Serif
    ;; skips (U+22C2/C3, U+222E), so drawn as text they came out as .notdef
    ;; boxes; the second font that does have them is a CFF OpenType file the
    ;; truetype loader cannot read.  Draw the LM design instead, like a fence:
    ;; base slot and its display design (the two links of the NEXTLARGER chain).
    (83 . "uni22C3") (91 . "uni22C3.v1")     ; \bigcup
    (84 . "uni22C2") (92 . "uni22C2.v1")     ; \bigcap
    (74 . "uni2A00") (75 . "uni2A00.v1")     ; \bigodot
    (76 . "uni2A01") (77 . "uni2A01.v1")     ; \bigoplus
    (78 . "uni2A02") (79 . "uni2A02.v1")     ; \bigotimes
    (85 . "uni2A04") (93 . "uni2A04.v1")     ; \biguplus
    (70 . "uni2A06") (71 . "uni2A06.v1")     ; \bigsqcup
    (86 . "uni22C0") (94 . "uni22C0.v1")     ; \bigwedge
    (87 . "uni22C1") (95 . "uni22C1.v1")     ; \bigvee
    (96 . "uni2210") (97 . "uni2210.v1")     ; \coprod
    (72 . "contourintegral") (73 . "contourintegral.v1"))
  "cmex10 slot -> the Latin Modern Math outline to draw that fence, radical or
n-ary operator with.")

(defun outline-number (string)
  "STRING as a number.  The tokenizer above hands over an integer, a decimal or
an exponent, which is what READ-FROM-STRING reads as the obvious number."
  (let ((*read-eval* nil))
    (read-from-string string)))

(defun outline-path-commands (data)
  "The SVG path DATA as ((command . coordinates) ...), in order.

GLYPH-PATHS.LISP uses absolute M, L, H, V, C and Z only, but this reads SVG's
grammar anyway so that a regenerated table with more of it still reads: the
command letters are collected one run of numbers at a time, and the coordinates
are parsed as reals (the generator writes them with FORMAT's ~g)."
  (let ((commands '())
        (index 0)
        (length (length data)))
    (flet ((separator-p (character)
             (member character '(#\Space #\Tab #\Newline #\,))))
      (loop while (< index length) do
        (let ((character (char data index)))
          (cond
            ((separator-p character) (incf index))
            ((alpha-char-p character)
             (push (cons (char-upcase character) nil) commands)
             (incf index))
            (t
             (let ((start index))
               (when (member (char data index) '(#\- #\+)) (incf index))
               (loop while (and (< index length)
                                (or (digit-char-p (char data index))
                                    (char= (char data index) #\.)))
                     do (incf index))
               (when (and (< index length)
                          (member (char data index) '(#\e #\E)))
                 (incf index)
                 (when (and (< index length)
                            (member (char data index) '(#\- #\+)))
                   (incf index))
                 (loop while (and (< index length)
                                  (digit-char-p (char data index)))
                       do (incf index)))
               (push (outline-number (subseq data start index))
                     (cdr (first commands)))))))))
    (dolist (entry commands) (setf (cdr entry) (nreverse (cdr entry))))
    (nreverse commands)))

(defun outline-path-segments (data)
  "DATA as (:move x y), (:line x y), (:cubic x1 y1 x2 y2 x y) and (:close),
in font units with y up."
  (let ((segments '())
        (x 0) (y 0) (start-x 0) (start-y 0))
    (flet ((add (segment) (push segment segments)))
      (dolist (entry (outline-path-commands data))
        (let ((command (car entry))
              (numbers (cdr entry)))
          (case command
            (#\M
             (loop for first = t then nil
                   while numbers
                   do (let ((px (pop numbers)) (py (pop numbers)))
                        (setf x px y py)
                        (if first
                            (progn (setf start-x x start-y y)
                                   (add (list :move x y)))
                            (add (list :line x y))))))
            (#\L
             (loop while numbers
                   do (let ((px (pop numbers)) (py (pop numbers)))
                        (setf x px y py)
                        (add (list :line x y)))))
            (#\H
             (loop while numbers
                   do (setf x (pop numbers))
                      (add (list :line x y))))
            (#\V
             (loop while numbers
                   do (setf y (pop numbers))
                      (add (list :line x y))))
            (#\C
             (loop while numbers
                   do (let ((x1 (pop numbers)) (y1 (pop numbers))
                            (x2 (pop numbers)) (y2 (pop numbers))
                            (px (pop numbers)) (py (pop numbers)))
                        (add (list :cubic x1 y1 x2 y2 px py))
                        (setf x px y py))))
            (#\Z
             (add (list :close))
             (setf x start-x y start-y))
            (t (error "~s is not a path command I know: ~a" command data))))))
    (nreverse segments)))

(defparameter *outline-path-cache* (make-hash-table :test #'equal)
  "Glyph name -> its parsed segments.  The table they come from is read-only.")

(defparameter *outline-design-cache* (make-hash-table :test #'equal)
  "Glyph name + pixel scale -> its local outline geometry.

The test must be EQUAL, not EQUALP: the key holds the glyph name as a string,
and EQUALP compares strings case-insensitively.  That made `cm-cmmi-m` and
`cm-cmmi-M` -- and cmex's parenleftbig / parenleftBig / parenleftBigg --
the same cache entry, so an uppercase letter or a larger delimiter was drawn
with whichever case was cached first (2026-12-18: a whole corpus export drew
M as m).

The outline paths are vector shapes; building the polygon/XOR region on every
paint is expensive (a page of \\mathcal glyphs repainted on each caret move).
Keep the local geometry and only translate it into place when drawing.")

(defparameter *outline-design-cache-limit* 4096
  "Bound the design cache; rare zoom levels should not grow it without end.")

(defun outline-segments (name)
  "NAME's segments, parsed once.  The table's entries are dotted -- the path
data is the tail of (name advance (x0 y0 x1 y1) . data) -- so it is CDDDR that
reaches it, not a FOURTH."
  (or (gethash name *outline-path-cache*)
      (setf (gethash name *outline-path-cache*)
            (outline-path-segments
             (cdddr (eikonal.math.typesetting::math-glyph-path name))))))

(defun outline-distance (x0 y0 x1 y1)
  (cl:sqrt (+ (expt (- x1 x0) 2) (expt (- y1 y0) 2))))

(defun outline-bezier-point (x0 y0 x1 y1 x2 y2 x3 y3 time)
  "De Casteljau at TIME on the cubic through the four control points."
  (let* ((u (- 1 time))
         (a0 (+ (* u x0) (* time x1))) (b0 (+ (* u y0) (* time y1)))
         (a1 (+ (* u x1) (* time x2))) (b1 (+ (* u y1) (* time y2)))
         (a2 (+ (* u x2) (* time x3))) (b2 (+ (* u y2) (* time y3)))
         (c0 (+ (* u a0) (* time a1))) (d0 (+ (* u b0) (* time b1)))
         (c1 (+ (* u a1) (* time a2))) (d1 (+ (* u b1) (* time b2))))
    (values (+ (* u c0) (* time c1)) (+ (* u d0) (* time d1)))))

(defun outline-polygons (segments x y pixel-x pixel-y)
  "SEGMENTS as coordinate lists for DRAW-POLYGON*, one per subpath.

The glyph origin goes to (X, Y) and PIXEL-X / PIXEL-Y are pixels per font unit
horizontally and vertically (CLIM's y grows downwards, the font's upwards).  They
are equal except where the vertical fit stretches a glyph to the box height; the
horizontal scale is always the design's natural one (see OUTLINE-GEOMETRY).  A
cubic is sampled into segments no longer than about 3px on
screen, which keeps a big brace's curves smooth without spending points on a
small one."
  (let ((polygons '())
        (points '())
        (current-x 0) (current-y 0))
    (labels ((emit (unit-x unit-y)
               ;; pushed as one flat stack, so that the reversal below yields
               ;; the (x1 y1 x2 y2 ...) sequence DRAW-POLYGON* wants
               (push (+ x (* unit-x pixel-x)) points)
               (push (- y (* unit-y pixel-y)) points))
             (cubic (x1 y1 x2 y2 x3 y3)
               (let* ((length (+ (outline-distance current-x current-y x1 y1)
                                 (outline-distance x1 y1 x2 y2)
                                 (outline-distance x2 y2 x3 y3)))
                      (finest (min pixel-x pixel-y))
                      (steps (max 4 (min 32 (ceiling (/ length (* 3.0d0 finest)))))))
                 (loop for index from 1 to steps
                       for time = (/ (float index 1.0d0) steps)
                       do (multiple-value-bind (bx by)
                              (outline-bezier-point current-x current-y
                                                    x1 y1 x2 y2 x3 y3 time)
                            (emit bx by))))
               (setf current-x x3 current-y y3)))
      (dolist (segment segments)
        (case (first segment)
          (:move
           (when points
             (push (nreverse points) polygons)
             (setf points '()))
           (setf current-x (second segment)
                 current-y (third segment))
           (emit current-x current-y))
          (:line
           (setf current-x (second segment)
                 current-y (third segment))
           (emit current-x current-y))
          (:cubic
           (cubic (second segment) (third segment)
                  (fourth segment) (fifth segment)
                  (sixth segment) (seventh segment)))
          (:close nil)))
      (when points (push (nreverse points) polygons))
      (nreverse polygons))))

(defun region-xor (region-a region-b)
  "The symmetric difference of two regions: the points in exactly one of them.

This is REGION-EXCLUSIVE-OR, which the geometry package defines but does not
export, so the two differences and the union are spelled out.  It is what an
even-odd fill *means* -- a point is painted when an odd number of contours
enclose it -- and, unlike a hand-written scanline fill, it goes through the
rasterizer, so a glyph's curved edges come out antialiased."
  (eikonal.clim:region-union
   (eikonal.clim:region-difference region-a region-b)
   (eikonal.clim:region-difference region-b region-a)))

(defstruct (outline-design (:constructor make-outline-design (polygons)))
  "The cached local geometry of one outline glyph at one pixel scale.

POLYGONS is the list of contours, each a flat (x1 y1 x2 y2 ...) list.  For a
multi-contour glyph the symmetric difference of the contours (even-odd holes)
is kept in REGION-CACHE; PIECE-CACHE is its one-time decomposition into
disjoint polygon coordinate lists.  Render streams fill all contours in one
output record (see OUTLINE-CONTOURS-OUTPUT-RECORD); other streams draw the
cached pieces through the caller's stream, so MAP-OVER-REGION-SET-REGIONS is
not re-run on every paint."
  polygons
  (region-cache nil)
  (region-computed-p nil)
  (piece-cache nil)
  (pieces-computed-p nil))

(defun outline-design-for (name pixel-x pixel-y)
  "Return the OUTLINE-DESIGN for NAME at local origin (0,0).

The design holds the glyph's contour polygons; the region form and its polygon
pieces are built lazily from them.  The caller translates it to the glyph's
position; the geometry itself is independent of that translation."
  (let* ((key (list name pixel-x pixel-y))
         (cached (gethash key *outline-design-cache*)))
    (unless cached
      (let ((polygons (outline-polygons (outline-segments name)
                                        0 0 pixel-x pixel-y)))
        (when (> (hash-table-count *outline-design-cache*)
                 *outline-design-cache-limit*)
          (clrhash *outline-design-cache*))
        (setf cached (make-outline-design polygons)
              (gethash key *outline-design-cache*) cached)))
    cached))

(defun outline-design-region (design)
  "DESIGN's glyph as one region (even-odd holes), built once on demand."
  (unless (outline-design-region-computed-p design)
    (let ((polygons (outline-design-polygons design)))
      (setf (outline-design-region-cache design)
            (cond ((null polygons) nil)
                  ((rest polygons)
                   (reduce #'region-xor
                           (mapcar #'eikonal.clim:make-polygon* polygons)))
                  (t (first polygons)))
            (outline-design-region-computed-p design) t)))
  (outline-design-region-cache design))

(defun outline-region-piece-coordinates (region)
  "REGION's polygon pieces as flat coordinate lists, or NIL if unsupported.

The region built by REGION-XOR consists of polygons and (possibly nested)
unions; collect the polygons once so the paint path can call
MEDIUM-DRAW-POLYGON* on the caller's stream without re-running the region map
every time."
  (let ((pieces '()))
    (labels ((walk (part)
               (cond
                 ((typep part 'eikonal.clim:standard-polygon)
                  (let ((coords '()))
                    (eikonal.clim:map-over-polygon-coordinates
                     (lambda (x y) (push x coords) (push y coords))
                     part)
                    (push (nreverse coords) pieces)))
                 ((typep part 'eikonal.clim:standard-region-union)
                  (dolist (sub (eikonal.clim:region-set-regions part))
                    (walk sub)))
                 (t (return-from outline-region-piece-coordinates nil)))))
      (cond ((null region) nil)
            (t (walk region) (nreverse pieces))))))

(defun outline-design-pieces (design)
  "DESIGN's fill pieces as flat coordinate lists, or NIL when unavailable.

A single-contour glyph is its own piece.  A multi-contour glyph is decomposed
once from its even-odd region; if the region has a shape other than polygons,
the caller falls back to DRAW-DESIGN on the region."
  (unless (outline-design-pieces-computed-p design)
    (setf (outline-design-piece-cache design)
          (let ((polygons (outline-design-polygons design)))
            (cond ((null polygons) nil)
                  ((rest polygons)
                   (outline-region-piece-coordinates
                    (outline-design-region design)))
                  (t (list (first polygons)))))
          (outline-design-pieces-computed-p design) t))
  (outline-design-piece-cache design))

;;; ---------------------------------------------------------------------------
;;; Filling a whole glyph through the caller's stream
;;; ---------------------------------------------------------------------------
;;;
;;; A glyph may have several contours.  Filling them one at a time through
;;; MEDIUM-DRAW-POLYGON* is both slow (the glyph gets decomposed/transformed once
;;; per piece) and, for even-odd region pieces, visibly seamed.  This operation
;;; records the contour list in one output record and, on the render medium,
;;; fills all contours in one AA pass (the font's nonzero winding rule).

(defgeneric medium-draw-polygon-contours* (medium polygon-seqs &key cache-key))

(defclass outline-contours-output-record
    (eikonal.clim:standard-displayed-output-record
     eikonal.clim:graphics-displayed-output-record)
  ((contours :initarg :contours
             :reader outline-contours-output-record-contours)
   ;; The contours are stored in the stream coordinates at recording time.
   ;; A retained page moves this record by changing OUTPUT-RECORD-POSITION
   ;; (the whole history root is translated on scroll); the old coordinates
   ;; must follow that delta on replay, or formulas stay at their pre-scroll
   ;; position while the text moves.  Keep the position at creation so replay
   ;; can compute exactly that delta.
   (initial-bounds-x :initarg :initial-bounds-x :initform 0.0d0
                     :accessor outline-contours-output-record-initial-x)
   (initial-bounds-y :initarg :initial-bounds-y :initform 0.0d0
                     :accessor outline-contours-output-record-initial-y)
   ;; RD10: optional glyph-shape key.  The renderer uses it, together with the
   ;; device transformation and subpixel phase, to reuse a rasterized alpha
   ;; mask instead of re-running the AA path rasterizer for every repaint.
   (cache-key :initarg :cache-key :initform nil
              :reader outline-contours-output-record-cache-key)))

(eikonal.clim.internals::defrecord-predicate outline-contours-output-record (contours)
  (if-supplied (contours)
    (equalp (slot-value record 'contours) contours)))

(defun outline-contours-bounds (contours)
  "Bounding rectangle of all coordinate sequences in CONTOURS."
  (let (x1 y1 x2 y2)
    (dolist (seq contours)
      (loop for index from 0 below (length seq) by 2
            for x = (aref seq index)
            for y = (aref seq (1+ index))
            do (setf x1 (if x1 (min x1 x) x)
                     x2 (if x2 (max x2 x) x)
                     y1 (if y1 (min y1 y) y)
                     y2 (if y2 (max y2 y) y))))
    (values (or x1 0) (or y1 0) (or x2 0) (or y2 0))))

(defun outline-coerce-contours (contours)
  (mapcar (lambda (seq)
            (if (vectorp seq) seq (coerce seq 'vector)))
          contours))

(defmethod medium-draw-polygon-contours* :around
    ((medium eikonal.clim.backend:transform-coordinates-mixin) polygon-seqs
     &key cache-key)
  (let* ((transform (eikonal.clim:medium-transformation medium))
         (identity (eikonal.clim:identity-transformation-p transform))
         (contours (outline-coerce-contours polygon-seqs)))
    (if identity
        (call-next-method medium contours :cache-key cache-key)
        (let* ((transformed
                 (mapcar (lambda (seq)
                           (eikonal.clim.internals::transform-positions transform seq))
                         contours))
               (old (eikonal.clim:medium-transformation medium)))
          (setf (eikonal.clim:medium-transformation medium)
                eikonal.clim:+identity-transformation+)
          (unwind-protect
               (call-next-method medium transformed :cache-key cache-key)
            (setf (eikonal.clim:medium-transformation medium) old))))))

(defmethod medium-draw-polygon-contours* :around
    ((stream eikonal.clim:output-recording-stream) polygon-seqs &key cache-key)
  (cond
    ((eikonal.clim:stream-recording-p stream)
     (let* ((transform (eikonal.clim:medium-transformation stream))
            (contours (outline-coerce-contours polygon-seqs))
            (transformed
              (if (eikonal.clim:identity-transformation-p transform)
                  contours
                  (mapcar (lambda (seq)
                            (eikonal.clim.internals::transform-positions transform seq))
                          contours)))
            (record (make-instance 'outline-contours-output-record
                                   :stream stream
                                   :contours transformed
                                   :cache-key cache-key)))
       (multiple-value-bind (x1 y1 x2 y2) (outline-contours-bounds transformed)
         (setf (outline-contours-output-record-initial-x record) x1
               (outline-contours-output-record-initial-y record) y1
               (eikonal.clim:rectangle-edges* record)
               (values x1 y1 x2 y2)))
       (eikonal.clim:stream-add-output-record stream record)))
    ((eikonal.clim:stream-drawing-p stream)
     (call-next-method stream polygon-seqs :cache-key cache-key))))

(defmethod eikonal.clim:replay-output-record
    ((record outline-contours-output-record) stream
     &optional region x-offset y-offset)
  (declare (ignore region))
  (multiple-value-bind (position-x position-y)
      (eikonal.clim:output-record-position record)
  (let ((dx (- position-x (outline-contours-output-record-initial-x record)))
        (dy (- position-y (outline-contours-output-record-initial-y record))))
    (eikonal.clim:with-drawing-options
        (stream :transformation
      (eikonal.clim:make-translation-transformation
          (+ x-offset dx) (+ y-offset dy)))
      (medium-draw-polygon-contours*
       stream (outline-contours-output-record-contours record)
       :cache-key (outline-contours-output-record-cache-key record))))))

(defmethod medium-draw-polygon-contours*
    ((sheet eikonal.clim:sheet) polygon-seqs &key cache-key)
  (let ((medium (eikonal.clim:sheet-medium sheet)))
    (when medium
      (medium-draw-polygon-contours* medium polygon-seqs :cache-key cache-key))))

;;; RD10: reuse rasterized outline masks.
;;;
;;; Each formula glyph is an outline filled through the AA path rasterizer.
;;; Scrolling a formula-heavy page repaints a few glyphs at a time, but the same
;;; glyph shapes/subpixel phases recur heavily: a 120-step scroll of
;;; derivations.eikon made 4531 outline draws from 159 glyph shapes and 1798
;;; shape+phase combinations.  Re-running AA for every one of those was 49% of
;;; the CPU samples and most of the 13MB/step allocation.  Cache the alpha mask
;;; (ink-independent) and fill it with FILL-IMAGE-MASK on later paints.
(defparameter *outline-mask-cache* (make-hash-table :test #'equal)
  "glyph-shape + transform + subpixel phase -> 8-bit alpha mask.")
(defparameter *outline-mask-cache-lock*
  (bt:make-lock "eikonal outline mask cache"))
(defparameter *outline-mask-cache-limit* 8192
  "Bound the outline mask cache; a huge corpus should not retain masks forever.")
(defparameter *outline-mask-cache-enabled-p* t
  "Bind to NIL to force the direct AA path (pixel-equivalence probes).")

(defun %outline-contours-device-bounds (contours transformation)
  "Bounding box of CONTOURS after the device TRANSFORMATION.

Iterates the coordinate lists without materializing transformed copies; this is
the hot path for cache hits."
  (declare (optimize (speed 3) (safety 1)))
  (multiple-value-bind (mxx mxy myx myy tx ty)
      (eikonal.clim.internals::get-transformation transformation)
    (let ((mxx (float mxx 1.0d0))
          (mxy (float mxy 1.0d0))
          (myx (float myx 1.0d0))
          (myy (float myy 1.0d0))
          (tx (float tx 1.0d0))
          (ty (float ty 1.0d0))
          (x1 nil) (y1 nil) (x2 nil) (y2 nil))
      (declare (type double-float mxx mxy myx myy tx ty))
      (dolist (seq contours)
        (loop for index from 0 below (length seq) by 2
              for x = (the double-float (aref seq index))
              for y = (the double-float (aref seq (1+ index)))
              do (let ((px (+ (* mxx x) (* mxy y) tx))
                       (py (+ (* myx x) (* myy y) ty)))
                   (declare (type double-float px py))
                   (setf x1 (if (or (null x1) (< px x1)) px x1)
                         x2 (if (or (null x2) (> px x2)) px x2)
                         y1 (if (or (null y1) (< py y1)) py y1)
                         y2 (if (or (null y2) (> py y2)) py y2)))))
      (values (or x1 0) (or y1 0) (or x2 0) (or y2 0)))))

(defun %outline-contours-mask-paths (contours transformation left top)
  "CONTOURS as render paths shifted so their device origin is (LEFT, TOP)."
  (declare (optimize (speed 3) (safety 1)))
  (multiple-value-bind (mxx mxy myx myy tx ty)
      (eikonal.clim.internals::get-transformation transformation)
    (let ((mxx (float mxx 1.0d0))
          (mxy (float mxy 1.0d0))
          (myx (float myx 1.0d0))
          (myy (float myy 1.0d0))
          (tx (float tx 1.0d0))
          (ty (float ty 1.0d0))
          (left (float left 1.0d0))
          (top (float top 1.0d0))
          (paths '()))
      (declare (type double-float mxx mxy myx myy tx ty left top))
      (dolist (seq contours (nreverse paths))
        (when (>= (length seq) 4)
          (let* ((x (the double-float (aref seq 0)))
                 (y (the double-float (aref seq 1)))
                 (path (eikonal.clim.render::make-path
                        (- (+ (* mxx x) (* mxy y) tx) left)
                        (- (+ (* myx x) (* myy y) ty) top))))
            (loop for index from 2 below (length seq) by 2
                  for x = (the double-float (aref seq index))
                  for y = (the double-float (aref seq (1+ index)))
                  do (eikonal.clim.render::line-to
                      path
                      (- (+ (* mxx x) (* mxy y) tx) left)
                      (- (+ (* myx x) (* myy y) ty) top)))
            (eikonal.clim.render::close-path path)
            (push path paths)))))))

(defun %make-outline-contours-mask (contours transformation left top width height)
  "Rasterize CONTOURS into an 8-bit alpha mask of WIDTH x HEIGHT."
  (let* ((image (eikonal.clim.render::make-image width height))
         (array (eikonal.clim.render::pattern-array image))
         (state (net.tuxee.aa:make-state))
         (mask (make-array (list height width)
                           :element-type '(unsigned-byte 8))))
    ;; FILL is for 1-D sequences; clear the ARGB image row by row.
    (dotimes (y height)
      (dotimes (x width)
        (setf (aref array y x) 0)))
    (eikonal.clim.render::aa-fill-paths
     image
     (eikonal.clim:make-rgb-color 1 1 1)
     (%outline-contours-mask-paths contours transformation left top)
     state
     eikonal.clim:+identity-transformation+
     eikonal.clim:+everywhere+)
    (dotimes (y height mask)
      (dotimes (x width)
        (setf (aref mask y x) (ldb (byte 8 24) (aref array y x)))))))

(defun %fill-outline-contours-mask (medium mask left top right bottom)
  "Fill MASK on MEDIUM at device rectangle LEFT/TOP/RIGHT/BOTTOM."
  (let ((mirror (eikonal.clim.render::medium-drawable medium)))
    (when mirror
      (eikonal.clim.render::with-image-locked (mirror)
        (let* ((image (eikonal.clim.render::image-mirror-image mirror))
               (array (and image (eikonal.clim.render::pattern-array image)))
               (ink (eikonal.clim:transform-region
                     (eikonal.clim.backend:medium-native-transformation medium)
                     (eikonal.clim:medium-ink medium)))
               (clip (eikonal.clim.backend:medium-device-region medium)))
          (when array
            (let ((region (eikonal.clim.render::fill-image-mask
                           array ink left top right bottom clip mask
                           (- left) (- top))))
              (eikonal.clim.render::%notify-image-updated mirror region))))))))

(defun %draw-cached-outline-contours (medium contours cache-key)
  "Draw CONTOURS through the outline mask cache, or rasterize and cache it."
  (let ((contours (outline-coerce-contours contours)))
    (when contours
      (let ((transformation
              (eikonal.clim.backend:medium-device-transformation medium)))
        (multiple-value-bind (x1 y1 x2 y2)
            (%outline-contours-device-bounds contours transformation)
          (let* ((left (floor x1))
                 (top (floor y1))
                 (right (ceiling x2))
                 (bottom (ceiling y2))
                 (width (- right left))
                 (height (- bottom top)))
            (when (and (plusp width) (plusp height))
              (let* ((phase-x (mod x1 1.0))
                     (phase-y (mod y1 1.0))
                     (linear (multiple-value-bind (a b c d)
                                 (eikonal.clim.internals::get-transformation
                                  transformation)
                               (list a b c d)))
                     (key (list cache-key linear phase-x phase-y
                                width height))
                     (mask nil))
                (bt:with-lock-held (*outline-mask-cache-lock*)
                  (setf mask (gethash key *outline-mask-cache*)))
                (unless mask
                  (setf mask (%make-outline-contours-mask
                              contours transformation left top width height))
                  (bt:with-lock-held (*outline-mask-cache-lock*)
                    (when (> (hash-table-count *outline-mask-cache*)
                             *outline-mask-cache-limit*)
                      (clrhash *outline-mask-cache*))
                    (setf (gethash key *outline-mask-cache*) mask)))
                (%fill-outline-contours-mask
                 medium mask left top right bottom)))))))))

(defmethod medium-draw-polygon-contours*
    ((medium eikonal.clim.render:render-medium-mixin) polygon-seqs
     &key cache-key)
  (if (and cache-key *outline-mask-cache-enabled-p*)
      (%draw-cached-outline-contours medium polygon-seqs cache-key)
      (let ((paths
              (loop for seq in polygon-seqs
                    for path = (eikonal.clim.render::make-path
                                (aref seq 0) (aref seq 1))
                    do (loop for index from 2 below (length seq) by 2
                             do (eikonal.clim.render::line-to path
                                                              (aref seq index)
                                                              (aref seq (1+ index))))
                       (eikonal.clim.render::close-path path)
                    collect path)))
        (eikonal.clim.render::%medium-fill-paths medium paths))))

(defmethod medium-draw-polygon-contours*
    ((medium eikonal.clim:medium) polygon-seqs &key cache-key)
  "Even-odd fallback for a medium without a multi-contour fill primitive."
  (declare (ignore cache-key))
  (let* ((polygons
           (mapcar (lambda (seq)
                     (eikonal.clim:make-polygon*
                      (if (vectorp seq) seq (coerce seq 'list))))
                   polygon-seqs))
         (region (cond ((null polygons) nil)
                       ((rest polygons)
                        (reduce #'region-xor polygons))
                       (t (first polygons)))))
    (when region
      (eikonal.clim:draw-design medium region :filled t))))

(defun outline-render-target-p (stream)
  "True when STREAM ultimately paints on a render backend."
  (or (typep stream 'eikonal.clim.render:render-medium-mixin)
      ; swallow-ok: 公式绘制/宿主文本度量回落；公式数据不受影响
      (let ((port (ignore-errors (eikonal.clim:port stream))))
        (typep port 'eikonal.clim.render:render-port-mixin))))

(defun cmex-outline-name (font code)
  "The outline to draw FONT's CODE with, or NIL if this glyph has none.

The mapping is per family because the code spaces are not shared: cmex slot
105 is a bracket while it is the letter i in cmr.  cmex and cmsy use the full
CM tables in EIKONAL.MATH.TYPESETTING (with the cmex7 / cmsy7 / cmsy5 optical
suffixes) and fall back to the Latin Modern Math designs only for an unencoded
slot.  cmr and cmmi use CM's own outlines too; the \\mathcal capitals are
cmsy10's calligraphic letters while the other cmr codes use cmr designs.

OUTLINE-GEOMETRY draws LM Math fallback designs fitted to the box, but a CM
design (CM-METRIC-OUTLINE-NAME-P) at its natural origin on the baseline."
  (let ((font-name (tex:math-font-name font)))
    (cond
      ((member font-name '("cmex" "cmsy") :test #'string=)
       ;; The typesetting renderer's mapping knows the CM design for every
       ;; cmsy/cmex slot (and the optical suffix cmex7 / cmsy7 / cmsy5).
       ;; The LM Math tables remain as a fallback for an unencoded slot.
       (or (eikonal.math.typesetting::cm-glyph-name font code)
           (if (equal font-name "cmex")
               (cdr (assoc code *cmex-outline-glyph-names*))
               (cdr (assoc code eikonal.math.typesetting::*cmsy-glyph-names*)))))
      ((equal font-name "cmr")
       ;; The renderer's mapping includes the AMS targets (\mathbb and
       ;; amssymb symbols), the CM text/script/scriptscript designs and the
       ;; bold CMMIB/CMBX fallbacks.
       (eikonal.math.typesetting::cm-glyph-name font code))
      ((equal font-name "cmmi")
       (let* ((base (eikonal.math.typesetting::cm-text-glyph-name "cmmi" code))
              (suffix (eikonal.math.typesetting::cm-outline-design-suffix font)))
         (and base (concatenate 'string "cm-cmmi-" base suffix)))))))

(defparameter *draw-trace* nil
  "When true, DRAW-CHAR prints the size and the baseline it picks for a glyph
that is drawn scaled.  Bound from the REPL when a glyph does not look right.
Defined before DRAW-GLYPH-OUTLINE, which reads it - defining it after the
function made the compiler treat it as an undefined variable.")

(defparameter *text-host-font-p* t
  "When true, \\text{} characters draw in the stream's host text face.

The formula's TeX box and metrics still come from the math fonts, so the
layout does not move; this only chooses the face that puts the ink on the
page.  The math-baseline exporter binds this to NIL to keep its Computer
Modern reference comparison.")

(defparameter *operator-glyphs*
  '(("cmr" . #x2B)                            ; +
    ("cmsy" . 0)                              ; −
    ("cmsy" . 6)                              ; ±
    ("cmsy" . 7))                             ; ∓
  "The plus/minus glyphs as (font name . slot).")

(defun operator-glyph-p (font-name code)
  "True when FONT-NAME's CODE is one of the plus/minus operators."
  (and (stringp font-name)
       (not (null (member (cons font-name code) *operator-glyphs* :test #'equal)))))

(defun draw-glyph-outline (stream x baseline font code scale)
  "Draw FONT's CODE as its outline inside the TeX box, or return NIL when this
glyph has no outline (the caller then draws the display font's glyph instead).

The mapping is the SVG renderer's: one font unit is the design size / 1000, the
glyph keeps its own origin, and its ink bottom is brought onto the box's depth
so that TeX's shift_amount finishes the placement.  Horizontally the outline is
drawn at its natural scale too, exactly like TeX (and SVG-DRAW-GLYPH-PATH): the
outlines are the CM designs, and CM's integrals overhang their advance (cmex
90's ink is 887 units wide on a 555.6-unit box), so fitting the ink into the
advance squeezed \\int to 0.56x and made it look far too thin and tall.  Every
other outline has its Latin Modern advance equal to CM's width (bracketleft.v2
is 417 units, cmex 2 is 4.167pt), so the old fit was natural there anyway."
  (multiple-value-bind (entry pixel-x pixel-y)
      (outline-geometry font code scale)
    (when entry
      (let* ((name (first entry))
             (ink-box (third entry))                     ; (x0 y0 x1 y1)
             (ink-bottom (second ink-box))
             (ink-top (fourth ink-box))
             (depth (tex:char-depth-of font code))
             ;; TeX's y grows upwards and its reference point is the baseline.
             ;; A CM-metric outline (the PFB design the TFM came from) is drawn
             ;; at its natural origin on the baseline.  Only a Latin Modern
             ;; Math fallback outline is repositioned so its ink bottom lands
             ;; on the box depth.
             (origin-y (if (eikonal.math.typesetting::cm-outline-natural-origin-p
                            font code name)
                           baseline
                           (+ baseline (* scale depth) (* pixel-y ink-bottom)))))
        (when *draw-trace*
          (format t "~&@@@OUTLINE ~a code=~a outline=~a box extent=~a bottom=~a ~
ink top/bottom=~a/~a~%"
                  (tex:math-font-name font) code name
                  (+ (tex:char-height-of font code) depth)
                  (+ baseline (* depth scale))
                  (- origin-y (* ink-top pixel-y))
                  (- origin-y (* ink-bottom pixel-y))))
        ;; A glyph can have several contours: an outer contour with holes
        ;; (o, e, A, \bigoplus) or overlapping strokes.  A single contour is
        ;; one polygon.  Multiple contours use the even-odd region (symmetric
        ;; difference), decomposed ONCE into polygon pieces; each paint draws
        ;; those pieces through the caller's own stream with
        ;; MEDIUM-DRAW-POLYGON*.
        ;; That removes the per-paint MAP-OVER-REGION-SET-REGIONS walk while
        ;; staying on the stream's recording/presentation path (filling the
        ;; medium directly bypassed that path and lost formula ink on the
        ;; first frame).
        ;;
        ;; The outline geometry is cached at the local origin; only the
        ;; translation changes per paint (mathcal glyphs used to rebuild the
        ;; polygon/XOR region dozens of times per page).
        (let ((design (outline-design-for name pixel-x pixel-y)))
          (when (outline-design-polygons design)
            (eikonal.clim:with-translation (stream x origin-y)
              (if (outline-render-target-p stream)
                  (medium-draw-polygon-contours*
                   stream (outline-design-polygons design)
                   :cache-key
                   (list name pixel-x pixel-y
                         (multiple-value-bind (mxx mxy myx myy)
                             (eikonal.clim.internals::get-transformation
                              (eikonal.clim:medium-transformation stream))
                           (list mxx mxy myx myy))))
                  (let ((pieces (outline-design-pieces design)))
                    (if pieces
                        (dolist (piece pieces)
                          (eikonal.clim:medium-draw-polygon* stream piece t t))
                        (if (rest (outline-design-polygons design))
                            (eikonal.clim:draw-design
                             stream (outline-design-region design) :filled t)
                            (eikonal.clim:draw-polygon*
                             stream (first (outline-design-polygons design))
                             :filled t))))))))
        t))))

(defun outline-geometry (font code scale)
  "The outline of FONT's CODE at SCALE as (values ENTRY PIXEL-X PIXEL-Y).

ENTRY is the *MATH-GLYPH-PATHS* entry, or NIL when the glyph has no outline.
PIXEL-X / PIXEL-Y are pixels per font unit horizontally and vertically.

Both are the design's natural scale (one font unit = design size / 1000), as
TeX draws the glyph (and SVG-DRAW-GLYPH-PATH): CM's integrals overhang their
advance (cmex 90's ink is 887 units wide on a 555.6-unit box), so fitting the
ink into the advance squeezed \\int to 0.56x and made it look far too thin and
tall.  Only the vertical scale is stretched to the box height: CM's grown
designs (radicals, fences, n-ary operators) are exactly as tall as the box
while LM Math's shapes are often shorter, which left the radical bar detached
and matrix parentheses too small."
  (let* ((mnsymbol
           (gethash code
                    (eikonal.math.typesetting::math-font-mnsymbol-outlines
                     font)))
         (name (or mnsymbol (cmex-outline-name font code)))
         (entry (and name (eikonal.math.typesetting::math-glyph-path name))))
    (when entry
      (let* ((ink-box (third entry))                     ; (x0 y0 x1 y1)
             (unit (/ (float (tex:math-font-size font) 1.0d0) 1000.0d0))
             (height (tex:char-height-of font code))
             (depth (tex:char-depth-of font code))
             (natural (* unit scale))
             (natural-height (* natural (- (fourth ink-box) (second ink-box))))
             ;; A CM-metric outline is not fitted vertically: its TFM box is
             ;; the design's own metrics (cmex's large designs already fill
             ;; it; cmsy's minus is deliberately a thin bar inside a tall box).
             (fit (if (or (eikonal.math.typesetting::cm-outline-natural-origin-p
                              font code name)
                          (not (plusp natural-height)))
                      1.0d0
                      (/ (* scale (+ height depth)) natural-height))))
        (values entry natural (* natural fit))))))

(defparameter *prime-shear* 0.16
  "撇号（U+2032）的水平剪切系数：画的时候做 (x, y) -> (x + k*Y, y)。

Latin Modern Math 的撇号一撇斜约 31°（ink 横跨 191 per mille，竖跨 318），比 TeX
的 \\prime 更斜。k = -0.12 把跨度减掉 0.12*318 ≈ 38 per mille，斜角降到约 26°，
也就是“看起来稍微竖直一点”。0 就是不做剪切，负得越多越竖直（-0.25 约 20°）。
注意 CLIM 的 y 向下：`k>0` 才是“顶部左移”（更竖直），`k<0` 反而更斜。
2026-11-27 用户报“太斜”，把符号从 -0.12 改成正的 0.16。")

(defparameter *prime-size-factor* 0.55
  "撇号（U+2032）在「按盒填满」之后再放大的系数：1.0 = 填满 TeX 盒，NIL/0 = 不动。

LM Math 的 U+2032 比 CM 的 cmsy 撇号矮而宽。按 `*GLYPH-INK-BOX*` 填满 TeX 盒后，
实测仍只有约 0.6 倍 x-height（TeX 的 \\prime 约 0.79）。放大时**底边仍贴盒底**
（上标提升量不变，只向上长）。1.3/1.2 倍在真实窗口里偏大（用户 2026-11-27），
收到 1.05；再用 `*PRIME-DROP*` 下移、`*PRIME-DX*` 右移一点。")

(defparameter *prime-drop* 330
  "撇号整体下移量，单位是绘制字号的 1/1000（80 = 0.08 em）。

TeX 的撇号底边正好落在 x 的顶线上（10pt 实测约 -0.5pt）；eikonal 的底边停在
TeX 盒底，比它高约 0.17 x-height（约 0.8pt @10pt）。绘制时下移这一点，框/光标格
不动，只有墨迹下沉。2026-11-27 用户“位置偏高”：40 → 80。")

(defparameter *prime-dx* 30
  "撇号整体右移量，单位是绘制字号的 1/1000（50 = 0.05 em）。

用户 2026-11-27 报“位置有点偏左”；撇号按 TeX 盒居中后，LM 的墨迹比 CM 的
偏左，绘制时右移一点，盒和光标格不动。")

(defun draw-missing-glyph (stream x baseline font code scale)
  "Draw a visible missing-glyph box (hollow frame + ?) and warn once."
  (eikonal.math.typesetting::note-missing-math-glyph font code)
  (let* ((width (max 1 (round (* scale (tex:char-width-of font code)))))
         (height (max 1 (round (* scale (tex:char-height-of font code)))))
         (depth (max 0 (round (* scale (tex:char-depth-of font code))))))
    (eikonal.clim:draw-rectangle* stream x (- baseline height)
                                  (+ x width) (+ baseline depth)
                                  :filled nil)
    (eikonal.clim:draw-text* stream "?" (+ x (/ width 2)) baseline
                             :align-x :center :align-y :center)))

(defun draw-host-text-char (stream x baseline font code scale)
  "Draw one \\text{} character in STREAM's host text face.

The TeX box still uses the math font's width, so the glyph is centred in the
box it was laid out for.  Its size follows the host body size (derived from
the formula scale) scaled by the math font's optical-size ratio, so \\text in
a script or scriptscript stays smaller than body text.  Return true when the
host face handled the character, NIL to fall back to the math glyph."
  (when *text-host-font-p*
    (let ((character (code-char code)))
      (when character
        (let* ((ten-point (eikonal.math.typesetting::math-font-ten-point font))
               (font-size (tex:math-font-size font))
               (ten-size (and ten-point (tex:math-font-size ten-point)))
               (style-ratio (if (and ten-size (plusp ten-size))
                                (/ (float font-size 1d0) ten-size)
                                1.0d0))
               (base-size (/ (* (float scale 1d0) 655360.0d0)
                             *math-x-height-scale*))
               (host-size (max 1 (round (* base-size style-ratio))))
               (host-style
                 ; swallow-ok: 公式绘制/宿主文本度量回落；公式数据不受影响
                 (ignore-errors
                   (let ((style (eikonal.clim:medium-text-style stream)))
                     (eikonal.clim:make-text-style
                      (eikonal.clim:text-style-family style)
                      (eikonal.clim:text-style-face style)
                      host-size)))))
          (when host-style
            (let* ((text (string character))
                   (box-width (* scale (tex:char-width-of font code)))
                   ; swallow-ok: 公式绘制/宿主文本度量回落；公式数据不受影响
                   (host-width (ignore-errors
                                 (eikonal.clim:stream-string-width
                                  stream text :text-style host-style))))
              (when (numberp host-width)
                (eikonal.clim:draw-text*
                 stream text
                 (+ x (round (- box-width host-width) 2))
                 baseline
                 :text-style host-style)
                t))))))))

(defun draw-char (stream x baseline font code scale &key host-text-p)
  "One glyph, positioned by TeX's metrics: the x comes from the caller (the
widths of the characters before it) and the size from the font's current size,
which is how script and scriptscript styles come out smaller.

The character drawn is the Unicode one the font's code maps to (GLYPH-UNICODE);
the width used for layout stays TeX's, so the layout is exact even where our
glyph does not match Computer Modern.

The size comes from the character's own metric box: a cmex delimiter variant
(cmex 16 is 18pt tall while the font's design size is 10pt) and a display-size
big operator carry their size in their metrics, and the text font we draw with
has one design.  A glyph drawn that way is *mapped onto its TeX box*: its ink
box, measured from the display font at generation time (*INK-BOXES*, see
SYMBOLS-UNICODE.LISP), is scaled to fill the box and its top is put at the box's
top.  TeX's own shift_amount has already placed the box, so this is what makes a
radical's hook meet its overbar and a \left( end where the matrix does -- an
em-based guess put the radical's hook above the bar, because a radical's ink
sits at the top of its box while a DejaVu paren's sits near the middle.

A *fence* or a *grown radical* is the exception: it is drawn from its own
Computer Modern design when there is one, and only the glyphs that have none are
substituted for (see the section above DRAW-GLYPH-OUTLINE)."
  (when (and host-text-p
             (draw-host-text-char stream x baseline font code scale))
    (return-from draw-char t))
  (when (draw-glyph-outline stream x baseline font code scale)
    (return-from draw-char t))
  ;; cmex 的 48..57 不是字形槽位；没有 outline 的槽位掉到这里会按 ASCII
  ;; 画出数字（用户看到括号变成 2/3/4/5）。宁可不画，也不画错字。
  (when (and (stringp (tex:math-font-name font))
             (string= (tex:math-font-name font) "cmex")
             (<= 48 code 57))
    (return-from draw-char nil))
  (let* ((design (tex:math-font-size font))
         (height (tex:char-height-of font code))
         (depth (tex:char-depth-of font code))
         (extent (max design (+ height depth)))
         (unicode (glyph-unicode font code))
         (character (and unicode (code-char unicode))))
    (unless unicode
      (draw-missing-glyph stream x baseline font code scale)
      (return-from draw-char t))
    (when character
      (let* ((font-name (tex:math-font-name font))
             ;; Greek must come from LM Math's italic block; Latin from LM Roman
             ;; Italic/Roman.  The old default :SERIF/:ITALIC drew formulas with
             ;; DejaVu Serif, which is neither CM's shape nor its width.
             (greek-italic (when (equal font-name "cmmi")
                             (let ((code (greek-math-italic-character character)))
                               (and code (code-char code)))))
             (raw-ink (glyph-ink-box font code (char-code character)))
             ;; Greek, the prime and symbols without an ink box (\leq, \neq,
             ;; \in ...) come from LM Math: LM Roman is a text design, its
             ;; prime is a thick block and its Greek looks like the Latin
             ;; letter.  Accent glyphs have an ink box measured for the text
             ;; face, so they keep that face.
             (math-symbol (or greek-italic
                              (and (>= (char-code character) #x80)
                                   (null raw-ink)
                                   ;; ≠ is the one borrowed glyph whose LM
                                   ;; Math ink is noticeably off-centre in the
                                   ;; CM box; keep it on the text face.
                                   (not (eql (char-code character) #x2260))
                                   character)))
             (family (or (gethash (cons font-name code) *glyph-family*)
                         (cond
                           (math-symbol :math-greek)
                           ;; The \vec arrow (cmr 23) is drawn from an ink box
                           ;; measured for the DejaVu text face; LM Roman's
                           ;; arrow is taller and put the mark above the box.
                           ;; The other accents keep LM Roman (closer to CM).
                           ((and (equal font-name "cmr") (eql code 23))
                            :serif)
                           ((equal font-name "cmmi") :math-italic)
                           (t :math-serif))))
             (slope (if (and (cmmi-letter-p font character)
                             (not math-symbol))
                        :italic :roman))
             ;; Not only the glyphs we *scale*: a radical's TeX box hangs
             ;; below the reference point (a cmex or cmsy radical has height
             ;; 0.4pt and depth 9.6pt) while a text font's radical is drawn
             ;; around the baseline, so the box has to be filled in either
             ;; case.  Ordinary letters have no entry here and keep the plain
             ;; baseline placement.
             (ink raw-ink)
             (prime-p (eql (char-code character) #x2032))
              (base-size
                (if ink
                    ;; the ink fills the box: (top - bottom) is in 1/1000 em
                    (let ((fill (max 1 (round (* scale (+ height depth) 1000
                                                 (/ 1 (- (first ink) (second ink))))))))
                      (if (and prime-p *prime-size-factor*
                               (plusp *prime-size-factor*))
                          (max 1 (round (* fill *prime-size-factor*)))
                          fill))
                    (max 1 (round (* scale extent)))))
              ;; +/−/±/∓ keep the digit size when the formula is scaled for the
              ;; prose x-height (see *OPERATOR-GLYPH-SIZE-FACTOR*).
              (size (if (and *operator-glyph-size-factor*
                             (operator-glyph-p font-name code))
                        (max 1 (round (* base-size *operator-glyph-size-factor*)))
                        base-size))
              (style (eikonal.clim:make-text-style family slope size))
              ;; 真正要画的字符：希腊字母换到 LM Math 的数学斜体码点（U+03BC 已
              ;; 在上面的希腊区映射里；旧码点 U+00B5 也换到 U+1D707。不换 U+00B5
              ;; 的话 LM Math 里没有它，字形从替代字体里来，和旁边的希腊字母不是
              ;; 一套——用户 2026-12-05 报的 mnd.eikon 里 µ 风格不同就是它）。测宽
              ;; 也得用这个字符：下面按它算居中偏移。
              (drawn (or greek-italic character)))
        (let ((y (cond
                   ;; A scaled-up prime keeps its ink bottom on the box bottom
                   ;; (only grows upward; the superscript shift is unchanged).
                   ((and ink prime-p *prime-size-factor*
                         (plusp *prime-size-factor*))
                    (+ baseline (* scale depth)
                       (floor (* (second ink) size) 1000)
                       (if *prime-drop*
                           (floor (* *prime-drop* size) 1000)
                           0)))
                   (ink
                    ;; box top, then down by the ink's own top
                    (+ (- baseline (* scale height))
                       (floor (* (first ink) size) 1000)))
                   (t baseline)))
              ;; Borrowed metrics: TeX laid this glyph out with a width it does
              ;; not have (a letter variant borrows its source letter's, anything
              ;; else gets a neutral half em -- see UNICODE.LISP; a scaled glyph
              ;; keeps the *design's* width, and Computer Modern's tall delimiters
              ;; hardly widen as they grow: the 24pt brace is 5.8pt wide, as wide
              ;; as the 12pt one), while what is drawn here is the display font's
              ;; own glyph, as wide as it is.  Where the two disagree the ink sits
              ;; off to one side of the box: `a≠b` came out with 11px to the left
              ;; of the relation and 7px to the right, and a grown brace stuck out
              ;; of the formula's right edge.  Centre the glyph in the box it was
              ;; laid out in.  Only a glyph drawn from another font needs it -- a
              ;; Computer Modern glyph carries its own metrics -- which is the
              ;; fallback glyphs (code >= #x80) and every glyph scaled into its
              ;; box.
              (x (if (or ink (>= (char-code drawn) #x80))
                     (+ x (round (- (* scale (tex:char-width-of font code))
                                    (eikonal.clim:stream-string-width
                                     stream (string drawn) :text-style style))
                                  2))
                     x)))
          (when *draw-trace*
            (format t "~&@@@DRAW font=~a code=~a char=~s size=~a y=~a ink=~s ~
scale=~s h=~a d=~a extent=~a design=~a style=~a~%"
                    (tex:math-font-name font) code character size y ink scale
                    height depth extent design style))
          (let ((character drawn))
            (if (and *prime-shear* (eql (char-code character) #x2032))
              ;; 撇号单独走一遍：Latin Modern Math 的 U+2032 比 TeX 的撇号更斜，
              ;; 用水平剪切 (x, y) -> (x + k y, y) 把它扶正一点（k<0 = 顶部左移）。
              ;; 剪切关于**字形的原点**做，所以先平移到 (x, y)，再在原点画。
              (eikonal.clim:with-translation
                  (stream (+ x (if *prime-dx*
                                   (round (* *prime-dx* size) 1000)
                                   0))
                          y)
                (eikonal.clim:with-drawing-options
                    (stream :text-style style
                            :transformation
                            (eikonal.clim:make-3-point-transformation*
                             0 0 1 0 0 1
                             0 0 1 0 *prime-shear* 1))
                  (eikonal.clim:draw-text* stream (string character) 0 0)))
                (eikonal.clim:with-drawing-options (stream :text-style style)
                  (eikonal.clim:draw-text* stream (string character) x y)))))))))

(defun draw-box-in-ink (stream box x baseline scale)
  "Draw BOX, honouring an INK attached to the box by a :COLOR noad."
  (let ((ink (tex:n-ink box)))
    (cond
      ((eq ink :phantom) nil)
      (ink
       (eikonal.clim:with-drawing-options (stream :ink ink)
         (draw-tex-box stream box x baseline scale)))
      (t (draw-tex-box stream box x baseline scale)))))

(defun draw-wide-char (stream x baseline font code scale width)
  "Draw a glyph stretched horizontally to WIDTH (a :WIDE-CHAR node)."
  (let* ((natural (max 1 (tex:char-width-of font code)))
         (sx (/ width natural)))
    (eikonal.clim:with-translation (stream x baseline)
      (eikonal.clim:with-scaling (stream sx 1)
        (draw-char stream 0 0 font code scale)))))

(defun draw-hlist (stream box x baseline scale)
  (let ((offset 0))
    (loop for node = (tex:n-list box) then (tex:n-link node)
          while node
          do (case (tex:n-type node)
               (:char
                (let ((font (tex:n-font node))
                      (code (tex:n-character node)))
                  (draw-char stream (+ x (* offset scale)) baseline font code scale
                             :host-text-p (tex:n-host-text node))
                  (incf offset (tex:char-width-of font code))))
               (:wide-char
                (draw-wide-char stream (+ x (* offset scale)) baseline
                                (tex:n-font node) (tex:n-character node)
                                scale (tex:n-width node))
                (incf offset (tex:n-width node)))
               (:placeholder
                ;; Zero ink: an empty slot is shown by the formula focus
                ;; background and the structural caret.  The old outline drew a
                ;; small blue square on a freshly opened formula (user
                ;; 2026-11-24).
                (incf offset (tex:n-width node)))
               (:cancel-line
                (eikonal.clim:draw-line*
                 stream
                 (+ x (* offset scale))
                 (+ baseline (* (tex:n-depth node) scale))
                 (+ x (* (+ offset (tex:n-width node)) scale))
                 (- baseline (* (tex:n-height node) scale)))
                (incf offset (tex:n-width node)))
               (:glue
                (incf offset (tex:glue-width-in-box (tex:n-glue node) box)))
               (:kern
                (incf offset (tex:n-width node)))
               (:rule
                (let ((width (rule-width node box))
                      (height (rule-height node box))
                      (depth (rule-depth node box)))
                  (draw-rule stream (+ x (* offset scale)) baseline
                             (* width scale) (* height scale) (* depth scale))
                  (incf offset width)))
               ((:hlist :vlist)
                ;; A sub-box is shifted down by its shift (TeX's y is up, CLIM's
                ;; is down, so the sign is the other way round from the SVG
                ;; renderer, which works in TeX coordinates).
                (draw-box-in-ink stream node
                                 (+ x (* offset scale))
                                 (+ baseline (* (tex:n-shift node) scale))
                                 scale)
                (incf offset (tex:n-width node)))))))

(defun draw-vlist (stream box x baseline scale)
  "The vlist's reference point is the last child's baseline, so we start at the
top edge, which is HEIGHT above it, and walk down."
  (let ((cursor (- baseline (* (tex:n-height box) scale))))
    (loop for node = (tex:n-list box) then (tex:n-link node)
          while node
          do (case (tex:n-type node)
               (:kern
                (incf cursor (* (tex:n-width node) scale)))
               (:glue
                (incf cursor (* (tex:glue-width-in-box (tex:n-glue node) box)
                                scale)))
               (:rule
                (let ((width (rule-width node box))
                      (height (rule-height node box))
                      (depth (rule-depth node box)))
                  (eikonal.clim:draw-rectangle* stream
                                        (+ x (* (tex:n-shift node) scale)) cursor
                                        (+ x (* (tex:n-shift node) scale)
                                           (* width scale))
                                        (+ cursor (* (+ height depth) scale))
                                        :filled t)
                  (incf cursor (* (+ height depth) scale))))
               ((:hlist :vlist)
                (draw-box-in-ink stream node
                                 (+ x (* (tex:n-shift node) scale))
                                 (+ cursor (* (tex:n-height node) scale))
                                 scale)
                (incf cursor (* (+ (tex:n-height node) (tex:n-depth node))
                                scale)))))))

(defun draw-tex-box (stream box x baseline scale)
  "Draw BOX with its reference point at (X, BASELINE), in pixels."
  (unless (eq (tex:n-ink box) :phantom)
    (case (tex:n-type box)
      (:hlist (draw-hlist stream box x baseline scale))
      (:vlist (draw-vlist stream box x baseline scale))
      (t nil))))
