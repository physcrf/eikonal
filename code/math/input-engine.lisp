;;;; MI2：TeXmacs 式数学输入的增量引擎。
;;;;
;;;; MI1 的输入层仍然每键把「整条键入串」重新解析一遍；于是一个字符会回头把已经
;;;; 显示出来的结构改掉：`a+b^` 先变成 `(SUP (+ A B) (EMPTY))`，再按 `2` 又变成
;;;; `(+ A (SUP B 2))`。这里改成真正的结构编辑：
;;;;
;;;;   * 键入串只表示**当前原子**（标识符/数字/名字前缀），不跨运算符；
;;;;   * 运算符按优先级包住一个明确的左操作数（`formula-editor-wrap-target`），
;;;;     空槽是下一个键入位置，而不是重新解析出来的尾巴；
;;;;   * 相邻原子、括号和模板都落在“当前项”的位置；词运算符（in/mod/…）在空格
;;;;     边界收尾成二元形式；
;;;;   * Backspace 只退当前 token 或当前空结构，绝不把半截输入写成 (TEXT …)。
;;;;
;;;; 公开入口仍是 FORMULA-EDITOR-TYPE-CHARACTER / -BACKSPACE / -FINALIZE-TYPING；
;;;; 排版、AST、document position 与 presentation 层不变。

