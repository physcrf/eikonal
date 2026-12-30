;;;; latex-export.lisp — 公式语义节点 -> LaTeX 源串（P7 第一片）。
;;;;
;;;; 这是**导出**方向：节点是真相，LaTeX 是给外部应用/论文用的表示。导入
;;;; （LaTeX -> 节点）是下一步，不在本文件里假装支持。
;;;;
;;;; 原则：
;;;; - 不依赖 eikonal.latex / eikonal.clim；只读节点、符号表与构造器参数；
;;;; - 输出是可编译的数学片段（不含 $...$ / \[...\] 包裹），调用方自己包；
;;;; - 不确定的节点显式退化（operatorname / \text / \square），不静默丢内容；
;;;; - 每个节点类都有方法；新增节点类时这里会因 no-applicable-method 失败，
;;;;   而不是悄悄输出空串（测试会覆盖全部构造器）。
(cl:in-package #:eikonal.math)

;;; ---------------------------------------------------------------------------
;;; 文本与符号
;;; ---------------------------------------------------------------------------

(defun latex-escape (string)
  "STRING 在 LaTeX 里的安全写法（数学模式与文本模式都够用）。"
  (with-output-to-string (out)
    (loop for char across string
          do (case char
               (#\\ (write-string "\\textbackslash{}" out))
               (#\{ (write-string "\\{" out))
               (#\} (write-string "\\}" out))
               (#\# (write-string "\\#" out))
               (#\$ (write-string "\\$" out))
               (#\% (write-string "\\%" out))
               (#\& (write-string "\\&" out))
               (#\_ (write-string "\\_" out))
               (#\^ (write-string "\\^{}" out))
               (#\~ (write-string "\\~{}" out))
               ;; 排版标点：pdflatex + T1/inputenc 不认 Unicode 破折号/引号。
               (#\– (write-string "--" out))
               (#\— (write-string "---" out))
               (#\‘ (write-string "`" out))
               (#\’ (write-string "'" out))
               (#\“ (write-string "``" out))
               (#\” (write-string "''" out))
               (#\… (write-string "\\ldots{}" out))
               ;; :ASCII 通道（pdflatex）里，文本节点里的 Unicode 数学字符同样要
               ;; 落成命令；\ensuremath 让它在文本与数学模式里都成立。
               (t
                (let ((command (and (eq *latex-symbol-style* :ascii)
                                    (> (char-code char) 127)
                                    (gethash char +latex-unicode-ascii-symbols+))))
                  (if command
                      (format out "\\ensuremath{~a}" command)
                      (write-char char out))))))))

(defun latex-text (string)
  "文本原子：\\text{...}（amsmath）。"
  (format nil "\\text{~a}" (latex-escape string)))

(defun latex-join (items separator)
  "用 SEPARATOR 连接 ITEMS 的字符串。"
  (with-output-to-string (out)
    (loop for item in items
          for first = t then nil
          do (unless first (write-string separator out))
             (write-string item out))))

(defun latex-prime-marks (marks)
  "撇号串 -> LaTeX：纯 ' 用 \\prime，其它按文本转义。"
  (if (and marks (plusp (length marks))
           (every (lambda (char) (char= char #\')) marks))
      (with-output-to-string (out)
        (dotimes (i (length marks) out)
          (write-string "\\prime" out)))
      (latex-escape (or marks ""))))

(defun latex-delimiter-pad (delimiter)
  "控制词定界符后补一个空格，避免 \\left\\langle x 被读成一个命令名。"
  (if (and (> (length delimiter) 1)
           (char= (char delimiter 0) #\\))
      (let ((last (char delimiter (1- (length delimiter)))))
        (if (alpha-char-p last)
            (concatenate 'string delimiter " ")
            delimiter))
      delimiter))

(defparameter +latex-function-names+
  '("arccos" "arcsin" "arctan" "arg" "cos" "cosh" "cot" "coth" "csc"
    "deg" "det" "dim" "exp" "gcd" "hom" "inf" "ker" "lg" "lim" "liminf"
    "limsup" "ln" "log" "max" "min" "Pr" "sec" "sin" "sinh" "sup" "tan"
    "tanh")
  "LaTeX 自带命令的函数名（小写比较）；其余用 \\operatorname。")

(defparameter +latex-composite-symbols+
  '(("big-sum" . "\\sum")
    ("big-prod" . "\\prod")
    ("big-cap" . "\\bigcap")
    ("big-cup" . "\\bigcup")
    ("big-sqcup" . "\\bigsqcup")
    ("big-pluscup" . "\\biguplus")
    ("big-vee" . "\\bigvee")
    ("big-wedge" . "\\bigwedge")
    ("big-odot" . "\\bigodot")
    ("big-oplus" . "\\bigoplus")
    ("big-otimes" . "\\bigotimes")
    ("big-int" . "\\int")
    ("neq" . "\\neq")
    ("ne" . "\\neq")
    ("leq" . "\\leq")
    ("geq" . "\\geq")
    ;; 关系是平坦序列里的符号原子；这几个名字在 Unicode 补充表里有码位但没有
    ;; 传统命令映射，导出成 \mathit{...} 是错的（旧关系节点这里是 \notin 一族）。
    ("notin" . "\\notin")
    ("nless" . "\\nless")
    ("ngtr" . "\\ngtr")
    ("nleq" . "\\nleq")
    ("ngeq" . "\\ngeq")
    ;; 合成符号：排版那边按 *COMPOSITE-SYMBOLS* 画，LaTeX 这边要有自己的命令，
    ;; 否则 LA-TEX-KNOWN-SYMBOL-NAME-P 查不到（它只查 *SYMBOLS*）就退成
    ;; \mathit{cdots} —— 那是斜体单词，不是省略号。
    ("cdots" . "\\cdots")
    ("ldots" . "\\ldots")
    ("mathellipsis" . "\\ldots")
    ("uparrow" . "\\uparrow")
    ("downarrow" . "\\downarrow")
    ("updownarrow" . "\\updownarrow")
    ("Uparrow" . "\\Uparrow")
    ("Downarrow" . "\\Downarrow")
    ("Updownarrow" . "\\Updownarrow")
    ;; 二元张量积；*symbols* 里只有大算符版本，这里让 (var "otimes") 导出成 \otimes。
    ("otimes" . "\\otimes")
    ;; TeXmacs 的花体名不是 LaTeX 命令：\Re 与 \Im 就是那两个花体字母。
    ("frak-R" . "\\Re")
    ("frak-I" . "\\Im"))
  "TeXmacs 名字里不能直接照抄成 LaTeX 命令的那些。")

(defun latex-known-symbol-name-p (name)
  "NAME 是否是符号表里的名字（区分大小写，和排版查表一致）。

含 SYMBOLS-EXTRA.LISP 的补充表：`\uparrow` 这类名字在生成的 *SYMBOLS* 里没有，
但排版确实画得出来，导出也必须写成真命令。"
  (and (or (assoc name *symbols* :test #'string=)
           (assoc name *extra-symbols* :test #'string=))
       t))

(defvar *latex-symbol-style* :unicode
  "数学符号的 LaTeX 写法：:UNICODE（默认，原样输出希腊/数学字符）或
:ASCII（按 pdflatex 的传统命令输出 `\\alpha`、`\\langle` 等）。

只有显式绑定为 :ASCII 时才改变输出；默认路径保持 EX1 的字节级不变。")

(defvar *latex-ascii-symbol-warnings* '()
  "本次导出里没有 ASCII 命令、只能保留 Unicode 的符号名（新→旧）。

EX4.5 的审计读它，确保新符号不会静默变成 pdflatex 的编译错误。")

(defun latex-symbol-command (name)
  "NAME（变量/符号名）在 LaTeX 里的写法。

先按 *ASCII-NAME-ALIASES* 归一到正式名字（`to`→`rightarrow`、`Re`→`frak-R`、
`dots`→`ldots`）：别名只是键盘写法，LaTeX 里没有这些命令。

*LATEX-SYMBOL-STYLE* 为 :ASCII 时优先用传统 LaTeX 命令；查不到就保留 Unicode
并记一条 warning，不静默降级。"
  (if (eq *latex-symbol-style* :ascii)
      (latex-ascii-symbol-command name)
      (latex-unicode-symbol-command name)))

(defparameter +latex-delimiter-names+
  '(("(" . "(") (")" . ")") ("[" . "[") ("]" . "]")
    ("/" . "/") ("<" . "\\langle") (">" . "\\rangle")
    ("|" . "|") ("vert" . "|") ("Vert" . "\\|")
    ("lbrace" . "\\{") ("rbrace" . "\\}")
    ("langle" . "\\langle") ("rangle" . "\\rangle")
    ("lfloor" . "\\lfloor") ("rfloor" . "\\rfloor")
    ("lceil" . "\\lceil") ("rceil" . "\\rceil")
    ("arrowvert" . "|") ("Arrowvert" . "\\|")
    ("bracevert" . "\\|")
    ("backslash" . "\\backslash")
    ("uparrow" . "\\uparrow") ("downarrow" . "\\downarrow")
    ("updownarrow" . "\\updownarrow")
    ("Uparrow" . "\\Uparrow") ("Downarrow" . "\\Downarrow")
    ("Updownarrow" . "\\Updownarrow")
    ("lmoustache" . "\\lmoustache") ("rmoustache" . "\\rmoustache")
    ("lgroup" . "\\lgroup") ("rgroup" . "\\rgroup"))
  "定界符名 -> LaTeX；区分大小写（vert 单竖线 vs Vert 双竖线）。")

(defun latex-delimiter-name (name)
  "定界符名（符号/关键字/字符串）-> LaTeX 定界符。"
  (let* ((raw (princ-to-string name))
         (name (if (and (plusp (length raw)) (char= (char raw 0) #\:))
                   (subseq raw 1)
                   raw))
         (entry (or (assoc name +latex-delimiter-names+ :test #'string=)
                    (assoc name +latex-delimiter-names+ :test #'string-equal))))
    (cond
      ((member name '("" "." "none") :test #'string-equal) ".")
      (entry (cdr entry))
      ((and (= 1 (length name))) (latex-escape name))
      (t (latex-escape name)))))

;;; ---------------------------------------------------------------------------
;;; ASCII 通道（EX4.2）：pdflatex 可编的传统命令
;;; ---------------------------------------------------------------------------
;;;
;;; 默认 :UNICODE 保持原样：希腊字母与数学符号直接写出字符，交给 XeLaTeX/unicode
;;; 字体。pdflatex 没有这层能力，所以 :ASCII 把同一批字符映射成 \alpha、\langle
;;; 这类命令；表里没有的字符保留 Unicode 并记 warning，让审计能捡出来。

(defparameter +latex-unicode-ascii-symbols+
  (let ((table (make-hash-table)))
    (loop for (character . command) in
          '((#\α . "\\alpha") (#\β . "\\beta") (#\γ . "\\gamma")
            (#\δ . "\\delta") (#\ε . "\\varepsilon") (#\ζ . "\\zeta")
            (#\η . "\\eta") (#\θ . "\\theta") (#\ι . "\\iota")
            (#\κ . "\\kappa") (#\λ . "\\lambda") (#\μ . "\\mu")
            (#\ν . "\\nu") (#\ξ . "\\xi") (#\ο . "o")
            (#\π . "\\pi") (#\ρ . "\\rho") (#\ς . "\\varsigma")
            (#\σ . "\\sigma") (#\τ . "\\tau") (#\υ . "\\upsilon")
            (#\φ . "\\varphi") (#\χ . "\\chi") (#\ψ . "\\psi")
            (#\ω . "\\omega")
            ;; 变体字母
            (#\ϵ . "\\epsilon") (#\ϑ . "\\vartheta") (#\ϕ . "\\phi")
            (#\ϖ . "\\varpi") (#\ϱ . "\\varrho") (#\µ . "\\mu")
            ;; 大写希腊：有 LaTeX 命令的用命令，没有的就是拉丁大写字母
            (#\Α . "A") (#\Β . "B") (#\Γ . "\\Gamma") (#\Δ . "\\Delta")
            (#\Ε . "E") (#\Ζ . "Z") (#\Η . "H") (#\Θ . "\\Theta")
            (#\Ι . "I") (#\Κ . "K") (#\Λ . "\\Lambda") (#\Μ . "M")
            (#\Ν . "N") (#\Ξ . "\\Xi") (#\Ο . "O") (#\Π . "\\Pi")
            (#\Ρ . "P") (#\Σ . "\\Sigma") (#\Τ . "T") (#\Υ . "\\Upsilon")
            (#\Φ . "\\Phi") (#\Χ . "X") (#\Ψ . "\\Psi") (#\Ω . "\\Omega")
            ;; 关系符
            (#\≤ . "\\leq") (#\≥ . "\\geq") (#\≠ . "\\neq")
            (#\≈ . "\\approx") (#\≳ . "\\gtrsim") (#\≲ . "\\lesssim")
            (#\≡ . "\\equiv") (#\∼ . "\\sim") (#\∝ . "\\propto")
            (#\≅ . "\\cong") (#\≪ . "\\ll") (#\≫ . "\\gg")
            (#\≮ . "\\nless") (#\≯ . "\\ngtr") (#\≰ . "\\nleq")
            (#\≱ . "\\ngeq")
            ;; 箭头
            (#\→ . "\\rightarrow") (#\← . "\\leftarrow")
            (#\↔ . "\\leftrightarrow") (#\⇒ . "\\Rightarrow")
            (#\⇐ . "\\Leftarrow") (#\⇔ . "\\Leftrightarrow")
            (#\↦ . "\\mapsto") (#\↑ . "\\uparrow") (#\↓ . "\\downarrow")
            (#\↕ . "\\updownarrow")
            ;; 定界符
            (#\⟨ . "\\langle") (#\⟩ . "\\rangle")
            (#\⌊ . "\\lfloor") (#\⌋ . "\\rfloor")
            (#\⌈ . "\\lceil") (#\⌉ . "\\rceil")
            ;; 常用算符/符号
            (#\∂ . "\\partial") (#\∞ . "\\infty")
            (#\± . "\\pm") (#\∓ . "\\mp") (#\× . "\\times")
            (#\÷ . "\\div") (#\⋅ . "\\cdot") (#\· . "\\cdot")
            (#\− . "-")
            (#\† . "\\dagger") (#\‡ . "\\ddagger")
            (#\∑ . "\\sum") (#\∏ . "\\prod")
            (#\∫ . "\\int") (#\∮ . "\\oint") (#\∇ . "\\nabla")
            (#\∈ . "\\in") (#\∉ . "\\notin")
            (#\⊂ . "\\subset") (#\⊃ . "\\supset")
            (#\⊆ . "\\subseteq") (#\⊇ . "\\supseteq")
            (#\∪ . "\\cup") (#\∩ . "\\cap")
            (#\∧ . "\\wedge") (#\∨ . "\\vee") (#\¬ . "\\neg")
            (#\∀ . "\\forall") (#\∃ . "\\exists") (#\∅ . "\\emptyset")
            (#\… . "\\ldots") (#\⋯ . "\\cdots")
            ;; 变体字母、算符与关系符（pdflatex 没有 Unicode 字体，必须成命令）
            (#\ℓ . "\\ell") (#\ℏ . "\\hbar") (#\∘ . "\\circ")
            (#\⊗ . "\\otimes") (#\⊕ . "\\oplus") (#\⊙ . "\\odot")
            (#\⋆ . "\\star") (#\≃ . "\\simeq") (#\≺ . "\\prec")
            (#\≻ . "\\succ") (#\⪯ . "\\preceq") (#\⪰ . "\\succeq")
            (#\⟺ . "\\Longleftrightarrow") (#\⟹ . "\\Longrightarrow")
            (#\⟸ . "\\Longleftarrow") (#\⊥ . "\\perp") (#\∥ . "\\parallel"))
          do (setf (gethash character table) command))
    table)
  "Unicode 数学字符 -> 传统 LaTeX 命令（EX4.2 的 :ASCII 通道）。")

(defparameter +latex-ascii-name-commands+
  '(("gtrsim" . "\\gtrsim") ("lesssim" . "\\lesssim")
    ("gtrless" . "\\gtrless") ("leqslant" . "\\leqslant")
    ("geqslant" . "\\geqslant") ("nleq" . "\\nleq") ("ngeq" . "\\ngeq")
    ("nless" . "\\nless") ("ngtr" . "\\ngtr")
    ("rightarrow" . "\\rightarrow") ("leftarrow" . "\\leftarrow")
    ("leftrightarrow" . "\\leftrightarrow"))
  "符号名不带 Unicode 字符时，:ASCII 通道仍要能写出的 AMS 命令。")

(defun latex-styled-letter (suffix)
  "字体变体名后半段 -> LaTeX 数学内容（单个字母原样，希腊名写成命令）。"
  (cond
    ((and (= (length suffix) 1) (alpha-char-p (char suffix 0)))
     (latex-escape suffix))
    ((latex-known-symbol-name-p suffix)
     (format nil "\\~a" suffix))
    (t (latex-escape suffix))))

(defun latex-styled-alphabet-command (name)
  "字体变体名（bbb-A、cal-A、frak-A、b-A、b-up-A、b-cal-A）-> LaTeX 命令，否则 NIL。

只在符号表里确实有该变体时认，避免把普通多字符变量（比如 b-meson）当成字体。
页面存盘的单个变体字（ℝ）也会先归一成名字再认。
\"b\" 是粗斜体（\\boldsymbol）；\\mathbf 的直立粗体是 \"b-up\"。"
  (multiple-value-bind (suffix style) (%styled-variable-parts name)
    (when style
      (let ((content (latex-styled-letter suffix)))
        (case style
          (:blackboard (format nil "\\mathbb{~a}" content))
          (:script (format nil "\\mathcal{~a}" content))
          (:fraktur (format nil "\\mathfrak{~a}" content))
          (:bold (format nil "\\boldsymbol{~a}" content))
          (:bold-upright (format nil "\\mathbf{~a}" content))
          (:bold-script (format nil "\\boldsymbol{\\mathcal{~a}}" content)))))))

(defun latex-unicode-symbol-command (name)
  "NAME 的 Unicode 写法（EX1 的默认路径；字节级保持不变）。"
  (let* ((name (or (cdr (assoc name *ascii-name-aliases* :test #'string-equal))
                   name))
         (composite (cdr (assoc name +latex-composite-symbols+ :test #'string=))))
    (cond
      (composite composite)
      ((latex-styled-alphabet-command name))
      ((and (= 1 (length name)) (alpha-char-p (char name 0)))
       (string (char name 0)))
      ((and (= 1 (length name)))
       (latex-escape name))
      ((latex-known-symbol-name-p name)
       (format nil "\\~a" name))
      ((member name +latex-function-names+ :test #'string-equal)
       (format nil "\\~a" name))
      (t
       ;; 多字符标识符（eff、tau_max、中文……）：保持直立，不猜成乘积。
       (format nil "\\mathit{~a}" (latex-escape name))))))

(defun latex-ascii-command-for-name (name)
  "一个符号名/单字符 -> 传统 LaTeX 命令串，或 NIL（留给调用方降级）。"
  (let ((name (or (cdr (assoc name *ascii-name-aliases* :test #'string-equal))
                  name)))
    (cond
      ((null name) nil)
      ((cdr (assoc name +latex-composite-symbols+ :test #'string=)))
      ((latex-styled-alphabet-command name))
      ((and (= 1 (length name))
            (gethash (char name 0) +latex-unicode-ascii-symbols+))
       (gethash (char name 0) +latex-unicode-ascii-symbols+))
      ((and (= 1 (length name)) (alpha-char-p (char name 0))
            (< (char-code (char name 0)) 128))
       (string (char name 0)))
      ((= 1 (length name)) (latex-escape name))
      ((cdr (assoc name +latex-ascii-name-commands+ :test #'string=)))
      ((cdr (assoc name +latex-delimiter-names+ :test #'string=)))
      ((latex-known-symbol-name-p name) (format nil "\\~a" name))
      ((member name +latex-function-names+ :test #'string-equal)
       (format nil "\\~a" name))
      (t nil))))

(defun latex-note-missing-ascii-symbol (name)
  "记一条 :ASCII 通道缺命令的 warning；同一个名字只记一次。"
  (unless (member name *latex-ascii-symbol-warnings* :test #'equal)
    (push name *latex-ascii-symbol-warnings*)
    (warn "LaTeX ASCII 导出没有 ~s 的命令；保留 Unicode。" name)))

(defun latex-ascii-symbol-command (name)
  "NAME 的 :ASCII 写法：先查传统命令，查不到再保留 Unicode 并记 warning。"
  (let ((command (latex-ascii-command-for-name name)))
    (or command
        (let ((fallback (latex-unicode-symbol-command name)))
          (when (some (lambda (character)
                        (> (char-code character) 127))
                      fallback)
            (latex-note-missing-ascii-symbol name))
          fallback))))

;;; ---------------------------------------------------------------------------
;;; 节点 -> LaTeX
;;; ---------------------------------------------------------------------------

(defun latex-control-word-end-p (text)
  "TEXT 是否以**控制词**结尾（`\cdot`、`\nabla`，且不是 `\,` 这种控制符）。"
  (let ((backslash (position #\\ text :from-end t)))
    (and backslash
         (> (length text) (1+ backslash))
         (every #'alpha-char-p (subseq text (1+ backslash))))))

(defun latex-concat (fragments)
  "把 LaTeX 片段按顺序拼起来，**必要处插一个空格**。

`\nabla` + `\cdot` + `E` 直接拼就是 `\nable\cdotE`：TeX 会把控制词一直读到字母
结束，`\cdotE` 是个不存在的命令。规则只有一条：前一段以控制词结尾、后一段以字母
开头时补一个空格。数学模式里空格不占位置，所以除这一种情况外一律不加（输出保持
最短，测试里逐字比较的期望值也不受影响）。"
  (with-output-to-string (out)
    (let ((previous nil))
      (dolist (fragment fragments)
        (when (and previous
                   (latex-control-word-end-p previous)
                   (plusp (length fragment))
                   (alpha-char-p (char fragment 0)))
          (write-char #\Space out))
        (write-string fragment out)
        (setf previous fragment)))))

(defgeneric node->latex (node)
  (:documentation "NODE 的 LaTeX 数学片段（不含 $...$ 包裹）。")
  (:method ((node math-number))
    (princ-to-string (first (node-arguments node))))
  (:method ((node math-variable))
    ;; 变量名保持原样：XeLaTeX 保留 Unicode（`β`），pdflatex 在
    ;; LATEX-SYMBOL-COMMAND 的 :ASCII 分支里翻成 \beta。不要在这里先把单字符
    ;; 变量名当符号名归一——那会把 XeLaTeX 的字面 β 也变成 \beta。
    (latex-symbol-command (first (node-arguments node))))
  (:method ((node math-text))
    (latex-text (first (node-arguments node))))
  (:method ((node math-upright))
    (format nil "\\mathrm{~a}" (latex-escape (first (node-arguments node)))))
  (:method ((node math-symbol))
    (let ((name (first (node-arguments node))))
      (if (eq *latex-symbol-style* :ascii)
          (latex-ascii-symbol-command name)
          (latex-escape name))))
  (:method ((node math-reference))
    (format nil "\\ref{~a}" (first (node-arguments node))))
  (:method ((node math-empty))
    "\\square")
  (:method ((node math-literal-delimiter))
    (latex-escape (first (node-arguments node))))
  (:method ((node math-sequence))
    (latex-concat (mapcar #'node->latex (node-arguments node))))
  (:method ((node math-row))
    (format nil "~{~a~^ & ~}" (mapcar #'node->latex (node-arguments node))))
  (:method ((node math-application))
    (let* ((name (application-head-name node))
           (body (format nil "~{~a~^ ~}" (mapcar #'node->latex
                                               (node-arguments node)))))
      (cond
        ((member name +latex-function-names+ :test #'string=)
         ;; 控制词后必须有分隔，否则 seq 把 \sin 和 x 拼成 \sinx。
         (format nil "\\~a ~@[~a~]" name (and (plusp (length body)) body)))
        ((string= name "mod")
         (format nil "\\bmod ~a" body))
        ((string= name "div")
         (format nil "\\div ~a" body))
        (t
         (format nil "\\operatorname{~a}~@[ ~a~]" (latex-escape name)
                 (and (plusp (length body)) body))))))
  (:method ((node math-infix))
    (let ((op (ecase (math-infix-operator node)
                (:plus "+") (:minus "-") (:times "\\times"))))
      (latex-join (mapcar #'node->latex (node-arguments node))
                  (format nil " ~a " op))))
  (:method ((node math-fraction))
    (format nil "\\frac{~a}{~a}"
            (node->latex (first (node-arguments node)))
            (node->latex (second (node-arguments node)))))
  (:method ((node math-division))
    (format nil "\\frac{~a}{~a}"
            (node->latex (first (node-arguments node)))
            (node->latex (second (node-arguments node)))))
  (:method ((node math-binomial))
    (format nil "\\binom{~a}{~a}"
            (node->latex (first (node-arguments node)))
            (node->latex (second (node-arguments node)))))
  (:method ((node math-sqrt))
    (let* ((arguments (node-arguments node))
           (index (second arguments)))
      (if index
          (format nil "\\sqrt[~a]{~a}" (node->latex index)
                  (node->latex (first arguments)))
          (format nil "\\sqrt{~a}" (node->latex (first arguments))))))
  (:method ((node math-superscript))
    (format nil "{~a}^{~a}"
            (node->latex (first (node-arguments node)))
            (node->latex (second (node-arguments node)))))
  (:method ((node math-subscript))
    (format nil "{~a}_{~a}"
            (node->latex (first (node-arguments node)))
            (node->latex (second (node-arguments node)))))
  (:method ((node math-left-superscript))
    (format nil "{}^{~a}{~a}"
            (node->latex (first (node-arguments node)))
            (node->latex (second (node-arguments node)))))
  (:method ((node math-left-subscript))
    (format nil "{}_{~a}{~a}"
            (node->latex (first (node-arguments node)))
            (node->latex (second (node-arguments node)))))
  (:method ((node math-left-scripts))
    (format nil "{}_{~a}^{~a}{~a}"
            (node->latex (first (node-arguments node)))
            (node->latex (second (node-arguments node)))
            (node->latex (third (node-arguments node)))))
  (:method ((node math-left-prime))
    (format nil "{}^{~a}{~a}"
            (latex-prime-marks (second (node-arguments node)))
            (node->latex (first (node-arguments node)))))
  (:method ((node math-right-prime))
    (format nil "{~a}^{~a}"
            (node->latex (first (node-arguments node)))
            (latex-prime-marks (second (node-arguments node)))))
  (:method ((node math-big))
    (let* ((arguments (node-arguments node))
           (name (string-downcase (princ-to-string (first arguments))))
           (command (case (intern (string-upcase name) :keyword)
                      (:sum "\\sum") (:prod "\\prod") (:coprod "\\coprod")
                      (:int "\\int") (:oint "\\oint") (:iint "\\iint")
                      (:iiint "\\iiint") (:iiiint "\\iiiint")
                      (:oiint "\\oiint") (:idotsint "\\idotsint")
                      (:cap "\\bigcap") (:cup "\\bigcup")
                      (:sqcup "\\bigsqcup") (:uplus "\\biguplus")
                      (:vee "\\bigvee") (:wedge "\\bigwedge")
                      (:odot "\\bigodot") (:otimes "\\bigotimes")
                      (:oplus "\\bigoplus")
                      (t (format nil "\\operatorname{~a}" (latex-escape name))))))
      (format nil "~a~@[_{~a}~]~@[^{~a}~]"
              command
              (and (second arguments) (node->latex (second arguments)))
              (and (third arguments) (node->latex (third arguments))))))
  (:method ((node math-named-operator))
    (let* ((arguments (node-arguments node))
           (name (first arguments))
           (body (format nil "~{~a~^ ~}" (mapcar #'node->latex (rest arguments)))))
      (if (member name +latex-function-names+ :test #'string-equal)
          (format nil "\\~a ~@[~a~]" (string-downcase name)
                  (and (plusp (length body)) body))
          (format nil "\\operatorname{~a}~@[ ~a~]" (latex-escape name)
                  (and (plusp (length body)) body)))))
  (:method ((node math-limits-operator))
    (let* ((arguments (node-arguments node))
           (name (first arguments))
           (lower (second arguments))
           (upper (third arguments))
           (body (format nil "~{~a~^ ~}" (mapcar #'node->latex (cdddr arguments))))
           (command (if (member name +latex-function-names+ :test #'string-equal)
                        (format nil "\\~a" (string-downcase name))
                        (format nil "\\operatorname*{~a}" (latex-escape name)))))
      (format nil "~a~@[_{~a}~]~@[^{~a}~]~@[ ~a~]"
              command
              (and lower (node->latex lower))
              (and upper (node->latex upper))
              (and (plusp (length body)) body))))
  (:method ((node math-accent))
    (let* ((kind (string-downcase (princ-to-string (first (node-arguments node)))))
           (nucleus (node->latex (second (node-arguments node))))
           (command (cdr (assoc kind '(("hat" . "\\hat") ("check" . "\\check")
                                       ("breve" . "\\breve") ("acute" . "\\acute")
                                       ("grave" . "\\grave") ("tilde" . "\\tilde")
                                       ("bar" . "\\bar") ("dot" . "\\dot")
                                       ("ddot" . "\\ddot") ("vec" . "\\vec"))
                                :test #'string=))))
      (unless command
        (error "~s 不是可导出的重音名。" kind))
      (format nil "~a{~a}" command nucleus)))
  (:method ((node math-wide))
    (let* ((kind (string-downcase (princ-to-string (first (node-arguments node)))))
           (content (node->latex (second (node-arguments node)))))
      (cond
        ((member kind '("hat") :test #'string=) (format nil "\\widehat{~a}" content))
        ((member kind '("tilde") :test #'string=) (format nil "\\widetilde{~a}" content))
        ((member kind '("bar") :test #'string=) (format nil "\\overline{~a}" content))
        ((member kind '("underbar") :test #'string=) (format nil "\\underline{~a}" content))
        ((member kind '("brace") :test #'string=) (format nil "\\overbrace{~a}" content))
        ((member kind '("underbrace") :test #'string=) (format nil "\\underbrace{~a}" content))
        ((cdr (assoc kind '(("rightarrow" . "\\xrightarrow")
                            ("to" . "\\xrightarrow")
                            ("leftarrow" . "\\xleftarrow")
                            ("leftrightarrow" . "\\xleftrightarrow")
                            ("Rightarrow" . "\\xRightarrow")
                            ("Leftarrow" . "\\xLeftarrow")
                            ("Leftrightarrow" . "\\xLeftrightarrow")
                            ("mapsto" . "\\xmapsto")
                            ("hookrightarrow" . "\\xhookrightarrow")
                            ("hookleftarrow" . "\\xhookleftarrow"))
                          :test #'string-equal))
         (format nil "~a{~a}"
                 (cdr (assoc kind '(("rightarrow" . "\\xrightarrow")
                                    ("to" . "\\xrightarrow")
                                    ("leftarrow" . "\\xleftarrow")
                                    ("leftrightarrow" . "\\xleftrightarrow")
                                    ("Rightarrow" . "\\xRightarrow")
                                    ("Leftarrow" . "\\xLeftarrow")
                                    ("Leftrightarrow" . "\\xLeftrightarrow")
                                    ("mapsto" . "\\xmapsto")
                                    ("hookrightarrow" . "\\xhookrightarrow")
                                    ("hookleftarrow" . "\\xhookleftarrow"))
                                  :test #'string-equal))
                 content))
        ((latex-known-symbol-name-p kind)
         ;; 宽箭头/宽符号：LaTeX 没有同名拉伸命令时，用 overset 把符号放到内容上方。
         (format nil "\\overset{\\~a}{~a}" kind content))
        (t (error "~s 不是可导出的宽重音/宽算符名。" kind)))))
  (:method ((node math-fence))
    (let* ((kind (first (node-arguments node)))
           (pair (fence-pair kind)))
      (format nil "\\left~a~a\\right~a"
              (latex-delimiter-pad (latex-delimiter-name (car pair)))
              (node->latex (second (node-arguments node)))
              (latex-delimiter-pad (latex-delimiter-name (cdr pair))))))
  (:method ((node math-delimiter))
    (let ((arguments (node-arguments node)))
      (format nil "\\left~a~a\\right~a"
              (latex-delimiter-pad (latex-delimiter-name (first arguments)))
              (node->latex (second arguments))
              (latex-delimiter-pad (latex-delimiter-name (third arguments))))))
  (:method ((node math-left-delimiter))
    (let* ((arguments (node-arguments node))
           (kind (first arguments))
           (pair (handler-case (fence-pair kind) (error () nil))))
      (format nil "\\left~a~@[~a~]\\right."
              (latex-delimiter-pad
               (latex-delimiter-name (or (and pair (car pair)) kind)))
              (and (second arguments) (node->latex (second arguments))))))
  (:method ((node math-right-delimiter))
    (let* ((arguments (node-arguments node))
           (kind (first arguments))
           (pair (handler-case (fence-pair kind) (error () nil))))
      (format nil "\\left.~@[~a~]\\right~a"
              (and (second arguments) (node->latex (second arguments)))
              (latex-delimiter-pad
               (latex-delimiter-name (or (and pair (cdr pair)) kind))))))
  (:method ((node math-mid))
    (let* ((arguments (node-arguments node))
           (kind (first arguments))
           (size (second arguments))
           (pair (handler-case (fence-pair kind) (error () nil))))
      (if size
          ;; plain \big/\Big is an Ord atom; export the undirected command,
          ;; not \bigl/\bigr (those are math-open/math-close).
          (format nil "\\~a~a"
                  (ecase size (1 "big") (3/2 "Big") (2 "bigg") (5/2 "Bigg"))
                  (latex-delimiter-pad (latex-delimiter-name kind)))
          (format nil "\\middle~a"
                  (latex-delimiter-pad
                   (latex-delimiter-name (or (and pair (car pair)) kind)))))))
  (:method ((node math-spacing))
    (ecase (first (node-arguments node))
      (:thin "\\,") (:medium "\\:") (:thick "\\;")
      (:space "\\ ") (:negative-thin "\\!")
      (:quad "\\quad") (:qquad "\\qquad")))
  (:method ((node math-style))
    (let* ((kind (string-downcase (princ-to-string (first (node-arguments node)))))
           (command (cdr (assoc kind '(("text" . "\\textstyle")
                                       ("inline" . "\\textstyle")
                                       ("display" . "\\displaystyle")
                                       ("script" . "\\scriptstyle")
                                       ("scriptscript" . "\\scriptscriptstyle"))
                                :test #'string=))))
      (format nil "~a{~a}" (or command "\\displaystyle")
              (node->latex (second (node-arguments node))))))
  (:method ((node math-color))
    (format nil "\\textcolor{~a}{~a}"
            (latex-escape (string-downcase
                           (princ-to-string (first (node-arguments node)))))
            (node->latex (second (node-arguments node)))))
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
      (node->latex content)))
  (:method ((node math-matrix))
    (format nil "\\begin{matrix}~{~a~^ \\\\ ~}\\end{matrix}"
            (mapcar #'node->latex (node-arguments node))))
  (:method ((node math-array))
    (let* ((arguments (node-arguments node))
           (alignments (first arguments))
           (columns (format nil "~{~a~}"
                            (mapcar (lambda (alignment)
                                      (ecase alignment
                                        (:left "l") (:center "c") (:right "r")))
                                    alignments))))
      (format nil "\\begin{array}{~a}~{~a~^ \\\\ ~}\\end{array}"
              columns (mapcar #'node->latex (rest arguments)))))
  (:method ((node math-neg))
    (format nil "-~a" (node->latex (first (node-arguments node)))))
  (:method ((node math-not))
    (format nil "\\not~a" (node->latex (first (node-arguments node)))))
  (:method ((node math-boxed))
    (format nil "\\boxed{~a}" (node->latex (first (node-arguments node)))))
  (:method ((node math-hphantom))
    (format nil "\\hphantom{~a}" (node->latex (first (node-arguments node)))))
  (:method ((node math-vphantom))
    (format nil "\\vphantom{~a}" (node->latex (first (node-arguments node)))))
  (:method ((node math-smash))
    (format nil "\\smash{~a}" (node->latex (first (node-arguments node)))))
  (:method ((node math-cancel))
    (format nil "\\cancel{~a}" (node->latex (first (node-arguments node)))))
  (:method ((node math-overline))
    (format nil "\\overline{~a}" (node->latex (first (node-arguments node)))))
  (:method ((node math-underline))
    (format nil "\\underline{~a}" (node->latex (first (node-arguments node)))))
  (:method ((node math-overbrace))
    (format nil "\\overbrace{~a}" (node->latex (first (node-arguments node)))))
  (:method ((node math-underbrace))
    (format nil "\\underbrace{~a}" (node->latex (first (node-arguments node)))))
  (:method ((node math-factorial))
    (format nil "{~a}!" (node->latex (first (node-arguments node)))))
  (:method ((node math-above))
    (format nil "\\overset{~a}{~a}"
            (node->latex (first (node-arguments node)))
            (node->latex (second (node-arguments node)))))
  (:method ((node math-below))
    (format nil "\\underset{~a}{~a}"
            (node->latex (first (node-arguments node)))
            (node->latex (second (node-arguments node))))))

(defun formula->latex (formula &key environment)
  "公式对象 FORMULA 的 LaTeX 表示。

ENVIRONMENT NIL 时是数学片段；给了环境名（`:equation` / `:equation*` /
字符串）时包成该环境，并带上 FORMULA 的 `:number` / `:label`：

- 有编号且环境是 `:equation` 时改用 `equation*` + `\\tag{编号}`（`equation`
  里不允许 `\\tag`）；无编号则用 `equation`；
- 有标签时追加 `\\label{...}`，供 `\\ref` 引用；
- 标签/编号在写入时已拒绝花括号和反斜杠，这里原样输出。"
  (let ((fragment (node->latex (formula-node formula)))
        (label (formula-label formula))
        (number (formula-number formula)))
    (if (null environment)
        fragment
        (let* ((requested (string-downcase (string environment)))
               (name (if (and number (string= requested "equation"))
                         "equation*"
                         requested)))
          (format nil "\\begin{~a}~a~@[\\tag{~a}~]~@[\\label{~a}~]\\end{~a}"
                  name fragment number label name)))))

;;; ---------------------------------------------------------------------------
;;; 纯文本投影：公式作为行内对象时，它的「可读正文」就是 LaTeX
;;; ---------------------------------------------------------------------------
;;;
;;; 核心的 NODE-PLAIN-TEXT 对行内对象一律给空串，扩展自己声明可读投影（见
;;; eikonal.document 的 DOCUMENT-OBJECT-PLAIN-TEXT 约定）。公式以前没有这一份，
;;; 于是任何按纯文本读文档的地方都会**丢掉公式**：聊天输入框就是最直接的受害者 ——
;;; 一条只有公式的消息读出来是空串，CHAT-INPUT-SEND 判定「全是空白」直接不发
;;; （用户 2026-11-29 要求输入框能数学输入）。display 用 `\[...\]`、行内用 `$...$`，
;;; 与 LaTeX 导出、.eikon 的写法一致；模型读到的也就是能直接理解的 TeX。
(defmethod api:document-object-display-text ((object formula))
  "How a formula reads in rendered text (search hit/TOC/export fallback).

CM3 T5: this is **display** text, not content text — a formula contributes no
characters to DOCUMENT-PLAIN-TEXT/DOCUMENT-CHARACTER-COUNT.
"
  (let ((latex (formula->latex object)))
    (if (eq (formula-style-keyword (formula-style object)) :display)
        (format nil "\\[~a\\]" latex)
        (format nil "$~a$" latex))))

(defmethod api:document-object-plain-text ((object formula))
  "A formula is not text: content projection is empty (CM3 T5)."
  (declare (ignore object))
  "")
