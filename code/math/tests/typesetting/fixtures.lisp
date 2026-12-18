;;;; fixtures.lisp — shared helpers for the test suites

(in-package :eikonal.math.typesetting.tests)

(defvar *default-fonts* nil)

(defun fonts-default ()
  (or *default-fonts* (setf *default-fonts* (make-default-fonts))))

(defun env-default (&key (style display-style))
  (make-env :style style :fonts (fonts-default)))

(defun param (key &optional (style display-style))
  "Named math parameter at STYLE via the default font vector (tex.web mathsy /
mathex)."
  (math-font-style-param (fonts-default) key style))

(defun cur-mu-at (&optional (style display-style))
  "Width of 1mu in sp at STYLE (tex.web cur_mu)."
  (let ((quad (math-font-param-at-size (fonts-default) +param-quad+
                                       (math-style-size-code style))))
    ;; tex.web x_over_n truncates toward zero: 655361/18 = 36408.
    (if (plusp quad) (floor quad 18) 65536)))

(defun mc (family code) (make-mchar :family family :code code))

(defun tree-char (family code) (make-math-char-tree (mc family code)))

(defun char-noad (family code)
  (ord-noad (make-math-char-field (mc family code))))

(defun typeset-tree (tree &optional (style display-style))
  (typeset-math-tree tree (env-default :style style)))

(defun typeset-mlist (mlist &optional (style display-style))
  (typeset-math mlist (env-default :style style)))

(defun typeset-tree-cm (tree &optional (style display-style))
  "Like TYPESET-TREE, but with EIKONAL.MATH:CM-FONTS -- the font vector the
application actually uses (install-cm-metrics + install-unicode-glyphs).  Some
exact pdftex comparisons are only meaningful on this path; the default mock
fonts leave a few script-size metrics at their text-size values."
  (typeset-math-tree tree (make-env :style style
                                    :fonts (eikonal.math:cm-fonts))))

;;; --- multi-noad formula builders -------------------------------------------
;;; Trees cover single-atom formulas; these assemble node-linked mlists for
;;; formulas whose atoms are several noads (integrals, continued fractions,
;;; operators with limits, ...).  \left...\right fences go through
;;; make-delimited-tree, which resolves plain TeX's \delcode for the fence.

(defun mseq (&rest noads)
  "Link NOADS into one mlist, left to right (TeX's link chain)."
  (let ((head nil) (tail nil))
    (dolist (n noads head)
      (if head (setf (n-link tail) n tail n) (setf head n tail n)))))

(defun mfield (mlist) (make-sub-mlist-field mlist))

(defun mchr (family code) (char-noad family code))
(defun mbin (family code) (bin-noad (make-math-char-field (mc family code))))
(defun mrel (family code) (rel-noad (make-math-char-field (mc family code))))

(defun mop (family code &key sup sub (limits :limits))
  "A math operator (\\mathop); SUP and SUB are mlists (or NIL)."
  (op-noad (make-math-char-field (mc family code)) :subtype limits
           :supscr (if sup (mfield sup) (make-empty-field))
           :subscr (if sub (mfield sub) (make-empty-field))))

(defun mfrac (num den) (make-fraction-noad nil (mfield num) (mfield den)))

(defun mradical (radicand)
  "\\sqrt: plain TeX \\radical\"270370, i.e. small cmsy char 112 → large
cmex char 112 (the growing variant chain)."
  (make-radical-noad (mfield radicand) (make-delimiter 2 112 3 112)))

(defun msup (tree mlist)
  "Attach MLIST as the superscript of the noad TREE compiles to."
  (let ((n (math-tree-to-mlist tree)))
    (setf (n-supscr n) (mfield mlist))
    n))

(defun msub (tree mlist)
  "Attach MLIST as the subscript of the noad TREE compiles to."
  (let ((n (math-tree-to-mlist tree)))
    (setf (n-subscr n) (mfield mlist))
    n))

(defun mnoad-sup (noad mlist) (setf (n-supscr noad) (mfield mlist)) noad)
(defun mnoad-sub (noad mlist) (setf (n-subscr noad) (mfield mlist)) noad)

(defun mrm-operator (name &key (limits :nolimits) sup sub)
  "An upright operator such as \\sin = \\mathop{\\rm sin}\\nolimits: NAME is
typeset in the roman font (family 0), which is what plain TeX does for the
function names, and is what keeps \\sin upright next to italic variables."
  (let ((n (op-noad (mfield (apply #'mseq
                                   (map 'list (lambda (ch) (mchr 0 (char-code ch)))
                                        name)))
                    :subtype limits)))
    (when sup (setf (n-supscr n) (mfield sup)))
    (when sub (setf (n-subscr n) (mfield sub)))
    n))

(defun mopen-paren () (open-noad (make-math-char-field (mc 0 40))))
(defun mclose-paren () (close-noad (make-math-char-field (mc 0 41))))

;;; --- box inspection helpers ------------------------------------------------

