;;;; mathml-import.lisp — Presentation MathML -> 公式语义节点（P7）。
;;;;
;;;; 自带一个最小的 XML reader（元素/属性/文本/实体），只服务 MathML 子集；
;;;; 不引入 XML 库。遇到不认识的元素**报错**，不静默丢内容。
(cl:in-package #:eikonal.math)

;;; ---------------------------------------------------------------------------
;;; 最小 XML reader
;;; ---------------------------------------------------------------------------

(defstruct (xml-element (:constructor make-xml-element (name &optional attributes children)))
  (name "" :type string :read-only t)
  (attributes '() :read-only t)
  (children '()))

(defun xml-whitespace-p (char)
  (member char '(#\Space #\Tab #\Newline #\Return)))

(defun xml-skip-whitespace (string position)
  (loop while (and (< position (length string))
                   (xml-whitespace-p (char string position)))
        do (incf position))
  position)

(defun xml-decode-entities (text)
  (with-output-to-string (out)
    (loop with position = 0
          while (< position (length text))
          do (let ((char (char text position)))
               (if (char= char #\&)
                   (let ((semicolon (position #\; text :start position)))
                     (if semicolon
                         (let ((entity (subseq text (1+ position) semicolon)))
                           (cond
                             ((string= entity "amp") (write-char #\& out))
                             ((string= entity "lt") (write-char #\< out))
                             ((string= entity "gt") (write-char #\> out))
                             ((string= entity "quot") (write-char #\" out))
                             ((string= entity "apos") (write-char #\' out))
                             ((and (> (length entity) 1) (char= (char entity 0) #\#))
                              (let* ((hex (char= (char entity 1) #\x))
                                     (digits (subseq entity (if hex 2 1)))
                                     (code (parse-integer digits :radix (if hex 16 10)))
                                     (decoded (and (code-char code) (string (code-char code)))))
                                (write-string (or decoded "?") out)))
                             (t (write-char #\& out) (write-string entity out)
                                (write-char #\; out)))
                           (setf position (1+ semicolon)))
                         (progn (write-char #\& out) (incf position))))
                   (progn (write-char char out) (incf position)))))))

(defun xml-parse (string)
  "把 XML 片段读成 XML-ELEMENT 列表。只处理元素/属性/文本/实体与注释。"
  (let ((position 0)
        (stack (list (make-xml-element "#root")))
        (length (length string)))
    (labels ((top () (first stack))
             (add-child (child)
               (push child (xml-element-children (top))))
             (skip-to (marker)
               (let ((found (search marker string :start2 position)))
                 (unless found (error "XML 里缺少 ~a" marker))
                 (setf position (+ found (length marker)))))
             (read-name ()
               (let ((start position))
                 (loop while (and (< position length)
                                  (let ((char (char string position)))
                                    (not (member char '(#\Space #\Tab #\Newline
                                                        #\Return #\> #\/ #\=)))))
                       do (incf position))
                 (subseq string start position)))
             (read-attribute-value ()
               (unless (and (< position length) (member (char string position)
                                                        '(#\" #\')))
                 (error "XML 属性缺少引号（位置 ~d）" position))
               (let ((quote (char string position)))
                 (incf position)
                 (let ((start position))
                   (loop until (and (< position length)
                                    (char= (char string position) quote))
                         do (incf position))
                   (unless (< position length)
                     (error "XML 属性引号没有闭合"))
                   (let ((value (subseq string start position)))
                     (incf position)
                     value)))))
      (loop
        (when (>= position length) (return))
        (let ((char (char string position)))
          (cond
            ((and (char= char #\<)
                  (search "<!--" string :start2 position :end2 (min length (+ position 4))))
             (skip-to "-->"))
            ((and (char= char #\<)
                  (search "<?" string :start2 position :end2 (min length (+ position 2))))
             (skip-to "?>"))
            ((char= char #\<)
             (incf position)
             (cond
               ((and (< position length) (char= (char string position) #\/))
                (incf position)
                (let ((name (read-name)))
                  (setf position (xml-skip-whitespace string position))
                  (unless (and (< position length) (char= (char string position) #\>))
                    (error "XML 关闭标签 ~a 缺 >" name))
                  (incf position)
                  (unless (string= name (xml-element-name (top)))
                    (error "XML 标签不匹配：</~a> vs <~a>" name
                           (xml-element-name (top))))
                  (let ((element (pop stack)))
                    (setf (xml-element-children element)
                          (nreverse (xml-element-children element))))))
               (t
                (let ((name (read-name)))
                  (setf position (xml-skip-whitespace string position))
                  (let ((attributes '())
                        (self-closing nil))
                    (loop
                      (when (>= position length) (error "XML 标签 ~a 没有结束" name))
                      (let ((char (char string position)))
                        (cond
                          ((char= char #\>)
                           (incf position)
                           (return))
                          ((and (char= char #\/) (< (1+ position) length)
                                (char= (char string (1+ position)) #\>))
                           (setf position (+ position 2) self-closing t)
                           (return))
                          (t
                           (let ((attribute-name (read-name)))
                             (unless (plusp (length attribute-name))
                               (error "XML 标签 ~a 里读到空属性名（位置 ~d）"
                                      name position))
                             (setf position (xml-skip-whitespace string position))
                             (unless (and (< position length)
                                          (char= (char string position) #\=))
                               (error "XML 属性 ~a 缺 =" attribute-name))
                             (incf position)
                             (setf position (xml-skip-whitespace string position))
                             (push (cons attribute-name (read-attribute-value))
                                   attributes))))))
                    (let ((element (make-xml-element
                                    name (nreverse attributes) nil)))
                      (if self-closing
                          (add-child element)
                          (progn (add-child element) (push element stack)))))))))
            (t
             (let ((start position))
               (loop while (and (< position length)
                                (not (char= (char string position) #\<)))
                     do (incf position))
               (let ((text (xml-decode-entities (subseq string start position))))
                 (when (find-if-not #'xml-whitespace-p text)
                   (add-child text))))))))
    (unless (= 1 (length stack))
      (error "XML 没有闭合：<~a>" (xml-element-name (top))))
    (coerce (reverse (xml-element-children (top))) 'list))))

;;; ---------------------------------------------------------------------------
;;; MathML -> 节点
;;; ---------------------------------------------------------------------------

(defun xml-child-elements (element)
  (remove-if #'stringp (xml-element-children element)))

(defun xml-text-content (element)
  (apply #'concatenate 'string
         (remove-if-not #'stringp (xml-element-children element))))

(defun xml-attribute (element name)
  (cdr (assoc name (xml-element-attributes element) :test #'string-equal)))

(defun xml-trim (string)
  (string-trim '(#\Space #\Tab #\Newline #\Return) string))

(defparameter +mathml-big-characters/import+
  '((#x2211 . :sum) (#x220F . :prod) (#x2210 . :coprod)
    (#x222B . :int) (#x222E . :oint) (#x222C . :iint)
    (#x222D . :iiint) (#x2A0C . :iiiint) (#x222F . :oiint)
    (#x22C2 . :cap) (#x22C3 . :cup) (#x2A06 . :sqcup)
    (#x2A04 . :uplus) (#x22C1 . :vee) (#x22C0 . :wedge)
    (#x2A00 . :odot) (#x2A01 . :oplus) (#x2A02 . :otimes)))

(defun mathml-operator-node (text)
  (let ((trimmed (xml-trim text)))
    (cond
      ((zerop (length trimmed)) (empty))
      ((cdr (assoc (char-code (char trimmed 0)) +mathml-big-characters/import+))
       (big (cdr (assoc (char-code (char trimmed 0))
                        +mathml-big-characters/import+))))
      ((and (= 1 (length trimmed))) (ensure-formula-node (char trimmed 0)))
      (t (var (string-downcase trimmed))))))

(defun mathml-accent-char-node (text base)
  "把重音字符 + 底数变成重音/宽重音节点；不认识的字符退回 ABOVE。"
  (cond
    ((string= text "ˆ") (accent :hat base))
    ((string= text "ˇ") (accent :check base))
    ((string= text "˘") (accent :breve base))
    ((string= text "´") (accent :acute base))
    ((string= text "`") (accent :grave base))
    ((string= text "˜") (accent :tilde base))
    ((string= text "˙") (accent :dot base))
    ((string= text "¨") (accent :ddot base))
    ((string= text "→") (accent :vec base))
    ((string= text "¯") (wide :bar base))
    ((string= text "⏞") (overbrace base))
    ((string= text "_") (underline base))
    ((string= text "⏟") (underbrace base))
    (t (above (var (xml-trim text)) base))))

(defun mathml-sequence-node (children)
  "MathML 的 mrow 语义：空 -> (empty)，单个 -> 该节点，多个 -> seq。
  这样导出器写的单子元素 mrow 不会在往返里多一层。"
  (cond ((null children) (empty))
        ((null (rest children)) (first children))
        (t (apply #'seq children))))

(defun mathml-import-element (element)
  (let* ((name (string-downcase (xml-element-name element)))
         (raw (xml-child-elements element)))
    (cond
      ((string= name "mmultiscripts")
       (let* ((base (mathml-import-element (first raw)))
              (rest (rest raw))
              (split (position "mprescripts" rest
                               :key (lambda (item)
                                      (string-downcase (xml-element-name item)))
                               :test #'string=))
              (pre (and split (subseq rest (1+ split))))
              (sub-element (and pre (first pre)))
              (sup-element (and pre (second pre)))
              (sub (and sub-element
                        (not (string= (string-downcase
                                       (xml-element-name sub-element))
                                      "none"))
                        (mathml-import-element sub-element)))
              (sup (and sup-element
                        (not (string= (string-downcase
                                       (xml-element-name sup-element))
                                      "none"))
                        (mathml-import-element sup-element))))
         (cond
           ((and sub sup) (lscripts sub sup base))
           (sub (lsub sub base))
           (sup (lsup sup base))
           (t base))))
      (t
       (let ((children (mapcar #'mathml-import-element raw)))
         (cond
           ((member name '("math" "mrow" "semantics" "mtd") :test #'string=)
            (mathml-sequence-node children))
           ((string= name "mtr") (apply #'row children))
           ((string= name "mi")
            (let* ((content (xml-trim (xml-text-content element)))
                   (variant (xml-attribute element "mathvariant"))
                   (style (cdr (assoc variant
                                      '(("double-struck" . :blackboard)
                                        ("script" . :script)
                                        ("fraktur" . :fraktur)
                                        ("bold-italic" . :bold)
                                        ("bold" . :bold-upright)
                                        ("bold-script" . :bold-script))
                                      :test #'string=))))
              (cond
                ((zerop (length content)) (empty))
                (style (math-alphabet style (var content)))
                (t (var content)))))
           ((string= name "mn")
            (let* ((content (xml-trim (xml-text-content element)))
                   (dot (position #\. content)))
              (num (if dot (read-from-string content)
                       (parse-integer content)))))
           ((string= name "mo")
            (mathml-operator-node (xml-text-content element)))
           ((string= name "mtext")
            (text (xml-text-content element)))
           ((string= name "mspace")
            (let ((width (or (xml-attribute element "width") "0.1667em")))
              (cond
                ((string= width "0.5em") (empty))
                ((search "-0.1667" width) (spacing :negative-thin))
                ((search "0.1667" width) (spacing :thin))
                ((search "0.2222" width) (spacing :medium))
                ((search "0.2778" width) (spacing :thick))
                ((search "0.3333" width) (spacing :space))
                ((string= width "1em") (spacing :quad))
                ((string= width "2em") (spacing :qquad))
                (t (spacing :thin)))))
           ((string= name "mfrac")
            (if (string= (or (xml-attribute element "linethickness") "") "0")
                (binom (first children) (second children))
                (frac (first children) (second children))))
           ((string= name "msqrt") (radical (mathml-sequence-node children)))
           ((string= name "mroot") (radical (first children) (second children)))
           ((string= name "msup") (sup (first children) (second children)))
           ((string= name "msub") (sub (first children) (second children)))
           ((string= name "msubsup")
            (sup (sub (first children) (second children)) (third children)))
           ((string= name "munder")
            (let ((base (first children)) (lower (second children)))
              (cond
                ((and (typep base 'math-big) lower) (sub base lower))
                (t (below lower base)))))
           ((string= name "mover")
            (let* ((base (first children))
                   (upper (second children))
                   (over-element (second raw))
                   (over-text (and over-element (xml-text-content over-element)))
                   (accent (xml-attribute element "accent")))
              (cond
                ((and (typep base 'math-big) upper) (sup base upper))
                ((and accent (string-equal accent "true") over-text)
                 (mathml-accent-char-node (xml-trim over-text) base))
                (t (above upper base)))))
           ((string= name "munderover")
            (let ((base (first children)) (lower (second children))
                  (upper (third children)))
              (cond
                ((typep base 'math-big) (sup (sub base lower) upper))
                (t (above upper (below lower base))))))
           ((string= name "mtable")
            (let ((align (xml-attribute element "columnalign")))
              (if align
                  (apply #'array-form
                         (mapcar (lambda (word)
                                   (cond ((string-equal word "left") :left)
                                         ((string-equal word "right") :right)
                                         (t :center)))
                                 (uiop:split-string align :separator '(#\Space)))
                         children)
                  (apply #'matrix children))))
           ((string= name "mstyle")
            (let ((content (mathml-sequence-node children)))
              (cond
                ((xml-attribute element "mathcolor")
                 (color (xml-attribute element "mathcolor") content))
                ((xml-attribute element "displaystyle")
                 (style :display content))
                ((xml-attribute element "scriptlevel")
                 (style (if (string= (xml-attribute element "scriptlevel") "1")
                            :script :scriptscript)
                        content))
                (t content))))
           ((string= name "menclose")
            (let ((content (mathml-sequence-node children))
                  (notation (or (xml-attribute element "notation") "")))
              (cond
                ((search "box" notation) (boxed content))
                ((search "updiagonal" notation) (cancel content))
                (t content))))
           ((string= name "mfenced")
            (delim (or (xml-attribute element "open") "(")
                   (mathml-sequence-node children)
                   (or (xml-attribute element "close") ")")))
           (t (error "不认识的 MathML 元素 <~a>" (xml-element-name element)))))))))

(defun mathml-string->node (string)
  "把 Presentation MathML 片段解析成公式节点。"
  (let ((elements (xml-parse string)))
    (unless (= 1 (length elements))
      (error "MathML 片段必须只有一个根元素，读到 ~d 个" (length elements)))
    (mathml-import-element (first elements))))

(defun formula-string->mathml-node (string)
  "同 MATHML-STRING->NODE；名字保留给调用方表达「导入到 formula」的意图。"
  (mathml-string->node string))
