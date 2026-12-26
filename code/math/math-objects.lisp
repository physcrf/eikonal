;;;; math-objects.lisp — 公式是 Lisp 对象
;;;;
;;;; A formula in this editor *is* a Lisp expression.  Nothing here reads markup:
;;;; MAKE-MATH-FORMULA takes Lisp data, compiles it to noads and typesets it
;;;; into a FORMULA object, which the buffer then holds like any other item -- a
;;;; character, an image, a formula, all the same kind of thing.
;;;;
;;;;   (make-math-formula (seq 'x #\= (frac (seq #\- 'b) (seq 2 #\* 'a))))
;;;;
;;;; The surface syntax:
;;;;
;;;;   numbers     42, 3.5, 1/2 (a ratio is a fraction: Lisp already has them)
;;;;   strings     "if" -- upright text
;;;;   symbols     a name the tables know (alpha, leq, infty ...) or a letter,
;;;;               which is a math variable (italic)
;;;;   (+ a b) (- a b) (* a b)                          operators, spaced by class
;;;;   (/ a b) (frac a b)                               a fraction
;;;;   (= a b) (< a b) (> a b) (<= a b) (>= a b) (neq a b) (!= a b) (in a b)
;;;;                                                    测试数据短写法；转成平坦
;;;;                                                    (seq a #\= b)（没有关系节点）
;;;;                                                    产品只收节点，不接受这些
;;;;                                                    quoted-list
;;;;   (^ a b) (sup a b) (_ a b) (sub a b)              scripts
;;;;   (sqrt x) (sqrt x n) (binom a b) (over x) (under x)
;;;;   (accent NAME x) (delim LEFT x RIGHT)             fences and accents
;;;;               accents: hat check breve acute grave tilde bar dot ddot vec
;;;;   (big NAME lower upper)                           big operator with limits
;;;;   (matrix (row a b) (row c d))                     each cell its own mlist
;;;;   (sin x) (lim x)                                  a function and its argument
;;;;   (list a b) or a bare list of the same forms      a sequence
;;;;
;;;; The built-in authoring forms, not LaTeX spellings:
;;;;
;;;;   (text "if") (upright "d")                        literal/upright text
;;;;   (operator "argmax" x)                             a named operator
;;;;   (operator-limits "argmax" lower upper body)       ... with limits
;;;;   (fence :paren x)                                  :BRACKET :BRACE :ANGLE
;;;;                                                     :BAR :DOUBLE-BAR :FLOOR
;;;;                                                     :CEIL
;;;;   (mid :bar)                                        middle delimiter inside
;;;;                                                     the fence content
;;;;   (left :paren x) (right :paren x)                  explicit side delimiters
;;;;   (neg x) (not x)                                   negation overlay
;;;;   (lsub i x) (lsup 2 x) (lscripts i 2 x)            left scripts
;;;;   (lprime f) (rprime f)                            left/right primes
;;;;   (overbrace x) (underbrace x)                      horizontal braces
;;;;   (style :text x) (color :red x)                    local style/colour
;;;;   (with (:color :red :style :text) x)               attribute composition
;;;;   (wide hat x) (wide bar x)                        wide accent/bar
;;;;   (spacing :thin)                                   :MEDIUM :THICK
;;;;                                                     :SPACE :NEGATIVE-THIN
;;;;                                                     :QUAD :QQUAD
;;;;   (above top x) (below bottom x)                    arbitrary stacking
;;;;   (array (:left :right) (row ...) ...)              aligned grid
;;;;
;;;; Each form also has a constructor function of the same name that returns the
;;;; form as data, so a program can compose a formula without a backquote.
;;;;
;;;; TeXmacs is the reference for *how* to typeset -- the CM fonts, TeX's boxes,
;;;; the spacing classes -- not for what a document is made of.  The symbol
;;;; tables in SYMBOLS.LISP / SYMBOLS-UNICODE.LISP are data (name -> font and
;;;; code); NOADS.LISP turns a character or a name into a noad.  The TeXmacs
;;;; markup reader is one importer among however many there will be and is not
;;;; on this path.

(in-package #:eikonal.math)

;;; ---------------------------------------------------------------------------
;;; Lisp expression -> noads
;;; ---------------------------------------------------------------------------

(defun link-noads (noads)
  "NOADS (a fresh Common Lisp list) as a node-linked mlist: the head node."
  (when noads
    (apply #'tex:nl noads)))

(defun noad-field (expression &optional path path-p)
  "EXPRESSION as a field (a sub-mlist); PATH/PATH-P tag its noads and the field.

The field carries PATH as its source so the box CLEAN-BOX builds for the
script/limit/accent argument can be found at the same path the editor uses,
even when the argument is a single math-char field (where no noad-level source
would survive)."
  (let ((field (tex:make-sub-mlist-field
                (link-noads (math-noads expression path path-p)))))
    (when (and path-p path)
      (setf (tex:field-source field) path))
    field))

(defun tag-noads (noads path)
  "Attach formula source PATH to every noad in NOADS.

The TeX mlist pass copies N-SOURCE from a noad to the hlist it produces, so this
is what lets a flat form (a relation, a function application) expose its atom
arguments to the formula editor even though no container box exists for the
whole argument."
  (when path
    (dolist (noad noads)
      (setf (tex:n-source noad) path)))
  noads)

(defun atom-noads (noads path path-p)
  "NOADS for one atom, tagged with PATH.

A multi-noad atom (a number's digits, a multi-letter identifier, a literal text
run) is wrapped in one ord container carrying PATH.  Without the container every
character noad shared the same source, and FORMULA-SOURCE-BOX returned only the
first one, so the caret/click cell of `123` was one digit wide in flat
expressions (list/operator arguments)."
  (cond
    ((null noads) noads)
    ((and path-p path (> (length noads) 1))
     (tag-noads (list (tex:ord-noad
                       (tex:make-sub-mlist-field (link-noads noads))))
                path))
    (t (tag-noads noads (and path-p path)))))

(defun math-noads (expression &optional path path-p)
  "The noads for a formula node, as a fresh Common Lisp list.

MC1 起公式的真相是 FORMULA-TREE；排版按类分派到 TYPESET-NODE。裸的
number/string/symbol 仍接受，因为 noad helper（operator 名字、limits 字段等）
偶尔直接传原子；旧的 quoted list 必须先由 LEGACY-FORM->NODE 转成节点，这里
不再做 head 分派。"
  (cond
    ((formula-tree-p expression)
     ;; A compound node that produces exactly one noad is itself a clickable
     ;; subexpression: tag the noad with the node's path when the renderer did
     ;; not already put a source on it (old MATH-NOADS did this in one place).
     (let ((noads (typeset-node expression path path-p)))
       (if (and path-p path (= (length noads) 1)
                (null (tex:n-source (first noads))))
           (tag-noads noads path)
           noads)))
    ((null expression)
     ;; A missing argument is NIL, and NIL *is* a symbol, so without this it walks
     ;; into NAME-NOADS and is typeset as the upright word "nil".
     (error "A formula argument is missing (NIL)."))
    ((numberp expression)
     (atom-noads (number-noads expression) path path-p))
    ((stringp expression)
     (atom-noads (text-noads expression) path path-p))
    ((symbolp expression)
     (atom-noads (name-noads expression) path path-p))
    ((consp expression)
     ;; 测试数据构造器仍可给 quoted-list（仅测试镜像）；产品路径由
     ;; COERCE-FORMULA-NODE 拒绝。
     (math-noads (coerce-formula-node expression) path path-p))
    (t (error "~s is not part of a formula." expression))))

(defun number-noads (number)
  "42 and 3.5 become their digits; a ratio is a fraction, the way Lisp writes one
(1/2 is the number one half)."
  (cond
    ((rationalp number)
     (if (= (denominator number) 1)
         (text-noads (princ-to-string (numerator number)))
         (list (tex:make-fraction-noad nil
                                       (noad-field (numerator number))
                                       (noad-field (denominator number))))))
    ((floatp number) (text-noads (princ-to-string number)))
    (t (error "~s is not a number I can typeset." number))))

(defun name-noads (name)
  "A symbol: a name the tables know (or a composite, a function name, a glyph
from the second font), or a single letter, which is a math variable.

The case of a lone letter needs a convention, because the Lisp reader upcases
symbols: (make-math-formula 'x) reaches this function as the symbol X and nothing
can tell it from (make-math-formula 'X).  So:

  x        a plain symbol means a *lower case* math variable (what a formula
           almost always wants) -- and so does |x|, or any spelling whose name
           has no lower case in it, because there is no telling it from X;
  :X       a keyword means the upper case letter.  That is the only way to
           write one, and it is why :A is how a matrix gets its name.

A name the tables know is looked up case-insensitively and gets the case of the
table's own spelling, so bbb-N and BBB-N are the same symbol."
  (let* ((string (symbol-name name))
         (key (name-key name)))
    (cond
      ((known-symbol-p key) (symbol-noads key))
      ((and (= (length string) 1) (alpha-char-p (char string 0)))
       (text-noads (string (if (keywordp name)
                               (char-upcase (char string 0))
                               (if (some #'lower-case-p string)
                                   (char string 0)
                                   (char-downcase (char string 0)))))))
      (t (symbol-noads key)))))

(defun name-key (name)
  "The spelling to look up a symbol by.  The tables keep both cases on purpose
(gamma and Gamma are two glyphs), and the Lisp reader has already upcased the
name, so a plain symbol asks for the lower-case spelling and a keyword for the
capitalised one -- the same rule as for a lone letter."
  (if (keywordp name)
      (string-capitalize (string-downcase (symbol-name name)))
      (string-downcase (symbol-name name))))

(defun operator-noads (names arguments &optional path path-p)
  "ARGUMENTS with NAMES between them (a list of symbol names: (* a b) is one
operator).  Each name gets the atom class plain.tex gives it, from the tables,
which is what decides the spacing around it.

NAMES is walked by index: a LOOP FOR ... IN clause next to a FOR ... ON one
stops the whole loop when the shorter list runs out, which silently dropped the
last argument of every two-argument form."
  (let ((head '())
        (tail nil)
        (count (length names)))
    (flet ((emit (nodes)
             (when nodes
               (if tail
                   (progn (setf (cdr tail) nodes)
                          (setf tail (last nodes)))
                   (setf head nodes
                         tail (last nodes))))))
      (loop for (argument . more) on arguments
            for index from 0
            do (emit (if path-p
                         (math-noads argument
                                     (append path (list index)) t)
                         (math-noads argument)))
               (when (and more (< index count))
                 (emit (name-noads (nth index names)))))
      head)))

(defun attach-script (kind noads expression &optional path path-p script-path)
  "Attach EXPRESSION to the last of NOADS, which is what the engine's own list
builder does with a script.  PATH/PATH-P tag the script expression.

SCRIPT-PATH, when given, is the script node's own cell path.  If the base noad
already carries a deeper source (a variable, an accent nucleus), attaching the
script to it would make the combined base+scripts box answer at the base path:
clicking the subscript then landed on the base's stretched cell box.  Wrap the
base in an ord noad carrying SCRIPT-PATH so the base keeps its own box and the
script node has one too."
  (unless noads
    (setf noads (list (tex:ord-noad (tex:make-empty-field)))))
  (let ((tail (car (last noads))))
    (when (and script-path
               (tex:n-source tail)
               (not (equal (tex:n-source tail) script-path)))
      (let ((wrapper (tex:ord-noad
                      (tex:make-sub-mlist-field (link-noads (list tail))))))
        ;; 已有脚本跟着尾节点一起进 wrapper。否则 a_k^b 会在下标时包一层、
        ;; 上标时把 wrapper 再包一层：pass 1 先排出「底 + k」，再把上标接在
        ;; 它右边，看起来就是 k 在前、上标横着跟在后面（用户 2026-11-30 报
        ;; \hat{a}_k^{dag} 横向错开）。两个脚本必须落在同一个 noad 上，
        ;; make_scripts 才会用 vlist 把它们上下对齐。
        (setf (tex:n-supscr wrapper) (tex:n-supscr tail)
              (tex:n-subscr wrapper) (tex:n-subscr tail)
              (tex:n-supscr tail) (tex:make-empty-field)
              (tex:n-subscr tail) (tex:make-empty-field))
        (setf (tex:n-source wrapper) script-path
              noads (append (butlast noads) (list wrapper))
              tail wrapper)))
    (let ((field (noad-field expression path path-p)))
      (ecase kind
        (:superscript (setf (tex:n-supscr tail) field))
        (:subscript (setf (tex:n-subscr tail) field)))))
  noads)

(defun script-noads (kind base expression &optional path path-p)
  "Attach EXPRESSION to the last noad BASE produced.  BASE is argument 0 of the
script form and EXPRESSION is argument 1."
  (attach-script kind
                 (math-noads base (and path-p (append path '(0))) path-p)
                 expression
                 (and path-p (append path '(1))) path-p
                 (and path-p path)))

(defun limit-noads (name arguments &optional path path-p)
  "(lim (to x 0) BODY...): the operator NAME with its first argument as the
limit and the rest as the body.  The operator has LIMITS, so in display style
the limit is set below it, exactly as \lim_{x\to0} is."
  (let ((noads (list (function-noad name t))))
    (when arguments
      (setf noads (attach-script :subscript noads (first arguments))))
    (append noads (loop for argument in (rest arguments)
                        for index from 1
                        append (if path-p
                                   (math-noads argument
                                               (append path (list index)) t)
                                   (math-noads argument))))))

(defun binary-function-noads (name arguments &optional path path-p)
  "a div b, a mod b: an upright name between its two arguments, as a Bin, which
is the class TeXmacs gives these (spacing none default)."
  (if (null arguments)
      ;; (mod) with nothing to divide is just the name.
      (list (function-noad name nil))
      (let ((head '())
            (tail nil))
        (labels ((emit (nodes)
                   (when nodes
                     (if tail
                         (progn (setf (cdr tail) nodes)
                                (setf tail (last nodes)))
                         (setf head nodes
                               tail (last nodes))))))
          (loop for (argument . more) on arguments
                for index from 0
                do (emit (if path-p
                             (math-noads argument
                                         (append path (list index)) t)
                             (math-noads argument)))
                   (when more
                     ;; A fresh operator node for every gap.  TEX:NL re-links the
                     ;; nodes it is given, so appending one shared node twice
                     ;; wiped the link to the argument between the two
                     ;; occurrences and (mod a b c) came out as A O C - b was
                     ;; dropped.
                     (emit (list (class-noad
                                  :bin (tex:make-sub-mlist-field
                                        (upright-mlist name)))))))
          head))))

(defun nucleus-field (expression &optional path path-p)
  "EXPRESSION as a nucleus field.  A single character stays a math-char field,
which is what accents need to compute their skew (tex.web make_math_accent);
anything else becomes a sub-mlist.  PATH/PATH-P tag its noads."
  (let* ((noads (math-noads expression path path-p))
         (nucleus (and (= (length noads) 1)
                       (tex:n-nucleus (first noads))))
         ;; A placeholder node (the visible (EMPTY) slot) has no nucleus field;
         ;; the sub-mlist fallback lets (sqrt (empty)), (accent hat (empty)) and
         ;; friends typeset instead of signalling a TYPE-ERROR when the input
         ;; template is empty.
         (field (if (and (typep nucleus 'tex:field)
                         (tex:field-math-char-p nucleus))
                    nucleus
                    (tex:make-sub-mlist-field (link-noads noads)))))
    ;; A single character stays a math-char field, which has no noad of its own
    ;; to carry the path; tag the field so CLEAN-BOX can stamp the accent/sqrt
    ;; nucleus box.
    (when (and path-p path)
      (setf (tex:field-source field) path))
    field))

(defparameter *accent-chars*
  ;; Accent name -> cmr code: plain.tex's \mathaccent"70XX assignments for \hat
  ;; \check \breve \acute \grave \tilde \bar \dot \ddot \vec (7 is \mathaccent's
  ;; class, 0 is cmr, XX is the code).  The engine's own accent test uses the same
  ;; hat/dot/tilde codes (94/95/126), and \bar is the macron (22) whose metric
  ;; METRICS.LISP had to patch in.
  '(("hat"   . 94)
    ("check" . 20)
    ("breve" . 21)
    ("acute" . 19)
    ("grave" . 18)
    ("tilde" . 126)
    ("bar"   . 22)
    ("dot"   . 95)
    ("ddot"  . 92)
    ("vec"   . 23))
  "Accent name (lower case) -> cmr code, for (accent hat x).")

(defvar *known-symbol-name-table* nil
  "NAME -> T for every symbol/composite/alias the tables know.

Built once from *SYMBOLS*, *COMPOSITE-SYMBOLS* and *ASCII-NAME-ALIASES*.  The
linear ASSOC this replaces ran for every atom of every typeset, so a 500-node
formula spent ~27ms per keystroke just comparing strings (MI1 M4).")

(defun known-symbol-name-table ()
  (or *known-symbol-name-table*
      (setf *known-symbol-name-table*
            (let ((table (make-hash-table :test #'equal)))
              (dolist (entry *symbols*)
                (setf (gethash (first entry) table) t))
              (dolist (entry *composite-symbols*)
                (setf (gethash (first entry) table) t))
              (dolist (pair *ascii-name-aliases*)
                (setf (gethash (first pair) table) t))
              table))))

(defun invalidate-known-symbol-name-table ()
  "Forget the derived table (a caller changed one of the source tables)."
  (setf *known-symbol-name-table* nil))

(defun known-symbol-p (name)
  "Whether NAME is a symbol the tables know (so that (subset a b) can be a
formula form rather than a function call).  A name only the alias table has
counts too: (to x 0) is x \\to 0, and TO is how TeXmacs spells \\rightarrow.
So does an ASCII spelling of a relation the tables keep under another name
(<LEQ> is `<=` on the keyboard), which is what makes `(!= a b)` a form."
  (and (not (member name '("list" "row") :test #'string=))
       (or (gethash name (known-symbol-name-table))
           (nth-value 0 (unicode-fallback name)))))

(defun fence-delimiter (name)
  "The delimiter a fence name stands for: (delim |(| x |)|).  An unknown name is
the empty delimiter, which is what TeXmacs' <nobracket> and \. mean.

The name is normalised the way a symbol name is (NAME-KEY).  The fence table
keeps its names as TeXmacs spells them -- lower case, \"lbrace\", \"langle\",
\"vert\" -- while the Lisp reader upcases a plain symbol, so (string 'lbrace)
is \"LBRACE\" and looked up raw it is an unknown name: every named fence but the
literal characters silently came out as *no* delimiters at all.  A keyword gets
the capitalised spelling, so :Uparrow is the double arrow and `uparrow` the
single one, exactly as for the symbols."
  (delimiter-named (if (symbolp name) (name-key name) (string name))))

(defun big-noads (arguments &optional path path-p)
  "(big NAME lower upper BODY...): a big operator (a name from the big-operator
table) with its limits on it and the body after it, the way the importer attaches
<rsub>/<rsup> to the operator."
  ;; (big) with no name would fall through to the plain-name path and be typeset
  ;; as the word "nil" instead of pointing at the missing name.
  (unless (and arguments (symbolp (first arguments)))
    (error "(big NAME lower upper BODY...) needs a big-operator NAME, got ~s."
           arguments))
  (destructuring-bind (name &optional lower upper &rest body) arguments
    (let ((noads (big-operator-noads (string-downcase (symbol-name name))
                                     (and path-p (append path '(0))))))
      (when (or lower upper)
        (let ((tail (car (last noads))))
          (when lower
            (setf (tex:n-subscr tail)
                  (noad-field lower (and path-p (append path '(1))) path-p)))
          (when upper
            (setf (tex:n-supscr tail)
                  (noad-field upper (and path-p (append path '(2))) path-p)))))
      (append noads
              (loop for expression in body
                    for index from 3
                    append (math-noads
                            expression
                            (and path-p (append path (list index)))
                            path-p))))))

;;; ---------------------------------------------------------------------------
;;; Lisp-native building blocks: text, named operators, fences, spacing
;;; ---------------------------------------------------------------------------

(defun stack-noads (top bottom content &optional path path-p
                    &key (top-index 0) (bottom-index 0) (content-index 1))
  "CONTENT with TOP above and BOTTOM below, using an operator with limits.

This is the general above/below construction; either TOP or BOTTOM may be NIL.
It deliberately uses TeX's limits layout, not an overbar: the content is the
nucleus and the two fields are ordinary sub/superscripts."
  (let ((noad (tex:stack-noad
               (noad-field content
                           (and path-p (append path (list content-index)))
                           path-p)
               :supscr (and top
                            (noad-field top
                                        (and path-p (append path (list top-index)))
                                        path-p))
               :subscr (and bottom
                            (noad-field bottom
                                        (and path-p (append path (list bottom-index)))
                                        path-p)))))
    (list noad)))

(defun literal-string (value)
  "VALUE as literal text: a string is kept, a symbol is lower-cased."
  (typecase value
    (string value)
    (symbol (string-downcase (symbol-name value)))
    (t (error "~s is not text for a formula." value))))

(defun custom-operator-noads (name arguments &key limits lower upper
                                  (body-index 1) path path-p)
  "An upright named operator, (operator \"argmax\" ...).  LIMITS controls whether
scripts are set above/below; LOWER/UPPER are attached when given."
  (let* ((name (literal-string name))
         (noads (list (function-noad name limits))))
    (when path-p
      (setf (tex:n-source (first noads)) (append path '(0))))
    (when lower
      (setf (tex:n-subscr (car noads))
            (noad-field lower (and path-p (append path '(1))) path-p)))
    (when upper
      (setf (tex:n-supscr (car noads))
            (noad-field upper (and path-p (append path '(2))) path-p)))
    (append noads
            (loop for argument in arguments
                  for index from body-index
                  append (math-noads
                          argument
                          (and path-p (append path (list index)))
                          path-p)))))

(defparameter +fence-pairs+
  '((:paren "(" . ")")
    (:bracket "[" . "]")
    (:brace "lbrace" . "rbrace")
    (:angle "langle" . "rangle")
    (:bar "vert" . "vert")
    (:double-bar "Vert" . "Vert")
    (:floor "lfloor" . "rfloor")
    (:ceil "lceil" . "rceil")
    ;; A transparent group: both delimiters are the empty delimiter, so
    ;; `{…}` is structurally a group without drawing extra marks.
    (:none "" . ""))
  "Keyword fence names for (fence :paren x).")

(defun formula-color (name)
  "Map a small set of colour names to the CLIM colour objects."
  (case name
    ((:red "red") eikonal.clim:+red+)
    ((:blue "blue") eikonal.clim:+blue+)
    ((:green "green") eikonal.clim:+green+)
    ((:black "black") eikonal.clim:+black+)
    ((:gray "gray" :grey "grey") eikonal.clim:+gray+)
    (t (error "~s is not a known formula colour." name))))

(defun fence-pair (kind)
  "The (left . right) fence names for KIND; an unknown kind is an error."
  (let ((key (intern (string-upcase (symbol-name kind)) :keyword)))
    (or (cdr (assoc key +fence-pairs+))
        (error "~s is not a fence kind (~{~a~^, ~})."
               kind (mapcar #'car +fence-pairs+)))))

(defparameter +math-space-widths+
  ;; TeX's math units at 10pt: 1mu = 655360/18 sp.  This layer has no style
  ;; context (the formula's env is display style), so the widths are the
  ;; display-size ones.
  '((:thin . 109226)         ; 3mu, \,
    (:medium . 145636)       ; 4mu, \:
    (:thick . 182044)        ; 5mu, \;
    (:space . 218452)        ; 6mu, \  (typed-space separator)
    (:negative-thin . -109226); -3mu, \!
    (:quad . 655360)         ; 1em
    (:qquad . 1310720))      ; 2em
  "Keyword -> width in scaled points for (spacing :thin).")

(defun math-space-noads (kind)
  "A kern noad for the named math space KIND."
  (let ((key (intern (string-upcase (symbol-name kind)) :keyword)))
    (let ((width (cdr (assoc key +math-space-widths+))))
      (unless width
        (error "~s is not a space kind (~{~a~^, ~})."
               kind (mapcar #'car +math-space-widths+)))
      (if (zerop width)
          nil
          (list (tex:new-kern width))))))

;;; ---------------------------------------------------------------------------
;;; Typesetting, and the formula object
;;; ---------------------------------------------------------------------------

(defparameter +empty-formula-width+ 786432
  "空公式（刚 `C-m` 出来的 `(EMPTY)`）在版面上占的宽度：1.2em @10pt。

空槽自己的盒只有 0.5em 宽、0.3em 高，而它没有字形 —— 光标/底色就成了一条几像素的
缝，「开了个数学区域」完全看不出来（用户 2026-11-22）。给根上的空公式一个像样的空盒，
版面也真的让出这块地方，后面的字不会压上来。")

(defparameter +empty-formula-height+ 458752 "空公式盒的高度：0.7em。")

(defparameter +empty-formula-depth+ 131072 "空公式盒的深度：0.2em。")

(defun math-formula-box (expression &key (style tex:display-style) fonts)
  "EXPRESSION（节点）typeset into a TeX box in math STYLE.

FONTS is the math font vector; default CM-FONTS (stream-scaled, digits sized to
the body's digit height).  Explicit-scale formulas pass
CM-FONTS-UNSCALED-DIGITS."
  (let* ((node (coerce-formula-node expression))
         (env (tex:make-env :style style :fonts (or fonts (cm-fonts))))
         (mlist (link-noads (math-noads node nil t)))
         (box (tex:mlist-to-box mlist (tex:env-math-style env)
                                (tex:env-math-fonts env))))
    ;; 序列末尾的 (EMPTY) 只是公式编辑器的光标槽（INPUT-ENGINE 的类型化占位），
    ;; 不是内容；它按 0.5em 的占位盒排版会在公式右端撑出一块看着像空格的空白
    ;; （用户 2026-12-27 报公式 `dt =` 右侧）。它排在最后，扣掉宽度不会移动前面
    ;; 的字形；首端和结构内部的空槽（分式分子、矩阵格子）保持占位宽度。
    (when (and (typep node 'math-sequence)
               (rest (node-arguments node))
               (typep (car (last (node-arguments node))) 'math-empty))
      (decf (tex:n-width box) (tex:n-width (tex:placeholder-node))))
    ;; 根上就是空公式：撑到「小区域」该有的大小（见 +EMPTY-FORMULA-WIDTH+）。
    (when (math-empty-p node)
      (setf (tex:n-width box) (max (tex:n-width box) +empty-formula-width+)
            (tex:n-height box) (max (tex:n-height box) +empty-formula-height+)
            (tex:n-depth box) (max (tex:n-depth box) +empty-formula-depth+)))
    ;; Source paths are stamped during typesetting (MATH-NOADS and the field
    ;; source copied by CLEAN-BOX); composite arguments with no container box
    ;; (a fence's content) are synthesized by FORMULA-SOURCE-BOX.  There is no
    ;; second form traversal, so no layer can overwrite a correct path.
    box))

(defun make-math-formula (expression &key scale ink (style :display) identity
                                    label number
                                    (mnsymbol-p *math-mnsymbol-p* mnsymbol-p-supplied-p)
                                    (mnsymbol-p-explicit nil mnsymbol-p-explicit-p))
  "The formula object for EXPRESSION, a Lisp expression (see the top of this
file).  STYLE is :DISPLAY (the default) or :INLINE; inline formulas use TeX's
text style, so limits sit beside the operator and the formula is smaller.
Without SCALE the formula follows the text size of the stream it lands on.
MNSYMBOL-P explicitly selects the optional MnSymbol mode; its default is the
current *MATH-MNSYMBOL-P* value."
  (let* ((node (coerce-formula-node expression))
         (tex-style (ecase style
                      (:display tex:display-style)
                      (:inline tex:text-style)
                      ((:text) tex:text-style)))
         ;; Stream-scaled formulas use the digit family calibrated to body digit
         ;; height; a caller-given SCALE keeps the original CM digit metrics.
         ;; The optional MnSymbol mode copies the same vector and installs its
         ;; own TFM metrics/outlines.
         (fonts (formula-fonts scale mnsymbol-p)))
    (let ((*math-mnsymbol-p* mnsymbol-p))
      (make-formula-from-box (math-formula-box node :style tex-style :fonts fonts)
                             :scale scale :source node :ink ink
                             :label (formula-normalize-label label)
                             :number (formula-normalize-number number)
                             :mnsymbol-p mnsymbol-p
                             :mnsymbol-p-explicit-p
                             (if mnsymbol-p-explicit-p
                                 mnsymbol-p-explicit
                                 mnsymbol-p-supplied-p)
                             :style (formula-style-keyword tex-style)
                             :identity identity))))

(defun %math-default-mnsymbol-p ()
  (or *math-mnsymbol-p*
      (let* ((fields eikonal.page:*page-fields*)
             (entry (and fields
                         (assoc "mnsymbol-p" fields :test #'string-equal))))
        (and entry (cdr entry)))))

(defun math (expression &key scale ink (style :display) identity label number
                           (mnsymbol-p (%math-default-mnsymbol-p)
                                       mnsymbol-p-supplied-p))
  "`.eikon` 里的公式构造器：`(math (seq #\\x #\\= 1))`。

`MAKE-MATH-FORMULA` 仍是 Lisp 构造器；页面与 `MAKE-LOAD-FORM` 写的是短名 `math`。
`:MNSYMBOL-P T` 显式选择可选 MnSymbol 模式；页面写回 mode 公式时会保留这个关键字，
CM 公式的页面形式保持原样。"
  (make-math-formula expression :scale scale :ink ink :style style
                     :identity identity :label label :number number
                     :mnsymbol-p mnsymbol-p
                     :mnsymbol-p-explicit mnsymbol-p-supplied-p))

;;; ---------------------------------------------------------------------------
;;; A document is objects too
;;; ---------------------------------------------------------------------------

(defmethod api:insert-document-object (buffer cursor (object formula))
  "A formula is one item: the editing commands move over it as a unit, the way
they move over a character."
  (api:insert-nodes-at-cursor
   buffer cursor (list (api:make-inline-object object)))
  :object)

;;; ---------------------------------------------------------------------------
;;; A formula in an .eikon file: MAKE-LOAD-FORM
;;; ---------------------------------------------------------------------------
;;;
;;; MAKE-LOAD-FORM is the standard answer to "how is this object built back from
;;; something written down" -- compile-file asks the same question, so a formula
;;; that goes into an .eikon file goes into a compiled file the same way.
;;;
;;; What is written down is the **expression** it was made from, not the typeset
;;; box: the box is what this machine's fonts produced, the expression is the
;;; formula.  Reading one back typesets it again, so a formula in a file stays a
;;; formula on any machine and at any text size.  The scale and the ink are
;;; carried along when they were given; an ink writes itself (CLIM has its own
;;; MAKE-LOAD-FORM for colours, which keeps a named colour's name).  A mode
;;; formula adds :MNSYMBOL-P T to the MATH form so page/read-back keeps its mode.

(defmethod make-load-form ((object formula) &optional environment)
  (declare (ignore environment))
  ;; A formula made by the low-level MAKE-FORMULA keeps a math-tree struct as
  ;; its source; that struct has no portable printed form and cannot be read
  ;; back as a formula.  Refuse at write time rather than writing #S(...).
  (let ((node (formula-node object)))
    (unless (formula-tree-p node)
      (error "这条公式的 source 是 ~s，不是可序列化的数学节点；不能写进页面。"
             (type-of node)))
    `(math ,(node->form node)
           :scale ,(formula-scale object)
           :ink ,(api:document-value-form (formula-ink object))
           :label ,(formula-label object)
           :number ,(formula-number object)
           :style ,(or (formula-style object) :display)
           ,@(cond
               ((formula-mnsymbol-p object)
                (list :mnsymbol-p t))
               ((formula-mnsymbol-p-explicit-p object)
                (list :mnsymbol-p nil))))))


;;; 这个系统直接加载时也把自己的清单登记上；EIKONAL.PACKAGE.RUNTIME 里那份声明让它
;;; **还没加载**时也能被 LIST-EXTENSIONS 枚举到。两处名字相同，加载时后者覆盖前者，
;;; 加载器会在加载完再按名字取一次，把 LOADED-P 记到新对象上。
(api:define-user-command (edit-formula-expression
                                :name "Edit a formula's Lisp expression"
                                :command-table api:global-table)
    ((object 'math-formula :prompt "formula"))
  "读一个 Lisp 数学表达式，重新排版同一个 formula 对象。

公式来自 TeXmacs 标记时，表达式是字符串；这里仍会尝试 `READ-FROM-STRING`，读不成或
排版不了就报错，不会把对象改成半坏状态。
"
  (let* ((default (format nil "~s" (formula-expression object)))
         (text (eikonal.clim:accept 'string :prompt "Lisp expression"
                                    :default default))
         (form (let ((*read-eval* nil)
                     (*package* (find-package '#:cl-user)))
                 (read-from-string text))))
    (handler-case
        (progn
          (retypeset-formula object form)
          (api:refresh-current-pane eikonal.clim:*application-frame*)
          (api:display-message "公式已重新排版：~s" form))
      (error (condition)
        (api:display-message "公式没改：~a" condition)))))

;; FORMULA-AT-POINT 在 STRUCTURE.LISP（比本文件晚加载）：它认 document-session，
;; 也兜住旧的 buffer 传法。这里不要再定义一份 —— 曾经两边各有一份，编译时报
;; redefining，而且谁生效取决于加载顺序。

(api:define-user-command (edit-formula-at-point
                            :name "Edit the formula at point"
                            :command-table api:global-table) ()
  "改光标处公式的 Lisp 表达式；不需要 presentation 选择。"
  (let ((object (formula-at-point)))
    (if (null object)
        (api:display-message "光标处没有公式。")
        (let* ((default (format nil "~s" (formula-expression object)))
               (text (eikonal.clim:accept 'string :prompt "Lisp expression"
                                          :default default))
               (form (let ((*read-eval* nil)
                           (*package* (find-package '#:cl-user)))
                       (read-from-string text))))
          (handler-case
              (progn
                (retypeset-formula object form)
                (api:refresh-current-pane eikonal.clim:*application-frame*)
                (api:display-message "公式已重新排版：~s" form))
            (error (condition)
              (api:display-message "公式没改：~a" condition)))))))

(api:bind-key 'api:global-table
              '((#\c :control) (#\m :control))
              'edit-formula-at-point)

;;; Markdown `$...$` / `$$...$$` 的 :math resolver（2026-12-05 补回）。
;;;
;;; 2026-11-29 随 legacy 一起删掉的是「从文本读 quoted-list 表达式」那条路，于是
;;; markdown 的公式一度没有 resolver、在聊天里按普通文本显示——用户的 `$\hat{X}$`
;;; 就原样露出反斜杠命令。LATEX-IMPORT 后来补上了 LaTeX 子集，`$...$` 里的写法本来
;;; 就是 LaTeX，所以这里按 LaTeX 重新解析成公式对象。
;;;
;;; 解析失败给 NIL：markdown 侧退回原文/代码片（MARKDOWN-NODES 的 fallback），聊天里
;;; 一条写错的公式不会把整条消息变空，也看得见它是哪一段没读进去。
(defun markdown-math-object (latex &optional context)
  "LaTeX 片段 -> 公式对象；解析不了给 NIL（调用方退回纯文本）。

   STYLE 跟 CONTEXT 的 :MODE 走：`$$...$$` 块级公式由 markdown 标成 :DISPLAY（展示式，
   ∑/∫ 的上下限在上下），行内 `$...$` 没有 mode，用 :INLINE（TeX text style，跟着正文字号）。"
  (let ((source (and (stringp latex)
                     (string-trim '(#\Space #\Tab #\Newline #\Return) latex)))
        (style (if (and context
                        (eq (api:inline-resolver-context-mode context) :display))
                   :display
                   :inline)))
    (when (and source (plusp (length source)))
      (handler-case
          (make-math-formula (latex-string->node source) :style style)
        (error () nil)))))

(eval-when (:load-toplevel :execute)
  (api:register-inline-resolver :math #'markdown-math-object))
;;; `.eikon` 页面构造器登记（EF1 §3.6）。旧的 MAKE-MATH-FORMULA 不再登记为
;;; 页面操作符；页面与写回认短名 MATH。
(eval-when (:load-toplevel :execute)
  (eikonal.page:define-page-operator 'math
                                     :provider :eikonal.math
                                     :documentation "造一个数学公式对象。"))
