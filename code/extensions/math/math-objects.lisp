;;;; math-objects.lisp — 公式是 Lisp 对象
;;;;
;;;; A formula in this editor *is* a Lisp expression.  Nothing here reads markup:
;;;; MAKE-MATH-FORMULA takes Lisp data, compiles it to noads and typesets it
;;;; into a FORMULA object, which the buffer then holds like any other item -- a
;;;; character, an image, a formula, all the same kind of thing.
;;;;
;;;;   (make-math-formula '(= x (frac (- b) (* 2 a))))
;;;;   (math (= x (frac (- b) (* 2 a))))          ; the same, as sugar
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
;;;;                                                    relations (ASCII
;;;;                                                    spellings work too)
;;;;   (^ a b) (sup a b) (_ a b) (sub a b)              scripts
;;;;   (sqrt x) (sqrt x n) (binom a b) (over x) (under x)
;;;;   (accent NAME x) (delim LEFT x RIGHT)             fences and accents
;;;;               accents: hat check breve acute grave tilde bar dot ddot vec
;;;;   (big NAME lower upper)                           big operator with limits
;;;;   (matrix (row a b) (row c d))                     each cell its own mlist
;;;;   (sin x) (lim x)                                  a function and its argument
;;;;   (list a b) or a bare list of the same forms      a sequence
;;;;
;;;; TeXmacs is the reference for *how* to typeset -- the CM fonts, TeX's boxes,
;;;; the spacing classes -- not for what a document is made of.  The symbol
;;;; tables in TEXMACS-SYMBOLS.LISP are data (name -> font and code), and the
;;;; helpers this file borrows from TEXMACS.LISP build single noads from a
;;;; character or a name; the markup reader that lives there is one importer
;;;; among however many there will be and is not on this path.

(in-package #:eikonal.math)

;;; ---------------------------------------------------------------------------
;;; Lisp expression -> noads
;;; ---------------------------------------------------------------------------

(defun link-noads (noads)
  "NOADS (a fresh Common Lisp list) as a node-linked mlist: the head node."
  (when noads
    (apply #'tex:nl noads)))

(defun noad-field (expression)
  "EXPRESSION as a field (a sub-mlist)."
  (tex:make-sub-mlist-field (link-noads (math-noads expression))))

(defun math-noads (expression)
  "The noads for EXPRESSION, as a fresh Common Lisp list.  They are linked once,
by the caller: NL clears the links of the nodes it is given, so a chain must
never be linked twice."
  (cond
    ((null expression)
     ;; A missing argument is NIL, and NIL *is* a symbol, so without this it walks
     ;; into NAME-NOADS and is typeset as the upright word "nil": (frac x),
     ;; (^ a), (sqrt), (over) would quietly draw something that looks deliberate.
     (error "A formula argument is missing (NIL)."))
    ((numberp expression) (number-noads expression))
    ((stringp expression) (text-noads expression))
    ((symbolp expression) (name-noads expression))
    ((consp expression)
     (if (eq (first expression) 'list)
         (loop for sub in (rest expression) append (math-noads sub))
         (form-noads expression)))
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
symbols: (math x) reaches this function as the symbol X and nothing can tell it
from (math X).  So:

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

(defun operator-noads (names arguments)
  "ARGUMENTS with NAMES between them (a list of symbol names: (* a b) is one
operator).  Each name gets the atom class plain.tex gives it, from the tables,
which is what decides the spacing around it.

NAMES is walked by index: a LOOP FOR ... IN clause next to a FOR ... ON one
stops the whole loop when the shorter list runs out, which silently dropped the
last argument of every two-argument form."
  (let ((noads nil)
        (count (length names)))
    (loop for (argument . more) on arguments
          for index from 0
          do (setf noads (append noads (math-noads argument)))
             (when (and more (< index count))
               (setf noads (append noads (name-noads (nth index names))))))
    noads))

(defun attach-script (kind noads expression)
  "Attach EXPRESSION to the last of NOADS, which is what the engine's own list
builder does with a script."
  (unless noads
    (setf noads (list (tex:ord-noad (tex:make-empty-field)))))
  (let ((field (noad-field expression))
        (tail (car (last noads))))
    (ecase kind
      (:superscript (setf (tex:n-supscr tail) field))
      (:subscript (setf (tex:n-subscr tail) field))))
  noads)

(defun script-noads (kind base expression)
  "Attach EXPRESSION to the last noad BASE produced."
  (attach-script kind (math-noads base) expression))

(defun limit-noads (name arguments)
  "(lim (to x 0) BODY...): the operator NAME with its first argument as the
limit and the rest as the body.  The operator has LIMITS, so in display style
the limit is set below it, exactly as \lim_{x\to0} is."
  (let ((noads (list (function-noad name t))))
    (when arguments
      (setf noads (attach-script :subscript noads (first arguments))))
    (append noads (loop for argument in (rest arguments)
                        append (math-noads argument)))))

(defun binary-function-noads (name arguments)
  "a div b, a mod b: an upright name between its two arguments, as a Bin, which
is the class TeXmacs gives these (spacing none default)."
  (if (null arguments)
      ;; (mod) with nothing to divide is just the name.
      (list (function-noad name nil))
      (let ((noads nil))
        (loop for (argument . more) on arguments
              do (setf noads (append noads (math-noads argument)))
                 (when more
                   ;; A fresh operator node for every gap.  TEX:NL re-links the
                   ;; nodes it is given, so appending one shared node twice wiped
                   ;; the link to the argument between the two occurrences and
                   ;; (mod a b c) came out as A O C - b was dropped.
                   (setf noads (append noads
                                       (list (class-noad
                                              :bin (tex:make-sub-mlist-field
                                                    (upright-mlist name))))))))
        noads)))

(defun nucleus-field (expression)
  "EXPRESSION as a nucleus field.  A single character stays a math-char field,
which is what accents need to compute their skew (tex.web make_math_accent);
anything else becomes a sub-mlist."
  (let ((noads (math-noads expression)))
    (if (and (= (length noads) 1)
             (tex:field-math-char-p (tex:n-nucleus (first noads))))
        (tex:n-nucleus (first noads))
        (tex:make-sub-mlist-field (link-noads noads)))))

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

(defun form-noads (form)
  "The noads for a compound Lisp form.  The head is looked up by *name*, so a
formula reads the same whichever package it is written in."
  (let ((head (string-downcase (symbol-name (first form))))
        (arguments (rest form)))
    (flet ((argument (n) (math-noads (nth n arguments)))
           (arg-field (n) (noad-field (nth n arguments)))
           (infix (name)
             (operator-noads (loop repeat (1- (length arguments)) collect name)
                             arguments)))
      (cond
        ((string= head "+") (infix '+))
        ((string= head "*") (infix '*))
        ((string= head "-")
         (if (= (length arguments) 1)
             (append (list (char-noad :ord 2 0)) (argument 0))  ; unary minus
             (infix '-)))
        ((string= head "=") (infix '=))
        ((string= head "<") (infix '<))
        ((string= head ">") (infix '>))
        ((string= head "<=") (infix 'leq))
        ((string= head ">=") (infix 'geq))
        ((string= head "neq") (infix 'neq))
        ((string= head "in") (infix 'in))
        ((or (string= head "frac") (string= head "/"))
         (list (tex:make-fraction-noad nil (arg-field 0) (arg-field 1))))
        ((string= head "binom")
         (list (tex:make-fraction-noad 0 (arg-field 0) (arg-field 1)
                                       (tex:make-delimiter 0 40 3 0)
                                       (tex:make-delimiter 0 41 3 1))))
        ((string= head "sqrt")
         (let ((noad (tex:make-radical-noad
                      (nucleus-field (first arguments))
                      (tex:make-delimiter 2 112 3 112))))
           (when (cdr arguments)
             (setf (tex:n-supscr noad) (arg-field 1)))
           (list noad)))
        ((or (string= head "^") (string= head "sup"))
         (script-noads :superscript (first arguments) (second arguments)))
        ((or (string= head "_") (string= head "sub"))
         (script-noads :subscript (first arguments) (second arguments)))
        ((string= head "over")
         (list (tex:make-over-noad (nucleus-field (first arguments)))))
        ((string= head "under")
         (list (tex:make-under-noad (nucleus-field (first arguments)))))
        ((string= head "accent")
         ;; A math accent: the glyph sits above the nucleus, and the engine
         ;; computes its skew from the nucleus (which is why NUCLEUS-FIELD keeps
         ;; a single character a math_char).  The codes are plain.tex's
         ;; \mathaccent"70XX ones -- the engine's own accent test uses the same
         ;; hat/dot/tilde codes (94/95/126).
         (let* ((requested (string-downcase (princ-to-string (first arguments))))
                (code (cdr (assoc requested *accent-chars* :test #'string=))))
           (unless code
             (error "~s is not an accent I know (~{~a~^, ~})."
                    (first arguments) (mapcar #'car *accent-chars*)))
           ;; The nucleus is not optional.  Without one (SECOND ARGUMENTS) is NIL,
           ;; and NIL *is* a symbol, so MATH-NOADS would walk it into the upright
           ;; text "NIL" -- (accent hat) would quietly draw a hat over the word.
           (unless (second arguments)
             (error "~s has no nucleus: write (accent ~a x)."
                    form (first arguments)))
           (list (tex:make-accent-noad (tex:make-mchar :family 0 :code code)
                                       (nucleus-field (second arguments))))))
        ((string= head "delim")
         (append (list (tex:left-noad (fence (first arguments))))
                 (argument 1)
                 (list (tex:right-noad (fence (third arguments))))))
        ((string= head "big") (big-noads arguments))
        ((string= head "matrix")
         (list (tex:make-matrix-noad
                (loop for row in arguments
                      ;; The form comes from whatever package the caller writes
                      ;; it in, so compare the head by name, the way FORM-NOADS
                      ;; looks its own head up - (eq (first row) 'row) is false
                      ;; for a ROW from another package.
                      do (unless (and (consp row)
                                      (symbolp (first row))
                                      (string-equal (symbol-name (first row)) "row"))
                           (error "~s is not a row: a matrix is (matrix (row ...) ...)."
                                  row))
                      collect (loop for cell in (rest row)
                                    collect (link-noads (math-noads cell)))))))
        ((string= head "row")
         (loop for argument in arguments append (math-noads argument)))
        ;; A name the symbol tables know, used as a form: (subset A (cup B C))
        ;; is A subset-of B union C.  With arguments it goes between them (or in
        ;; front of the single one), without any it is just the symbol.
        ((known-symbol-p head)
         (let ((name (intern (string-upcase head) :eikonal.math)))
           (case (length arguments)
             (0 (name-noads name))
             (1 (append (name-noads name) (argument 0)))
             ;; N-ary use needs the operator once per gap: OPERATOR-NOADS walks
             ;; NAMES by index, so passing a one-element list put the symbol
             ;; between the first two arguments only and (cup a b c) came out
             ;; as a union b c.
             (t (operator-noads (loop repeat (1- (length arguments))
                                      collect name)
                                arguments)))))
        ((member head *limit-function-names* :test #'string-equal)
         (limit-noads head arguments))
        ((member head *binary-function-names* :test #'string-equal)
         (binary-function-noads head arguments))
        ((member head *function-names* :test #'string-equal)
         (append (list (function-noad head nil))
                 (loop for argument in arguments append (math-noads argument))))
        (t (error "~s is not a formula form." form))))))

(defun known-symbol-p (name)
  "Whether NAME is a symbol the tables know (so that (subset a b) can be a
formula form rather than a function call).  A name only the alias table has
counts too: (to x 0) is x \\to 0, and TO is how TeXmacs spells \\rightarrow.
So does an ASCII spelling of a relation the tables keep under another name
(<LEQ> is `<=` on the keyboard), which is what makes `(!= a b)` a form."
  (and (not (member name '("list" "row") :test #'string=))
       (or (table-entry name *symbols*)
           (table-entry name *composite-symbols*)
           (nth-value 0 (unicode-fallback name))
           (assoc name *ascii-name-aliases* :test #'string-equal))))

(defun fence (name)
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

(defun big-noads (arguments)
  "(big NAME lower upper BODY...): a big operator (a name from the big-operator
table) with its limits on it and the body after it, the way the importer attaches
<rsub>/<rsup> to the operator."
  ;; (big) with no name would fall through to the plain-name path and be typeset
  ;; as the word "nil" instead of pointing at the missing name.
  (unless (and arguments (symbolp (first arguments)))
    (error "(big NAME lower upper BODY...) needs a big-operator NAME, got ~s."
           arguments))
  (destructuring-bind (name &optional lower upper &rest body) arguments
    (let ((noads (big-operator-noads (string-downcase (symbol-name name)))))
      (when (or lower upper)
        (let ((tail (car (last noads))))
          (when lower (setf (tex:n-subscr tail) (noad-field lower)))
          (when upper (setf (tex:n-supscr tail) (noad-field upper)))))
      (append noads (loop for expression in body append (math-noads expression))))))

;;; ---------------------------------------------------------------------------
;;; Typesetting, and the formula object
;;; ---------------------------------------------------------------------------

(defun math-formula-box (expression)
  "EXPRESSION (Lisp data) typeset into a TeX box."
  (let* ((env (tex:make-env :style tex:display-style :fonts (cm-fonts)))
         (mlist (link-noads (math-noads expression))))
    (tex:mlist-to-box mlist (tex:env-math-style env) (tex:env-math-fonts env))))

(defun make-math-formula (expression &key scale ink)
  "The formula object for EXPRESSION, a Lisp expression (see the top of this
file).  The object holds the typeset box and, like every inline object, reaches
the screen as a CLIM presentation.  INK is the colour to draw it in, which is a
property of the object here rather than a wrapper around it.  Without SCALE the
formula is drawn at the text size of the stream it lands on, so it follows the
editor's font size."
  (make-formula-from-box (math-formula-box expression) :scale scale
                                                       :source expression
                                                       :ink ink))

(defmacro math (expression)
  "Sugar for MAKE-MATH-FORMULA: (math (= x (frac (- b) (* 2 a))))."
  `(make-math-formula ',expression))

;;; ---------------------------------------------------------------------------
;;; A document is objects too
;;; ---------------------------------------------------------------------------

(defmethod clim-base:insert-document-object (buffer cursor (object formula))
  "A formula is one item: the editing commands move over it as a unit, the way
they move over a character."
  (base:insert-nodes-at-cursor
   buffer cursor (list (eikonal.document:make-inline-object object)))
  :object)

;;; ---------------------------------------------------------------------------
;;; A formula in an .eik file: MAKE-LOAD-FORM
;;; ---------------------------------------------------------------------------
;;;
;;; MAKE-LOAD-FORM is the standard answer to "how is this object built back from
;;; something written down" -- compile-file asks the same question, so a formula
;;; that goes into an .eik file goes into a compiled file the same way.
;;;
;;; What is written down is the **expression** it was made from, not the typeset
;;; box: the box is what this machine's fonts produced, the expression is the
;;; formula.  Reading one back typesets it again, so a formula in a file stays a
;;; formula on any machine and at any text size.  The scale and the ink are
;;; carried along when they were given; an ink writes itself (CLIM has its own
;;; MAKE-LOAD-FORM for colours, which keeps a named colour's name).

(defmethod make-load-form ((object formula) &optional environment)
  (declare (ignore environment))
  `(make-math-formula ',(formula-expression object)
                      :scale ,(formula-scale object)
                      :ink ,(base:document-value-form (formula-ink object))))


;;; 这个系统直接加载时也把自己的清单登记上；EIKONAL.EXTENSIONS 里那份声明让它
;;; **还没加载**时也能被 LIST-EXTENSIONS 枚举到。两处名字相同，加载时后者覆盖前者，
;;; 加载器会在加载完再按名字取一次，把 LOADED-P 记到新对象上。
(clim-base:define-command (com-edit-formula-expression
                                :name "Edit a formula's Lisp expression"
                                :command-table eikonal.editor.base::global-table)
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
          (clim-base:refresh-current-pane eikonal.clim:*application-frame*)
          (eikonal.esclados.minibuffer:display-message "公式已重新排版：~s" form))
      (error (condition)
        (eikonal.esclados.minibuffer:display-message "公式没改：~a" condition)))))

(defun formula-at-point (&optional (buffer (clim-base:current-buffer)))
  "The formula item at BUFFER's point, or NIL."
  (let ((item (and buffer (clim-base:item-at-point buffer))))
    (and (typep item 'formula) item)))

(clim-base:define-command (com-edit-formula-at-point
                            :name "Edit the formula at point"
                            :command-table eikonal.editor.base::global-table) ()
  "改光标处公式的 Lisp 表达式；不需要 presentation 选择。"
  (let ((object (formula-at-point)))
    (if (null object)
        (eikonal.esclados.minibuffer:display-message "光标处没有公式。")
        (let* ((default (format nil "~s" (formula-expression object)))
               (text (eikonal.clim:accept 'string :prompt "Lisp expression"
                                          :default default))
               (form (let ((*read-eval* nil)
                           (*package* (find-package '#:cl-user)))
                       (read-from-string text))))
          (handler-case
              (progn
                (retypeset-formula object form)
                (clim-base:refresh-current-pane eikonal.clim:*application-frame*)
                (eikonal.esclados.minibuffer:display-message "公式已重新排版：~s" form))
            (error (condition)
              (eikonal.esclados.minibuffer:display-message "公式没改：~a" condition)))))))

(eikonal.esclados.command-table-manipulation:set-key
 'com-edit-formula-at-point 'eikonal.editor.base::global-table
 '((#\c :control) (#\m :control)))

(base:define-extension "math"
    :description "TeX 数学排版：公式对象与行内公式视图"
    :systems ("eikonal.math"))

;;; Markdown `$...$`: the content is a Lisp math expression (the math object's
;;; native form), not TeX.  TeX parsing is a separate job; expressions that do
;;; not read as one complete Lisp form stay text.
(defun markdown-math-object (expression)
  (let ((*read-eval* nil)
        (*package* (find-package '#:cl-user)))
    (handler-case
        (multiple-value-bind (form position)
            (read-from-string expression)
          (when (= position (length expression))
            (make-math-formula form)))
      (error () nil))))

(let ((package (find-package "EIKONAL.CHAT")))
  (when package
    (let ((symbol (find-symbol "*MARKDOWN-MATH-RESOLVER*" package)))
      (when symbol
        (setf (symbol-value symbol) #'markdown-math-object)))))
