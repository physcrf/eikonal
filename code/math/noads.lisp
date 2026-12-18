;;;; noads.lisp — 从「一个字符」或「一个名字」到 noad
;;;;
;;;; This is the layer a formula is built on: a character becomes a noad with the
;;;; class plain.tex gives it (so + is a Bin, = is a Rel, and the spacing between
;;;; atoms comes out right), a name becomes the symbol the tables know, and a
;;;; function name becomes an operator.  It knows nothing about any input format
;;;; -- MATH-OBJECTS.LISP builds Lisp expressions with it, and that is the way in.
;;;;
;;;; The tables it reads (SYMBOLS.LISP, SYMBOLS-UNICODE.LISP) are generated data:
;;;; name -> atom class, font and code, from Computer Modern's TFM metrics,
;;;; LaTeX's fontmath.ltx and the symbol tables TeXmacs ships.  TeXmacs is the
;;;; reference for *how* to typeset; nothing here reads its markup.

(cl:in-package #:eikonal.math)

(defparameter *ascii-math*
  ;; char -> (class family code).  plain.tex's \mathcode assignments; the four
  ;; hex digits there are <class><family><char>.  These classes are what decide
  ;; TeX's inter-atom spacing, so + is a Bin, = is a Rel, - is not the ASCII
  ;; hyphen but the cmsy minus, * is the cmsy asterisk, and so on.
  '((#\! :close 0 33)
    (#\' :ord   2 48)                   ; \prime
    (#\( :open  0 40)
    (#\) :close 0 41)
    (#\* :bin   2 3)                    ; \ast
    (#\+ :bin   0 43)
    (#\, :punct 1 59)
    (#\- :bin   2 0)                    ; cmsy minus
    (#\. :ord   1 58)
    (#\/ :ord   1 61)
    (#\: :rel   0 58)
    (#\; :punct 0 59)
    (#\< :rel   1 60)
    (#\= :rel   0 61)
    (#\> :rel   1 62)
    (#\? :close 0 63)
    (#\[ :open  0 91)
    (#\\ :ord   2 110)
    (#\] :close 0 93)
    (#\{ :open  2 102)
    (#\| :ord   2 106)
    (#\} :close 2 103))
  "plain.tex's \\mathcode assignments, keyed by the ASCII character.")

(defparameter *ascii-name-aliases*
  ;; ASCII spellings a Lisp formula can write, which TeXmacs' own tables do not
  ;; have: TeXmacs spells those relations <leq>, <geq>, <neq>, while the keyboard
  ;; writes <=, >=, !=.  They resolve to the canonical name, so both spellings get
  ;; the same glyph and the same Computer Modern metrics -- without this a bare
  ;; `<=` is not a name any table knows, falls through to upright text, and
  ;; measures as the two characters "<=" instead of the single glyph.
  (append '(("!=" . "neq")
            ("<=" . "leq")
            (">=" . "geq"))
          *extra-name-aliases*)
  "Name (lower case) -> the canonical name it stands for, so that a form and a
bare symbol both reach the same glyph.  SYMBOLS-EXTRA.LISP adds the keyboard
spellings whose canonical names are in the supplement table (to, le, ge, ne) or
in the generated one (Re, Im, dots).")

(defparameter *composite-symbols*
  ;; Symbols TeX composes out of several characters (fontmath.ltx).
  '(("ldots" (:punct 1 58) (:punct 1 58) (:punct 1 58))
    ("mathellipsis" (:punct 1 58) (:punct 1 58) (:punct 1 58))
    ("cdots" (:punct 2 1) (:punct 2 1) (:punct 2 1))
    ;; fontmath.ltx: \mapsto = \mapstochar (cmsy 55) + \rightarrow (cmsy 33).
    ("mapsto" (:rel 2 55) (:rel 2 33))
    ;; \longmapsto = \mapstochar \relbar \joinrel \rightarrow; \joinrel is
    ;; -3mu (the same -109226 design-sp kern as \!).
    ("longmapsto" (:rel 2 55) (:smash :rel 2 0) (:kern -109226) (:rel 2 33))
    ("longrightarrow" (:smash :rel 2 0) (:kern -109226) (:rel 2 33))
    ;; \Longleftrightarrow = \Leftarrow \joinrel \Rightarrow.
    ("Longleftrightarrow" (:rel 2 40) (:kern -109226) (:rel 2 41))
    ;; fontmath.ltx: \neq = \not= = cmsy \not (54) + cmr = (61).  The LM Math
    ;; \not is a combining glyph that overlays the preceding base, so draw the
    ;; equals first and the zero-width \not after it.
    ("neq" (:rel 0 61) (:rel 2 54))))

(defparameter *composite-symbol-classes*
  '(("mapsto" . :rel)
    ("longmapsto" . :rel)
    ("longrightarrow" . :rel)
    ("Longleftrightarrow" . :rel)
    ("neq" . :rel))
  "Composite-symbol name -> the class of the whole atom.  Without an override
the components stay ungrouped and ATOM-NOADS wraps them in an Ord noad.")

(defvar *symbol-entries-by-name*
  (let ((table (make-hash-table :test #'equal)))
    (dolist (entry (append *symbols* *extra-symbols*))
      (setf (gethash (first entry) table) entry))
    table)
  "NAME -> entry of *SYMBOLS*; same data as the linear table, O(1) (MI1 M4).")

(defvar *composite-symbol-entries-by-name*
  (let ((table (make-hash-table :test #'equal)))
    (dolist (entry *composite-symbols*) (setf (gethash (first entry) table) entry))
    table)
  "NAME -> entry of *COMPOSITE-SYMBOLS* (MI1 M4).")

;;; *FUNCTION-NAMES*, *BINARY-FUNCTION-NAMES* and *LIMIT-FUNCTION-NAMES* are
;;; generated into SYMBOLS.LISP from TeXmacs' own classification
;;; (Unary-operator-textual-symbol, Binary-operator-symbol,
;;; N-ary-operator-symbol in progs/language/std-symbols.scm), so the lists are
;;; the reference's, not a hand copy: \sin and \exp upright with their scripts
;;; at the right, a div b and a mod b as binary operators, \lim, \max, \sup
;;; and friends with their limits above and below in display style.



(defun delimiter-named (name)
  "The engine delimiter the fence NAME names; an unknown name, <nobracket> and
\\. are the empty delimiter."
  (cond ((null name) (tex:null-delimiter))
        ((member name '("nobracket" ".") :test #'string=) (tex:null-delimiter))
        (t (let ((entry (assoc name *fences* :test #'string=)))
             (if entry
                 (destructuring-bind (name small-family small-code
                                      large-family large-code) entry
                   (declare (ignore name))
                   (tex:make-delimiter small-family small-code
                                       large-family large-code))
                 (tex:null-delimiter))))))

(defun character-math (character)
  "The (class family code) TeX gives CHARACTER in math mode."
  (let ((entry (assoc character *ascii-math*)))
    (cond (entry (rest entry))
          ;; 数字走独立的 family，字体的度量/字号在 CM-FONTS 里按正文数字
          ;; 高度标定，不跟数学小写字母共享 1.2 倍的 x-height 系数。
          ((digit-char-p character)
           (list :ord tex:*math-digit-family* (char-code character)))
          ((alpha-char-p character) (list :ord 1 (char-code character)))
          (t (list :ord 0 (char-code character))))))

(defun class-noad (class field)
  (ecase class
    (:ord (tex:ord-noad field))
    (:op (tex:op-noad field))
    (:bin (tex:bin-noad field))
    (:rel (tex:rel-noad field))
    (:open (tex:open-noad field))
    (:close (tex:close-noad field))
    (:punct (tex:punct-noad field))
    (:inner (tex:inner-noad field))))

(defun char-noad (class family code)
  (class-noad class (tex:make-math-char-field
                     (tex:make-mchar :family family :code code))))

;;; *SYMBOLS-BY-UNICODE* is defined further down (it needs the generated table);
;;; LETTER-NOAD reads it at call time, so only the special declaration is needed
;;; here to keep the compiler from taking it for an undefined lexical variable.
(declaim (special *symbols-by-unicode*))

(defun letter-noad (character)
  "A single letter as a math variable.

An ASCII letter is a cmmi slot whose code is the character code.  A non-ASCII
letter has no cmmi slot: the code of α is 945, FETCH finds no metric for it and
the glyph silently disappears.  Such a letter therefore goes through the same
tables SYMBOL-NOADS uses, by codepoint: the canonical symbol-table entry when
there is one (α is cmmi 11, the same glyph as \"alpha\"), otherwise the
borrowed-metric cmr entry INSTALL-UNICODE-GLYPHS put there."
  (if (< (char-code character) #x80)
      (char-noad :ord 1 (char-code character))
      (let ((canonical (gethash (char-code character) *symbols-by-unicode*)))
        (if canonical
            (destructuring-bind (name unicode class family code) canonical
              (declare (ignore name unicode))
              (char-noad class family code))
            (char-noad :ord 0 (char-code character))))))

(defun text-noads (string)
  "A run of ordinary characters, as noads: a single letter is a math variable
(cmmi, italic), a recognised function name is an upright operator, and a digit
or punctuation is the character plain.tex maps it to."
  (let ((noads '())
        (index 0)
        (length (length string)))
    (flet ((add (noad) (setf noads (nconc noads (list noad)))))
      (loop while (< index length)
            for character = (char string index)
            do (cond
                 ((alpha-char-p character)
                  (let ((end index))
                    (loop while (and (< end length)
                                     (alpha-char-p (char string end)))
                          do (incf end))
                    (let ((word (subseq string index end)))
                      (cond
                        ((member word *limit-function-names* :test #'string-equal)
                         (add (function-noad word t)))
                        ((member word *function-names* :test #'string-equal)
                         (add (function-noad word nil)))
                        ((> (length word) 1)
                         ;; Not a function name: TeX reads each letter as a
                         ;; variable of its own.
                         (loop for letter across word
                               do (add (letter-noad letter))))
                        (t
                         (add (letter-noad character))))
                      (setf index end))))
                 (t
                  (destructuring-bind (class family code)
                      (character-math character)
                    (add (char-noad class family code)))
                  (incf index)))))
    noads))

(defun function-noad (name limits)
  "\\sin and \\lim: an operator whose nucleus is upright roman text."
  (tex:op-noad (tex:make-sub-mlist-field (upright-mlist name))
               :subtype (if limits :limits :nolimits)))

(defun upright-mlist (string &key host-text)
  "STRING as upright characters, chained into an mlist.

字母用 cmr（family 0）；数字走数字 family，这样 \\text{2026} 里的数字
也不会被公式的 x-height 放大系数带大。"
  (let ((head nil) (tail nil))
    (loop for character across string
          for noad = (char-noad :ord
                                (if (digit-char-p character)
                                    tex:*math-digit-family*
                                    0)
                                (char-code character))
          do (when host-text (setf (tex:n-host-text noad) t))
             (if tail (setf (tex:n-link tail) noad) (setf head noad))
             (setf tail noad))
    head))

(defparameter *fallback-classes*
  ;; Names that only the Unicode fallback table has (nothing in *SYMBOLS*): the
  ;; generated table carries no *atom class*, and the class is what TeX's spacing
  ;; is computed from.  Without it this path typesets everything as :ord, so
  ;; `a≠b` came out with no space around the relation at all -- `leq` is fine
  ;; because it IS in the main table (cmsy 20, class :rel).  The classes below
  ;; are the ones plain TeX gives these names (\neq is a Rel).  Lower case; add
  ;; more here as other fallback relations turn up.
  '(("neq" . :rel)
    ;; AMS/LaTeX relations absent from the generated table; their glyph is the
    ;; Unicode/LM Math fallback, but TeX's spacing class is still Rel.
    ("mapsto" . :rel)
    ("longmapsto" . :rel)
    ("Longleftrightarrow" . :rel)
    ("lesssim" . :rel)
    ("gtrsim" . :rel))
  "Fallback-only name -> its atom class (TeX's classification).")

(defparameter *symbols-by-unicode*
  (let ((table (make-hash-table)))
    (loop for entry in (append *symbols* *extra-symbols*)
          do (setf (gethash (second entry) table) entry))
    table)
  "Unicode codepoint -> the symbol table entry that has it.  TeXmacs writes
several names for one glyph -- <to> for <rightarrow>, <le> for <leq>, both
listed in its alias tables with the codepoint only -- so this is what lets an
alias be typeset exactly like its canonical name, with real CM metrics, instead
of dropping into the borrowed-metric fallback.")

(defun table-entry (name table)
  "The entry for NAME in TABLE, case-insensitively: the tables are keyed the way
their sources write the names (<bbb-N>, <frak-A>), while Lisp upcases symbols."
  (or (assoc name table :test #'string=)
      (assoc name table :test #'string-equal)))

(defun composite-noads (name entry)
  "The noads for composite symbol NAME described by TABLE ENTRY.

  ENTRY is (NAME component...), where a component is a (class family code)
  char, (:kern width), or (:smash class family code).  A whole-symbol class in
  *COMPOSITE-SYMBOL-CLASSES* wraps the components in one class noad."
  (let* ((components
           (loop for component in (rest entry)
                 collect (cond
                           ((eq (first component) :kern)
                            (tex:new-kern (second component)))
                           ((eq (first component) :smash)
                            (let ((noad (char-noad (second component)
                                                   (third component)
                                                   (fourth component))))
                              (setf (tex:n-smash noad) t)
                              noad))
                           (t
                            (destructuring-bind (class family code) component
                              (char-noad class family code))))))
         (whole-class
           (cdr (assoc name *composite-symbol-classes* :test #'string=))))
    (if whole-class
        (list (class-noad
               whole-class
               (tex:make-sub-mlist-field (link-noads components))))
        components)))

(defun symbol-noads (name)
  "The noads for a TeXmacs symbol name."
  ;; An ASCII spelling of a relation the tables know under another name (`<=` is
  ;; <leq>): go through the canonical name, so that `(list a <= b)` and `(<= a b)`
  ;; typeset the same glyph.  See *ASCII-NAME-ALIASES*.
  (let ((alias (cdr (assoc name *ascii-name-aliases* :test #'string-equal))))
    (when alias
      (return-from symbol-noads (symbol-noads alias))))
  (cond
    ;; \<#4E2D\> is a character given by its codepoint.  The length check is
    ;; strictly greater than one: "#" alone passed the vacuous EVERY and then
    ;; signalled SUBSEQ-OUT-OF-BOUNDS from PARSE-INTEGER.
    ((and (> (length name) 1) (char= (char name 0) #\#)
          (every (lambda (c) (digit-char-p c 16)) (subseq name 1)))
     (list (char-noad :ord 0 (parse-integer name :start 1 :radix 16))))
    ((string= name "nobracket") nil)
    (t
     (let ((entry (or (gethash name *symbol-entries-by-name*)
                      (table-entry name *symbols*))))
       (cond
         ((and *math-mnsymbol-p*
               (gethash name *mnsymbol-composite-entries-by-name*))
          (composite-noads
           name (gethash name *mnsymbol-composite-entries-by-name*)))
         (entry
          (destructuring-bind (name unicode class family code) entry
            (declare (ignore name unicode))
            (list (char-noad class family code))))
         ((gethash name *composite-symbol-entries-by-name*)
          (composite-noads
           name (gethash name *composite-symbol-entries-by-name*)))
         ((member name *limit-function-names* :test #'string-equal)
          (list (function-noad name t)))
         ((or (member name *function-names* :test #'string-equal)
              (member name *binary-function-names* :test #'string-equal))
          (list (function-noad name nil)))
         (t
          (multiple-value-bind (unicode source font) (unicode-fallback name)
            (declare (ignore source))
            (let ((canonical (and unicode
                                  (gethash unicode *symbols-by-unicode*))))
              (cond
                ;; An alias of a glyph Computer Modern has: <to> is
                ;; <rightarrow>, and it should measure like it too.
                (canonical
                 (destructuring-bind (name unicode class family code) canonical
                   (declare (ignore name unicode))
                   (list (char-noad class family code))))
                ;; The generated table wanted a second font and it is not
                ;; there: .notdef boxes are worse than the name.
                ((and font (not (fallback-font-available-p)))
                 (list (text-noad name)))
                ;; Computer Modern has no glyph for it, but a text font has the
                ;; character: draw that, with the metrics UNICODE.LISP installed.
                ((and unicode (>= unicode #x80))
                 (list (char-noad (or (cdr (assoc name *fallback-classes*
                                                  :test #'string-equal))
                                      :ord)
                                  0 unicode)))
                ;; An ASCII character: TeXmacs' own <less> and <gtr> are this.
                (unicode
                 (text-noads (string (code-char unicode))))
                (t
                 ;; A character or a letter the tables have nothing to say
                 ;; about: TEXT-NOADS gives it the class plain.tex gives it
                 ;; (so < is a Rel) and sets a lone letter as a math variable.
                 (text-noads name)))))))))))

(defun big-operator-noads (name &optional operator-path)
  "TeXmacs <big|sum> and friends; the scripts go on the last of the glyphs.

OPERATOR-PATH, when given, is the operator cell path.  A multi-glyph operator
(\\iint) is wrapped in one ord so the cell box covers every glyph and the
scripts still attach to the last one."
  (let ((entry (or (and *math-mnsymbol-p*
                        (assoc name *mnsymbol-bigop-overrides* :test #'string=))
                   (assoc name *big-operators* :test #'string=))))
    (cond
      (entry
       (destructuring-bind (name class family code limits multiplicity) entry
         (declare (ignore name))
         (let ((noads
                 (loop for index from 1 to multiplicity
                       collect
                       (let ((field
                               (tex:make-math-char-field
                                (tex:make-mchar :family family :code code))))
                         (cond
                           ((and (= index multiplicity) (eq limits :limits))
                            (tex:op-noad field :subtype :limits))
                           ;; \int and friends are deliberately \nolimits in
                           ;; TeX: display style must NOT move the bounds above
                           ;; and below.  Leaving the subtype :normal let
                           ;; MLIST-TO-HLIST promote them to :limits, which made
                           ;; \int_0^1 45% taller than LaTeX.
                           ((and (= index multiplicity) (eq limits :nolimits))
                            (tex:op-noad field :subtype :nolimits))
                           (t (class-noad class field)))))))
           (when (> multiplicity 1)
             ;; amsmath's \iint = \int\!\!\!\int: the repeated integral
             ;; glyphs overlap, unlike two independent :op noads (Op-Op thin).
             (setf noads
                   (loop for noad in noads
                         for index from 0
                         when (plusp index)
                           collect (tex:new-kern -327678)
                         collect noad)))
           (cond
             ((null operator-path) noads)
             ((null (rest noads))
              (setf (tex:n-source (first noads)) operator-path)
              noads)
             (t
              (let ((container
                      (tex:ord-noad
                       (tex:make-sub-mlist-field (apply #'tex:nl noads)))))
                (setf (tex:n-source container) operator-path)
                (list container)))))))
      (t (symbol-noads name)))))

(defun text-noad (string &key host-text)
  "STRING as upright roman text in one noad (\\text and the unknown-symbol
fallback)."
  (let ((mlist (upright-mlist string :host-text host-text)))
    (if mlist
        (tex:ord-noad (tex:make-sub-mlist-field mlist))
        (tex:ord-noad (tex:make-empty-field)))))
