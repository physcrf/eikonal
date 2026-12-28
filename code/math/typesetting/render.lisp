;;;; render.lisp — SVG / text rendering of TeX boxes
;;;;
;;;; Walks the hlist/vlist node lists produced by mlist_to_hlist and emits SVG.
;;;; Geometry comes straight from the TeX boxes (width/height/depth/
;;;; shift_amount + the box's glue setting), so no extra bookkeeping is needed.
;;;;
;;;; Coordinate convention: box coordinates are in sp (1pt = 65536 sp), y grows
;;;; UP. SVG coordinates are pt (sp*scale), y grows DOWN.

(in-package :eikonal.math.typesetting)

(defstruct (svg-ctx (:conc-name svg-))
  (out nil)
  (scale 1/65536 :type ratio)
  (fonts nil))

(defun sp->pt (ctx sp) (* sp (svg-scale ctx)))

(defun xml-escape (s)
  (with-output-to-string (o)
    (dotimes (i (length s))
      (let ((c (char s i)))
        (case c
          (#\< (princ "&lt;" o)) (#\> (princ "&gt;" o))
          (#\& (princ "&amp;" o)) (#\" (princ "&quot;" o))
          (#\' (princ "&apos;" o))
          (t (when (>= (char-code c) 32) (princ c o))))))))

;;; ---------------------------------------------------------------------------
;;; Glyph preview mapping (CM encoding → visible Unicode)
;;; ---------------------------------------------------------------------------

(defparameter *cmex-glyph-unicode*
  ;; cmex10 slot -> Unicode preview glyph.  Every *size* of one delimiter maps
  ;; to the same codepoint: cmex draws a bracket at 12/18/24/30pt as four
  ;; designs (cmex10.tfm's NEXTLARGER chain 2 -> 104 -> 20 -> 34), and the
  ;; renderer scales whichever one TeX picked onto the box TeX made for it, so
  ;; the codepoint only has to name the *shape*.
  ;;
  ;; The parentheses were the only fences with an entry.  Every other fence fell
  ;; back to its own slot number, which is a control character: a \left[ asked
  ;; the display font for U+0002, got a .notdef box drawn at the wrong size, and
  ;; the formula came out with its ink above its own box.  (\lbrace was worse
  ;; still -- the named fences did not even resolve; see FENCE in the math
  ;; extension.)
  '((80 . 8721) (81 . 8719) (82 . 8747) (83 . 8899) (84 . 8898) (85 . 10756)
    (86 . 8897) (87 . 8896) (72 . 8750) (74 . 10752) (76 . 10753) (78 . 10754)
    (96 . 8720)
    ;; and their display-size designs (the cmex10 NEXTLARGER chain): one shape
    ;; per chain, not one per slot -- 91 is \bigcup's 24pt union, not an integral.
    (88 . 8721) (89 . 8719) (90 . 8747) (91 . 8899) (92 . 8898) (93 . 10756)
    (94 . 8897) (95 . 8896) (73 . 8750) (75 . 10752) (77 . 10753) (79 . 10754)
    (97 . 8720) (70 . 10758) (71 . 10758)
    ;; parentheses: 0/16/18/32 are \big( at 12/18/24/30pt, 1/17/19/33 the right
    ;; one; 40/41 are the engine's own printable aliases for them.
    (0 . 40) (1 . 41) (16 . 40) (17 . 41) (18 . 40) (19 . 41)
    (32 . 40) (33 . 41) (40 . 40) (41 . 41)
    ;; [ ]        (2 -> 104 -> 20 -> 34, and 3 -> 105 -> 21 -> 35)
    (2 . #x005B) (104 . #x005B) (20 . #x005B) (34 . #x005B)
    (3 . #x005D) (105 . #x005D) (21 . #x005D) (35 . #x005D)
    ;; \lfloor \rfloor   (4 -> 106 -> 22 -> 36, 5 -> 107 -> 23 -> 37)
    (4 . #x230A) (106 . #x230A) (22 . #x230A) (36 . #x230A)
    (5 . #x230B) (107 . #x230B) (23 . #x230B) (37 . #x230B)
    ;; \lceil \rceil     (6 -> 108 -> 24 -> 38, 7 -> 109 -> 25 -> 39)
    (6 . #x2308) (108 . #x2308) (24 . #x2308) (38 . #x2308)
    (7 . #x2309) (109 . #x2309) (25 . #x2309) (39 . #x2309)
    ;; { }   (8 -> 110 -> 26, 9 -> 111 -> 27; the chain runs on to 40/41, which
    ;; the engine has already claimed for the printable parentheses)
    (8 . #x007B) (110 . #x007B) (26 . #x007B)
    (9 . #x007D) (111 . #x007D) (27 . #x007D)
    ;; \langle \rangle   (10 -> 68 -> 28 -> 42, 11 -> 69 -> 29 -> 43)
    (10 . #x27E8) (68 . #x27E8) (28 . #x27E8) (42 . #x27E8)
    (11 . #x27E9) (69 . #x27E9) (29 . #x27E9) (43 . #x27E9)
    ;; | ‖ -- the bar is drawn from extensible pieces (12: REP 14), the double
    ;; bar is 13.
    (12 . #x007C) (13 . #x2016)
    ;; arrows: \left\updownarrow, \uparrow, \downarrow, \Uparrow, \Downarrow.
    (119 . #x2195) (120 . #x2191) (121 . #x2193)
    (126 . #x21D1) (127 . #x21D3)
    (112 . 8730) (113 . 8730) (114 . 8730) (115 . 8730)
    (116 . 8730) (117 . 9474) (118 . 8730)))

(defparameter *cmsy-glyph-unicode*
  ;; cmsy10 slot -> Unicode preview glyph, for the slots whose codepoint is not
  ;; the slot number.
  '((0 . 8722) (1 . 8901) (2 . 215) (3 . #x2217) (4 . 247) (5 . 8900)
    (6 . 177) (7 . 8723) (8 . 8853) (9 . 8854) (10 . 8855) (11 . 8856)
    (12 . 8857) (18 . 8725) (49 . 8734) (54 . #x0338)
    ;; The fences whose *small* variant is a cmsy glyph -- the floor, ceiling,
    ;; brace and angle brackets, the bars, the up-down arrows, the backslash.
    ;; (The other fences are ASCII in cmr and need no entry.)  Without these the
    ;; slot number was taken for a codepoint: `{x}` asked the display font for
    ;; #\f, `\lfloor x\rfloor` for #\b.  Codes 19..48 are covered by the symbol
    ;; table, which the math extension merges into this one.
    (98 . #x230A) (99 . #x230B) (100 . #x2308) (101 . #x2309)
    (102 . #x007B) (103 . #x007D) (104 . #x27E8) (105 . #x27E9)
    (106 . #x2223) (107 . #x2225) (108 . #x2195) (109 . #x21D5)
    (110 . #x005C)
    ;; cmsy radical signs (cmsy10 112 = \sqrt; 113–115 are larger variants).
    (112 . 8730) (113 . 8730) (114 . 8730) (115 . 8730)))

(defparameter *cmmi-glyph-unicode*
  (append
   ;; Latin capitals A-Z -> MATHEMATICAL ITALIC CAPITAL (U+1D434..)
   (loop for i from 0 below 26 collect (cons (+ 65 i) (+ #x1D434 i)))
   ;; Latin small a-z -> MATHEMATICAL ITALIC SMALL (U+1D44E..)
   (loop for i from 0 below 26 collect (cons (+ 97 i) (+ #x1D44E i)))
   ;; cmmi10 Greek capitals (slots 0-10) -> MATH ITALIC CAPITAL GREEK
   '((0 . #x1D6E4) (1 . #x1D6E5) (2 . #x1D6E9) (3 . #x1D6EB) (4 . #x1D6EC)
     (5 . #x1D6EF) (6 . #x1D6F1) (7 . #x1D6F3) (8 . #x1D6F7) (9 . #x1D6F9)
     (10 . #x1D6FA))
   ;; cmmi10 Greek small (slots 11-33) -> MATH ITALIC SMALL GREEK (no omicron)
   '((11 . #x1D6FC) (12 . #x1D6FD) (13 . #x1D6FE) (14 . #x1D6FF) (15 . #x1D700)
     (16 . #x1D701) (17 . #x1D702) (18 . #x1D703) (19 . #x1D704) (20 . #x1D705)
     (21 . #x1D706) (22 . #x1D707) (23 . #x1D708) (24 . #x1D709) (25 . #x1D70B)
     (26 . #x1D70C) (27 . #x1D70E) (28 . #x1D70F) (29 . #x1D710) (30 . #x1D711)
     (31 . #x1D712) (32 . #x1D713) (33 . #x1D714))
   ;; The cmmi variant letters have no Mathematical Italic codepoint; Unicode
   ;; keeps them in the Greek block (\varsigma is final sigma U+03C2).
   '((34 . #x03F5)   ; \varepsilon (lunate epsilon)
     (35 . #x03D1)   ; \vartheta
     (36 . #x03D6)   ; \varpi
     (37 . #x03F1)   ; \varrho
     (38 . #x03C2)   ; \varsigma
     (39 . #x03C6))  ; \varphi
   ;; cmmi10 ',' is at slot 59
   '((59 . 44)))
  "cmmi (CM math italic) slot -> Unicode. Letters map to the Mathematical
Italic block, which is where Latin Modern Math keeps the slanted math letters
(U+0078 etc. are the upright text letters).")

(defparameter *cmr-glyph-unicode*
  '(;; OT1 slots 0-10: upright uppercase Greek (TeX \Gamma..\Omega live here,
     ;; family 0, not in the math italic font).
     (0 . #x0393) (1 . #x0394) (2 . #x0398) (3 . #x039B) (4 . #x039E)
     (5 . #x03A0) (6 . #x03A3) (7 . #x03A5) (8 . #x03A6) (9 . #x03A8)
     (10 . #x03A9)
     (39 . #x2019) (96 . #x2018) (123 . #x2013) (124 . #x2014)
     ;; OT1 slot 126 is the HIGH tilde that \tilde uses; Unicode puts that
     ;; glyph at U+02DC, whereas U+007E is a low (mid-x-height) tilde.
     (126 . #x02DC))
  "cmr (OT1) code -> Unicode preview glyph for the slots whose Unicode
counterpart is not the same code point.")

(defparameter *lm-glyph-ink*
  '((8721 . (1.0560 -0.25 0.75)) (8719 . (0.9440 -0.25 0.75))
    (8747 . (0.6650 -0.306 0.805)) (40 . (0.3890 -0.248 0.748))
    (41 . (0.3890 -0.248 0.748)) (8730 . (0.8330 -0.96 0.04))
    (9474 . (0.6660 -0.2702 0.7702))))

(defun symbol-slot-glyph-unicode (family code)
  "符号表里 (FAMILY, SLOT) 对应的码位；没有就 NIL。

CM 的一族字体共用槽位号：cmsy10 的 0x30 (48) 是 \\prime、0x79 (121) 是
\\dagger、0x14 (20) 是 \\leq。上面那几张表只列了需要“预览设计”的几档，别的槽位
不在表里时 CM-GLYPH-CODE 会退回 (t code)，把**槽位号当成码位**画出来 —— 撇号
于是画成数字 0、\\dagger 画成字母 y（用户 2026-11-26 截图比对：公式 (7) 的 a′
在编辑器里又高又小还是竖直的，TeX 里是斜撇）。

符号表本来就存了每个名字的码位，这里按 (family, slot) 去查，查表在**调用时**
做，免得依赖两边的装载顺序。"
  (let ((symbols (and (find-package "EIKONAL.MATH")
                      (find-symbol "*SYMBOLS*" "EIKONAL.MATH")))
        (extra (and (find-package "EIKONAL.MATH")
                    (find-symbol "*EXTRA-SYMBOLS*" "EIKONAL.MATH"))))
    (when symbols
      (loop for (name unicode class fam slot)
              in (append (and (boundp symbols) (symbol-value symbols))
                         (and extra (boundp extra) (symbol-value extra)))
            when (and (eql fam family) (eql slot code))
              return unicode))))

(defparameter *missing-math-glyph-warned*
  (make-hash-table :test #'equal)
  "已经报过的 (字体名 . 槽位)；重画时不重复刷屏。")

(defun note-missing-math-glyph (font code)
  "报一次缺字；之后同一个 (字体, 槽位) 不再报。"
  (let* ((name (and (typep font 'math-font) (math-font-name font)))
         (key (cons name code)))
    (unless (gethash key *missing-math-glyph-warned*)
      (setf (gethash key *missing-math-glyph-warned*) t)
      (warn "数学字形缺失：~a 槽位 ~d 没有 Unicode 映射，画缺字盒。"
            (or name "?") code))))

(defun cm-glyph-code (font code)
  "FONT 的 CODE 槽位对应的 Unicode 码位；没有映射给 NIL。

**家族 1/2/3 的槽位号不是码位**：cmsy 34 是 \uparrow，把 34 当码位就画成
`#`（用户 2026-11-30 报 quapi §3 的 spin 下标）。表里查不到就返回 NIL，由
绘制层画缺字盒，不再退回槽位号。cmr 的 32–126 是 ASCII 位置，仍可退回码位。
"
  (let* ((name (and (typep font 'math-font) (math-font-name font)))
         (family (cond ((equal name "cmsy") 2)
                       ((equal name "cmmi") 1)
                       ((equal name "cmr") 0)
                       ((equal name "cmex") 3)
                       (t nil))))
    (or (cond ((and (equal name "cmex") (cdr (assoc code *cmex-glyph-unicode*))))
              ((and (equal name "cmsy") (cdr (assoc code *cmsy-glyph-unicode*))))
              ((and (equal name "cmmi") (cdr (assoc code *cmmi-glyph-unicode*))))
              ((and (equal name "cmr") (cdr (assoc code *cmr-glyph-unicode*)))))
        ;; 表里没有的槽位：问符号表和补充表（\uparrow、\prime、\dagger、
        ;; \leq … 都靠这一步）。
        (and family (symbol-slot-glyph-unicode family code))
        ;; cmr 的 OT1 可打印槽位与 ASCII 同码；cmsy/cmmi/cmex 不能这样退。
        (and (eql family 0) (<= 32 code 126) code))))

;;; ---------------------------------------------------------------------------
;;; MATH-table size variants (drawn as outlines — they have no codepoint)
;;; ---------------------------------------------------------------------------
;;; CM's cmex10 and cmsy10 carry several *design* sizes of the big operators,
;;; radicals and delimiters. Latin Modern Math keeps the same designs in
;;; MATH-table variants (summation.v1, radical.v1…, parenleft.v2…) which are
;;; not reachable through Unicode, so we map the CM code to the LM glyph name
;;; and draw its outline (src/glyph-paths.lisp).

(defparameter *cmex-glyph-names*
  ;; delimiters: cmex 0/16/18 = "(" at ~12/18/24pt, 1/17/19 = ")"
  '((0 . "parenleft.v2") (1 . "parenright.v2")
    (16 . "parenleft.v4") (17 . "parenright.v4")
    (18 . "parenleft.v6") (19 . "parenright.v6")
    ;; big operators: base design and its display design.  One shape per
    ;; NEXTLARGER chain -- 84 is \bigcap, not a summation, and 91 is \bigcup's
    ;; 24pt union, not an integral.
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
    (72 . "contourintegral") (73 . "contourintegral.v1")
    ;; extensible-delimiter pieces (cmex 48..67): see the same block in
    ;; FORMULA-DRAW.LISP.  VAR-DELIMITER assembles a fence taller than the
    ;; largest design out of these, so they have no codepoint and no entry in
    ;; the variant tables above; without a name here SVG-DRAW-CHAR drew each
    ;; piece as a missing-glyph box.
    (48 . "uni239B") (49 . "uni239E") (64 . "uni239D") (65 . "uni23A0")
    (66 . "uni239C") (67 . "uni239F")
    (50 . "uni23A1") (51 . "uni23A4") (52 . "uni23A3") (53 . "uni23A6")
    (54 . "uni23A2") (55 . "uni23A5")
    (56 . "uni23A7") (57 . "uni23AB") (58 . "uni23A9") (59 . "uni23AD")
    (60 . "uni23A8") (61 . "uni23AC") (62 . "braceleft.ex")
    (63 . "braceright.ex")
    ;; radicals: 112..115 = 12/18/24/30pt, 116/117/118 = extensible pieces
    (112 . "radical.v1") (113 . "radical.v2")
    (114 . "radical.v3") (115 . "radical.v4")
    (116 . "uni23B7") (117 . "radical.ex") (118 . "radical.tp"))
  "cmex10 code -> Latin Modern Math glyph name.")

(defparameter *cmsy-glyph-names*
  '((112 . "radical")
    ;; \not is the combining long solidus (zero advance in cmsy10); drawing it
    ;; as the combining glyph lets a \not= composite overlay the equals.
    (54 . "uni0338")
    ;; 10pt 的角括号（cmsy 104/105）：文本字体里的 U+27E8 比 LM Math 的设计重一档，
    ;; 而长大的角括号（cmex 10/68/28/42、11/69/29/43）走的是 LM Math 的大设计——
    ;; 两边因此一个粗一个细（用户 2026-12-04：(5) 的尖括号比 (3,4) 的粗）。10pt 也
    ;; 走 LM Math，两边同一套笔画。条目的 v2/v4/v6/v7 只决定大小，粗细一致。
    (104 . "uni27E8") (105 . "uni27E9"))
  "cmsy10 code -> Latin Modern Math glyph name.")

(defparameter *cmsy-cm-outline-names*
  '((34 . "cm-arrowup") (35 . "cm-arrowdown") (108 . "cm-arrowboth")
    (42 . "cm-arrowdblup") (43 . "cm-arrowdbldown") (109 . "cm-arrowdblboth")
    (102 . "cm-braceleft") (103 . "cm-braceright"))
  "cmsy code -> Computer Modern cmsy outline base name (cmsy10/7/5).

LaTeX's default \\uparrow/\\downarrow/\\{/\\} are the short CM cmsy designs;
the ordinary cmsy fallback draws Latin Modern Math's single (tall/thin)
design.  The entries in GLYPH-PATHS carry the optical suffix: \"\" (cmsy10),
\"7\" (cmsy7), \"5\" (cmsy5).")

(defun cm-outline-design-suffix (font)
  "Optical suffix for the CM outline of FONT: \"\", \"7\" or \"5\".

cmex has no 5pt design: TeX's scriptscript math font is cmex7 scaled to
5pt, so that size uses the cmex7 outlines (suffix \"7\").  The cmex font
objects carry design-size 10pt in every slot (the engine builds them from
cmex10), so cmex selects its outline design by the actual font size.  Other
families keep the design-size test: the digit family is a scaled copy whose
size changed but whose CMR design (10/7/5) did not."
  (let ((name (and (typep font 'math-font) (math-font-name font))))
    (if (equal name "cmex")
        (case (math-font-size font)
          (458752 "7")
          (327680 "7")
          (t ""))
        (case (math-font-design-size font)
          (458752 "7")
          (327680 "5")
          (t "")))))

(defun cm-text-glyph-name (font code)
  "TFM CODE -> CM glyph name for FONT (cmmi/cmr/cmsy/cmex), or NIL."
  (cdr (assoc code
              (cdr (assoc font *cm-font-glyph-names* :test #'string=)))))

(defun bold-unicode-target (unicode)
  "Unicode b-* fallback -> (METRIC-FONT . CODE) from EIKONAL.MATH, or NIL.

The table is loaded after this file (UNICODE.LISP is in EIKONAL.MATH), so the
lookup is at call time, like SYMBOL-SLOT-GLYPH-UNICODE."
  (let ((symbol (and (find-package "EIKONAL.MATH")
                     (find-symbol "*BOLD-UNICODE-TARGETS*" "EIKONAL.MATH"))))
    (and symbol (boundp symbol)
         (gethash unicode (symbol-value symbol)))))

(defun bold-math-glyph-name (font code)
  "CM outline name for a b-* Unicode fallback CODE in CMR FONT, or NIL.

The metric target (CMMIB vs CMBX, and its TFM code) comes from the same
BOLD-UNICODE-TARGETS table that supplied the box metrics.  The outline suffix
comes from FONT's design size, so a bold letter inside a script uses the
cmmib7/cmbx7 design.  A b-* name with no target stays on the LM Math fallback."
  (let ((target (bold-unicode-target code)))
    (when target
      (let* ((metric-font (car target))
             (fcode (cdr target))
             (suffix (cm-outline-design-suffix font)))
        ;; 用户 2026-12-28：粗体数学字母（U+1D400 块，页面的 𝐚 等）一律按 LaTeX
        ;; \bm 画成粗斜体 CMMIB，不再按 b-up-* 的度量目标画粗直立 CMBX（那看起来
        ;; 像文本黑体，和正文的斜体变量不一致）。CMMIB 没有的槽位（数字）才退回
        ;; 度量目标的 CMBX。
        (or (let ((base (and (not (<= 48 fcode 57)) ; CMMIB 的零是 oldstyle 数字
                             (cm-text-glyph-name "cmmib" fcode))))
              (and base (concatenate 'string "cm-cmmib-" base suffix)))
            (let* ((font-name (ecase metric-font
                                (:cmmib "cmmib")
                                (:cmbx "cmbx")))
                   (base (cm-text-glyph-name font-name fcode)))
              (and base
                   (concatenate 'string "cm-" font-name "-" base suffix))))))))

(defun ams-glyph-name (font code)
  "CM outline name for an AMS Unicode fallback CODE in CMR FONT, or NIL.

The metric and outline data live in EIKONAL.MATH, which loads after this file,
so the target table is looked up at call time.  The optical suffix follows the
font design (msam10/msam7/msam5 and msbm10/msbm7/msbm5)."
  (let* ((package (find-package "EIKONAL.MATH"))
         (symbol (and package (find-symbol "*AMS-UNICODE-TARGETS*" package))))
    (when (and symbol (boundp symbol))
      (let ((target (gethash code (symbol-value symbol))))
        (when target
          (destructuring-bind (font-name font-code glyph) target
            (declare (ignore font-code))
            (concatenate 'string "cm-" font-name "-" glyph
                         (cm-outline-design-suffix font))))))))

(defun cm-glyph-name (font code)
  (let ((name (and (typep font 'math-font) (math-font-name font))))
    (cond ((equal name "cmex")
           ;; CM's own cmex design for every slot, including the 10pt
           ;; designs and the assembly pieces.  The LM Math table stays as a
           ;; fallback for an unencoded slot.
           (or (let* ((base (cm-text-glyph-name "cmex" code))
                      (suffix (cm-outline-design-suffix font)))
                 (and base
                      (concatenate 'string "cm-cmex-" base suffix)))
               (cdr (assoc code *cmex-glyph-names*))))
          ((equal name "cmsy")
           (or (let ((base (cdr (assoc code *cmsy-cm-outline-names*))))
                 (and base
                      (concatenate 'string base
                                   (cm-outline-design-suffix font))))
               ;; Every other cmsy glyph: CM's own design (relations,
               ;; arrows, operators, the small radical, \mathcal ...).
               (let* ((base (cm-text-glyph-name "cmsy" code))
                      (suffix (cm-outline-design-suffix font)))
                 (and base
                      (concatenate 'string "cm-cmsy-" base suffix)))
               (cdr (assoc code *cmsy-glyph-names*))))
          ;; \mathcal capitals: the cmr font carries the Unicode script
          ;; codepoint (see unicode.lisp); the glyph to draw is the cmsy10
          ;; calligraphic design of the same letter.  Otherwise, the cmr
          ;; digits are drawn from Computer Modern's own zero..nine designs.
          ((equal name "cmr")
           (or (script-capital-glyph-name code)
               (bold-math-glyph-name font code)
               (ams-glyph-name font code)
               (let* ((base (cm-text-glyph-name "cmr" code))
                      (suffix (cm-outline-design-suffix font)))
                 (and base
                      (concatenate 'string "cm-cmr-" base suffix)))))
          ;; cmmi letters: Computer Modern's math italic, not Latin Modern
          ;; Math's cursive single design.
          ((equal name "cmmi")
           (let* ((base (cm-text-glyph-name "cmmi" code))
                  (suffix (cm-outline-design-suffix font)))
             (and base
                  (concatenate 'string "cm-cmmi-" base suffix))))
          (t nil))))

(defun cm-metric-outline-name-p (name)
  "True when NAME's outline is a CM *text-design* outline drawn at the baseline.

The cmmi/cmr/cmsy designs (the cmsy arrows/braces and the cmsy10 calligraphic
capitals) are the fonts the eikonal character metrics come from; TeX draws
such a glyph at its natural origin on the baseline, and its TFM h/d need not
equal its ink box.  cmsy's minus, for example, has 5.83pt height and 0.83pt
depth for a 0.4pt-thick bar centred on the math axis.

cmex designs are deliberately NOT in this class: they are *hanging* designs.
cmex10's bracketleftBig has h=11.5pt/d=6.5pt for an 18pt glyph whose ink runs
from -17.59pt to +0.4pt; TeX gives the glyph a shift_amount.  Without that
shift the bracket hangs 11pt below its box (the 2026-12-18 inl-2273 report).
cmex is mapped into the box by SVG-DRAW-GLYPH-PATH / OUTLINE-GEOMETRY, and a
Latin Modern Math fallback outline (summation.v1 etc.) is fitted to the box."
  (and name
       (not (search "cm-cmex-" name))
       (or (search "cm-" name) (search "cal-" name))))

(defun mnsymbol-outline-name-p (name)
  "True when NAME is an optional MnSymbol-mode outline path."
  (and (stringp name)
       (>= (length name) 2)
       (string= name "mn" :end1 2 :end2 2)))

(defun cm-outline-natural-origin-p (font code name)
  "True when the outline NAME is drawn at its natural origin on the baseline.

CM text designs (cmmi/cmr/cmsy, the cmsy arrows/braces and the calligraphic
capitals) have TFM metrics that place the glyph at the baseline.  The cmex
*big operators and wide accents* (codes 70-103) also have their metrics in the
baseline-relative form: summationdisplay's h/d are 1pt/15pt for an ink box
-14pt..0, so its 1pt bottom margin is part of TeX's design.

The other cmex designs (delimiters, radicals, extensible pieces) are hanging:
their box is the delimiter/radical box, not the glyph's baseline extents.
SVG-DRAW-GLYPH-PATH and FORMULA-DRAW's OUTLINE-GEOMETRY map the ink into that
box; drawing them at the baseline would hang them far below it."
  (and (stringp name)
       (or (mnsymbol-outline-name-p name)
           (cm-metric-outline-name-p name)
           (and (search "cm-cmex-" name)
                (typep font 'math-font)
                (<= 70 code 103)))))

(defvar *ams-glyph-paths* nil
  "MSAM/MSBM outline entries, loaded after this file (AMS-GLYPH-PATHS.LISP).")

(defvar *mnsymbol-glyph-path-table* nil
  "MnSymbol outline entries keyed by path name (MNSYMBOL-DATA.LISP).")

(defun math-glyph-path (name)
  "The outline entry called NAME from the CM, AMS, or MnSymbol tables."
  (and name
       (or (assoc name *math-glyph-paths* :test #'string=)
           (and *ams-glyph-paths*
                (assoc name *ams-glyph-paths* :test #'string=))
           (and *mnsymbol-glyph-path-table*
                (gethash name *mnsymbol-glyph-path-table*)))))

(defun svg-draw-glyph-path (ctx x y font code w h d)
  "Draw the glyph CM-CODE as an outline at the TeX box origin.

A CM-metric outline keeps its natural origin at the baseline; a Latin Modern
Math fallback outline has its ink box mapped onto the CM char box (x .. x+w,
-d .. +h) instead."
  (let* ((mnsymbol (and (typep font 'math-font)
                        (gethash code (math-font-mnsymbol-outlines font))))
         (entry (math-glyph-path (or mnsymbol (cm-glyph-name font code)))))
    (when entry
      (destructuring-bind (name adv (gx0 gy0 gx1 gy1) . dstr) entry
        (declare (ignore adv w))
        (let* ((scale (svg-scale ctx))
               ;; One font unit = size/1000 sp (natural size, as TeX draws it).
               (unit (/ (float (math-font-size font) 1d0) 1000.0d0))
               ;; CM outlines sit at their own origin; only LM Math outlines
               ;; are repositioned so their ink bottom lands on the box depth.
               (ty (if (cm-outline-natural-origin-p font code name)
                       0
                       (- (- d) (* gy0 unit)))))
          (format (svg-out ctx)
                  "<g transform=\"translate(~F,~F) scale(~F,~F)\"><path d=\"~A\" data-glyph=\"~A\"/></g>~%"
                  (* x scale)
                  (- (* (+ y ty) scale))
                  (* unit scale)
                  (- (* unit scale))
                  dstr
                  name)
          t)))))

(defun svg-font-name (font)
  "Font family to put in the SVG. For cmr we select the Latin Modern
optical size (10/7/5pt) that matches the TFM the metrics came from: a 7pt
design is NOT cmr10 scaled (widths differ ~0.79 vs 0.70), so drawing cmr7
metrics with lmroman10 at 7pt would be too narrow."
  (let ((name (and (typep font 'math-font) (math-font-name font))))
    (cond ((null name) "serif")
          ((search "cmr" name)
           (case (math-font-design-size font)
             (458752 "LM Roman Seven")  ; cmr7  (script)
             (327680 "LM Roman Five")   ; cmr5  (scriptscript)
             (t "Latin Modern Roman"))) ; cmr10 (text)
          ((or (search "cmmi" name) (search "cmsy" name) (search "cmex" name))
           ;; LM Math ships a single design; CM's cmmi7/cmsy7 have no LM
           ;; OpenType counterpart, so script math stays scaled.
           "Latin Modern Math")
          (t name))))

(defun script-capital-glyph-name (unicode)
  "The glyph-path name (\"cal-A\") when UNICODE is a \\mathcal capital letter
that has a Computer Modern cmsy10 outline, else NIL.

\\mathcal is the Computer Modern calligraphic alphabet of cmsy10 (what LaTeX
with the default fonts typesets).  Latin Modern Math carries the Unicode
script letters, which are a *different* hand: its U+2110 I is a cursive
J-shape where CM's calligraphic I has a bar above and below (user
2026-12-17).  So these glyphs are drawn from their cmsy10 outlines, recorded
in *MATH-GLYPH-PATHS* by tools/gen-glyph-paths.py.  Bold script (b-cal-) has
no cmsy10 design and keeps the Unicode text route."
  (let ((symbols (and (find-package "EIKONAL.MATH")
                      (find-symbol "*SYMBOLS-UNICODE*" "EIKONAL.MATH")))
        (predicate (and (find-package "EIKONAL.MATH")
                        (find-symbol "SCRIPT-CAPITAL-SYMBOL-P" "EIKONAL.MATH"))))
    (and symbols predicate (boundp symbols) (fboundp predicate)
         (loop for (name entry-unicode) in (symbol-value symbols)
               when (and (eql entry-unicode unicode)
                         (= (length name) 5)
                         (string= name "cal-" :end1 4 :end2 4)
                         (funcall predicate name))
                 do (return name)))))

(defun script-capital-unicode-p (unicode)
  "True when UNICODE is a \\mathcal / \\mathcal-bold capital letter.

Latin Modern Roman has no script glyphs; naming it in the SVG makes the
renderer substitute another hand.  The ones with a cmsy10 outline never reach
the text route (SVG-DRAW-GLYPH-PATH handles them); the bold ones (b-cal-) are
still drawn from Latin Modern Math's Unicode script block."
  (let ((symbols (and (find-package "EIKONAL.MATH")
                      (find-symbol "*SYMBOLS-UNICODE*" "EIKONAL.MATH")))
        (predicate (and (find-package "EIKONAL.MATH")
                        (find-symbol "SCRIPT-CAPITAL-SYMBOL-P" "EIKONAL.MATH"))))
    (and symbols predicate (boundp symbols) (fboundp predicate)
         (loop for (name entry-unicode) in (symbol-value symbols)
               thereis (and (eql entry-unicode unicode)
                            (funcall predicate name))))))

(defun cmex-preview-transform (font code w h d)
  "Scale/translate to map Latin Modern's Unicode ink onto the CM metric box."
  (if (not (and (typep font 'math-font) (equal (math-font-name font) "cmex")))
      (values 1 1 0)
      (let* ((uni (cm-glyph-code font code))
             (ink (cdr (assoc uni *lm-glyph-ink*))))
        (if (null ink)
            (values 1 1 0)
            (let* ((f (math-font-size font))
                   (adv (first ink)) (y0 (second ink)) (y1 (third ink))
                   (ic (math-font-char-italic font code))
                   (sx (/ (+ w ic) (* adv f)))
                   (sy (/ (+ h d) (* (- y1 y0) f)))
                   (ty (/ (+ d (* y0 f sy)) 65536)))
              (values sx sy ty))))))

;;; ---------------------------------------------------------------------------
;;; Drawing primitives
;;; ---------------------------------------------------------------------------

(defun optical-stretch-x (ctx font code)
  "CM's 7pt/5pt math fonts are separate optical designs: their advances are
~13-18% wider than cmmi10/cmsy10 scaled down to that size. Latin Modern Math
ships a single design, so we stretch the glyph horizontally to the TFM advance
as an approximation (no effect at text size, and never for cmr, which has real
optical sizes in lmroman7/lmroman5)."
  (let ((name (and (typep font 'math-font) (math-font-name font))))
    (if (and name (member name '("cmmi" "cmsy") :test #'string=)
             (< (math-font-size font) 655360))
        (let ((f10 (math-font-ten-point font)))
          (if f10
              (let ((wbox (math-font-char-width font code))
                    (w10 (math-font-char-width f10 code)))
                (if (plusp w10)
                    (/ (float wbox 1d0)
                       (* w10 (/ (float (math-font-size font) 1d0) 655360.0d0)))
                    1.0d0))
              1.0d0))
        1.0d0)))

(defun svg-draw-missing-glyph (ctx x y font code w h d)
  "画一个可见的缺字盒（空心框 + ?），并报一次缺字。"
  (note-missing-math-glyph font code)
  (let* ((out (svg-out ctx))
         (px (sp->pt ctx x))
         (top (- (sp->pt ctx (+ y h))))
         (width (sp->pt ctx w))
         (height (sp->pt ctx (+ h d)))
         (fam (svg-font-name font))
         (size (sp->pt ctx (math-font-size font))))
    (format out "<rect x=\"~F\" y=\"~F\" width=\"~F\" height=\"~F\" fill=\"none\" stroke=\"black\" stroke-width=\"0.4\"/>~%"
            px top width (max 0.1 height))
    (format out "<text x=\"~F\" y=\"~F\" font-family=\"~A\" font-size=\"~F\" text-anchor=\"middle\">?</text>~%"
            (+ px (/ width 2)) (- (sp->pt ctx y)) fam size)))

(defun svg-draw-char (ctx x y font code w h d)
  ;; The outline first: a CM design glyph (a grown radical, a big operator, a
  ;; delimiter's assembly piece) has no codepoint at all, so asking for the
  ;; codepoint first turned every piece of an assembled fence into a
  ;; missing-glyph box even when its outline was in the table.
  (when (svg-draw-glyph-path ctx x y font code w h d)
    (return-from svg-draw-char nil))
  (let ((unicode (cm-glyph-code font code)))
    (if (null unicode)
        (svg-draw-missing-glyph ctx x y font code w h d)
        (let ((out (svg-out ctx)))
          (multiple-value-bind (sx sy ty) (cmex-preview-transform font code w h d)
            (setf sx (* sx (optical-stretch-x ctx font code)))
            (let ((px (sp->pt ctx x))
                  (py (- (sp->pt ctx y)))
                   (text (xml-escape (string (code-char unicode))))
                   (fam (if (and (equal (math-font-name font) "cmr")
                                 (script-capital-unicode-p unicode))
                            "Latin Modern Math"
                            (svg-font-name font)))
                  (size (sp->pt ctx (math-font-size font))))
              (flet ((emit ()
                       (format out "<text x=\"~F\" y=\"~F\" font-family=\"~A\" font-size=\"~F\">~A</text>~%"
                               px py fam size text)))
                (cond ((and (= sx 1) (= sy 1) (= ty 0)) (emit))
                      (t
                       (format out "<g transform=\"translate(~F,~F) scale(~F,~F)\">~%"
                               px (+ py ty) (coerce sx 'double-float)
                               (coerce sy 'double-float))
                       (format out "<text x=\"0\" y=\"0\" font-family=\"~A\" font-size=\"~F\">~A</text>~%"
                               fam size text)
                       (format out "</g>~%"))))))))))

(defun svg-draw-rule (ctx x y width height depth)
  (format (svg-out ctx)
          "<rect x=\"~F\" y=\"~F\" width=\"~F\" height=\"~F\" fill=\"black\"/>~%"
          (sp->pt ctx x)
          (- (sp->pt ctx (+ y height)))
          (sp->pt ctx width)
          (sp->pt ctx (+ height depth))))

;;; ---------------------------------------------------------------------------
;;; Box traversal
;;; ---------------------------------------------------------------------------

(defun rule-width-in (rule box)
  (if (is-running (n-width rule)) (n-width box) (n-width rule)))
(defun rule-height-in (rule box)
  (if (is-running (n-height rule)) (n-height box) (n-height rule)))
(defun rule-depth-in (rule box)
  (if (is-running (n-depth rule)) (n-depth box) (n-depth rule)))

(defun render-hlist (ctx box x y)
  (let ((cx 0))
    (let ((p (n-list box)))
      (loop while p do
        (case (n-type p)
          (:char
           (let ((f (n-font p)) (c (n-character p)))
             (svg-draw-char ctx (+ x cx) y f c
                            (char-width-of f c) (char-height-of f c)
                            (char-depth-of f c))
             (incf cx (char-width-of f c))))
          (:glue
           (incf cx (glue-width-in-box (n-glue p) box)))
          (:kern
           (incf cx (n-width p)))
          (:rule
           (let ((w (rule-width-in p box))
                 (h (rule-height-in p box))
                 (d (rule-depth-in p box)))
             (svg-draw-rule ctx (+ x cx) y w h d)
             (incf cx w)))
          (:placeholder
           ;; No ink, but it occupies width; skipping it shifted every
           ;; following glyph left in the SVG.
           (incf cx (n-width p)))
          (:wide-char
           (svg-draw-char ctx (+ x cx) y (n-font p) (n-character p)
                          (n-width p) (n-height p) (n-depth p))
           (incf cx (n-width p)))
          (:cancel-line
           ;; The CLIM renderer draws the cancel slash; SVG used to drop it.
           (let ((w (n-width p))
                 (h (n-height p))
                 (d (n-depth p)))
             (format (svg-out ctx)
                     "<line x1=\"~F\" y1=\"~F\" x2=\"~F\" y2=\"~F\" stroke=\"black\" stroke-width=\"0.4\"/>~%"
                     (sp->pt ctx x)
                     (- (sp->pt ctx (- y d)))
                     (sp->pt ctx (+ x cx w))
                     (- (sp->pt ctx (+ y h))))
             (incf cx w)))
          ((:hlist :vlist)
           (render-box ctx p (+ x cx) (- y (n-shift p)))
           (incf cx (n-width p)))
          (t nil))
        (setf p (n-link p))))))

(defun render-vlist (ctx box x y)
  ;; The vlist's reference point is the last child's baseline; walk top-down
  ;; from the top edge (y + height).
  (let ((cursor (+ y (n-height box)))
        (p (n-list box)))
    (loop while p do
      (case (n-type p)
        (:kern (decf cursor (n-width p)))
        (:glue (decf cursor (glue-width-in-box (n-glue p) box)))
        (:rule
         (let ((w (rule-width-in p box))
               (h (rule-height-in p box))
               (d (rule-depth-in p box)))
           (svg-draw-rule ctx (+ x (n-shift p)) (- cursor h) w h d)
           (decf cursor (+ h d))))
        ((:hlist :vlist)
         (let ((baseline (- cursor (n-height p))))
           (render-box ctx p (+ x (n-shift p)) baseline)
           (decf cursor (+ (n-height p) (n-depth p)))))
        (:char
         ;; char nodes never occur in a vlist in TeX; ignore defensively.
         nil)
        (t nil))
      (setf p (n-link p)))))

(defun render-box (ctx box x y)
  (case (n-type box)
    (:hlist (render-hlist ctx box x y))
    (:vlist (render-vlist ctx box x y))
    (t nil)))

;;; ---------------------------------------------------------------------------
;;; Top-level entry points
;;; ---------------------------------------------------------------------------

(defparameter *svg-padding-fraction* 1/25
  "Fraction of a box's total height added as viewBox padding on every side.
Latin Modern's glyph ink overshoots the CM/TFM box by a fraction of a point
(e.g. math-italic letters by ~0.11pt top and bottom), so without padding a
browser clips the outermost pixels.")

(defun render-to-svg (box &key (scale 1/65536) (fonts nil))
  "Render the TeX box BOX to an SVG string."
  (let* ((out (make-string-output-stream))
         (ctx (make-svg-ctx :out out :scale scale :fonts fonts))
         (w (n-width box))
         (h (n-height box))
         (d (n-depth box))
         (pad (max 6554 (round (* (+ h d) *svg-padding-fraction*))))
         (vw (+ w pad pad))
         (vh (+ h d pad pad)))
    (format out "<?xml version=\"1.0\" encoding=\"UTF-8\"?>~%")
    (format out "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"~Fpt\" height=\"~Fpt\" viewBox=\"~F ~F ~F ~F\">~%"
            (sp->pt ctx vw) (sp->pt ctx vh)
            (sp->pt ctx (- pad)) (- (sp->pt ctx (+ h pad)))
            (sp->pt ctx vw) (sp->pt ctx vh))
    (render-box ctx box 0 0)
    (format out "</svg>~%")
    (get-output-stream-string out)))

(defun dump-node (out box x y indent)
  (format out "~v,0T~A at (~A,~A) w=~A h=~A d=~A~%"
          indent (string-upcase (symbol-name (n-type box)))
          x y (n-width box) (n-height box) (n-depth box))
  (when (member (n-type box) '(:hlist :vlist))
    (dump-children out box x y (+ indent 2))))

(defun dump-children (out box x y indent)
  (let ((p (n-list box)))
    (if (eq (n-type box) :hlist)
        (let ((cx 0))
          (loop while p do
            (cond ((char-node-p p)
                   (let ((unicode (cm-glyph-code (n-font p) (n-character p))))
                     (format out "~v,0TCHAR #\\~A at (~A,~A)~%"
                             indent
                             (if unicode (code-char unicode) #\?)
                             (+ x cx) y))
                   (incf cx (char-width-of (n-font p) (n-character p))))
                  ((eq (n-type p) :rule)
                   (format out "~v,0TRULE at (~A,~A) w=~A h=~A d=~A~%"
                           indent (+ x cx) y (n-width p) (n-height p) (n-depth p))
                   (incf cx (n-width p)))
                  ((eq (n-type p) :glue) (incf cx (glue-width-in-box (n-glue p) box)))
                  ((eq (n-type p) :kern) (incf cx (n-width p)))
                  (t (dump-node out p (+ x cx) (- y (n-shift p)) indent)
                     (incf cx (n-width p))))
            (setf p (n-link p))))
        (let ((cursor (+ y (n-height box))))
          (loop while p do
            (cond ((eq (n-type p) :kern) (decf cursor (n-width p)))
                  ((eq (n-type p) :glue) (decf cursor (glue-width-in-box (n-glue p) box)))
                  (t (dump-node out p x (- cursor (n-height p)) indent)
                     (decf cursor (+ (n-height p) (n-depth p)))))
            (setf p (n-link p)))))))

(defun render-to-string (box &key (fonts nil))
  "Human-readable dump of a TeX box tree (for tests/debugging)."
  (declare (ignore fonts))
  (let ((out (make-string-output-stream)))
    (dump-node out box 0 0 0)
    (get-output-stream-string out)))
