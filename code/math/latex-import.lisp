;;;; latex-import.lisp — LaTeX 数学片段 -> 公式语义节点（P7 第二片）。
;;;;
;;;; 只实现导出器覆盖得到的一个子集，目标不是完整 TeX：分组、上下标、分式/根号、
;;;; 常见重音/包装、\left...\right、matrix/array 环境、希腊/符号命令、空格。
;;;; 不认识的命令**报错**，不静默丢内容——导入失败比悄悄缺一块好排查。
(cl:in-package #:eikonal.math)

(defstruct (latex-parser (:constructor %make-latex-parser (string)))
  (string "" :type string :read-only t)
  (position 0 :type fixnum)
  (length 0 :type fixnum))

(defun %latex-error (parser format-control &rest arguments)
  (error "LaTeX 解析失败（位置 ~d）：~a"
         (latex-parser-position parser)
         (apply #'format nil format-control arguments)))

(defun %make-parser (string)
  (let ((parser (%make-latex-parser string)))
    (setf (latex-parser-length parser) (length string))
    parser))

(defun %peek (parser &optional (offset 0))
  (let ((position (+ (latex-parser-position parser) offset)))
    (and (< position (latex-parser-length parser))
         (char (latex-parser-string parser) position))))

(defun %advance (parser)
  (let ((char (%peek parser)))
    (when char (incf (latex-parser-position parser)))
    char))

(defun %eof-p (parser)
  (null (%peek parser)))

(defun %skip-space (parser)
  (loop while (let ((char (%peek parser)))
                (and char (member char '(#\Space #\Tab #\Newline #\Return))))
        do (%advance parser)))

(defun %looking-at (parser string)
  (let ((start (latex-parser-position parser)))
    (and (<= (+ start (length string)) (latex-parser-length parser))
         (string= string (latex-parser-string parser)
                  :start2 start :end2 (+ start (length string))))))

(defun %expect-char (parser char &optional (what (string char)))
  (%skip-space parser)
  (unless (eql (%peek parser) char)
    (%latex-error parser "期望 ~a，读到 ~s" what (%peek parser)))
  (%advance parser))

(defun %read-command-name (parser)
  "在反斜杠之后读命令名：字母串（可带 *）或单个非字母字符。"
  (%expect-char parser #\\)
  (cond
    ((null (%peek parser)) (%latex-error parser "反斜杠后没有命令"))
    ((alpha-char-p (%peek parser))
     (with-output-to-string (out)
       (loop while (and (%peek parser) (alpha-char-p (%peek parser)))
             do (write-char (%advance parser) out))
       (when (eql (%peek parser) #\*) (write-char (%advance parser) out))))
    (t (string (%advance parser)))))

(defun %command-at-p (parser name)
  "不消费地看当前位置是否是 \\NAME。"
  (let ((position (latex-parser-position parser)))
    (unwind-protect
         (and (eql (%peek parser) #\\)
              (let ((actual (handler-case (%read-command-name parser)
                              (error () nil))))
                (and actual (string-equal actual name))))
      (setf (latex-parser-position parser) position))))

(defun %read-raw-group (parser)
  "读一个 {...} 的原始内容（不解析数学，嵌套花括号计数）。"
  (%skip-space parser)
  (%expect-char parser #\{)
  (with-output-to-string (out)
    (let ((depth 1))
      (loop
        (let ((char (%advance parser)))
          (cond
            ((null char) (%latex-error parser "花括号没有闭合"))
            ((eql char #\{) (incf depth) (write-char char out))
            ((eql char #\})
             (decf depth)
             (if (zerop depth) (return) (write-char char out)))
            ((eql char #\\)
             (let ((next (%advance parser)))
               (unless next (%latex-error parser "反斜杠后没有字符"))
               (write-char char out)
               (write-char next out)))
            (t (write-char char out))))))))

(defun %read-optional-group (parser)
  "读一个可选的 [...] 原始内容；没有给 NIL。"
  (%skip-space parser)
  (when (eql (%peek parser) #\[)
    (%advance parser)
    (with-output-to-string (out)
      (loop for char = (%advance parser)
            do (cond ((null char) (%latex-error parser "方括号没有闭合"))
                     ((eql char #\]) (return))
                     (t (write-char char out)))))))

(defun %latex-unescape-text (string)
  (with-output-to-string (out)
    (loop with position = 0
          while (< position (length string))
          do (let ((char (char string position)))
               (if (and (eql char #\\) (< (1+ position) (length string)))
                   (progn (write-char (char string (1+ position)) out)
                          (incf position 2))
                   (progn (write-char char out)
                          (incf position)))))))

;;; ---------------------------------------------------------------------------
;;; 命令分派
;;; ---------------------------------------------------------------------------

(defparameter +latex-import-accents+
  '(("hat" . :hat) ("check" . :check) ("breve" . :breve)
    ("acute" . :acute) ("grave" . :grave) ("tilde" . :tilde)
    ("bar" . :bar) ("dot" . :dot) ("ddot" . :ddot) ("vec" . :vec)))

(defparameter +latex-import-wrappers+
  '(("boxed" . boxed) ("hphantom" . hphantom) ("vphantom" . vphantom)
    ("smash" . smash) ("cancel" . cancel)
    ("overline" . overline) ("underline" . underline)
    ("overbrace" . overbrace) ("underbrace" . underbrace)
    ("not" . negate)))

(defparameter +latex-import-big-names+
  '(("sum" . :sum) ("prod" . :prod) ("coprod" . :coprod)
    ("int" . :int) ("oint" . :oint) ("iint" . :iint)
    ("iiint" . :iiint) ("iiiint" . :iiiint) ("oiint" . :oiint)
    ("idotsint" . :idotsint)
    ("bigcap" . :cap) ("bigcup" . :cup) ("bigsqcup" . :sqcup)
    ("biguplus" . :uplus) ("bigvee" . :vee) ("bigwedge" . :wedge)
    ("bigodot" . :odot) ("bigotimes" . :otimes) ("bigoplus" . :oplus)))

(defparameter +latex-import-limit-names+
  '("lim" "liminf" "limsup" "max" "min" "sup" "inf" "gcd"))

(defparameter +latex-import-big-delimiter-sizes+
  '(("big" . 1) ("Big" . 3/2) ("bigg" . 2) ("Bigg" . 5/2))
  "\\big 等定界符尺寸命令。大小写有意义，不能先做 downcase。")

(defparameter +latex-import-big-left-names+
  '(("bigl" . 1) ("Bigl" . 3/2) ("biggl" . 2) ("Biggl" . 5/2))
  "\\bigl 等带方向的左侧尺寸命令。")

(defparameter +latex-import-big-right-names+
  '(("bigr" . 1) ("Bigr" . 3/2) ("biggr" . 2) ("Biggr" . 5/2))
  "\\bigr 等带方向的右侧尺寸命令。")

(defun %latex-import-symbol-name (name)
  "LaTeX 命令名 -> 我们的符号名；不是符号给 NIL。

大小写有意义：符号表里 \\Delta 与 \\delta、\\Gamma 与 \\gamma 是两项；
先按原样查，查不到再退回小写别名（\\le、\\to、\\vert…）。"
  (let ((down (string-downcase name)))
    (cond
      ((string= name "|") "Vert")          ; \| is \Vert (double vertical line)
      ((known-symbol-p name) name)
      ((member down '("le" "leq") :test #'string=) "leq")
      ((member down '("ge" "geq") :test #'string=) "geq")
      ((member down '("ne" "neq") :test #'string=) "neq")
      ((string= down "to") "rightarrow")
      ((string= down "vert") "vert")
      ((string= down "vert") "vert")
      ((string= down "lbrace") "lbrace")
      ((string= down "rbrace") "rbrace")
      ((string= down "prime") "prime")
      ((known-symbol-p down) down)
      (t nil))))

(defun %symbol-latex-atom (name)
  "LaTeX 符号名 -> 原子：字母是变量（`\\varepsilon` -> `#\\ε`），其余是符号原子。

字母在页面方言里就是变量，非字母（\\infty、\\langle、\\dagger、\\times…）是带 class 的
符号原子。两者都写成字符 —— 名字只留在符号表里（2026-12-04 方言）。"
  (let ((char (symbol-char name)))
    (cond
      ((null char) (var name))
      ((alpha-char-p char) (var char))
      (t (make-instance 'math-symbol :arguments (list (string char)))))))

(defun %parse-import-command (parser name)
  "把命令 NAME 解析成节点；返回 (:skip) 表示不产生内容。"
  (let ((down (string-downcase name)))
    (cond
      ;; 声明类：不产生内容（由外层命令消费参数）。
      ((member down '("limits" "nolimits" "displaystyle" "textstyle"
                      "scriptstyle" "scriptscriptstyle")
               :test #'string=)
       :skip)
      ;; 重音
      ((cdr (assoc down +latex-import-accents+ :test #'string=))
       (accent (cdr (assoc down +latex-import-accents+ :test #'string=))
               (%parse-argument parser)))
      ;; 宽重音
      ((member down '("widehat" "widetilde") :test #'string=)
       (wide (if (string= down "widehat") :hat :tilde)
             (%parse-argument parser)))
      ;; 分式 / 根号 / 二项式
      ((member down '("frac" "dfrac" "tfrac") :test #'string=)
       (let ((fraction (frac (%parse-argument parser)
                            (%parse-argument parser))))
         (cond ((string= down "dfrac") (style :display fraction))
               ((string= down "tfrac") (style :text fraction))
               (t fraction))))
      ((string= down "binom") (binom (%parse-argument parser) (%parse-argument parser)))
      ((string= down "sqrt")
       (let ((index (%read-optional-group parser)))
         (radical (%parse-argument parser)
                  (and index (string->node index)))))
      ;; 文本 / 直立
      ((string= down "ref")
       (ref (%latex-unescape-text (%read-raw-group parser))))
      ((string= down "text") (text (%latex-unescape-text (%read-raw-group parser))))
      ;; physics 包最常用的几个宏；只实现 main_v1.tex 实际用到的语义。
      ((string= down "dd") (upright "d"))
      ((string= name "Tr") (op "Tr"))
      ((string= down "ket")
       (delim "|" (%parse-argument parser) "rangle"))
      ((string= down "bra")
       (delim "langle" (%parse-argument parser) "|"))
      ((string= down "mel")
       ;; physics' \mel is \matrixelement's normal form:
       ;;   \vphantom{#2}\left\langle #1\middle\vert\smash{#2}\middle\vert#3\right\rangle
       ;; The smashes keep the middle operator out of the fence-height
       ;; calculation (only the bra and ket size the brackets), while the
       ;; leading vphantom restores the operator's height to the surrounding
       ;; line box.  Both pieces are needed for the exact physics layout.
       (let* ((bra (%parse-argument parser))
              (operator (%parse-argument parser))
              (ket (%parse-argument parser)))
         (seq (vphantom operator)
              (delim "langle"
                     (seq bra (mid "|") (smash operator) (mid "|") ket)
                     "rangle"))))
      ((member down '("mathrm" "mathsf" "mathtt" "operatorname")
               :test #'string=)
       (let ((content (%latex-unescape-text (%read-raw-group parser))))
         (if (string= down "operatorname")
             (op content)
             (upright content))))
      ((string= down "operatorname*")
       (lim (%latex-unescape-text (%read-raw-group parser))))
      ((string= down "mathit") (%parse-argument parser))
      ((string= down "mathbf")
       (math-alphabet :bold-upright (%parse-argument parser)))
      ((string= down "mathbb")
       (math-alphabet :blackboard (%parse-argument parser)))
      ((string= down "mathcal")
       (math-alphabet :script (%parse-argument parser)))
      ((string= down "mathfrak")
       (math-alphabet :fraktur (%parse-argument parser)))
      ((member down '("bm" "boldsymbol") :test #'string=)
       (math-alphabet :bold (%parse-argument parser)))
      ;; 一元包装
      ((cdr (assoc down +latex-import-wrappers+ :test #'string=))
       (funcall (cdr (assoc down +latex-import-wrappers+ :test #'string=))
                (%parse-argument parser)))
      ;; 上下叠放
      ((string= down "overset")
       (let ((top (%parse-argument parser)))
         (above top (%parse-argument parser))))
      ((string= down "underset")
       (let ((bottom (%parse-argument parser)))
         (below bottom (%parse-argument parser))))
      ;; 颜色
      ((string= down "textcolor")
       (let ((color-name (%latex-unescape-text (%read-raw-group parser))))
         (color color-name (%parse-argument parser))))
      ;; 定界符
      ((string= down "left")
       (%parse-delimited parser))
      ((string= down "middle")
       (mid (%read-delimiter-name parser)))
      ((string= down "right")
       (%latex-error parser "\\right 没有对应的 \\left"))
      ((cdr (assoc name +latex-import-big-left-names+ :test #'string=))
       (%parse-big-left parser
                        (cdr (assoc name +latex-import-big-left-names+
                                    :test #'string=))))
      ((cdr (assoc name +latex-import-big-right-names+ :test #'string=))
       (%parse-big-right parser
                         (cdr (assoc name +latex-import-big-right-names+
                                     :test #'string=))))
      ((cdr (assoc name +latex-import-big-delimiter-sizes+ :test #'string=))
       (%parse-big-command parser
                           (cdr (assoc name +latex-import-big-delimiter-sizes+
                                       :test #'string=))))
      ;; 矩阵/数组
      ((string= down "begin") (%parse-environment parser))
      ((string= down "end") (%latex-error parser "没有匹配的 \\end"))
      ;; 大算符 / 限制算符 / 函数
      ((cdr (assoc down +latex-import-big-names+ :test #'string=))
       (big (cdr (assoc down +latex-import-big-names+ :test #'string=))))
      ((member down +latex-import-limit-names+ :test #'string=)
       (lim down))
      ((member down +latex-function-names+ :test #'string-equal)
       (if (string= down "exp")
           ;; physics redefines \exp with \opbraces: the following plain
           ;; [..]/(..) group is auto-sized with \left/\right, like LaTeX's
           ;; \exp[\sum...] in the paper.  \exp\Big[...] keeps the explicit
           ;; size (the next token is a command, not a bare delimiter).
           (let ((head (app down))
                 (braced (%parse-exp-braces parser)))
             (if braced (seq head braced) head))
           (app down)))
      ;; 空格
      ((string= name ",") (spacing :thin))
      ((string= name ":") (spacing :medium))
      ((string= name ";") (spacing :thick))
      ((string= name "!") (spacing :negative-thin))
      ((string= name " ") (spacing :space))
      ((string= down "quad") (spacing :quad))
      ((string= down "qquad") (spacing :qquad))
      ;; 字面字符
      ((member down '("{" "}" "%" "$" "&" "#" "_") :test #'string=)
       ;; \{ and \} are the math symbols lbrace/rbrace (small CM cmsy), not
       ;; literal text braces; \left\{ uses %READ-DELIMITER-NAME instead.
       (if (member down '("{" "}") :test #'string=)
           (%symbol-latex-atom (if (string= down "{") "lbrace" "rbrace"))
           (ldelim down)))
      (t
       (let ((symbol (%latex-import-symbol-name name)))
         (cond
           (symbol (%symbol-latex-atom symbol))
           (t (%latex-error parser "不认识的命令 \\~a" name))))))))

(defun %parse-exp-braces (parser)
  "Parse the plain bracket group after physics' \\exp, if present.
The physics package wraps \\exp with \\opbraces, which turns a following
[bracketed] or (parenthesized) group into an auto-sized fence."
  (%skip-space parser)
  (let ((open (%peek parser)))
    (when (member open '(#\[ #\())
      (%advance parser)
      (let ((close (if (eql open #\[) #\] #\)))
            (items '()))
        (loop
          (%skip-space parser)
          (cond
            ((%eof-p parser) (%latex-error parser "\\exp 的定界符没有闭合"))
            ((eql (%peek parser) close) (%advance parser) (return))
            ((eql (%peek parser) #\}) (%latex-error parser "\\exp 的定界符里遇到 }"))
            (t (let ((node (%parse-atom parser)))
                 (when (and node (not (eq node :skip)))
                   (push (%parse-postfix parser node) items))))))
        (delim (string open) (%items->node (nreverse items)) (string close))))))

(defun %parse-delimited (parser)
  "\\left<d> ... \\right<d>（可含 \\middle）。"
  (let ((left (%read-delimiter-name parser))
        (items '()))
    (loop
      (%skip-space parser)
      (cond
        ((%eof-p parser) (%latex-error parser "\\left 没有 \\right"))
        ((%command-at-p parser "right") (return))
        ((eql (%peek parser) #\}) (%latex-error parser "定界符里遇到 }"))
        (t (let ((node (%parse-atom parser)))
             (when (and node (not (eq node :skip)))
               (push (%parse-postfix parser node) items))))))
    (%read-command-name parser)              ; \right
    (let ((right (%read-delimiter-name parser)))
      (delim left (%items->node (nreverse items)) right))))

(defun %opening-delimiter-p (name)
  (member name '("(" "[" "|" "lbrace" "langle" "lfloor" "lceil" "lvert" "vert")
                 :test #'string=))

(defun %closing-delimiter-p (name)
  (member name '(")" "]" "|" "rbrace" "rangle" "rfloor" "rceil" "rvert"
                 "vert" "Vert")
                 :test #'string=))

(defun %parse-big-left (parser size)
  "\\bigl<d>：一个独立的定界符 noad；内容不必在同一个行里。"
  (let ((delimiter (%read-delimiter-name parser)))
    (unless (%opening-delimiter-p delimiter)
      (%latex-error parser "~s 不是开定界符" delimiter))
    (left delimiter nil size)))

(defun %parse-big-right (parser size)
  "\\bigr<d>：一个独立的定界符 noad；可以和 \\bigl 跨行配对。"
  (let ((delimiter (%read-delimiter-name parser)))
    (unless (%closing-delimiter-p delimiter)
      (%latex-error parser "~s 不是闭定界符" delimiter))
    (right delimiter nil size)))

(defun %parse-big-command (parser size)
  "\\big<d> / \\Big<d>：无方向的固定尺寸定界符，TeX 把它当 Ord 原子。

Directional \\bigl/\\bigr are Open/Close; the plain command must not be turned
into a left/right fence noad, or the following spacing (op-open vs op-ord,
open-bin vs ord-bin) is wrong."
  (let ((delimiter (%read-delimiter-name parser)))
    (mid delimiter size)))

(defun %read-delimiter-name (parser)
  "读一个定界符 token，返回我们的节点名（\"\"=空定界符）。"
  (%skip-space parser)
  (let ((char (%peek parser)))
    (cond
      ((null char) (%latex-error parser "缺少定界符"))
      ((eql char #\\) (let ((name (%read-command-name parser)))
                         (cond ((string= name ".") "")
                               ((string= name "{") "lbrace")
                               ((string= name "}") "rbrace")
                               ((string= name "|") "Vert")
                               ((member name '("langle" "rangle" "lfloor" "lceil"
                                               "rfloor" "rceil" "uparrow" "downarrow"
                                               "updownarrow" "Uparrow" "Downarrow"
                                               "Updownarrow" "vert" "Vert" "backslash")
                                        :test #'string=)
                                name)
                               (t (%latex-error parser "~a 不是定界符" name)))))
      ((member char '(#\( #\) #\[ #\] #\| #\/ #\< #\>) )
       (%advance parser) (string char))
      (t (%latex-error parser "~s 不是定界符" char)))))

;;; ---------------------------------------------------------------------------
;;; 矩阵 / 数组
;;; ---------------------------------------------------------------------------

(defun %parse-environment (parser)
  (let* ((name (string-downcase (%latex-unescape-text (%read-raw-group parser))))
         (alignments (when (string= name "array")
                       (loop for char across (%read-raw-group parser)
                             when (find char "lcr")
                               collect (ecase char
                                         (#\l :left)
                                         (#\c :center)
                                         (#\r :right)))))
         (rows (%parse-environment-rows parser name)))
    (cond
      ((string= name "matrix") (apply #'matrix rows))
      ((string= name "pmatrix") (fence :paren (apply #'matrix rows)))
      ((string= name "bmatrix") (fence :bracket (apply #'matrix rows)))
      ((string= name "Bmatrix") (fence :brace (apply #'matrix rows)))
      ((string= name "vmatrix") (fence :bar (apply #'matrix rows)))
      ((string= name "Vmatrix") (fence :double-bar (apply #'matrix rows)))
      ((string= name "array") (apply #'array-form (or alignments '(:left)) rows))
      ((string= name "cases") (apply #'cases rows))
      ((string= name "aligned")
       (array* '(:right :left) rows :vertical :baseline :jot 0.3))
      ;; amsmath 的三个常用数学环境：gathered 是居中单列，split 是一个
      ;; equation 内的多行对齐，smallmatrix 是矩阵的 script 尺寸版本。
      ((string= name "gathered")
       (array* '(:center) rows :vertical :baseline :jot 0.3))
      ((string= name "split")
       (array* '(:right :left) rows :vertical :baseline :jot 0.3))
      ((string= name "smallmatrix")
       ;; AMS smallmatrix cells are scriptstyle (not the textstyle cells a
       ;; normal matrix uses), with the script baselineskip of an array.
       (let ((ncols (reduce #'max rows
                            :key (lambda (row) (length (node-arguments row)))
                            :initial-value 1)))
         (style :script
                (array* (make-list ncols :initial-element :center)
                        rows
                        :cell-style :display
                        :vertical :baseline :jot 0
                        :baseline-skip 0.7526
                        :strut-height 0 :strut-depth 0))))
      (t (%latex-error parser "不认识的数学环境 ~a" name)))))

(defun %parse-environment-rows (parser name)
  (let ((rows '()))
    (loop
      (%skip-space parser)
      (when (%command-at-p parser "end") (return))
      (let ((cells '()))
        (loop
          (let ((cell (%parse-sequence-until-row-end parser)))
            (push cell cells))
          (%skip-space parser)
          (cond
            ((eql (%peek parser) #\&) (%advance parser))
            ((%command-at-p parser "\\") (%read-command-name parser)
             (%read-optional-group parser)
             (return))
            ((%command-at-p parser "end") (return))
            ((%eof-p parser) (%latex-error parser "环境 ~a 没有 \\end" name))
            (t (%latex-error parser "环境 ~a 里读到 ~s" name (%peek parser)))))
        (push (apply #'row (nreverse cells)) rows)))
    (%read-command-name parser)              ; \end
    (let ((end-name (string-downcase (%latex-unescape-text (%read-raw-group parser)))))
      (unless (string= name end-name)
        (%latex-error parser "\\begin{~a} 配到 \\end{~a}" name end-name)))
    (nreverse rows)))

(defun %parse-sequence-until-row-end (parser)
  "解析一格内容，停在 & / \\\\ / \\end。"
  (let ((items '()))
    (loop
      (%skip-space parser)
      (cond
        ((%eof-p parser) (return))
        ((member (%peek parser) '(#\& #\})) (return))
        ((%command-at-p parser "\\") (return))
        ((%command-at-p parser "end") (return))
        ((%command-at-p parser "right") (return))
        (t (let ((node (%parse-atom parser)))
             (when (and node (not (eq node :skip)))
               (push (%parse-postfix parser node) items))))))
    (%items->node (nreverse items))))

;;; ---------------------------------------------------------------------------
;;; 序列、原子、上下标
;;; ---------------------------------------------------------------------------

(defun %parse-atom (parser)
  (%skip-space parser)
  (let ((char (%peek parser)))
    (cond
      ((null char) nil)
      ((eql char #\{) (%parse-group parser))
      ((eql char #\}) nil)
      ((eql char #\\) (%parse-import-command parser (%read-command-name parser)))
      ((digit-char-p char) (%parse-number parser))
      ((alpha-char-p char) (var (string (%advance parser))))
      ((eql char #\~) (%advance parser) (spacing :space))
      ((eql char #\') (%advance parser) (rprime (empty) (string char)))
      (t (%advance parser) (ensure-formula-node char)))))

(defun %parse-group (parser)
  (%expect-char parser #\{)
  (let ((node (%parse-sequence parser)))
    (%expect-char parser #\} "}")
    node))

(defun %parse-number (parser)
  (let ((start (latex-parser-position parser)))
    (loop while (and (%peek parser) (digit-char-p (%peek parser)))
          do (%advance parser))
    (when (and (eql (%peek parser) #\.)
               (%peek parser 1)
               (digit-char-p (%peek parser 1)))
      (%advance parser)
      (loop while (and (%peek parser) (digit-char-p (%peek parser)))
            do (%advance parser)))
    (let ((text (subseq (latex-parser-string parser) start
                        (latex-parser-position parser))))
      (cond
        ((find #\. text)
         (let ((number (read-from-string text)))
           (if (string= text (princ-to-string number))
               (num number)
               ;; Preserve deliberate trailing/leading zeroes as individual
               ;; math atoms.  A Lisp float would print 4.30 as "4.3".
               (apply #'seq
                      (loop for char across text
                            collect (if (char= char #\.)
                                        (ensure-formula-node #\.)
                                        (num (digit-char-p char))))))))
        ;; A leading-zero run is a sequence of distinct digit atoms in TeX
        ;; (e.g. the |00> basis label), not the integer 0: parsing it as a
        ;; number would drop the zero and narrow the formula.
        ((and (> (length text) 1) (char= (char text 0) #\0))
         (apply #'seq
                (loop for char across text
                      collect (num (digit-char-p char)))))
        (t (num (parse-integer text)))))))

(defun %parse-argument (parser)
  "命令参数：{...} 解析成数学序列，否则读一个原子。"
  (%skip-space parser)
  (if (eql (%peek parser) #\{)
      (%parse-group parser)
      ;; TeX macro arguments are single tokens.  A bare "12" after \frac is
      ;; therefore 1 and 2, not the number twelve; scripts and other command
      ;; arguments have the same rule.  Only the digit run is special: the
      ;; rest of an unbraced argument is already one atom in this parser.
      (let ((char (%peek parser)))
        (if (and char (digit-char-p char))
            (progn (%advance parser) (num (digit-char-p char)))
            (let ((node (%parse-atom parser)))
              (if (or (null node) (eq node :skip))
                  (%latex-error parser "缺少命令参数")
                  node))))))

(defun %items->node (items)
  "单元素直接返回，空给 (empty)，多元素包 seq。"
  (cond ((null items) (empty))
        ((null (rest items)) (first items))
        (t (apply #'seq items))))

(defun %parse-sequence (parser)
  (let ((items '()))
    (loop
      (%skip-space parser)
      (cond
        ((%eof-p parser) (return))
        ((eql (%peek parser) #\}) (return))
        ((%command-at-p parser "right") (return))
        ((%command-at-p parser "end") (return))
        (t (let ((node (%parse-atom parser)))
             (when (and node (not (eq node :skip)))
               (push (%parse-postfix parser node) items))))))
    (%items->node (nreverse items))))

(defun %parse-postfix (parser base)
  (let ((node base))
    (loop
      (%skip-space parser)
      (let ((char (%peek parser)))
        (cond
          ((eql char #\^)
           (%advance parser)
           (setf node (%attach-script node :sup (%parse-argument parser))))
          ((eql char #\_)
           (%advance parser)
           (setf node (%attach-script node :sub (%parse-argument parser))))
          ((eql char #\')
           (let ((marks (with-output-to-string (out)
                          (loop while (eql (%peek parser) #\')
                                do (write-char (%advance parser) out)))))
             (setf node (rprime node marks))))
          (t (return node)))))))

(defun %attach-script (node kind script)
  (cond
    ((typep node 'math-limits-operator)
     (let ((arguments (copy-list (node-arguments node))))
       (setf (nth (if (eq kind :sub) 1 2) arguments) script)
       (node-from-arguments node arguments)))
    ((eq kind :sub) (sub node script))
    (t (sup node script))))

;;; ---------------------------------------------------------------------------
;;; 入口
;;; ---------------------------------------------------------------------------

(defun string->node (string)
  "把 LaTeX 数学片段（不含 $...$）解析成公式节点。"
  (let* ((parser (%make-parser string))
         (node (%parse-sequence parser)))
    (%skip-space parser)
    (unless (%eof-p parser)
      (%latex-error parser "还有没读完的内容：~s" (%peek parser)))
    node))

(defun latex-string->node (string)
  "STRING 的 LaTeX 数学片段 -> 公式节点（P7 第二片）。"
  (string->node string))