(in-package #:eikonal.math)

(defvar *formula-first-key-p* nil
  "True for the first key after a click/navigation (no continuous run yet).

The first operator typed into an explicitly focused cell stays inside that cell
(`a/b` with the denominator focused + `+` edits the denominator).  Once a run is
under way, operators use precedence to decide how far left they wrap, which is
what makes linear typing `a+b^2` mean a + b^2 rather than a + (b^2) inside the
focused atom only.")

;; MI3.1：+FORMULA-PRECEDENCE-*+ 常量与词运算符分类已移进 TYPED-RUN.LISP，
;; 本文件继续使用它们（加载顺序：structure -> typed-run -> input-engine）。

(defmacro with-input-edit ((state) &body body)
  "Run BODY as one input edit, recording undo only for the first real edit.

The engine moves focus and installs intermediate structures several times per
key; only the first change of a continuous typing run belongs in undo, and a
key that changes nothing (typing `a` over `a`) leaves the flag for the next key."
  (let ((state-var (gensym "STATE")) (record (gensym "RECORD")))
    `(let* ((,state-var ,state)
            (,record (formula-edit-state-typing-record-pending ,state-var)))
       (prog1 (with-formula-edit (,state-var :record ,record)
                ,@body)
         (when ,record
           (setf (formula-edit-state-typing-record-pending ,state-var) nil))))))

;;; ---------------------------------------------------------------------------
;;; 形式分类与优先级
;;; ---------------------------------------------------------------------------

(defun formula-form-head-name (form)
  "Upper-case head name of FORM (list or MC1 node), or NIL for an atom."
  (cond
    ((formula-tree-p form) (node-head-name form))
    ((and (consp form) (symbolp (first form)))
     (string-upcase (symbol-name (first form))))))

(defparameter +formula-relation-heads+
  (remove-duplicates
   (append '("=" "<" ">" "LEQ" "GEQ" "NEQ" "RIGHTARROW" "LEFTARROW"
             "LEFTRIGHTARROW" "LONGLEFTARROW" "LONGRIGHTARROW"
             "LONGLEFTRIGHTARROW")
           (mapcar #'string-upcase +formula-typed-relation-names+))
   :test #'string=)
  "形式头里属于关系（最低优先级）的名字。")

(defun formula-relation-head-p (head)
  (and head (member head +formula-relation-heads+ :test #'string=)))

(defparameter +formula-relation-atom-names+
  '("=" "<" ">" "leq" "geq" "neq" "in" "notin"
    "rightarrow" "leftarrow" "leftrightarrow"
    "Rightarrow" "Leftrightarrow" "longleftarrow" "longrightarrow"
    "longleftrightarrow" "approx" "equiv" "propto" "perp" "parallel"
    "sim" "simeq" "cong" "asymp" "doteq" "subset" "supset"
    "subseteq" "supseteq")
  "关系原子名：平坦序列里它们只是带 Rel spacing 的字符/符号，没有分组。")

(defun formula-relation-atom-node-p (node)
  "NODE 是关系原子吗（`#\\=` 这种字符符号，或 `(var \"leq\")` 这种命名符号）。"
  (let ((name (cond ((typep node 'math-symbol)
                     (first (node-arguments node)))
                    ((typep node 'math-variable)
                     (first (node-arguments node))))))
    (and (stringp name)
         (member name +formula-relation-atom-names+ :test #'string-equal))))

(defun formula-relation-atom-name (node)
  (when (formula-relation-atom-node-p node)
    (first (node-arguments node))))

(defun formula-sequence-node-p (value)
  (and (formula-tree-p value) (typep value 'math-sequence)))

(defun formula-relation-atom-before-p (sequence index)
  "SEQUENCE 里 INDEX 之前有关系原子吗？平坦序列里关系就是操作数边界。"
  (loop for position below index
        when (formula-relation-atom-node-p (formula-child sequence position))
          return t))

(defun formula-editor-relation-atom (name formula path)
  "关系 NAME 的原子节点：单字符用字符原子，命名关系按符号表查（`leq` -> ≤）。

命名关系在表达式包里 intern 成符号（带 origin），旧视图/测试看到的才是同一个
符号身份，和键入的标识符一致。
"
  (if (= 1 (length name))
      (ensure-formula-node (char name 0))
      (ensure-formula-node (intern (string-upcase name)
                                   (formula-expression-package formula path)))))

(defun formula-editor-insert-relation-atom (state name &key expression
                                                      (path nil path-p))
  "Insert relation NAME as a flat atom after the left operand.

关系不是节点（2026-11-29 删除 MATH-RELATION）：`a = b` 就是
`(seq (var \"a\") #\\= (var \"b\"))`。原子放在旧关系组会占的位置——整个左操作数
之后（爬过优先级更高的算符，但不跨过同一个平坦序列里更早的关系原子），后面跟一个
空槽，下一个操作数填进去。
"
  (let* ((formula (formula-edit-state-formula-or-error state))
         (expression (or expression (formula-node formula)))
         (path (if path-p path (formula-edit-state-path state)))
         (atom (formula-editor-relation-atom name formula path))
         (target (if (or (not *formula-first-key-p*)
                         (formula-literal-delimiter-value-p
                          (formula-path-value expression path)))
                     (formula-editor-wrap-target expression path
                                                 +formula-precedence-relation+)
                     path))
         (target-value (formula-path-value expression target)))
    (unless (or (null target-value) (formula-empty-value-p target-value))
      (let* ((parent (butlast target))
             (index (first (last target)))
             (parent-value (formula-path-value expression parent))
             (empty (empty)))
        (multiple-value-bind (new focus)
            (cond
              ;; The operand is the whole sequence: append to it.
              ((formula-sequence-node-p target-value)
               (let ((children (node-arguments target-value)))
                 (values (formula-path-replace
                          expression target
                          (node-from-arguments
                           target-value
                           (append (copy-seq children) (list atom empty))))
                         ;; 空槽在 ATOM 之后：新序列长度 = 旧长度 + 2。
                         (append target (list (1+ (length children)))))))
              ;; A sibling sequence: splice after the operand.
              ((formula-sequence-node-p parent-value)
               (values (formula-path-replace
                        expression parent
                        (node-from-arguments
                         parent-value
                         (let ((arguments (copy-seq (node-arguments parent-value))))
                           (append (subseq arguments 0 (1+ index))
                                   (list atom empty)
                                   (subseq arguments (1+ index))))))
                       (append parent (list (+ index 2)))))
              ;; Any other parent (fence/frac cell/…): wrap the operand.
              (t
               (values (formula-path-replace expression target
                                             (seq target-value atom empty))
                       (append target (list 2)))))
          (with-input-edit (state)
            (formula-edit-set-expression state new))
          (formula-editor-reset-run state)
          (formula-editor-focus state
                                (formula-edit-state-formula-or-error state)
                                focus)
          (formula-editor-clear-factor-context state)
          t)))))

(defun formula-form-last-content-index (form index)
  (let ((indices (formula-content-argument-indices form)))
    (and indices (eql index (first (last indices))))))

(defun formula-parent-ascendable-p (parent precedence &key right-assoc scripts-p)
  "True when a new operator may wrap PARENT as its left operand.

PARENT is the form that directly contains the focus; the caller has already
checked that the focus is its last content argument.  `^` is right-associative,
so an equal-precedence SUP is *not* crossed (`a^b^c` nests to the right); other
operators cross equal precedence (`a+b+c` stays left-associative)."
  (let* ((head (formula-form-head-name parent))
         (arguments (and (or (consp parent) (formula-tree-p parent))
                         (formula-child-count parent))))
    (cond
      ((null head) nil)
      ((string= head "LIST") (not scripts-p))
      ((member head '("SUP" "SUB") :test #'string=)
       (and (>= +formula-precedence-script+ precedence)
            (if right-assoc (> +formula-precedence-script+ precedence) t)))
      ((string= head "FACTORIAL") (>= +formula-precedence-postfix+ precedence))
      ((and (string= head "-") (eql arguments 1))
       (>= +formula-precedence-unary+ precedence))
      ((member head '("NEG" "NOT") :test #'string=)
       (>= +formula-precedence-unary+ precedence))
      ((member head '("+" "-") :test #'string=)
       (and (eql arguments 2) (>= +formula-precedence-additive+ precedence)))
      ((member head '("*" "FRAC" "MOD" "DIV") :test #'string=)
       (and (eql arguments 2) (>= +formula-precedence-multiplicative+ precedence)))
      ((formula-relation-head-p head)
       (and (eql arguments 2) (>= +formula-precedence-relation+ precedence)))
      (t nil))))

(defun formula-editor-wrap-target (expression path precedence
                                   &key right-assoc scripts-p)
  "The subexpression a new operator of PRECEDENCE should wrap.

Start at PATH (the focused leaf/compound) and climb while the parent is a
transparent operator of at least PRECEDENCE and the focus is its last operand.
Stops at fences, function arguments, matrix cells, big-operator bodies: those
are hard boundaries a typed operator must not escape."
  (loop
    (when (null path) (return nil))
    (let* ((parent (butlast path))
           (index (first (last path)))
           (parent-value (formula-path-value expression parent)))
      (if (and (or (consp parent-value) (formula-tree-p parent-value))
               (formula-form-last-content-index parent-value index)
               ;; 平坦序列里的关系原子是操作数边界：`a = b` 里从 b 出发的新算符
               ;; 只能包 b，不能跨过 `=` 去包整个序列。
               (not (and (formula-sequence-node-p parent-value)
                         (formula-relation-atom-before-p parent-value index)))
               (formula-parent-ascendable-p parent-value precedence
                                            :right-assoc right-assoc
                                            :scripts-p scripts-p))
          (setf path parent)
          (return path)))))

(defun formula-editor-adjacency-target (state)
  "Where a new adjacent atom/fence/template attaches (“the current term”).

This is the same climb as `*` (precedence 30), so `a+b c` puts c next to b,
while `x^2 y` puts y next to the whole power.  An empty slot is special: typing
into it fills that slot instead of attaching beside its parent."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (expression (formula-node formula))
         (current (formula-path-value expression path)))
    (if (formula-empty-value-p current)
        path
        (formula-editor-wrap-target expression path
                                    +formula-precedence-multiplicative+
                                    :scripts-p nil))))

;;; ---------------------------------------------------------------------------
;;; 键入串（只表示当前 token）
;;; ---------------------------------------------------------------------------

(defun formula-editor-run-text (state)
  "The raw characters of the run being typed at the focused path, or NIL."
  (let ((typing (formula-edit-state-typing state)))
    (when (and (stringp typing)
               (plusp (length typing))
               (equal (formula-edit-state-typing-path state)
                      (formula-edit-state-path state)))
      typing)))

(defun formula-digit-run-p (text &key allow-number-punctuation)
  "True when TEXT is a run of decimal digits (and, if asked, `.`/`e`/signs)."
  (and (plusp (length text))
       (every (lambda (character)
                (or (digit-char-p character)
                    (and allow-number-punctuation
                         (member character '(#\. #\e #\E #\+ #\-) :test #'char=))))
              text)))

(defun formula-number-prefix-state (text)
  "Classify TEXT as a number run: :COMPLETE, :PENDING or NIL.

`:PENDING` is `3.` / `2e` / `1.5e-`: the next character can still turn it into
a number, so the document keeps the last complete value and the run waits.  A
letter after a complete number starts an adjacent atom (`2e2x` -> 200.0 · x).
"
  (when (plusp (length text))
    (let* ((n (length text))
           (i 0)
           (digits-before 0)
           (digits-after 0)
           (dot-p nil)
           (e-p nil)
           (sign-p nil)
           (exponent-digits 0)
           (valid t))
      (loop while (and (< i n) (digit-char-p (char text i)))
            do (incf i) (incf digits-before))
      (when (and (< i n) (char= (char text i) #\.))
        (setf dot-p t)
        (incf i)
        (loop while (and (< i n) (digit-char-p (char text i)))
              do (incf i) (incf digits-after)))
      (when (and (< i n) (member (char text i) '(#\e #\E)))
        (setf e-p t)
        (incf i)
        (when (and (< i n) (member (char text i) '(#\+ #\-)))
          (setf sign-p t)
          (incf i))
        (loop while (and (< i n) (digit-char-p (char text i)))
              do (incf i) (incf exponent-digits)))
      (unless (and (= i n) (or (plusp digits-before)
                               (and dot-p (plusp digits-after))))
        (setf valid nil))
      (when valid
        (cond
          ((and e-p (zerop exponent-digits)
                (= i n)
                (plusp digits-before))
           :pending)
          ((and dot-p (zerop digits-after) (not e-p) (= i n))
           :pending)
          (t :complete))))))

(defun formula-number-complete-prefix (text)
  "The longest complete-number prefix of TEXT and the remainder."
  (loop for end from (length text) downto 1
        for prefix = (subseq text 0 end)
        when (eq (formula-number-prefix-state prefix) :complete)
          return (values prefix (subseq text end))
        finally (return (values nil text))))

(defun formula-typed-identifier-run-p (text)
  "True when TEXT can still be a single identifier token."
  (and (plusp (length text))
       (let ((first (char text 0)))
         (or (alpha-char-p first)
             (char= first #\\)))
       (every (lambda (character)
                (or (alpha-char-p character)
                    (digit-char-p character)
                    (char= character #\\)))
              text)))

(defun formula-editor-run-value (state text)
  "The value TEXT denotes as the *current token*, or NIL when incomplete.

MI3.1：具体规则在 TYPED-RUN.LISP 的纯函数 FORMULA-TOKEN-VALUE；这里只补上
STATE 的包。Unlike the old whole-expression reparse this only ever sees
letters/digits (and the odd punctuation) of one token."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (package (formula-expression-package formula path)))
    (formula-token-value text package)))

(defun formula-editor-write-run (state text &key record)
  "Install/refresh the value of the current token TEXT and keep it pending.

MI3.1：token 分类（词运算符/模板/延后模板/模板前缀/值/待续）由纯函数
CLASSIFY-FORMULA-TOKEN 决定；本函数只执行分类结果。模板名在键入时安装，`sin`
这类更长名字的前缀先按标识符显示，等边界或更长名字。
Returns :TEMPLATE, :VALUE or :PENDING."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (package (formula-expression-package formula path))
         (token (classify-formula-token
                 text
                 :package package
                 :factor-active-p (formula-edit-state-factor-active-p state)))
         (value (formula-input-token-value token)))
    (setf (formula-edit-state-typing state) text
          (formula-edit-state-typing-path state) path
          (formula-edit-state-space-pending state) nil)
    (case (formula-input-token-kind token)
      ;; `mod`/`div` 在已有左操作数时是词运算符，不是模板。
      (:word-operator
       (formula-editor-write-token-value state text value record)
       :VALUE)
      (:template
       (if (formula-typed-template state (formula-input-token-template token)
                                   record)
           :TEMPLATE
           (progn (formula-editor-write-token-value state text value record)
                  :VALUE)))
      ;; `sin` 仍是 `sinh` 的前缀：先显示成标识符，等空格/离开再收尾。
      (:deferred-template
       (formula-editor-write-token-value state text value record)
       :VALUE)
      (:template-prefix
       (if (formula-typed-template state (formula-input-token-template token)
                                   record)
           (progn
             (loop for character across (formula-input-token-remainder token)
                   do (formula-editor-type-character state character))
             :TEMPLATE)
           (progn (formula-editor-write-token-value state text value record)
                  :VALUE)))
      (t
       (formula-editor-write-token-value state text value record)
       (if value :VALUE :PENDING)))))

(defun formula-editor-write-token-value (state text value record)
  "Write VALUE for token TEXT, or keep the old value and show TEXT as pending."
  ; swallow-debt: 公式 token 写入的当前公式探测失败会误判 pending，需报告
  (let ((current (ignore-errors (formula-editor-current state))))
    (cond
      ((null value)
       (setf (formula-edit-state-pending-text state) text)
       (setf (formula-edit-state-typing state) text
             (formula-edit-state-typing-path state)
             (formula-edit-state-path state))
       nil)
      (t
       (unless (equal value current)
         (formula-editor-replace-content state value :record record))
       (setf (formula-edit-state-pending-text state) ""
             (formula-edit-state-typing state) text
             (formula-edit-state-typing-path state)
             (formula-edit-state-path state))
       value))))

;;; ---------------------------------------------------------------------------
;;; 相邻因子
;;; ---------------------------------------------------------------------------

(defun formula-editor-confirm-space (state)
  "Turn the pending separator into an explicit (SPACING :SPACE) plus an empty
slot.  Plain Space is only a token separator; Tab after it creates width."
  (when (and state (formula-edit-state-space-pending state))
    (let* ((formula (formula-edit-state-formula-or-error state))
           (base-path (formula-editor-adjacency-target state))
           (base (formula-path-value (formula-node formula) base-path))
           (package (formula-expression-package formula base-path)))
      (unless (formula-empty-value-p base)
        (multiple-value-bind (new new-index list-p added)
            (formula-editor-append-value
             (formula-node formula) base-path
             (empty) t package)
          (declare (ignore list-p added))
          (with-input-edit (state)
            (formula-edit-set-expression state new))
          (formula-editor-focus state
                                (formula-edit-state-formula-or-error state)
                                (append base-path (list new-index)))
          (formula-editor-clear-factor-context state)
          (setf (formula-edit-state-space-pending state) nil
                (formula-edit-state-typing state) ""
                (formula-edit-state-typing-path state) nil
                (formula-edit-state-pending-text state) "")
          t)))))

(defun formula-editor-append-value (expression path value spacing package)
  "Append VALUE after the expression at PATH, as a (LIST …) sibling.

Returns (values NEW-EXPRESSION NEW-ARG-INDEX APPENDED-TO-LIST-P ARGS-ADDED).
When the expression at PATH already is a (LIST …), VALUE is appended to it (so
`a b c` stays flat); otherwise a new LIST is wrapped around it.  MC1c：EXPRESSION
是节点树，追加结果也是节点；VALUE 可以是节点或旧 form（过渡期转换）。"
  (let* ((current (formula-path-value expression path))
         (value (formula-editing-node value))
         (spacing-node (and spacing (spacing :space))))
    (if (and (formula-tree-p current)
             (string= "LIST" (formula-form-head-name current)))
        (let* ((count (formula-child-count current))
               (index (+ count (if spacing 1 0)))
               (args (append (loop for position below count
                                   collect (formula-child current position))
                             (when spacing (list spacing-node))
                             (list value)))
               (new (node-path-rebuild current args)))
          (values (node-path-replace expression path new)
                  index t (if spacing 2 1)))
        (let* ((index (if spacing 2 1))
               (new (if spacing
                        (seq current spacing-node value)
                        (seq current value))))
          (values (node-path-replace expression path new)
                  index nil 0)))))

(defun formula-editor-insert-literal-character (state character)
  "Insert CHARACTER as literal TEXT, never as an operator/template.

`\` and `/` are ordinary characters in the editor now: commands come from
Ctrl/Alt keys, not from TeX-style backslash names or a bare slash.  A TEXT leaf
keeps both on the text path (and gives the backslash a real font glyph instead
of the .notdef box)."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (current (formula-path-value (formula-node formula) path))
         (package (formula-expression-package formula path))
         (value (text (string character))))
    (cond
      ((formula-selection-paths state)
       (formula-rewrite-selection state value)
       (setf (formula-edit-state-typing state) ""
             (formula-edit-state-typing-path state) nil)
       t)
      ((formula-empty-value-p current)
       ;; Replace the empty slot at the focused path, not the whole formula:
       ;; the slot may be nested in a LIST/fence (e.g. the cell opened at a
       ;; deletion gap).
       (formula-editor-replace-content
        state value :record (formula-edit-state-typing-record-pending state))
       (formula-editor-focus state (formula-edit-state-formula-or-error state)
                             path 1)
       (setf (formula-edit-state-typing state) ""
             (formula-edit-state-typing-path state) nil
             (formula-edit-state-pending-text state) "")
       t)
      (t
       (let ((base-path (formula-editor-adjacency-target state)))
         (multiple-value-bind (new new-index list-p added)
             (formula-editor-append-value (formula-node formula)
                                          base-path value nil package)
           (declare (ignore list-p added))
           (with-input-edit (state)
             (formula-edit-set-expression state new))
           (formula-editor-focus state
                                 (formula-edit-state-formula-or-error state)
                                 (append base-path (list new-index)) 1)
           (setf (formula-edit-state-typing state) ""
                 (formula-edit-state-typing-path state) nil
                 (formula-edit-state-pending-text state) "")
           t))))))

(defun formula-editor-insert-literal-symbol (state character)
  "Insert CHARACTER as a one-character math-symbol atom, never a TEXT run.

`/`, `,`, `;`, `:` and `?` are content characters (D10.2/D10.3): each becomes its
own math atom (so TeX's atom class still decides the spacing), and the next
character starts an adjacent factor instead of replacing it.  That is what keeps
`a/(b+c)` editable and `a,b` / `1,000` / `f(a,b)` from losing what was typed."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (current (formula-path-value (formula-node formula) path))
         (package (formula-expression-package formula path))
         (value (make-instance 'math-symbol
                               :arguments (list (string character)))))
    (cond
      ((formula-selection-paths state)
       (formula-rewrite-selection state value)
       (setf (formula-edit-state-typing state) ""
             (formula-edit-state-typing-path state) nil
             (formula-edit-state-pending-text state) "")
       t)
      ((formula-empty-value-p current)
       (formula-editor-replace-content
        state value :record (formula-edit-state-typing-record-pending state))
       (formula-editor-focus state (formula-edit-state-formula-or-error state)
                             path)
       (setf (formula-edit-state-typing state) ""
             (formula-edit-state-typing-path state) nil
             (formula-edit-state-pending-text state) ""
             (formula-edit-state-space-pending state) t)
       t)
      (t
       (let ((base-path (formula-editor-adjacency-target state)))
         (multiple-value-bind (new new-index list-p added)
             (formula-editor-append-value (formula-node formula)
                                          base-path value nil package)
           (declare (ignore list-p added))
           (with-input-edit (state)
             (formula-edit-set-expression state new))
           (formula-editor-focus state
                                 (formula-edit-state-formula-or-error state)
                                 (append base-path (list new-index)))
           (setf (formula-edit-state-typing state) ""
                 (formula-edit-state-typing-path state) nil
                 (formula-edit-state-pending-text state) ""
                 (formula-edit-state-space-pending state) t)
           t))))))

(defun formula-text-literal-character-p (character)
  "True when CHARACTER belongs inside an existing literal TEXT leaf.

TEXT is the engine's literal path (`\alpha`): letters, digits, CJK and spaces
extend it.  Syntax characters end the leaf and take their structural meaning,
so `\alpha+1` keeps `+1` as editable math instead of swallowing it into TEXT
(D10.3)."
  (not (member character '(#\+ #\- #\* #\/ #\^ #\_ #\= #\< #\>
                           #\! #\' #\′ #\° #\| #\( #\) #\[ #\] #\{ #\}
                           #\, #\; #\: #\?) :test #'char=)))

(defun formula-editor-start-factor (state text)
  "Start a new adjacent atom carrying TEXT after the current term."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (base-path (formula-editor-adjacency-target state))
         (base (formula-path-value (formula-node formula) base-path))
         (package (formula-expression-package formula base-path))
         (placeholder (empty)))
    (if (formula-empty-value-p base)
        ;; An empty slot is the insertion point itself; fill it.
        (progn
          (setf (formula-edit-state-typing state) ""
                (formula-edit-state-typing-path state) path
                (formula-edit-state-space-pending state) nil
                (formula-edit-state-pending-text state) "")
          (formula-editor-write-run state text :record (formula-edit-state-typing-record-pending state))
          t)
        (multiple-value-bind (new new-index list-p added)
            (formula-editor-append-value (formula-node formula)
                                         base-path placeholder nil package)
          (with-input-edit (state)
            (formula-edit-set-expression state new))
          (let ((new-path (append base-path (list new-index))))
            (formula-editor-focus state
                                  (formula-edit-state-formula-or-error state)
                                  new-path)
            ;; FORMULA-EDITOR-FOCUS resets the transient context; record the
            ;; left operand only after it.
            (setf (formula-edit-state-factor-active-p state) t
                  (formula-edit-state-factor-left-path state) base-path
                  (formula-edit-state-factor-left-value state) base
                  (formula-edit-state-factor-list-p state) list-p
                  (formula-edit-state-factor-args-added state) added
                  (formula-edit-state-space-pending state) nil
                  (formula-edit-state-typing state) ""
                  (formula-edit-state-typing-path state) new-path
                  (formula-edit-state-pending-text state) "")
            (formula-editor-write-run state text :record nil)
            t)))))

(defun formula-editor-start-factor-template (state name)
  "Insert template NAME as an adjacent factor of the current term.

Used for `a√x` / `a∑x` / `2√x`: only an EMPTY slot is filled in place.  A
non-empty atom (variable, number, literal punctuation, TEXT leaf) keeps its
content and gets the root/big operator as an adjacent factor — the typed
character must never replace the left operand (D10.1).  NAMEs `root3`/`root4`
stand for the indexed radicals (`∛`/`∜`)."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (base-path (formula-editor-adjacency-target state))
         (base (formula-path-value (formula-node formula) base-path))
         (package (formula-expression-package formula base-path))
         (placeholder (empty)))
    (if (formula-empty-value-p base)
        (cond
          ((string= name "root3") (formula-editor-insert-root state 3 :record (formula-edit-state-typing-record-pending state)))
          ((string= name "root4") (formula-editor-insert-root state 4 :record (formula-edit-state-typing-record-pending state)))
          (t (formula-typed-template state name (formula-edit-state-typing-record-pending state))))
        (multiple-value-bind (new new-index list-p added)
            (formula-editor-append-value (formula-node formula)
                                         base-path placeholder nil package)
          (declare (ignore list-p added))
          (with-input-edit (state)
            (formula-edit-set-expression state new))
          (let ((new-path (append base-path (list new-index))))
            (formula-editor-focus state
                                  (formula-edit-state-formula-or-error state)
                                  new-path)
            (formula-editor-clear-factor-context state)
            (cond
              ((string= name "root3") (formula-editor-insert-root state 3 :record (formula-edit-state-typing-record-pending state)))
              ((string= name "root4") (formula-editor-insert-root state 4 :record (formula-edit-state-typing-record-pending state)))
              (t (formula-typed-template state name nil)))
            t)))))

(defun formula-editor-clear-factor-context (state)
  "Forget the pending adjacent factor (word operator / template already settled)."
  (setf (formula-edit-state-factor-active-p state) nil
        (formula-edit-state-factor-left-path state) nil
        (formula-edit-state-factor-left-value state) nil
        (formula-edit-state-factor-list-p state) nil
        (formula-edit-state-factor-args-added state) 0)
  state)

(defun formula-editor-restore-factor (state expression)
  "Undo the temporary LIST append for the pending factor in EXPRESSION.

MC1c：EXPRESSION 是节点树；LIST 段的参数按节点路径参数取，重建回节点。"
  (let ((left-path (formula-edit-state-factor-left-path state))
        (left-value (formula-edit-state-factor-left-value state)))
    (cond
      ((not (formula-edit-state-factor-active-p state)) expression)
      ((formula-edit-state-factor-list-p state)
       (let* ((list-node (formula-path-value expression left-path))
              (count (formula-child-count list-node))
              (added (formula-edit-state-factor-args-added state))
              (keep (max 0 (- count added)))
              (args (loop for position below keep
                          collect (formula-child list-node position)))
              (trimmed (node-path-rebuild list-node args)))
         (node-path-replace expression left-path trimmed)))
      (t
       (node-path-replace expression left-path
                          (formula-editing-node left-value))))))

;;; ---------------------------------------------------------------------------
;;; 运算符：按优先级包住左操作数
;;; ---------------------------------------------------------------------------

(defun formula-editor-operator-head (character package)
  "Formula head for a single-character structural operator."
  (case character
    (#\/ "FRAC")
    (#\^ "SUP")
    (#\_ "SUB")
    (t (string character))))

(defun formula-editor-operator-precedence (character)
  (case character
    ((#\= #\< #\>) +formula-precedence-relation+)
    ((#\+ #\-) +formula-precedence-additive+)
    ((#\* #\/) +formula-precedence-multiplicative+)
    ((#\^ #\_) +formula-precedence-script+)
    (t +formula-precedence-additive+)))

(defun formula-editor-apply-binary-operator (state head precedence
                                             &key right-assoc scripts-p (linear t))
  "Wrap the correct left operand at HEAD (a form name) and focus the new slot."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (expression (formula-node formula))
         ;; An operator typed after a literal closing delimiter belongs to the
         ;; whole group (`f(x)` + `*` is f(x) times ..., not `)` times ...),
         ;; even when this is the first key of a fresh edit run.
         (target (if (or linear
                         (formula-literal-delimiter-value-p
                          (formula-path-value expression path)))
                     (formula-editor-wrap-target expression path precedence
                                                 :right-assoc right-assoc
                                                 :scripts-p scripts-p)
                     path))
         (target-value (formula-path-value expression target)))
    (unless (or (null target-value) (formula-empty-value-p target-value))
      (let* ((package (formula-expression-package formula target))
             (empty (empty))
             (new (formula-path-replace
                   expression target
                   (formula-node-for-head
                    (intern head package)
                    (list target-value empty)))))
        (with-input-edit (state)
          (formula-edit-set-expression state new))
        (formula-editor-reset-run state)
        (formula-editor-focus state
                              (formula-edit-state-formula-or-error state)
                              (append target (list 1)))
        (formula-editor-clear-factor-context state)
        t))))

(defun formula-editor-insert-unary-minus (state)
  "Insert (- (EMPTY)) at the focus and put the caret in its argument."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (current (formula-path-value (formula-node formula) path)))
    (when (formula-empty-value-p current)
      (let* ((package (formula-expression-package formula path))
             (new (formula-path-replace
                   (formula-node formula) path
                   (formula-editing-node
                    (list (intern "-" package)
                          (empty))))))
        (with-input-edit (state)
          (formula-edit-set-expression state new))
        (formula-editor-reset-run state)
        (formula-editor-focus state
                              (formula-edit-state-formula-or-error state)
                              (append path (list 0)))
        t))))

(defun formula-editor-type-binary-character (state character)
  "Handle `+ - * / ^ _ = < >` structurally."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (current (formula-path-value (formula-node formula) path)))
    (cond
      ;; Big operator body: `_`/`^` jump to the limit slots (existing behavior).
      ((formula-big-operator-script-path state character)
       (formula-editor-focus state
                             (formula-edit-state-formula-or-error state)
                             (formula-big-operator-script-path state character))
       (setf (formula-edit-state-typing state) ""
             (formula-edit-state-typing-path state) nil)
       t)
      ((formula-empty-value-p current)
       (case character
         (#\- (formula-editor-insert-unary-minus state))
         ;; A bare operator in an empty slot has no left operand; keep the slot.
         (t t)))
      ((char= character #\^)
       (formula-editor-apply-binary-operator state "SUP" +formula-precedence-script+
                                             :right-assoc t :scripts-p t
                                             :linear (not *formula-first-key-p*)))
      ((char= character #\_)
       (formula-editor-apply-binary-operator state "SUB" +formula-precedence-script+ :scripts-p t
                                             :linear (not *formula-first-key-p*)))
      ((char= character #\/)
       (formula-editor-apply-binary-operator state "FRAC" +formula-precedence-multiplicative+
                                             :linear (not *formula-first-key-p*)))
      ((char= character #\<)
       (formula-editor-insert-relation-atom state "<"))
      ((char= character #\>)
       (formula-editor-insert-relation-atom state ">"))
      ((char= character #\=)
       (formula-editor-insert-relation-atom state "="))
      (t
       (formula-editor-apply-binary-operator
        state (formula-editor-operator-head character
                                            (formula-expression-package
                                             formula path))
        (formula-editor-operator-precedence character)
        :linear (not *formula-first-key-p*))))))

(defun formula-editor-apply-word-operator (state text)
  "Close a word operator (`in`, `mod`, `subset`...) against its left operand."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (package (formula-expression-package
                   formula (formula-edit-state-path state)))
         (head (formula-word-operator-head text package))
         (precedence (formula-word-operator-precedence text)))
    (when (and head (formula-edit-state-factor-active-p state))
      (when (string-equal head "IN")
        (let ((expression (formula-editor-restore-factor
                           state (formula-node formula)))
              (left-path (formula-edit-state-factor-left-path state)))
          (return-from formula-editor-apply-word-operator
            (prog1
                (formula-editor-insert-relation-atom
                 state "in"
                 :expression expression
                 :path (if (formula-path-valid-p expression left-path)
                           left-path
                           (formula-edit-state-path state)))
              (setf (formula-edit-state-typing state) ""
                    (formula-edit-state-typing-path state) nil
                    (formula-edit-state-pending-text state) "")))))
      (let* ((expression (formula-editor-restore-factor
                          state (formula-node formula)))
             (left-path (formula-edit-state-factor-left-path state))
             (target (if (formula-path-valid-p expression left-path)
                         (formula-editor-wrap-target expression left-path
                                                     precedence)
                         left-path))
             (target-value (if (formula-path-valid-p expression target)
                               (formula-path-value expression target)
                               (formula-edit-state-factor-left-value state)))
             (empty (empty))
             (new (formula-path-replace
                   expression target
                   (formula-node-for-head
                    (intern head package)
                    (list target-value empty)))))
        (with-input-edit (state)
          (formula-edit-set-expression state new))
        (formula-editor-reset-run state)
        (formula-editor-focus state
                              (formula-edit-state-formula-or-error state)
                              (append target (list 1)))
        (formula-editor-clear-factor-context state)
        (setf (formula-edit-state-typing state) ""
              (formula-edit-state-typing-path state) nil
              (formula-edit-state-pending-text state) "")
        t))))

(defun formula-editor-apply-postfix (state name precedence)
  "Wrap the current operand in postfix form NAME (e.g. FACTORIAL)."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (expression (formula-node formula))
         (target (formula-editor-wrap-target expression path precedence
                                             :scripts-p t))
         (value (formula-path-value expression target)))
    (unless (or (null value) (formula-empty-value-p value))
      (let* ((new (formula-path-replace
                   expression target
                   (if (string-equal name "FACTORIAL")
                       (factorial value)
                       (formula-node-for-head
                        (intern name (formula-expression-package formula target))
                        (list value))))))
        (with-input-edit (state)
          (formula-edit-set-expression state new))
        (formula-editor-reset-run state)
        (formula-editor-focus state
                              (formula-edit-state-formula-or-error state)
                              target)
        (setf (formula-edit-state-last-postfix-path state) target
              (formula-edit-state-last-postfix-value state) value)
        (formula-editor-clear-factor-context state)
        t))))

(defun formula-editor-apply-fixed-script (state kind content)
  "Wrap the current operand in SUP/SUB with fixed CONTENT (unicode scripts)."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (expression (formula-node formula))
         (target (formula-editor-wrap-target expression path +formula-precedence-script+
                                             :scripts-p t
                                             :right-assoc (eq kind :sup)))
         (value (formula-path-value expression target)))
    (unless (or (null value) (formula-empty-value-p value))
      (let* ((new (formula-path-replace
                   expression target
                   (ecase kind
                     (:sup (sup value (formula-editing-node content)))
                     (:sub (sub value (formula-editing-node content)))))))
        (with-input-edit (state)
          (formula-edit-set-expression state new))
        (formula-editor-reset-run state)
        (formula-editor-focus state
                              (formula-edit-state-formula-or-error state)
                              target)
        (formula-editor-clear-factor-context state)
        t))))

(defun formula-editor-upgrade-relation (state character)
  "Upgrade a just-typed relation atom: `<` + `=` -> `leq`, `>` + `=` -> `geq`,
`-` + `>` -> `rightarrow`.

Only fires while the operator's right slot is still the focused empty slot, so
`a<b` followed by `=` still means `a<b` then `=`.  Relations are flat atoms now:
the upgrade swaps the atom in place (and turns the binary minus into a flat
`(seq a (var \"rightarrow\") □)`).
"
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state)))
    (when path
      (let* ((parent-path (butlast path))
             (parent (formula-path-value (formula-node formula)
                                         parent-path))
             (head (formula-form-head-name parent))
             (current (formula-editor-current-node state))
             (index (first (last path))))
        (when (formula-empty-value-p current)
          (cond
            ;; 平坦序列 [关系原子, 空槽]: swap the atom.
            ((and (formula-sequence-node-p parent)
                  (plusp index)
                  (eql index (1- (formula-child-count parent))))
             (let* ((atom (formula-child parent (1- index)))
                    (name (formula-relation-atom-name atom))
                    (replacement
                      (cond
                        ((and (char= character #\=) (string= name "<")) "leq")
                        ((and (char= character #\=) (string= name ">")) "geq")
                        (t nil))))
               (when replacement
                 (let ((new (formula-path-replace
                             (formula-node formula) parent-path
                             (node-from-arguments
                              parent
                              (let ((arguments (copy-seq (node-arguments parent))))
                                (setf (nth (1- index) arguments)
                                        (formula-editor-relation-atom replacement formula path))
                                arguments)))))
                   (with-input-edit (state)
                     (formula-edit-set-expression state new))
                   (formula-editor-focus
                    state (formula-edit-state-formula-or-error state) path)
                   t))))
            ;; `-` + `>`: binary minus with an empty right slot -> flat arrow.
            ((and (string= head "-")
                  (eql index 1)
                  (= 2 (formula-child-count parent)))
             (when (char= character #\>)
               (let* ((content (formula-child parent 0))
                      (new (formula-path-replace
                            (formula-node formula) parent-path
                            (seq content
                                 (formula-editor-relation-atom
                                  "rightarrow" formula path)
                                 (empty)))))
                 (with-input-edit (state)
                   (formula-edit-set-expression state new))
                 (formula-editor-focus
                  state (formula-edit-state-formula-or-error state)
                  (append parent-path (list 2)))
                 t)))
            (t nil)))))))

(defun formula-editor-upgrade-factorial (state character)
  "Turn `a!` + `=` into `a != □` (flat: `(seq a (var \"neq\") □)`) while `!`
was the last keystroke."
  (let ((path (formula-edit-state-last-postfix-path state))
        (value (formula-edit-state-last-postfix-value state)))
    ;; The postfix may be at the formula root, whose path is NIL; VALUE is the
    ;; “there is a live postfix” marker.
    (when (and value (char= character #\=))
      (let* ((formula (formula-edit-state-formula-or-error state))
             (expression (formula-node formula)))
        (when (and (formula-path-valid-p expression path)
                   (let ((current (formula-path-value expression path)))
                     (and (formula-tree-p current)
                          (string= "FACTORIAL"
                                   (or (formula-form-head-name current) ""))
                          (node-equal (formula-child current 0)
                                      (formula-editing-node value))))
          (let* ((new (formula-path-replace
                       expression path
                       (seq (formula-child (formula-path-value expression path) 0)
                            (formula-editor-relation-atom
                             "neq" formula path)
                            (empty)))))
            (with-input-edit (state)
              (formula-edit-set-expression state new))
            (formula-editor-focus state
                                  (formula-edit-state-formula-or-error state)
                                  (append path (list 2)))
            (setf (formula-edit-state-last-postfix-path state) nil
                  (formula-edit-state-last-postfix-value state) nil)
            t)))))))

;;; ---------------------------------------------------------------------------
;;; 定界符
;;; ---------------------------------------------------------------------------

(defun formula-editor-find-fence (state kind)
  "Path of the nearest fence of KIND that strictly contains the focus."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (expression (formula-node formula))
         (path (formula-edit-state-path state)))
    (labels ((ancestors (path)
               (when path
                 (cons (butlast path) (ancestors (butlast path))))))
      (loop for candidate in (ancestors path)
            for value = (formula-path-value expression candidate)
            when (and (formula-fence-expression-p value)
                      (formula-fence-matches-kind-p value kind))
              return (values candidate t)))))

(defun formula-typed-by-typing (state text)
  "Parse TEXT by driving the incremental engine in a scratch view state.

This is the paste/import path that keeps a single typed front end: instead of
the old whole-string parser, a throw-away formula is filled key by key (with the
paired-FENCE mode enabled, which is what an imported text means) and finalized;
the resulting expression is returned, or NIL when the run is incomplete."
  (let* ((formula-object (formula-edit-state-formula-or-error state))
         (empty (empty))
         (formula (make-math-formula empty))
         (scratch (ensure-formula-edit-state (api:make-view-state)))
         (*formula-auto-pair-delimiters-p* t))
    (formula-editor-focus scratch formula nil)
    (loop for character across text
          do (formula-editor-type-character scratch character))
    ;; An unreadable tail (`a,`) leaves PENDING-TEXT set; finalize clears it
    ;; while committing only the readable prefix, which would silently import
    ;; `A` from `a,`.  Treat both the pre- and post-finalize pending run as an
    ;; incomplete parse.
    (let ((pending-before (formula-edit-state-pending-text scratch)))
      (commit-formula-token scratch)
      (unless (or (plusp (length pending-before))
                  (plusp (length (formula-edit-state-pending-text scratch))))
        (formula-expression (formula-edit-state-formula scratch))))))

(defun formula-editor-insert-literal-delimiter (state character)
  "Insert CHARACTER as a one-character delimiter atom, without pairing it.

This is the development/debugging path selected when
`*FORMULA-AUTO-PAIR-DELIMITERS-P*` is NIL.  Each key is one visible atom:
typing `f(x` leaves `(LIST F (LDELIM \"(\") X)`, and the closing `)` only
appears when the user presses it.  LDELIM is a normal form whose character noad
carries this document path, so the caret has real geometry."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (character (formula-canonical-delimiter character))
         (base-path (if *formula-first-key-p*
                        (formula-edit-state-path state)
                        (formula-editor-adjacency-target state)))
         (base (formula-path-value (formula-node formula) base-path))
         (package (formula-expression-package formula base-path))
         (value (ldelim (string character))))
    (cond
      ((formula-empty-value-p base)
       (let ((new (formula-path-replace (formula-node formula)
                                        base-path value)))
         (with-input-edit (state)
           (formula-edit-set-expression state new))
         (formula-editor-focus state
                               (formula-edit-state-formula-or-error state)
                               base-path)
         (formula-editor-clear-factor-context state)
         (setf (formula-edit-state-space-pending state) nil
               (formula-edit-state-typing state) ""
               (formula-edit-state-typing-path state) nil)
         t))
      (t
       (multiple-value-bind (new new-index list-p added)
           (formula-editor-append-value (formula-node formula)
                                        base-path value nil package)
         (declare (ignore list-p added))
         (with-input-edit (state)
           (formula-edit-set-expression state new))
         (let ((new-path (append base-path (list new-index))))
           (formula-editor-focus state
                                 (formula-edit-state-formula-or-error state)
                                 new-path))
         (formula-editor-clear-factor-context state)
         (setf (formula-edit-state-space-pending state) nil
               (formula-edit-state-typing state) ""
               (formula-edit-state-typing-path state) nil)
         t)))))

(defun formula-editor-open-fence-at (state character)
  "Open a paired fence at the current term, or fill the focused empty slot.

An empty slot (the denominator after `/`, the right side after `+`) is filled;
a non-empty term gets the fence as an adjacent factor, so `a/(b+c)` works and
`a/b(` still means “next to the fraction” rather than “inside the denominator”.
"
  (let* ((formula (formula-edit-state-formula-or-error state))
         (kind (formula-fence-kind-for-character character))
         (base-path (if *formula-first-key-p*
                        (formula-edit-state-path state)
                        (formula-editor-adjacency-target state)))
         (base (formula-path-value (formula-node formula) base-path))
         (package (formula-expression-package formula base-path))
         (fence (fence kind (empty))))
    (cond
      ((null kind) nil)
      ((formula-empty-value-p base)
       (let ((new (formula-path-replace (formula-node formula)
                                        base-path fence)))
         (with-input-edit (state)
           (formula-edit-set-expression state new))
         (formula-editor-focus state
                               (formula-edit-state-formula-or-error state)
                               (append base-path (list 1)))
         (formula-editor-clear-factor-context state)
         (setf (formula-edit-state-space-pending state) nil)
         t))
      (t
       (multiple-value-bind (new new-index list-p added)
           (formula-editor-append-value (formula-node formula)
                                        base-path fence nil package)
         (declare (ignore list-p added))
         (with-input-edit (state)
           (formula-edit-set-expression state new))
         (let ((new-path (append base-path (list new-index))))
           (formula-editor-focus state
                                 (formula-edit-state-formula-or-error state)
                                 (append new-path (list 1))))
         (formula-editor-clear-factor-context state)
         (setf (formula-edit-state-space-pending state) nil
               (formula-edit-state-typing state) ""
               (formula-edit-state-typing-path state) nil)
         t)))))

(defun formula-editor-close-fence-structural (state character)
  "Close the nearest matching fence; double bars need two closing `|` keys."
  (let ((kind (formula-closing-fence-kind character)))
    (when kind
      (multiple-value-bind (fence-path found-p)
          (formula-editor-find-fence state kind)
        (when found-p
          (let* ((formula (formula-edit-state-formula-or-error state))
                 (value (formula-path-value (formula-node formula)
                                            fence-path))
                 (double-bar (eq (formula-fence-kind value) :double-bar))
                 (group (eq (formula-fence-kind value) :none)))
            (cond
              ;; `{…}` is a transparent group: removing the fence node on `}`
              ;; keeps the expression tree identical to `{a+b}^2` -> (+ a b).
              (group
               (let* ((content (formula-fence-content value))
                      (new (formula-path-replace
                            (formula-node formula) fence-path content)))
                 (with-input-edit (state)
                   (formula-edit-set-expression state new))
                 (formula-editor-reset-run state)
                 (formula-editor-focus state
                                       (formula-edit-state-formula-or-error state)
                                       fence-path)
                 (setf (formula-edit-state-typing state) ""
                       (formula-edit-state-typing-path state) nil)
                 t))
              ((and double-bar
                    (not (formula-edit-state-pending-double-bar-close state)))
               (setf (formula-edit-state-pending-double-bar-close state) t)
               t)
              (t
               (setf (formula-edit-state-pending-double-bar-close state) nil)
               (let* ((next (formula-next-content-sibling-path formula
                                                               fence-path))
                      (next-empty
                        (and next
                             (formula-empty-value-p
                              (formula-path-value (formula-node formula)
                                                  next))
                             next)))
                 (formula-editor-focus state formula (or next-empty fence-path)))
               (setf (formula-edit-state-typing state) ""
                     (formula-edit-state-typing-path state) nil
                     (formula-edit-state-pending-text state) "")
               t))))))))

(defun formula-editor-double-bar-upgrade (state)
  "Turn the empty `| |` fence into a norm (double-bar)."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state)))
    (when path
      (let* ((parent-path (butlast path))
             (parent (formula-path-value (formula-node formula)
                                         parent-path)))
        (when (and (formula-fence-expression-p parent)
                   (eq (formula-fence-kind parent) :bar)
                   (formula-empty-value-p (formula-fence-content parent)))
          (let* ((new (formula-path-replace
                       (formula-node formula) parent-path
                       (fence :double-bar (empty)))))
            (with-input-edit (state)
              (formula-edit-set-expression state new))
            (formula-editor-focus state
                                  (formula-edit-state-formula-or-error state)
                                  (append parent-path (list 1)))
            t))))))

;;; ---------------------------------------------------------------------------
;;; 字符分类（Unicode 输入）
;;; ---------------------------------------------------------------------------

(defun formula-unicode-script-character (character)
  "Classify superscript/subscript characters.

Returns (values KIND CONTENT) for a digit/letter, (values :SIGN KIND SIGN) for a
sign, or NIL.  CONTENT for a letter is its lower-case spelling (a string); the
caller interns it in the formula's package."
  (cond
    ((assoc character +unicode-superscript-digits+)
     (values :sup (cdr (assoc character +unicode-superscript-digits+))))
    ((assoc character +unicode-superscript-letters+)
     (values :sup (cdr (assoc character +unicode-superscript-letters+))))
    ((assoc character +unicode-subscript-digits+)
     (values :sub (cdr (assoc character +unicode-subscript-digits+))))
    ((assoc character +unicode-subscript-letters+)
     (values :sub (cdr (assoc character +unicode-subscript-letters+))))
    ((member character '(#\⁻ #\₋))
     (values :sign :sup "-"))
    ((member character '(#\⁺ #\₊))
     (values :sign :sub "+"))
    (t nil)))

(defun formula-unicode-superscript-or-subscript-p (character)
  (multiple-value-bind (kind content sign)
      (formula-unicode-script-character character)
    (declare (ignore content sign))
    (not (null kind))))

(defun formula-editor-handle-unicode-script (state character)
  "Handle a superscript/subscript character; return true when consumed."
  (multiple-value-bind (kind content sign)
      (formula-unicode-script-character character)
    (cond
      ((null kind) nil)
      ((eq kind :sign)
       ;; Positive signs are dropped (`x⁺²` is x²); a negative waits for the
       ;; digit/letter that follows.
       (setf (formula-edit-state-script-sign state)
             (and (string= sign "-") (cons content "-")))
       (formula-editor-flush-typing state)
       t)
      (t
       (let ((pending (formula-edit-state-script-sign state)))
         (setf (formula-edit-state-script-sign state) nil)
         (formula-editor-flush-typing state)
         (let* ((formula (formula-edit-state-formula-or-error state))
                (path (formula-edit-state-path state))
                (package (formula-expression-package formula path))
                (value (cond
                         ((numberp content)
                          (if (and pending (string= (cdr pending) "-")
                                   (not (eq (car pending) :plus)))
                              (- content)
                              content))
                         ((stringp content)
                          (formula-typed-identifier content package))
                         (t content))))
           (declare (ignore sign))
           (formula-editor-apply-fixed-script
            state (if (eq kind :sign) :sup kind) value)))
       t))))(defun formula-editor-unicode-operator-character (character)
  "Map visually equivalent Unicode operator spellings to their ASCII key."
  (cond
    ((member character '(#\× #\· #\⋅ #\∗)) #\*)
    ((member character '(#\÷ #\∕)) #\/)
    ((char= character #\−) #\-)
    (t nil)))

(defun formula-editor-symbol-atom-character-p (character)
  "True when CHARACTER names a Unicode math symbol the tables know."
  (and (plusp (length (formula-symbol-name-for-character character)))
       t))

(defun formula-symbol-name-for-character (character)
  "The TeXmacs symbol name for CHARACTER, or NIL."
  (when character
    (gethash (char-code character) +unicode-character-symbol-names+)))

;;; ---------------------------------------------------------------------------
;;; 主入口：普通字符
;;; ---------------------------------------------------------------------------

(defun formula-editor-text-leaf-insert-p (state current)
  "True when the caret is inside a (TEXT …) leaf and should insert literally."
  (multiple-value-bind (text kind) (formula-text-leaf-value current)
    (declare (ignore kind))
    (let ((offset (and text (formula-text-offset state text))))
      (and text
           (or (plusp offset)
               (and (= offset (length text))
                    (or (plusp (length text))
                        (equal (formula-edit-state-path state)
                               (formula-edit-state-text-entry state)))))))))

(defun formula-editor-insert-text-character (state current character)
  (multiple-value-bind (text kind) (formula-text-leaf-value current)
    (declare (ignore kind))
    (let* ((offset (formula-text-offset state text))
           (new-text (concatenate 'string
                                  (subseq text 0 offset)
                                  (string character)
                                  (subseq text offset)))
           (new-value (formula-rebuild-text-leaf current new-text))
           (path (formula-edit-state-path state)))
      (formula-editor-replace-content
       state new-value :record (and (formula-edit-state-typing-record-pending state)
                                  (not (formula-edit-state-text-run state))))
      (formula-editor-focus state
                            (formula-edit-state-formula-or-error state)
                            path (1+ offset))
      (setf (formula-edit-state-typing state) ""
            (formula-edit-state-typing-path state) nil
            (formula-edit-state-text-run state) t
            (formula-edit-state-delete-run state) nil
            (formula-edit-state-space-pending state) nil)
      t)))

(defun formula-editor-insert-before-cell-p (state current)
  "True when content typed at the caret starts a NEW cell in front of CURRENT.

The caret sits on the left edge of the cell a Backspace just exposed
(`ATOM-CARET-START-P`, offset 0) inside a LIST: the typed content belongs in the
removed cell's slot, so it must not replace the cell to its right.  The rule is
about the caret position, not about the character class or the cell kind: the
next cell may be a variable, identifier, number, TEXT/UPRIGHT, operator glyph
or a compound node, and the typed content may be an atom (letter, digit or
symbol-table glyph) or literal content (backslash, slash or punctuation)
(user 2026-12-27: `d' after deleting an upright `d' swallowed `t').

An `(EMPTY)` slot already *is* the removed cell's slot, so typing fills it in
place instead of inserting another cell before it."
  (let ((path (formula-edit-state-path state)))
    (and (formula-edit-state-atom-caret-start-p state)
         (zerop (or (formula-edit-state-offset state) 0))
         (not (formula-empty-value-p current))
         (if (null path)
             ;; A two-cell sequence collapses to its remaining cell (the
             ;; formula root).  The deleted slot is the root cell's left edge:
             ;; turn the root back into a sequence with a fresh cell in front.
             (not (and (or (consp current) (formula-tree-p current))
                       (string-equal "LIST"
                                     (formula-form-head-name current))))
             (and (integerp (first (last path)))
                  (let ((parent (formula-path-value
                                 (formula-node
                                  (formula-edit-state-formula-or-error state))
                                 (butlast path))))
                    (and parent
                         (or (consp parent) (formula-tree-p parent))
                         (string-equal "LIST" (formula-form-head-name parent)))))))))

(defun formula-editor-insert-empty-before-cell (state)
  "Insert a fresh (EMPTY) cell in front of the focused cell and focus it.

Used at a deletion gap: the next character (atom or literal content) is then
typed into this cell instead of replacing the cell that took the deleted one's
place.  Returns the new cell's path."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state)))
    (if (null path)
        ;; The sequence collapsed to a root cell; wrap it back into a LIST
        ;; with the new cell at index 0.
        (let ((new-root (seq (empty) (formula-node formula)))
              (new-path (list 0)))
          (with-input-edit (state)
            (formula-edit-set-expression state new-root))
          (formula-editor-focus state
                                (formula-edit-state-formula-or-error state)
                                new-path)
          (setf (formula-edit-state-atom-caret-start-p state) nil
                (formula-edit-state-typing state) ""
                (formula-edit-state-typing-path state) new-path
                (formula-edit-state-pending-text state) "")
          new-path)
        (let* ((parent-path (butlast path))
               (index (first (last path)))
               (parent (formula-path-value (formula-node formula) parent-path))
               (children (loop for position below (formula-child-count parent)
                               collect (formula-child parent position)))
               (rebuilt (node-path-rebuild
                         parent
                         (append (subseq children 0 index)
                                 (list (empty))
                                 (subseq children index))))
               (new-path (append parent-path (list index))))
          (with-input-edit (state)
            (formula-edit-set-expression
             state
             (node-path-replace (formula-node formula) parent-path rebuilt)))
          (formula-editor-focus state
                                (formula-edit-state-formula-or-error state)
                                new-path)
          (setf (formula-edit-state-atom-caret-start-p state) nil
                (formula-edit-state-typing state) ""
                (formula-edit-state-typing-path state) new-path
                (formula-edit-state-pending-text state) "")
          new-path))))

(defun formula-editor-insert-atom-in-front (state text)
  "Insert a fresh cell in front of the focused cell and type TEXT into it."
  (formula-editor-insert-empty-before-cell state)
  (formula-editor-write-run state text :record nil)
  t)

(defun formula-editor-open-insertion-gap (state)
  "Open a fresh cell at the deletion gap and focus it; NIL when not at a gap.

Content characters handled outside FORMULA-EDITOR-INSERT-ATOM-CHARACTER (the
literal backslash, slash and punctuation) call this first so they land in the
removed cell's slot like ordinary atoms instead of growing beside the cell that
took its place."
  (let ((current (ignore-errors (formula-editor-current-node state))))
    (when (and current (formula-editor-insert-before-cell-p state current))
      (formula-editor-insert-empty-before-cell state)
      t)))

(defun formula-editor-insert-atom-character (state character)
  "Insert an ordinary atom character, extending or starting the local run."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (current (formula-path-value (formula-node formula) path))
         (text (string character))
         (run (formula-editor-run-text state))
         (number-run (and run (formula-number-prefix-state run))))
    (cond
      ;; A variant/completion just replaced the atom: the next character starts
      ;; an adjacent factor (`a' Tab -> alpha, then `x' -> alpha x), instead of
      ;; replacing the symbol the user just chose.
      ((formula-edit-state-replace-adjacent-p state)
       (setf (formula-edit-state-replace-adjacent-p state) nil)
       (formula-editor-start-factor state text))
      ;; A space separates tokens: the next atom is adjacent, never a replacement.
      ((formula-edit-state-space-pending state)
       (formula-editor-start-factor state text))
      ;; Continue the current identifier (`ab`, `theta`, `x2`).
      ((and run
            (formula-typed-identifier-run-p run)
            (or (alpha-char-p character)
                (digit-char-p character)
                (char= character #\\)))
       (formula-editor-write-run state (concatenate 'string run text)
                                 :record nil)
       t)
      ;; Continue a number/decimal/exponent run (`12`, `3.14`, `1e-3`).
      ((and number-run
            (or (digit-char-p character)
                (member character '(#\. #\e #\E #\+ #\-) :test #'char=)))
       (formula-editor-write-run state (concatenate 'string run text)
                                 :record nil)
       t)
      ;; `2e` + `x`: the e was not an exponent after all; it belongs to the next
      ;; identifier (`2ex` => 2 · ex).
      ((and run (eq number-run :pending) (alpha-char-p character))
       (multiple-value-bind (prefix remainder)
           (formula-number-complete-prefix run)
         (when prefix
           (formula-editor-write-run state prefix :record nil))
         (formula-editor-start-factor
          state (concatenate 'string remainder text)))
       t)
      ;; An atom typed on the left edge of the cell a Backspace exposed starts a
      ;; NEW cell in front of it (`dt' minus `d', typing `d'; same for digits
      ;; and symbol-table glyphs).
      ((formula-editor-insert-before-cell-p state current)
       (formula-editor-insert-atom-in-front state text))
      ;; A number followed by a letter is adjacency (`2x`), not a new number.
      ((and (if (formula-tree-p current)
                (typep current 'math-number)
                (numberp current))
            (alpha-char-p character)
            (not (member character '(#\e #\E) :test #'char=)))
       (formula-editor-start-factor state text))
      ;; EMPTY and textual atoms (TEXT/UPRIGHT) are replaced, not grown beside:
      ;; typing `z` on a focused (TEXT "abc") at offset 0 replaces the cell.
      ((formula-atomic-value-p current)
       (formula-editor-write-run state text :record (formula-edit-state-typing-record-pending state))
       t)
      ;; Other compound cells (fences, fractions, lists, matrices) grow a new
      ;; adjacent factor.
      ((not (formula-atomic-value-p current))
       (formula-editor-start-factor state text))
      ;; Symbols/numbers without a live run start a fresh token here.
      (t
       (formula-editor-write-run state text :record (formula-edit-state-typing-record-pending state))
       t))))

;;; ---------------------------------------------------------------------------
;;; public entry points
;;; ---------------------------------------------------------------------------

(defun commit-formula-token (state)
  "Commit the local typed run at a boundary (space, operator, leave).

MI3.1：token 分类由纯函数 CLASSIFY-FORMULA-TOKEN（BOUNDARY-P T）给出；本函数
只执行分类结果，是 token 的**单一 finalize 入口**。MI3.3 起一次 commit 结束
这段 token：提交成功后 typing/typing-path 清空（数字待续分支除外，余文已经作为
新 token 开始键入）。Returns :WORD when it built a word operator, :TEMPLATE
when a template took over, :VALUE when a normal token/value was committed, or
:PENDING.  The function is idempotent: it clears the run before committing, so
the focus change made by a template cannot finalize the same run twice."
  (let ((typing (formula-edit-state-typing state))
        (typing-path (formula-edit-state-typing-path state))
        (path (formula-edit-state-path state)))
    (when (and (stringp typing)
               (plusp (length typing))
               (equal typing-path path))
      (let ((text (string-trim '(#\Space #\Tab) typing)))
        (setf (formula-edit-state-typing state) ""
              (formula-edit-state-typing-path state) nil
              (formula-edit-state-pending-text state) "")
        (when (plusp (length text))
          (let* ((formula (formula-edit-state-formula-or-error state))
                 (package (formula-expression-package formula path))
                 (token (classify-formula-token
                         text
                         :package package
                         :factor-active-p
                         (formula-edit-state-factor-active-p state)
                         :boundary-p t))
                 (result
                   (case (formula-input-token-kind token)
                     (:word-operator
                      (formula-editor-apply-word-operator state text)
                      :WORD)
                     (:template
                      (formula-typed-template
                       state (formula-input-token-template token) nil)
                      (formula-editor-clear-factor-context state)
                      :TEMPLATE)
                     (:number-pending
                      ;; `2e`/`3.` at a boundary: commit the complete prefix and
                      ;; let the remainder start its own token (`2e` -> 2 · e).
                      (let ((prefix (formula-input-token-value token))
                            (remainder (formula-input-token-remainder token)))
                        (when prefix
                          (formula-editor-write-run state prefix :record nil))
                        (loop for character across remainder
                              do (formula-editor-type-character
                                  state character))
                        (formula-editor-clear-factor-context state)
                        :VALUE))
                     (t
                      (let ((value (formula-input-token-value token)))
                        (when value
                          (formula-editor-write-token-value
                           state text value nil))
                        (formula-editor-clear-factor-context state)
                        (if value :VALUE :PENDING))))))
            ;; 一次 commit 结束这段 token；旧实现把 TEXT 留在 TYPING 里当“当前
            ;; 显示 token”，FLUSH-TYPING 于是每次导航都重复提交同一段。
            (unless (eq result :number-pending)
              (formula-editor-reset-typing state)
              (setf (formula-edit-state-pending-text state) ""))
            result))))))

(defun formula-editor-type-character-body (state character)
  "Type CHARACTER into STATE's focused cell as an incremental structural edit.

This replaces MI1's whole-run reparse.  Every branch either edits one leaf or
wraps one explicit subexpression; no branch reparses the formula from text.
"
  (formula-editor-reset-completion state)
  (setf (formula-edit-state-pending-text state) "")
  ;; A pending Unicode sign (⁻/₊) only survives one key.
  (let ((script-sign (formula-edit-state-script-sign state)))
    (when (and script-sign
               (not (formula-unicode-superscript-or-subscript-p character)))
      (setf (formula-edit-state-script-sign state) nil)))
  ;; Two-key relations upgrade before they become a fresh operator.
  (when (formula-editor-upgrade-relation state character)
    (when (char= character #\=)
      (setf (formula-edit-state-last-postfix-path state) nil
            (formula-edit-state-last-postfix-value state) nil))
    (return-from formula-editor-type-character-body t))
  (when (formula-editor-upgrade-factorial state character)
    (return-from formula-editor-type-character-body t))
  (setf (formula-edit-state-last-postfix-path state) nil
        (formula-edit-state-last-postfix-value state) nil)
  ;; A character range is replaced by the typed character (not a structural
  ;; selection); this must run before the cell-selection/wrap branch.
  (when (nth-value
         1
         (formula-editor-splice-character-range
          state (string character)
          :record (formula-edit-state-typing-record-pending state)))
    (setf (formula-edit-state-typing state) ""
          (formula-edit-state-typing-path state) nil
          (formula-edit-state-text-run state) t
          (formula-edit-state-delete-run state) nil
          (formula-edit-state-space-pending state) nil)
    (return-from formula-editor-type-character-body t))
  ;; A structural selection is replaced by the literal character, not wrapped
  ;; into a fraction/operator: `/` and `\` are always content now.
  (when (and (formula-selection-paths state)
             (member character '(#\\ #\/) :test #'char=))
    (return-from formula-editor-type-character-body
      (formula-editor-insert-literal-character state character)))
  ;; A selection wraps instead of typing into its first cell.
  (when (formula-selection-paths state)
    (cond
      ((formula-structure-operator-kind character)
       (formula-editor-wrap-selection
        state (formula-structure-operator-kind character)))
      ((formula-structure-binary-character-p character)
       (formula-editor-wrap-selection-binary state character))
      ((and *formula-auto-pair-delimiters-p*
            (formula-structure-opening-character-p character))
       (formula-editor-wrap-selection-fence state character))
      ((and (not *formula-auto-pair-delimiters-p*)
            (or (formula-structure-opening-character-p character)
                (formula-structure-closing-character-p character)))
       ;; Literal mode: a delimiter replaces the selection with its literal
       ;; one-character atom; it must not silently build a paired FENCE.
       (let* ((formula (formula-edit-state-formula-or-error state))
              (package (formula-expression-package
                        formula (formula-edit-state-path state))))
         (formula-rewrite-selection
          state (formula-literal-delimiter-form character package)))
       (setf (formula-edit-state-typing-record-pending state) nil)
       (setf (formula-edit-state-typing state) ""
             (formula-edit-state-typing-path state) nil))
      (t
       (let ((value (formula-editor-run-value state (string character))))
         (when value
           (formula-rewrite-selection state value)
           (setf (formula-edit-state-typing-record-pending state) nil)
           (setf (formula-edit-state-typing state) (string character)
                 (formula-edit-state-typing-path state)
                 (formula-edit-state-path state))))))
    (return-from formula-editor-type-character-body t))
  ;; Literal text leaf: only literal characters extend it.  An operator or
  ;; delimiter ends the TEXT run and takes its structural meaning (`\alpha+1`).
  ; swallow-debt: 当前公式节点探测失败会改变键入路径；需报告
  (let ((current (ignore-errors (formula-editor-current-node state))))
    (when (and current
               (formula-editor-text-leaf-insert-p state current)
               (formula-text-literal-character-p character))
      (return-from formula-editor-type-character-body
        (formula-editor-insert-text-character state current character))))
  ;; `\` stays literal TEXT; `/` is a one-character math atom, never a fraction
  ;; or a TEXT run that swallows the rest of the formula (D10.3).
  (when (char= character #\\) 
    (formula-editor-open-insertion-gap state)
    (return-from formula-editor-type-character-body
      (formula-editor-insert-literal-character state character)))
  (when (char= character #\/)
    (formula-editor-open-insertion-gap state)
    (return-from formula-editor-type-character-body
      (formula-editor-insert-literal-symbol state character)))
  (let ((character (formula-canonical-delimiter character)))
    (cond
      ;; `1e-` / `2e+`: the sign belongs to the pending exponent, not to a
      ;; binary subtraction/addition.
      ((and (member character '(#\+ #\-) :test #'char=)
            (let ((run (formula-editor-run-text state)))
              (and run (eq (formula-number-prefix-state run) :pending))))
       (formula-editor-write-run
        state (concatenate 'string (formula-editor-run-text state)
                           (string character))
        :record nil)
       t)
      ;; Space is only a separator: it ends the token and arms Tab to insert
      ;; an explicit (SPACING :SPACE); the next atom itself stays adjacent.
      ((member character '(#\Space #\Tab) :test #'char=)
       (let ((result (commit-formula-token state)))
         (unless (member result '(:WORD :TEMPLATE) :test #'eq)
           ; swallow-debt: 当前公式节点探测失败会改变键入路径；需报告
           (let ((current (ignore-errors (formula-editor-current-node state))))
             (unless (or (null current) (formula-empty-value-p current))
               (setf (formula-edit-state-space-pending state) t)))))
       t)
      ;; Explicit structural operators.
      ((member character '(#\+ #\- #\* #\/ #\^ #\_ #\= #\< #\>) :test #'char=)
       (commit-formula-token state)
       (formula-editor-type-binary-character state character)
       t)
      ((char= character #\!)
       (commit-formula-token state)
       (formula-editor-apply-postfix state "FACTORIAL" +formula-precedence-postfix+)
       t)
      ((member character '(#\' #\′) :test #'char=)
       (commit-formula-token state)
       (formula-editor-apply-fixed-script
        state :sup
        (intern "PRIME" (formula-expression-package
                        (formula-edit-state-formula-or-error state)
                        (formula-edit-state-path state))))
       t)
      ((char= character #\°)
       (commit-formula-token state)
       (formula-editor-apply-fixed-script
        state :sup
        (intern "DEGREE" (formula-expression-package
                         (formula-edit-state-formula-or-error state)
                         (formula-edit-state-path state))))
       t)
      ;; Unicode superscript/subscript.
      ((formula-unicode-superscript-or-subscript-p character)
       (formula-editor-handle-unicode-script state character)
       t)
      ;; `|` opens, upgrades `| |` to a norm, or closes the enclosing bars.
      ((char= character #\|)
       (commit-formula-token state)
       (if *formula-auto-pair-delimiters-p*
           (cond
             ((formula-editor-double-bar-upgrade state) t)
             ((formula-editor-close-fence-structural state character) t)
             (t (formula-editor-open-fence-at state character) t))
           (progn
             (formula-editor-insert-literal-delimiter state character)
             t)))
      ;; Paired delimiters, or one literal delimiter atom per key in literal mode.
      ((formula-structure-opening-character-p character)
       (commit-formula-token state)
       (if *formula-auto-pair-delimiters-p*
           (formula-editor-open-fence-at state character)
           (formula-editor-insert-literal-delimiter state character))
       t)
      ((formula-structure-closing-character-p character)
       (commit-formula-token state)
       (if *formula-auto-pair-delimiters-p*
           (formula-editor-close-fence-structural state character)
           (formula-editor-insert-literal-delimiter state character))
       t)
      ;; Literal punctuation is content, not a separator: `a,b`, `1,000` and
      ;; `f(a,b)` must keep the comma and both sides (D10.2).
      ((member character '(#\, #\; #\: #\?) :test #'char=)
       (commit-formula-token state)
       (formula-editor-open-insertion-gap state)
       (formula-editor-insert-literal-symbol state character)
       t)
      ;; Direct Unicode relation/operator spellings.
      ((formula-typed-unicode-relation-head (string character))
       (commit-formula-token state)
       (formula-editor-insert-relation-atom
        state (string-downcase
               (formula-typed-unicode-relation-head (string character))))
       t)
      ((formula-editor-unicode-operator-character character)
       (commit-formula-token state)
       (formula-editor-type-binary-character
        state (formula-editor-unicode-operator-character character))
       t)
      ((member character '(#\√ #\∛ #\∜) :test #'char=)
       (commit-formula-token state)
       (formula-editor-start-factor-template
        state (if (char= character #\√)
                  "sqrt"
                  (if (char= character #\∛) "root3" "root4")))
       t)
      ((assoc character +unicode-big-operators+)
       (commit-formula-token state)
       (formula-editor-start-factor-template
        state (cdr (assoc character +unicode-big-operators+)))
       t)
      ;; `...`
      ((char= character #\.)
       (let ((run (formula-editor-run-text state)))
         (cond
           ((and run (formula-digit-run-p run :allow-number-punctuation t))
            (formula-editor-write-run state (concatenate 'string run ".")
                                      :record nil))
           ((and run (every (lambda (c) (char= c #\.)) run))
            (formula-editor-write-run state (concatenate 'string run ".")
                                      :record nil))
           (t
            ;; A dot after a token that cannot be a number stays in the pending
            ;; run (`a.`), exactly like other punctuation; it must not create an
            ;; empty adjacent factor.
            (formula-editor-write-run
             state (concatenate 'string (or run "") ".")
             :record (null run))))))
      ;; Everything else that has a symbol-table entry is an atom character.
      ((formula-editor-symbol-atom-character-p character)
       (formula-editor-insert-atom-character state character)
       t)
      ;; Ordinary letters/digits (and a leading backslash) start or extend a
      ;; token; they are not necessarily in the Unicode symbol table.
      ((or (alpha-char-p character)
           (digit-char-p character)
           (char= character #\\))
       (formula-editor-insert-atom-character state character)
       t)
      ;; Unknown punctuation: keep it in the pending run rather than writing TEXT.
      (t
       (let ((run (formula-editor-run-text state)))
         (formula-editor-write-run state (concatenate 'string (or run "") (string character))
                                   :record (null run)))
       t))))

(defun formula-editor-type-character (state character)
  "Type CHARACTER as one key of a continuous structural typing run.

The first key after navigation/leave opens one undo entry; all keys of the run
(including the operators and structures it creates) share it.  The engine's own
focus moves are made with `*FORMULA-PRESERVE-TYPING-SESSION*` so they do not
split the run."
  (let ((first (not (formula-edit-state-typing-session state))))
    ;; 每段键入有自己的 run 身份（cons），document 撤销只合并同一身份的
    ;; object-edit：导航/退格之后的新一段键入不会并进上一段（MI3.3）。
    (when first
      (setf (formula-edit-state-typing-session state) (list :typing)))
    (setf (formula-edit-state-delete-run state) nil
          (formula-edit-state-delete-session state) nil)
    (when first
      (setf (formula-edit-state-typing-record-pending state) t))
    (unwind-protect
         (let ((*formula-preserve-typing-session* t)
               (*formula-first-key-p* first))
           (formula-editor-type-character-body state character))
      (setf (formula-edit-state-replace-adjacent-p state) nil))))

(defun formula-editor-note-delete-run (state)
  "Mark STATE as inside a continuous delete run, keeping the run identity.

The identity object (a cons) is what the document undo uses as the coalescing
key; replacing it with T on every key would split one held Backspace into one
undo entry per character (MI3.3)."
  (unless (formula-edit-state-delete-run state)
    (setf (formula-edit-state-delete-run state) t)))

(defun formula-editor-backspace (state)
  "Backspace; one continuous delete run is one undo entry."
  (setf (formula-edit-state-replace-adjacent-p state) nil)
  (let ((first (not (formula-edit-state-delete-run state))))
    ;; 连续退格是独立的一段：run 身份不同于任何键入段，document 撤销不会把
    ;; 退格并进上一段键入（MI3.3）。DELETE-RUN 自己仍是“已经删过”的布尔标记，
    ;; 第一键的 :record 判断不能看到它已置位。
    (when first
      (setf (formula-edit-state-delete-session state) (list :delete)))
    (setf (formula-edit-state-typing-session state) nil
          (formula-edit-state-typing-record-pending state) first)
    (let ((*formula-preserve-typing-session* t))
      (formula-editor-backspace-body state))))

;;; ---------------------------------------------------------------------------
;;; Backspace / Delete
;;; ---------------------------------------------------------------------------

(defun formula-spacing-form-p (value)
  (and (consp value)
       (string= "SPACING" (formula-form-head-name value))))

(defun formula-editor-collapsible-right-operand-p (head)
  (or (member head '("+" "-" "FRAC" "SUP" "SUB" "MOD" "DIV")
              :test #'string=)
      ;; `*` and its Tab variants (`times`, `ast`, `cdot`, `star`) collapse the
      ;; same way, so Backspace on the empty right slot returns the left operand.
      (member head +formula-multiplication-variants+ :test #'string-equal)
      (formula-relation-head-p head)
      (member head '("NEG" "NOT") :test #'string=)))

(defun formula-editor-collapse-empty-slot (state)
  "Backspace on an empty slot removes the structure that made it.

`a+` -> `a`, `x^` -> `x`, `a/` -> `a`, `(- (EMPTY))` -> `(EMPTY)`, and an empty
factor in a LIST is removed (with its spacing).  This is what makes the
structural editor reversible without a separate “delete structure” command.

MC1c：在节点树上做；参数序列按旧 form 编号归一（SQRT 根指数、BIG body）。"
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state)))
    (when path
      (let* ((parent-path (butlast path))
             (index (first (last path)))
             (parent (formula-path-value (formula-node formula)
                                         parent-path))
             (head (formula-form-head-name parent))
             (args (when (or (consp parent) (formula-tree-p parent))
                     (loop for position below (formula-child-count parent)
                           collect (formula-child parent position))))
             (rebuild (lambda (new-args)
                        (node-path-rebuild parent new-args))))
        (cond
          ;; Binary/function right argument: drop the operator, keep the left.
          ((and head args
                (eql index 1)
                (>= (length args) 2)
                (formula-editor-collapsible-right-operand-p head)
                (not (formula-empty-value-p (first args))))
           (let ((new (formula-path-replace
                       (formula-node formula) parent-path
                       (first args))))
             (with-input-edit (state)
               (formula-edit-set-expression state new))
             (formula-editor-focus state
                                   (formula-edit-state-formula-or-error state)
                                   parent-path)
             (formula-editor-clear-factor-context state)
             t))
          ;; A unary function application whose only argument became empty:
          ;; `(cos □)` collapses back to `□` (user 2026-11-24: after `cos
          ;; alpha`, Backspace removed alpha and then stopped).
          ((and head args
                (eql index 0)
                (= (length args) 1)
                (member head +formula-function-template-names+
                        :test #'string-equal)
                (formula-empty-value-p (first args)))
           (let ((new (formula-path-replace
                       (formula-node formula) parent-path (empty))))
             (with-input-edit (state)
               (formula-edit-set-expression state new))
             (formula-editor-focus state
                                   (formula-edit-state-formula-or-error state)
                                   parent-path)
             (formula-editor-clear-factor-context state)
             t))
          ;; Unary minus: remove it.
          ((and head (string= head "-") args (= (length args) 1)
                (eql index 0))
           (let ((new (formula-path-replace
                       (formula-node formula) parent-path (empty))))
             (with-input-edit (state)
               (formula-edit-set-expression state new))
             (formula-editor-focus state
                                   (formula-edit-state-formula-or-error state)
                                   parent-path)
             (formula-editor-clear-factor-context state)
             t))
          ;; 平坦关系后面的空槽：`a = □` 退回 `a`。关系原子和空槽一起删
          ;; （关系不是分组，没有「右操作数」可去掉）。
          ((and head (string= head "LIST") args
                (formula-empty-value-p (nth index args))
                (plusp index)
                (formula-relation-atom-node-p (nth (1- index) args)))
           (let* ((keep (loop for argument in args
                              for position from 0
                              unless (member position (list (1- index) index))
                                collect argument))
                  (value (cond ((null keep) (empty))
                               ((null (rest keep)) (first keep))
                               (t (funcall rebuild keep))))
                  (new (formula-path-replace
                        (formula-node formula) parent-path value)))
             (with-input-edit (state)
               (formula-edit-set-expression state new))
             (let ((focus (if (and (or (consp value) (formula-tree-p value))
                                   (string= "LIST"
                                            (formula-form-head-name value)))
                              parent-path
                              (butlast parent-path))))
               (formula-editor-focus
                state (formula-edit-state-formula-or-error state) focus))
             (formula-editor-clear-factor-context state)
             t))
          ;; An empty adjacent factor: remove it (any position) and its
          ;; SPACING.  Only the last factor used to collapse; an empty first
          ;; factor of `(LIST (EMPTY) V)` left Backspace stuck (MI3.5).
          ((and head (string= head "LIST") args
                (formula-empty-value-p (nth index args)))
           (let* ((keep (loop for argument in args
                              for position from 0
                              unless (= position index)
                                collect argument))
                  (trimmed
                    (cond
                      ;; Spacing before the removed factor goes with it.
                      ((and (plusp index)
                            (formula-spacing-form-p (nth (1- index) args)))
                       (loop for argument in keep
                             for position from 0
                             unless (= position (1- index))
                               collect argument))
                      ;; Otherwise spacing after it.
                      ((and (< index (1- (length args)))
                            (formula-spacing-form-p (nth (1+ index) args)))
                       (loop for argument in keep
                             for position from 0
                             unless (= position index)
                               collect argument))
                      (t keep)))
                  (value (cond ((null trimmed) (empty))
                               ((null (rest trimmed)) (first trimmed))
                               (t (funcall rebuild trimmed))))
                  (new (formula-path-replace
                        (formula-node formula) parent-path value)))
             (with-input-edit (state)
               (formula-edit-set-expression state new))
             (if (and (or (consp value) (formula-tree-p value))
                      (string= "LIST" (formula-form-head-name value)))
                 ;; The caret stays at the cut: the next sibling takes the
                 ;; cell's place, or the end of the new last cell.
                 (formula-editor-focus-after-cell-removal state parent-path index)
                 (formula-editor-focus
                  state (formula-edit-state-formula-or-error state)
                  (butlast parent-path)))
             (formula-editor-clear-factor-context state)
             t))
          (t nil))))))

(defun formula-editor-cell-end-offset (value)
  "Offset just past VALUE's last character, for the caret at a cell's end."
  (multiple-value-bind (text) (formula-text-leaf-value value)
    (cond (text (length text))
          ((formula-atomic-value-p value) 1)
          (t 0))))

(defun formula-editor-focus-after-cell-removal (state parent-path index)
  "Put the caret where the removed cell was, inside the LIST at PARENT-PATH.

INDEX is the cell that went away.  The next sibling takes its place at offset 0;
when the last cell went, the caret sits at the end of the new last cell -- never
on the parent at offset 0, which put it at the start of the formula so that the
next Backspace hit the leading `d` instead of `t` (user 2026-12-25).  If a
two-cell sequence collapses to its remaining cell, the caret stays at the cut
as well: the remaining cell's left edge when the first cell went, its end when
the last did."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (rebuilt (formula-path-value (formula-node formula) parent-path)))
    (if (and (or (consp rebuilt) (formula-tree-p rebuilt))
             (string-equal "LIST" (formula-form-head-name rebuilt)))
        (cond
          ((< index (formula-child-count rebuilt))
           (formula-editor-focus state formula
                                 (append parent-path (list index)) 0)
           ;; The caret took the removed cell's slot: it sits on the LEFT edge
           ;; of the next cell, so a typed letter starts a new cell in front of
           ;; it instead of replacing it (user 2026-12-27).
           (setf (formula-edit-state-atom-caret-start-p state) t))
          ((plusp (formula-child-count rebuilt))
           (let ((target (append parent-path
                                 (list (1- (formula-child-count rebuilt))))))
             (formula-editor-focus
              state formula target
              (formula-editor-cell-end-offset
               (formula-path-value (formula-node formula) target)))))
          (t (formula-editor-focus state formula parent-path)))
        ;; The list collapsed to its remaining child, so the parent now holds
        ;; that child directly.  The caret stays at the cut: deleting the first
        ;; cell leaves it on the remaining cell's LEFT edge (the removed slot);
        ;; deleting the last cell leaves it at that cell's end.
        (progn
          (formula-editor-focus
           state formula parent-path
           (if (zerop index)
               0
               (formula-editor-cell-end-offset rebuilt)))
          (when (zerop index)
            (setf (formula-edit-state-atom-caret-start-p state) t))))))

(defun formula-caret-at-cell-left-edge-p (state value)
  "True when STATE's caret is at VALUE's left edge.

The source of truth depends on the cell kind: a one-glyph operator has no
character offset, so its explicit ATOM-CARET-START-P bit is the side; a text
leaf keeps the side in its character offset.  Keeping the choice here stops
delete/typing code from re-deriving it from offset=0 alone (the `a;` bug).
This is the math caret's own affinity, separate from document-line `side`."
  (if (formula-operator-symbol-cell-p value)
      (formula-edit-state-atom-caret-start-p state)
      (zerop (or (multiple-value-bind (text)
                     (formula-text-leaf-value value)
                   (and text (formula-text-offset state text)))
                 (formula-edit-state-offset state)
                 0))))

(defun formula-editor-splice-cell (state path record)
  "Remove the cell at PATH from its variadic LIST parent, or clear it in place.

A spent cell of a sequence goes away entirely instead of leaving an `(EMPTY)`
slot that only takes width; a fixed-arity slot (FRAC, SUP, ...) still gets the
empty slot because the structure needs its argument.  Returns T."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (parent-path (and path (butlast path)))
         (index (and path (first (last path))))
         (parent (and path (formula-path-value (formula-node formula)
                                               parent-path))))
    (if (and (integerp index)
             parent
             (or (consp parent) (formula-tree-p parent))
             (string-equal "LIST" (formula-form-head-name parent))
             (> (formula-child-count parent) 1)
             ;; An operator-head cell is addressed inside its operator node
             ;; (or at path 0 of a BIG-first sequence); deleting it clears
             ;; the operator and keeps the body, it never splices the LIST
             ;; that happens to hold the operator node.
             (null (nth-value 0 (formula-operator-head-cell
                                 (formula-node formula) path)))
             (not (formula-spacing-form-p
                   (formula-path-value (formula-node formula) path))))
        (let* ((keep (loop for position below (formula-child-count parent)
                           unless (= position index)
                             collect (formula-child parent position)))
               ;; ME1 §3.1.1：只剩一格时塌成该格，不生成单格 LIST。
               (value (cond ((null keep) (empty))
                            ((null (rest keep)) (first keep))
                            (t (node-path-rebuild parent keep))))
               (*formula-preserve-typing-session* t))
          (formula-editor-focus state formula parent-path)
          (formula-editor-replace-content state value :record record)
          (formula-editor-focus-after-cell-removal state parent-path index)
          (formula-editor-note-delete-run state)
          t)
        (progn (formula-editor-clear-cell state :record record) t))))

(defun formula-editor-backspace-body (state)
  "Backspace one token/character, or collapse the structure around an empty slot.

Unlike MI1 this never reparses a shorter string: an unparsable pending run is
shortened in place, so `a;` + Backspace leaves `A` instead of writing
`(TEXT \"a\")`.
"
  (formula-editor-reset-completion state)
  (setf (formula-edit-state-pending-text state) "")
  ;; A character range is a sub-string of one leaf, not a cell selection:
  ;; splice it before FORMULA-SELECTION-PATHS (which collapses it to the whole
  ;; cell and used to clear the entire leaf).
  (when (nth-value
         1
         (formula-editor-splice-character-range
          state "" :record (not (formula-edit-state-delete-run state))))
    (setf (formula-edit-state-typing state) ""
          (formula-edit-state-typing-path state) nil
          (formula-edit-state-text-run state) nil
          (formula-edit-state-space-pending state) nil)
    (formula-editor-note-delete-run state)
    (return-from formula-editor-backspace-body t))
  (when (formula-selection-paths state)
    (formula-rewrite-selection state nil)
    (setf (formula-edit-state-typing-record-pending state) nil)
    (setf (formula-edit-state-typing state) ""
          (formula-edit-state-typing-path state) nil)
    (formula-editor-clear-factor-context state)
    (return-from formula-editor-backspace-body t))
  (setf (formula-edit-state-anchor state) nil
        (formula-edit-state-anchor-offset state) 0)
  (when (formula-editor-delete-empty-fence state)
    (formula-editor-clear-factor-context state)
    (return-from formula-editor-backspace-body t))
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (current (formula-path-value (formula-node formula) path))
         (run (formula-editor-run-text state)))
    ;; 1. The local token is the first thing Backspace edits.
    (when run
      (let ((shorter (subseq run 0 (1- (length run)))))
        (when (zerop (length shorter))
          (formula-editor-clear-factor-context state))
        (cond
          ((zerop (length shorter))
           (formula-editor-clear-cell state :record (formula-edit-state-typing-record-pending state)))
          (t
           (let ((value (formula-editor-run-value state shorter)))
             (cond
               (value
                (unless (equal value (formula-editor-current state))
                  (formula-editor-replace-content state value :record (formula-edit-state-typing-record-pending state))))
               (t
                (setf (formula-edit-state-pending-text state) shorter)))
             (setf (formula-edit-state-typing state) shorter
                   (formula-edit-state-typing-path state) path
                   (formula-edit-state-space-pending state) nil)
             (formula-editor-note-delete-run state))))
        (return-from formula-editor-backspace-body t)))
    ;; 2. A character inside a text/symbol/number leaf.  A named math symbol
    ;; (varepsilon installed by Tab) is one glyph, not a text run: Backspace
    ;; removes the whole cell instead of trimming its name down to `varepsilo'
    ;; (user 2026-12-26).
    (multiple-value-bind (text kind) (formula-text-leaf-value current)
      (let ((offset (and text (formula-text-offset state text))))
        (when (and text (plusp offset)
                   (eq kind :symbol)
                   (formula-named-symbol-leaf-p state current))
          ;; One glyph: focus the cell itself and remove it from its sequence.
          (let ((*formula-preserve-typing-session* t))
            (formula-editor-focus state formula path 0))
          (formula-editor-splice-cell
           state path (not (formula-edit-state-delete-run state)))
          (formula-editor-reset-input-substate state)
          (formula-editor-note-delete-run state)
          (return-from formula-editor-backspace-body t))
        (when (and text (plusp offset))
          (let* ((new-text (concatenate 'string
                                        (subseq text 0 (1- offset))
                                        (subseq text offset)))
                 (empty-p (zerop (length new-text)))
                 ;; A leaf-internal path addresses the leaf's text argument:
                 ;; `(0 0)` is cell 0's text inside `(UPRIGHT "d")`.  When the
                 ;; last character goes, the whole cell becomes the empty slot;
                 ;; putting `(EMPTY)` into the leaf's argument built
                 ;; `(UPRIGHT (EMPTY))` and failed the node constructor
                 ;; (user 2026-12-25: Backspace inside `d` was not accepted).
                 (empty-path (if (and empty-p
                                      (consp path)
                                      (or (stringp current)
                                          (symbolp current)
                                          (numberp current)))
                                 (butlast path)
                                 path))
                 (record (not (formula-edit-state-delete-run state)))
                 ;; A cell of a sequence (LIST) is variadic: when its last
                 ;; character goes, splice the cell out instead of leaving an
                 ;; `(EMPTY)` slot that only takes width (`-i dτ` -> `-i τ`).
                 ;; A fixed-arity slot (FRAC, SUP, ...) keeps the empty slot
                 ;; because the structure needs that argument.
                 (splice (and empty-p
                              (consp empty-path)
                              (let* ((index (first (last empty-path)))
                                     (parent-path (butlast empty-path))
                                     (parent (formula-path-value
                                              (formula-node formula)
                                              parent-path)))
                                (when (and (integerp index)
                                           parent
                                           (or (consp parent)
                                               (formula-tree-p parent))
                                           (string-equal
                                            "LIST"
                                            (formula-form-head-name parent))
                                           (> (formula-child-count parent) 1))
                                  (let* ((keep (loop for position
                                                       below (formula-child-count parent)
                                                     unless (= position index)
                                                       collect (formula-child
                                                                parent position)))
                                         (value (cond ((null keep)
                                                       (empty))
                                                      ((null (rest keep))
                                                       (first keep))
                                                      (t
                                                       (node-path-rebuild
                                                        parent keep)))))
                                    (list parent-path value index))))))
                 (new-value (if empty-p
                                (formula-empty-slot formula empty-path)
                                (formula-rebuild-text-leaf current new-text))))
            (cond
              (splice
               ;; Install the shortened sequence at the parent and keep the
               ;; caret where the deleted cell was: on the next sibling, or on
               ;; the sequence when that was the last cell.
               (let* ((parent-path (first splice))
                      (value (second splice))
                      (index (third splice))
                      (*formula-preserve-typing-session* t))
                 (formula-editor-focus state formula parent-path)
                 (formula-editor-replace-content state value :record record)
                 (formula-editor-focus-after-cell-removal state parent-path index)))
              (t
               (when (not (equal empty-path path))
                 ;; Move the caret onto the cell itself so REPLACE-CONTENT
                 ;; installs the empty slot there; same delete run for undo.
                 (let ((*formula-preserve-typing-session* t))
                   (formula-editor-focus state formula empty-path)))
               (formula-editor-replace-content state new-value :record record)
               (formula-editor-focus state
                                     (formula-edit-state-formula-or-error state)
                                     (if empty-p empty-path path)
                                     (if empty-p 0 (1- offset)))))
            (setf (formula-edit-state-typing state) ""
                  (formula-edit-state-typing-path state) nil
                  (formula-edit-state-text-run state) nil)
            (formula-editor-note-delete-run state)
            (return-from formula-editor-backspace-body t)))))
    ;; 2b. Caret at the left edge of a filled cell in a sequence: the character
    ;; before it is the last character of the previous cell.  Cells of a
    ;; sequence (`d τ = d t`) are separate leaves, not one text run, so jump to
    ;; that sibling's end and let the same logic delete there; without a
    ;; previous sibling the cell is cleared below.  (User 2026-12-25: Backspace
    ;; between `d` and `τ` cleared `τ` instead of `d`.)
    (when (and path
               (let ((parent (formula-path-value (formula-node formula)
                                                 (butlast path))))
                 (and (or (consp parent) (formula-tree-p parent))
                      (string-equal "LIST" (formula-form-head-name parent))))
               (or (formula-atomic-value-p current)
                   (formula-text-leaf-value current))
               (not (formula-empty-value-p current))
               ;; Operator glyphs use the explicit side bit; text leaves use
               ;; their character offset (see FORMULA-CARET-AT-CELL-LEFT-EDGE-P).
               (formula-caret-at-cell-left-edge-p state current))
      (let ((previous (formula-previous-content-sibling-path formula path)))
        (when previous
          (let ((previous-value (formula-path-value (formula-node formula)
                                                    previous)))
            (multiple-value-bind (previous-text)
                (formula-text-leaf-value previous-value)
              (formula-editor-focus state
                                    (formula-edit-state-formula-or-error state)
                                    previous
                                    (if previous-text (length previous-text) 0))
              (cond
                ((or previous-text
                     (not (formula-atomic-value-p previous-value)))
                 ;; Text/symbol/number leaf: continue at its end (step 2 deletes
                 ;; its last character); a compound sibling acts on its own
                 ;; last content leaf.
                 (return-from formula-editor-backspace-body
                   (formula-editor-backspace-body state)))
                (t
                 ;; A single-character atom: remove it in place -- the same
                 ;; result as Backspace with the caret at its right edge, and in
                 ;; a sequence the cell itself goes away instead of leaving an
                 ;; `(EMPTY)` slot behind.
                 (formula-editor-splice-cell
                  state previous
                  (not (formula-edit-state-delete-run state)))
                 (return-from formula-editor-backspace-body t))))))))
    ;; 3. Empty slot / atom / compound.
    (cond
      ((formula-literal-delimiter-value-p current)
       ;; A literal delimiter is one atom: Backspace removes it, and in a
       ;; sequence the cell itself goes away (no `(EMPTY)` slot left behind).
       (formula-editor-splice-cell
        state (formula-edit-state-path state)
        (not (formula-edit-state-delete-run state)))
       t)
      ((formula-empty-value-p current)
       (formula-editor-collapse-empty-slot state))
      ((formula-atomic-value-p current)
       ;; "Delete content" in a variadic sequence: splice the cell.  The
       ;; helper falls back to clear-cell for a fixed-arity slot or an
       ;; operator-head cell (BIG/OPERATOR keeps its body).
       (formula-editor-splice-cell
        state (formula-edit-state-path state)
        (not (formula-edit-state-delete-run state)))
       (formula-editor-reset-input-substate state)
       (formula-editor-note-delete-run state)
       t)
      (t
       ;; Root/compound focus: Backspace has no character to delete, so act on
       ;; the last content leaf.  `f(x` with the root focused then deletes `x`
       ;; instead of silently doing nothing (user 2026-11-24).
       (let* ((leaf-paths (formula-content-leaf-paths current))
              (last (first (last leaf-paths))))
         (when last
           (let* ((target (append path last))
                  (value (formula-path-value (formula-node formula) target)))
             ;; Root/compound Backspace acts at the *end* of the last content
             ;; leaf, not at offset 0; otherwise a sequence leaf reads as its
             ;; left edge and deletes the previous cell (a; / f(x).
             (formula-editor-focus state
                                   (formula-edit-state-formula-or-error state)
                                   target
                                   (formula-editor-cell-end-offset value)))
           (formula-editor-backspace-body state)))))))
