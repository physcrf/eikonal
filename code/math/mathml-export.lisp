;;;; mathml-export.lisp — 公式语义节点 -> Presentation MathML（P7）。
;;;;
;;;; 与 latex-export 同一层：节点是真相，MathML 是给浏览器/外部工具的单向投影。
;;;; 只输出片段（<math> 由调用方包），不读 MathML（导入是后续）。
(cl:in-package #:eikonal.math)

(defun xml-escape (string)
  (with-output-to-string (out)
    (loop for char across string
          do (case char
               (#\& (write-string "&amp;" out))
               (#\< (write-string "&lt;" out))
               (#\> (write-string "&gt;" out))
               (#\" (write-string "&quot;" out))
               (t (write-char char out))))))

(defun xml-tag (name content &rest attributes)
  (format nil "<~a~{ ~a=\"~a\"~}>~a</~a>"
          name attributes content name))

(defparameter +mathml-big-characters+
  '(("sum" . #x2211) ("prod" . #x220F) ("coprod" . #x2210)
    ("int" . #x222B) ("oint" . #x222E) ("iint" . #x222C)
    ("iiint" . #x222D) ("iiiint" . #x2A0C) ("oiint" . #x222F)
    ("idotsint" . #x222B)
    ("cap" . #x22C2) ("cup" . #x22C3) ("sqcup" . #x2A06)
    ("uplus" . #x2A04) ("vee" . #x22C1) ("wedge" . #x22C0)
    ("odot" . #x2A00) ("oplus" . #x2A01) ("otimes" . #x2A02))
  "大算符名 -> Unicode 码点。")

(defparameter +mathml-fence-pairs+
  '((:paren #x28 #x29) (:bracket #x5B #x5D) (:brace #x7B #x7D)
    (:angle #x27E8 #x27E9) (:bar #x7C #x7C) (:double-bar #x2016 #x2016)
    (:floor #x230A #x230B) (:ceil #x2308 #x2309) (:none #x200B #x200B))
  "fence kind -> (left-codepoint right-codepoint)。")

(defun mathml-delimiter-character (name)
  (let ((name (string-downcase (princ-to-string name))))
    (cond
      ((member name '("" "." "none") :test #'string=) "")
      ((cdr (assoc name '(("(" . 40) (")" . 41) ("[" . 91) ("]" . 93)
                           ("/" . 47) ("|" . 124) ("<" . 10216) (">" . 10217)
                           ("lbrace" . 123) ("rbrace" . 125)
                           ("langle" . 10216) ("rangle" . 10217)
                           ("lfloor" . 8970) ("rfloor" . 8971)
                           ("lceil" . 8968) ("rceil" . 8969)
                           ("vert" . 124) ("Vert" . 8214)
                           ("backslash" . 92)
                           ("uparrow" . 8593) ("downarrow" . 8595)
                           ("updownarrow" . 8597)
                           ("Uparrow" . 8657) ("Downarrow" . 8659)
                           ("Updownarrow" . 8661))
                         :test #'string-equal)))
      ((= 1 (length name)) (char-code (char name 0)))
      (t (char-code #\?)))))

(defun codepoint-string (codepoint)
  (if (and (integerp codepoint) (<= 0 codepoint) (< codepoint char-code-limit)
           (code-char codepoint))
      (string (code-char codepoint))
      "?"))

(defparameter +mathml-mathvariant+
  '((:blackboard . "double-struck")
    (:script . "script")
    (:fraktur . "fraktur")
    (:bold . "bold-italic")
    (:bold-upright . "bold")
    (:bold-script . "bold-script"))
  "字体样式 -> MathML mathvariant。")

(defun mathml-variable-content (name)
  "变量名 -> MathML <mi> 的内容（符号表里有 Unicode 码点就用码点）。"
  (let ((entry (assoc name *symbols* :test #'string=)))
    (if entry (codepoint-string (second entry)) name)))

;;; ---------------------------------------------------------------------------
;;; 节点 -> MathML
;;; ---------------------------------------------------------------------------

(defgeneric node->mathml (node)
  (:documentation "NODE 的 Presentation MathML 片段（不含 <math> 包裹）。")
  (:method ((node math-number))
    (xml-tag "mn" (xml-escape (princ-to-string (first (node-arguments node))))))
  (:method ((node math-variable))
    (let ((name (first (node-arguments node))))
      (multiple-value-bind (suffix style) (%styled-variable-parts name)
        (if style
            (xml-tag "mi"
                     (xml-escape (mathml-variable-content suffix))
                     "mathvariant"
                     (cdr (assoc style +mathml-mathvariant+)))
            (xml-tag "mi" (xml-escape (mathml-variable-content name)))))))
  (:method ((node math-text))
    (xml-tag "mtext" (xml-escape (first (node-arguments node)))))
  (:method ((node math-upright))
    (xml-tag "mtext" (xml-escape (first (node-arguments node)))))
  (:method ((node math-symbol))
    (xml-tag "mo" (xml-escape (first (node-arguments node)))))
  (:method ((node math-reference))
    (xml-tag "mtext" (xml-escape (format nil "(ref ~a)"
                                          (first (node-arguments node))))))
  (:method ((node math-empty))
    "<mspace width=\"0.5em\"/>")
  (:method ((node math-literal-delimiter))
    (xml-tag "mo" (xml-escape (first (node-arguments node)))))
  (:method ((node math-sequence))
    (xml-tag "mrow" (format nil "~{~a~}" (mapcar #'node->mathml
                                                (node-arguments node)))))
  (:method ((node math-row))
    (xml-tag "mtr"
             (format nil "~{~a~}"
                     (mapcar (lambda (cell)
                               (xml-tag "mtd" (node->mathml cell)))
                             (node-arguments node)))))
  (:method ((node math-application))
    (let* ((head (application-head-name node))
           (body (format nil "~{~a~}" (mapcar #'node->mathml
                                              (node-arguments node)))))
      (xml-tag "mrow" (concatenate 'string
                                   (xml-tag "mi" (xml-escape head))
                                   body))))
  (:method ((node math-infix))
    (let ((op (ecase (math-infix-operator node)
                (:plus "+") (:minus "−") (:times "×"))))
      (xml-tag "mrow"
               (format nil "~{~a~^~a~}"
                       (mapcar #'node->mathml (node-arguments node))
                       (xml-tag "mo" (xml-escape op))))))
  (:method ((node math-fraction))
    (xml-tag "mfrac"
             (format nil "~a~a"
                     (node->mathml (first (node-arguments node)))
                     (node->mathml (second (node-arguments node))))))
  (:method ((node math-division))
    (xml-tag "mfrac"
             (format nil "~a~a"
                     (node->mathml (first (node-arguments node)))
                     (node->mathml (second (node-arguments node))))))
  (:method ((node math-binomial))
    (xml-tag "mrow"
             (concatenate 'string
                          (xml-tag "mo" "(")
                          (xml-tag "mfrac" (format nil "~a~a"
                                                   (node->mathml (first (node-arguments node)))
                                                   (node->mathml (second (node-arguments node))))
                                   "linethickness" "0")
                          (xml-tag "mo" ")"))))
  (:method ((node math-sqrt))
    (let ((index (second (node-arguments node))))
      (if index
          (xml-tag "mroot" (format nil "~a~a"
                                   (node->mathml (first (node-arguments node)))
                                   (node->mathml index)))
          (xml-tag "msqrt" (node->mathml (first (node-arguments node)))))))
  (:method ((node math-superscript))
    (xml-tag "msup" (format nil "~a~a"
                            (node->mathml (first (node-arguments node)))
                            (node->mathml (second (node-arguments node))))))
  (:method ((node math-subscript))
    (xml-tag "msub" (format nil "~a~a"
                            (node->mathml (first (node-arguments node)))
                            (node->mathml (second (node-arguments node))))))
  (:method ((node math-left-superscript))
    (xml-tag "mmultiscripts"
             (format nil "~a<mprescripts/>~a~a"
                     (node->mathml (second (node-arguments node)))
                     "<none/>"
                     (node->mathml (first (node-arguments node))))))
  (:method ((node math-left-subscript))
    (xml-tag "mmultiscripts"
             (format nil "~a<mprescripts/>~a~a"
                     (node->mathml (second (node-arguments node)))
                     (node->mathml (first (node-arguments node)))
                     "<none/>")))
  (:method ((node math-left-scripts))
    (xml-tag "mmultiscripts"
             (format nil "~a<mprescripts/>~a~a"
                     (node->mathml (third (node-arguments node)))
                     (node->mathml (first (node-arguments node)))
                     (node->mathml (second (node-arguments node))))))
  (:method ((node math-left-prime))
    (xml-tag "msup" (format nil "~a~a"
                            (node->mathml (first (node-arguments node)))
                            (xml-tag "mo" "′"))))
  (:method ((node math-right-prime))
    (xml-tag "msup" (format nil "~a~a"
                            (node->mathml (first (node-arguments node)))
                            (xml-tag "mo" "′"))))
  (:method ((node math-big))
    (let* ((arguments (node-arguments node))
           (name (string-downcase (princ-to-string (first arguments))))
           (char (codepoint-string
                  (or (cdr (assoc name +mathml-big-characters+ :test #'string=))
                      #x2211)))
           (op (xml-tag "mo" (xml-escape char)))
           (sub (second arguments))
           (sup (third arguments))
           (limits (let ((entry (assoc name *big-operators* :test #'string=)))
                     (and entry (member :limits (cddddr entry))))))
      (cond
        ((and sub sup)
         (xml-tag (if limits "munderover" "msubsup")
                  (format nil "~a~a~a" op (node->mathml sub) (node->mathml sup))))
        (sub (xml-tag (if limits "munder" "msub")
                      (format nil "~a~a" op (node->mathml sub))))
        (sup (xml-tag (if limits "mover" "msup")
                      (format nil "~a~a" op (node->mathml sup))))
        (t op))))
  (:method ((node math-named-operator))
    (let* ((arguments (node-arguments node))
           (name (first arguments))
           (body (format nil "~{~a~}" (mapcar #'node->mathml (rest arguments)))))
      (xml-tag "mrow" (concatenate 'string
                                   (xml-tag "mo" (xml-escape name))
                                   body))))
  (:method ((node math-limits-operator))
    (let* ((arguments (node-arguments node))
           (name (first arguments))
           (lower (second arguments))
           (upper (third arguments))
           (body (format nil "~{~a~}" (mapcar #'node->mathml (cdddr arguments))))
           (op (xml-tag "mo" (xml-escape name))))
      (xml-tag "mrow"
               (concatenate
                'string
                (cond
                  ((and lower upper)
                   (xml-tag "munderover" (format nil "~a~a~a" op
                                                 (node->mathml lower)
                                                 (node->mathml upper))))
                  (lower (xml-tag "munder" (format nil "~a~a" op
                                                   (node->mathml lower))))
                  (upper (xml-tag "mover" (format nil "~a~a" op
                                                  (node->mathml upper))))
                  (t op))
                body))))
  (:method ((node math-accent))
    (let* ((kind (string-downcase (princ-to-string (first (node-arguments node)))))
           (char (cdr (assoc kind '(("hat" . "ˆ") ("check" . "ˇ") ("breve" . "˘")
                                    ("acute" . "´") ("grave" . "`") ("tilde" . "˜")
                                    ("bar" . "¯") ("dot" . "˙") ("ddot" . "¨")
                                    ("vec" . "→"))
                                 :test #'string=))))
      (xml-tag "mover" (format nil "~a~a"
                               (node->mathml (second (node-arguments node)))
                               (xml-tag "mo" (xml-escape (or char "ˆ"))))
               "accent" "true")))
  (:method ((node math-wide))
    (let* ((kind (string-downcase (princ-to-string (first (node-arguments node)))))
           (content (node->mathml (second (node-arguments node)))))
      (cond
        ((member kind '("bar") :test #'string=)
         (xml-tag "mover" (format nil "~a~a" content (xml-tag "mo" "¯"))
                  "accent" "true"))
        ((member kind '("underbar") :test #'string=)
         (xml-tag "munder" (format nil "~a~a" content (xml-tag "mo" "_"))
                  "accentunder" "true"))
        ((member kind '("brace") :test #'string=)
         (xml-tag "mover" (format nil "~a~a" content (xml-tag "mo" "⏞"))))
        ((member kind '("underbrace") :test #'string=)
         (xml-tag "munder" (format nil "~a~a" content (xml-tag "mo" "⏟"))))
        ((member kind '("rightarrow" "to") :test #'string=)
         (xml-tag "mover" (format nil "~a~a" content (xml-tag "mo" "→"))))
        ((member kind '("leftarrow") :test #'string=)
         (xml-tag "mover" (format nil "~a~a" content (xml-tag "mo" "←"))))
        (t (xml-tag "mover" (format nil "~a~a" content (xml-tag "mo" "ˆ")))))))
  (:method ((node math-fence))
    (let* ((kind (first (node-arguments node)))
           (pair (assoc (intern (string-upcase kind) :keyword)
                        +mathml-fence-pairs+)))
      (xml-tag "mrow"
               (format nil "~a~a~a"
                       (xml-tag "mo" (xml-escape (codepoint-string
                                                  (or (second pair) #x28))))
                       (node->mathml (second (node-arguments node)))
                       (xml-tag "mo" (xml-escape (codepoint-string
                                                  (or (third pair) #x29))))))))
  (:method ((node math-delimiter))
    (let ((arguments (node-arguments node)))
      (xml-tag "mrow"
               (format nil "~a~a~a"
                       (xml-tag "mo" (xml-escape
                                      (codepoint-string (mathml-delimiter-character
                                                         (first arguments)))))
                       (node->mathml (second arguments))
                       (xml-tag "mo" (xml-escape
                                      (codepoint-string (mathml-delimiter-character
                                                         (third arguments)))))))))
  (:method ((node math-left-delimiter))
    (let ((arguments (node-arguments node)))
      (xml-tag "mrow"
               (format nil "~a~@[~a~]"
                       (xml-tag "mo" (xml-escape
                                      (codepoint-string (mathml-delimiter-character
                                                         (first arguments)))))
                       (and (second arguments) (node->mathml (second arguments)))))))
  (:method ((node math-right-delimiter))
    (let ((arguments (node-arguments node)))
      (xml-tag "mrow"
               (format nil "~@[~a~]~a"
                       (and (second arguments) (node->mathml (second arguments)))
                       (xml-tag "mo" (xml-escape
                                      (codepoint-string (mathml-delimiter-character
                                                         (first arguments)))))))))
  (:method ((node math-mid))
    (xml-tag "mo" (xml-escape
                   (codepoint-string (mathml-delimiter-character
                                      (first (node-arguments node)))))))
  (:method ((node math-spacing))
    (ecase (first (node-arguments node))
      (:thin "<mspace width=\"0.1667em\"/>")
      (:medium "<mspace width=\"0.2222em\"/>")
      (:thick "<mspace width=\"0.2778em\"/>")
      (:space "<mspace width=\"0.3333em\"/>")
      (:negative-thin "<mspace width=\"-0.1667em\"/>")
      (:quad "<mspace width=\"1em\"/>")
      (:qquad "<mspace width=\"2em\"/>")))
  (:method ((node math-style))
    (let* ((kind (string-downcase (princ-to-string (first (node-arguments node)))))
           (attribute (cdr (assoc kind '(("display" . "displaystyle")
                                         ("text" . "displaystyle")
                                         ("inline" . "displaystyle")
                                         ("script" . "scriptlevel")
                                         ("scriptscript" . "scriptlevel"))
                                    :test #'string=))))
      (xml-tag "mstyle" (node->mathml (second (node-arguments node)))
               (or attribute "displaystyle")
               (if (member kind '("script" "scriptscript") :test #'string=)
                   (if (string= kind "script") "1" "2")
                   "true"))))
  (:method ((node math-color))
    (xml-tag "mstyle" (node->mathml (second (node-arguments node)))
             "mathcolor"
             (xml-escape (string-downcase
                          (princ-to-string (first (node-arguments node)))))))
  (:method ((node math-with))
    (let ((content (second (node-arguments node)))
          (attributes (first (node-arguments node))))
      (dolist (pair (loop for (key value) on attributes by #'cddr
                          collect (cons key value)))
        (setf content
              (case (car pair)
                (:color (make-instance 'math-color
                                       :arguments (list (cdr pair) content)))
                (:style (make-instance 'math-style
                                       :arguments (list (cdr pair) content)))
                (t (error "~s 不是公式属性。" (car pair))))))
      (node->mathml content)))
  (:method ((node math-matrix))
    (xml-tag "mtable"
             (format nil "~{~a~}"
                     (mapcar (lambda (row)
                               (xml-tag "mtr"
                                        (format nil "~{~a~}"
                                                (mapcar (lambda (cell)
                                                          (xml-tag "mtd"
                                                                   (node->mathml cell)))
                                                        (node-arguments row)))))
                             (node-arguments node)))))
  (:method ((node math-array))
    (let* ((arguments (node-arguments node))
           (alignments (first arguments))
           (columns (format nil "~{~a~^ ~}"
                            (mapcar (lambda (alignment)
                                      (ecase alignment
                                        (:left "left") (:center "center") (:right "right")))
                                    alignments))))
      (xml-tag "mtable"
               (format nil "~{~a~}"
                       (mapcar (lambda (row)
                                 (xml-tag "mtr"
                                          (format nil "~{~a~}"
                                                  (mapcar (lambda (cell)
                                                            (xml-tag "mtd"
                                                                     (node->mathml cell)))
                                                          (node-arguments row)))))
                               (rest arguments)))
               "columnalign" columns)))
  (:method ((node math-neg))
    (xml-tag "mrow"
             (format nil "~a~a" (xml-tag "mo" "−")
                     (node->mathml (first (node-arguments node))))))
  (:method ((node math-not))
    (xml-tag "menclose" (node->mathml (first (node-arguments node)))
             "notation" "updiagonalstrike"))
  (:method ((node math-boxed))
    (xml-tag "menclose" (node->mathml (first (node-arguments node)))
             "notation" "box"))
  (:method ((node math-hphantom))
    (xml-tag "mphantom" (node->mathml (first (node-arguments node)))))
  (:method ((node math-vphantom))
    (xml-tag "mphantom" (node->mathml (first (node-arguments node)))))
  (:method ((node math-smash))
    (xml-tag "mpadded" (node->mathml (first (node-arguments node)))
             "height" "0" "depth" "0"))
  (:method ((node math-cancel))
    (xml-tag "menclose" (node->mathml (first (node-arguments node)))
             "notation" "updiagonalstrike"))
  (:method ((node math-overline))
    (xml-tag "mover" (format nil "~a~a"
                             (node->mathml (first (node-arguments node)))
                             (xml-tag "mo" "¯"))
             "accent" "true"))
  (:method ((node math-underline))
    (xml-tag "munder" (format nil "~a~a"
                              (node->mathml (first (node-arguments node)))
                              (xml-tag "mo" "_"))
             "accentunder" "true"))
  (:method ((node math-overbrace))
    (xml-tag "mover" (format nil "~a~a"
                             (node->mathml (first (node-arguments node)))
                             (xml-tag "mo" "⏞"))))
  (:method ((node math-underbrace))
    (xml-tag "munder" (format nil "~a~a"
                              (node->mathml (first (node-arguments node)))
                              (xml-tag "mo" "⏟"))))
  (:method ((node math-factorial))
    (xml-tag "mrow"
             (format nil "~a~a"
                     (node->mathml (first (node-arguments node)))
                     (xml-tag "mo" "!"))))
  (:method ((node math-above))
    (xml-tag "mover" (format nil "~a~a"
                             (node->mathml (second (node-arguments node)))
                             (node->mathml (first (node-arguments node))))))
  (:method ((node math-below))
    (xml-tag "munder" (format nil "~a~a"
                              (node->mathml (second (node-arguments node)))
                              (node->mathml (first (node-arguments node)))))))

(defun formula->mathml (formula)
  "公式对象 FORMULA 的 Presentation MathML 片段。"
  (node->mathml (formula-node formula)))