(defun box-width (b) (n-width b))
(defun box-h (b) (n-height b))
(defun box-d (b) (n-depth b))

(defun find-node (n type)
  "First node of type TYPE in the subtree rooted at box N."
  (when n
    (cond ((char-node-p n) nil)
          ((eq (n-type n) type) n)
          ((member (n-type n) '(:hlist :vlist))
           (let ((p (n-list n)))
             (loop while p do
               (let ((f (find-node p type))) (when f (return f)))
               (setf p (n-link p)))))
          (t nil))))

(defun find-child (box type) (find-node box type))

(defun count-nodes (n type)
  (when n
    (cond ((char-node-p n) 0)
          ((eq (n-type n) type)
           (+ 1 (let ((c 0) (p (n-list n)))
                  (loop while p do (incf c (count-nodes p type)) (setf p (n-link p)))
                  c)))
          ((member (n-type n) '(:hlist :vlist))
           (let ((c 0) (p (n-list n)))
             (loop while p do (incf c (count-nodes p type)) (setf p (n-link p)))
             c))
          (t 0))))

(defun child-shift (box)
  "Shift of the first child box of BOX (nil if none)."
  (let ((p (n-list box)))
    (loop while p do
      (when (member (n-type p) '(:hlist :vlist)) (return (n-shift p)))
      (setf p (n-link p)))))

(defun nth-child (box i)
  (let ((p (n-list box)) (k 0))
    (loop while p do
      (when (= k i) (return p))
      (incf k)
      (setf p (n-link p)))))

(defun collect-nodes (box type)
  "All nodes of TYPE in BOX's subtree, in order."
  (let ((acc nil))
    (labels ((walk (n)
               (when n
                 (unless (char-node-p n)
                   (when (eq (n-type n) type) (push n acc))
                   (let ((p (n-list n)))
                     (loop while p do
                       (walk p)
                       (setf p (n-link p))))))))
      (walk box))
    (nreverse acc)))

;;; --- SVG helpers -----------------------------------------------------------

(defun count-substring (needle haystack)
  (let ((count 0) (start 0))
    (loop for pos = (search needle haystack :start2 start)
          while pos do (incf count) (setf start (+ pos (length needle))))
    count))

(defun svg-data-glyph-names (svg)
  "All DATA-GLYPH values in SVG, in order."
  (let ((acc nil) (start 0) (needle "data-glyph=\""))
    (loop for pos = (search needle svg :start2 start)
          while pos do
            (let* ((name-start (+ pos (length needle)))
                   (name-end (position #\" svg :start name-start)))
              (if name-end
                  (progn (push (subseq svg name-start name-end) acc)
                         (setf start (1+ name-end)))
                  (return))))
    (nreverse acc)))

(defun svg-glyph-name-p (name)
  "True when NAME is an ordinary glyph outline, not a big design.
Letters, digits, ordinary cmsy symbols (relations, operators, the small
radical), arrows, braces and calligraphic capitals are glyph runs; cmex
summation/radical size variants, extensible pieces and cm-cmmi/cmr designs
larger than the text size are designs."
  (or (some (lambda (prefix) (and (>= (length name) (length prefix))
                                  (string= prefix name :end2 (length prefix))))
            '("cm-cmmi-" "cm-cmr-" "cm-cmsy-" "cm-cmmib-" "cm-cmbx-"
              "cm-msam-" "cm-msbm-"
              "cm-arrow" "cm-brace" "cal-"))
      (member name '("uni27E8" "uni27E9" "uni0338") :test #'string=)))

(defun svg-design-count (svg prefix)
  "Count design outlines whose DATA-GLYPH name starts with PREFIX."
  (count-if (lambda (name)
              (and (>= (length name) (length prefix))
                   (string= prefix name :end2 (length prefix))))
            (svg-data-glyph-names svg)))

(defun svg-element-counts (svg)
  "Alist (tag . count) for the elements we emit.

:glyph counts <text> runs plus ordinary CM glyph outlines (the METRICS and
semantics tests call these glyph runs); :design counts the big/design CM
outlines (summation, radical, cmex variants and extensible pieces)."
  (let* ((names (svg-data-glyph-names svg))
         (glyph-paths (count-if #'svg-glyph-name-p names))
         (design-paths (- (length names) glyph-paths)))
    (list (cons :text (count-substring "<text" svg))
          (cons :glyph (+ (count-substring "<text" svg) glyph-paths))
          (cons :design design-paths)
          (cons :rect (count-substring "<rect" svg))
          (cons :path (count-substring "<path" svg))
          (cons :group (count-substring "<g " svg)))))

(defun svg-well-formed-p (svg)
  "Very small well-formedness check: the tag names we emit are balanced."
  (and (search "<?xml" svg)
       (search "<svg" svg)
       (search "</svg>" svg)
       (= (count-substring "<text" svg) (count-substring "</text>" svg))
       (= (count-substring "<g " svg) (count-substring "</g>" svg))))
