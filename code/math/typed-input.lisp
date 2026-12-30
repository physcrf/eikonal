;;;; TeXmacs 式输入层（MI1 M1–M3 的输入侧）：部分结构、自动配对、结构包装。
;;;;
;;;; 这一层不重写 parser 与排版；它只决定「一个键入前缀应该变成什么结构」：
;;;;
;;;;   * FORMULA-PARSE-PARTIAL-STRING：完整解析不了的末尾（`a+`、`x^`、`a/`、
;;;;     `(a+b`）变成带 (EMPTY) 的部分结构，不再回落成 (TEXT "…")。
;;;;   * 连续字母是数学标识符（符号表优先，未知就 intern）；见 STRUCTURE.LISP 的
;;;;     parse-atom。
;;;;   * 自动配对：默认开启（TeXmacs 数学模式的默认）。`(` `[` `{` `|` 等开定界符
;;;;     插 FENCE 空槽，闭定界符把焦点移出配对，空配对退格整体删。把
;;;;     `*FORMULA-AUTO-PAIR-DELIMITERS-P*` 设成 NIL 时退回逐键的
;;;;     `(LDELIM "…")` 原子（调试输入引擎用）。
;;;;   * 选区 + 结构运算符 = wrap（`^` `_` `+` `-` `*`），不是把 (TEXT "^")
;;;;     写进第一个格；ASCII `/` 和 `\` 始终是字面字符（分数入口是 M-f）。
;;;;   * M-f / M-s：TeXmacs 的分数/根号入口（math-kbd.scm:142/147）。
;;;;   * 公式焦点下 Esc 退出公式（eikonal 约定；TeXmacs 的 Esc 是 Meta 前缀）。
;;;;
;;;; 键位依据是 TeXmacs 2.1.4 的 progs/math/math-kbd.scm 与
;;;; progs/utils/edit/auto-close.scm，不是印象（MI1 §4 M0）。

(in-package #:eikonal.math)

;;; ---------------------------------------------------------------------------
;;; 定界符表
;;; ---------------------------------------------------------------------------

(defparameter +formula-fence-openers+
  '((#\( . :paren) (#\[ . :bracket) (#\| . :bar)
    (#\{ . :none)
    (#\⟨ . :angle) (#\⌊ . :floor) (#\⌈ . :ceil))
  "Opening delimiter -> FENCE kind (MI1 M1).")

(defparameter +formula-fence-closers+
  '((#\) . :paren) (#\] . :bracket) (#\| . :bar)
    (#\} . :none)
    (#\⟩ . :angle) (#\⌋ . :floor) (#\⌉ . :ceil))
  "Closing delimiter -> the FENCE kind it closes.")

(defparameter *formula-auto-pair-delimiters-p* t
  "When true, typing a delimiter creates a paired FENCE.

The default is T, like TeXmacs' automatic brackets in math mode.  Set it to NIL
to insert `(` and `)` one key at a time as literal LDELIM atoms, so an
unfinished `f(x` really shows only the keys pressed (and `)` is not invented by
the editor).  The parser and the paired-FENCE commands remain available either
way.")

(defun formula-literal-delimiter-value-p (value)
  "True when VALUE is a literal delimiter form, `(LDELIM \"(\")` / math-literal-delimiter."
  (let* ((string (cond ((formula-tree-p value)
                        (and (typep value 'math-literal-delimiter)
                             (first (node-arguments value))))
                       ((consp value)
                        (and (symbolp (first value))
                             (string= "LDELIM" (symbol-name (first value)))
                             (second value))))))
    (and (stringp string)
         (= (length string) 1)
         (or (formula-structure-opening-character-p (char string 0))
             (formula-structure-closing-character-p (char string 0))))))

(defun formula-literal-delimiter-form (character package)
  "The literal delimiter atom for CHARACTER, interned in PACKAGE.

It is a normal Lisp form, so the formula stays structurally editable; unlike a
bare string it cannot be mistaken for TeXmacs source."
  (list (intern "LDELIM" package)
        (string (formula-canonical-delimiter character))))

(defun formula-structure-opening-character-p (character)
  "True when CHARACTER opens an auto-paired delimiter.

Full-width delimiters from a CJK IME are folded to their ASCII spelling first
(see `+FORMULA-FULLWIDTH-DELIMITER-ALIASES+`)."
  (not (null (assoc (formula-canonical-delimiter character)
                    +formula-fence-openers+))))

(defun formula-structure-closing-character-p (character)
  "True when CHARACTER can close an auto-paired delimiter."
  (not (null (assoc (formula-canonical-delimiter character)
                    +formula-fence-closers+))))

(defun formula-fence-kind-for-character (character)
  (cdr (assoc (formula-canonical-delimiter character)
              +formula-fence-openers+)))

(defun formula-closing-fence-kind (character)
  (cdr (assoc (formula-canonical-delimiter character)
              +formula-fence-closers+)))

(defun formula-fence-expression-p (value)
  "True when VALUE is a (FENCE KIND CONTENT) expression or math-fence node."
  (if (formula-tree-p value)
      (typep value 'math-fence)
      (and (consp value)
           (symbolp (first value))
           (string= "FENCE" (symbol-name (first value)))
           (>= (length value) 3)
           (keywordp (second value)))))

(defun formula-fence-kind (value)
  "FENCE 的 kind（:paren/:bar/...）。"
  (if (formula-tree-p value)
      (and (typep value 'math-fence) (first (node-arguments value)))
      (and (consp value) (second value))))

(defun formula-fence-content (value)
  "FENCE 的内容格。"
  (if (formula-tree-p value)
      (and (typep value 'math-fence) (second (node-arguments value)))
      (and (consp value) (third value))))

;;; ---------------------------------------------------------------------------
;;; 部分结构：键入前缀 -> 带 (EMPTY) 的结构
;;; ---------------------------------------------------------------------------

(defun formula-typed-identifier (name package)
  "NAME as a math identifier: the symbol table's spelling, else intern it.

A single upper-case letter becomes a keyword: that is the package's existing
convention for an upper-case math variable (see NAME-NOADS), so typing `X` no
longer renders as lower-case `x`.  Longer names stay ordinary symbols."
  (or (formula-symbol-for-name name package)
      (if (and (= (length name) 1)
               (upper-case-p (char name 0)))
          (intern (string-upcase name) :keyword)
          (if (and (> (length name) 1) (some #'lower-case-p name))
              ;; 多字母名字按字母逐个排：这里必须保留键入时的大小写，
              ;; 否则 `xN` 被 upcase 成 `XN`，渲染时又降成小写 `xn`
              ;; （在已有大写变量旁键入字母时 N 变成 n）。
              (intern name package)
              (intern (string-upcase name) package)))))

;;; ---------------------------------------------------------------------------
;;; 自动配对
;;; ---------------------------------------------------------------------------

(defun formula-fence-matches-kind-p (value kind)
  "True when fence VALUE is closed by KIND.  `|` closes both |x| and ||x||."
  (let ((actual (formula-fence-kind value)))
    (or (eq actual kind)
        (and (eq kind :bar) (member actual '(:bar :double-bar) :test #'eq)))))

(defun formula-editor-inside-fence (state kind)
  "Path of the nearest ancestor FENCE of KIND around the focus, or NIL.

The focus itself must be *inside* the fence: closing a delimiter while the
focus already sits on a fence (outside) does nothing."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (expression (formula-node formula))
         (path (formula-edit-state-path state)))
    (labels ((ancestors (path)
               "Parent paths of PATH, ending with the root NIL."
               (when path
                 (let ((parent (butlast path)))
                   (cons parent (ancestors parent))))))
      (loop for candidate in (ancestors path)
            for value = (formula-path-value expression candidate)
            when (and (formula-fence-expression-p value)
                      (formula-fence-matches-kind-p value kind))
              return (values candidate t)))))

(defun formula-editor-open-fence (state character &key separate)
  "Insert a paired FENCE for CHARACTER at the focus and enter its content.

A non-empty current cell is kept as an adjacent factor: typing `f(` gives
`(LIST F (FENCE …))`, not a fence that swallowed the f.  SEPARATE is used when
the user typed a space before `(`: the current cell and the new fence become a
`(LIST … (SPACING :SPACE) …)` with a visible space, when the caller explicitly
asks for SEPARATE.  Plain typed Space does not: it only separates tokens until
Tab confirms it.  Neither path inserts a `*`: eikonal lays out what was typed,
it does not infer multiplication.

MC1c：当前格与新建 FENCE 都是节点，组合用 (seq …) 构造。"
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (current (formula-editor-current-node state))
         (kind (formula-fence-kind-for-character character))
         (fence-node (fence kind (empty)))
         (keep-current (and (not (formula-empty-value-p current))
                            current))
         (value (cond ((not keep-current) fence-node)
                      (separate
                       (seq current (spacing :space) fence-node))
                      (t
                       (seq current fence-node))))
         (new (formula-path-replace (formula-node formula) path value))
         (focus (cond ((not keep-current) (append path (list 1)))
                      (separate (append path (list 2 1)))
                      (t (append path (list 1 1))))))
    (with-formula-edit (state)
      (formula-edit-set-expression state new))
    (formula-editor-focus state (formula-edit-state-formula-or-error state)
                          focus)
    (formula-editor-reset-typing state)
    t))

(defun formula-editor-double-bar-fence (state)
  "Turn the empty | fence the focus is in into a || (norm) fence.

Typing the second `|` of `||` upgrades the empty absolute-value fence instead of
closing it (TeXmacs math-kbd.scm: `| |` -> <||>).  Return true when it did."
  (multiple-value-bind (fence-path found-p)
      (formula-editor-inside-fence state :bar)
    (when found-p
      (let* ((formula (formula-edit-state-formula-or-error state))
             (value (formula-path-value (formula-node formula)
                                        fence-path)))
        (when (and (eq (formula-fence-kind value) :bar)
                   (formula-empty-value-p (formula-fence-content value)))
          (let* ((new (formula-path-replace
                       (formula-node formula)
                       fence-path
                       (fence :double-bar (empty)))))
            (with-formula-edit (state)
              (formula-edit-set-expression state new))
            (formula-editor-focus state
                                  (formula-edit-state-formula-or-error state)
                                  (append fence-path (list 1)))
            t))))))

(defun formula-editor-close-fence (state character)
  "Move the focus out of the paired FENCE that CHARACTER closes; NIL if none.

A || norm needs two closing bars: the first marks the pending close in the typed
run, the second leaves the fence."
  (let ((kind (formula-closing-fence-kind character)))
    (when kind
      (multiple-value-bind (fence-path found-p)
          (formula-editor-inside-fence state kind)
        (when found-p
          (let* ((formula (formula-edit-state-formula-or-error state))
                 (value (formula-path-value (formula-node formula)
                                            fence-path))
                 (double-bar (eq (formula-fence-kind value) :double-bar))
                 (pending (and (equal (formula-edit-state-typing-path state)
                                      (formula-edit-state-path state))
                               (string= (formula-edit-state-typing state) "|"))))
            (cond
              ((and double-bar (not pending))
               (setf (formula-edit-state-typing state) "|"
                     (formula-edit-state-typing-path state)
                     (formula-edit-state-path state))
               t)
              (t
               ;; Focus the cell *after* the fence.  An empty following sibling
               ;; is an unambiguous insertion point; any other sibling is real
               ;; content and the focus stays on the fence (its caret is drawn
               ;; on the right delimiter), before that content.  The old focus
               ;; on the fence's *content* path made the next typed character go
               ;; back inside the parentheses (user 2026-11-23).
               (let* ((next (formula-next-content-sibling-path formula fence-path))
                      (next-empty
                        (and next
                             (formula-empty-value-p
                              (formula-path-value (formula-node formula)
                                                  next))
                             next)))
                 (formula-editor-focus state formula (or next-empty fence-path)))
               (formula-editor-reset-typing state)
               t))))))))

(defun formula-editor-delete-empty-fence (state)
  "Delete an empty FENCE body: `(|)` backspaces to a plain empty slot."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state)))
    (when path
      (let* ((parent-path (butlast path))
             (parent (formula-path-value (formula-node formula)
                                         parent-path)))
        (when (and (formula-fence-expression-p parent)
                   (equal path (append parent-path (list 1)))
                   (formula-empty-value-p
                    (formula-editor-current-node state)))
          (let* ((new (formula-path-replace
                       (formula-node formula)
                       parent-path
                       (empty))))
            (with-formula-edit (state)
              (formula-edit-set-expression state new))
            (formula-editor-focus state
                                  (formula-edit-state-formula-or-error state)
                                  parent-path)
            (formula-editor-reset-typing state)
            t))))))

;;; ---------------------------------------------------------------------------
;;; 选区 + 结构运算符 = wrap
;;; ---------------------------------------------------------------------------

(defun formula-structure-operator-kind (character)
  "The wrap kind for a structural operator character, or NIL."
  (case character
    (#\^ :sup)
    (#\_ :sub)
    (t nil)))

(defun formula-structure-binary-character-p (character)
  "True for binary operators that wrap a selection with an empty right slot."
  (member character '(#\+ #\- #\*) :test #'char=))

(defun formula-selection-subexpression-path (state)
  "The subexpression a selection should be wrapped as.

A single selected cell wraps itself.  A range of siblings wraps the smallest
subexpression that contains all of them, so selecting `a` and `b` in `(+ a b)`
and pressing M-f gives `(FRAC (+ a b) …)`, not a half-eaten selection."
  (let ((paths (formula-selection-paths state)))
    (cond
      ((null paths) (values nil nil))
      ((null (rest paths)) (values (first paths) t))
      (t (values (reduce (lambda (left right)
                           (formula-path-common-prefix left right))
                         paths)
                 t)))))

(defun formula-editor-wrap-selection (state kind &key (focus :slot))
  "Wrap the selection in KIND (:FRAC/:SUP/:SUB/:SQRT/:NEG/:ABOVE/:BELOW)."
  (multiple-value-bind (path found-p)
      (formula-selection-subexpression-path state)
    (when found-p
      (formula-editor-wrap-at state kind path nil focus)
      (formula-editor-clear-mark state)
      t)))

(defun formula-editor-wrap-selection-binary (state character)
  "Wrap the selection in (CHARACTER selection (EMPTY)) and focus the slot."
  (let* ((formula (formula-edit-state-formula-or-error state)))
    (multiple-value-bind (path found-p)
        (formula-selection-subexpression-path state)
      (when found-p
      (let* ((current (formula-path-value (formula-node formula) path))
             (wrapped (ecase character
                        (#\+ (plus current (empty)))
                        (#\- (minus current (empty)))
                        (#\* (times current (empty)))))
             (new (formula-path-replace (formula-node formula)
                                        path wrapped)))
        (with-formula-edit (state)
          (formula-edit-set-expression state new))
        (formula-editor-focus state (formula-edit-state-formula-or-error state)
                              (append path (list 1)))
        (formula-editor-clear-mark state)
        t)))))

(defun formula-editor-wrap-selection-fence (state character)
  "Wrap the selection in a paired FENCE for CHARACTER; the focus exits it."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (kind (formula-fence-kind-for-character character)))
    (multiple-value-bind (path found-p)
        (formula-selection-subexpression-path state)
      (when (and found-p kind)
      (let* ((current (formula-path-value (formula-node formula) path))
             (wrapped (fence kind current))
             (new (formula-path-replace (formula-node formula)
                                        path wrapped)))
        (with-formula-edit (state)
          (formula-edit-set-expression state new))
        (formula-editor-focus state (formula-edit-state-formula-or-error state)
                              path)
        (formula-editor-clear-mark state)
        t)))))

(defun formula-editor-delete-key (state direction)
  "Dispatch a Delete/Backspace key: :FORWARD deletes right, else backward.

Named -KEY so it does not shadow FORMULA-EDITOR-DELETE, the explicit
structure-delete command (C-c C-k)."
  (if (eq direction :forward)
      (formula-editor-forward-delete state)
      (formula-editor-backspace state)))

(defun formula-editor-append-factor (state value)
  "Append VALUE as an adjacent factor of the focused compound cell.

MI1 M3：复合格上直接打字不再吞键。 焦点落到新因子，于是后续字符进它。
The form is `(LIST ...)`, not `(* ...)`: adjacency is layout, not an inferred
mathematical multiplication (eikonal only typesets what the user wrote)."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (current (formula-editor-current-node state))
         (wrapped (seq current (formula-editing-node value)))
         (new (formula-path-replace (formula-node formula) path wrapped)))
    (with-formula-edit (state)
      (formula-edit-set-expression state new))
    (formula-editor-focus state (formula-edit-state-formula-or-error state)
                          (append path (list 1)))
    t))

(defun formula-next-content-sibling-path (formula path)
  "Path of the next typed-content sibling of PATH, or NIL.

Closing a delimiter uses this so the focus lands on the following cell when the
fence is not the last argument of its parent, instead of staying on the fence."
  (when path
    (let* ((parent (butlast path))
           (index (first (last path)))
           (parent-expression (formula-path-value (formula-node formula)
                                                  parent))
           (indices (formula-content-argument-indices parent-expression))
           (position (position index indices)))
      (when position
        (let ((next (nth (1+ position) indices)))
          (and next (append parent (list next))))))))

(defun formula-previous-content-sibling-path (formula path)
  "Path of the previous typed-content sibling of PATH, or NIL.

Backspace at the left edge of a cell edits the character before the caret,
which belongs to this sibling -- cells of a sequence (`d τ = d t`) are separate
leaves, not one text run."
  (when path
    (let* ((parent (butlast path))
           (index (first (last path)))
           (parent-expression (formula-path-value (formula-node formula)
                                                  parent))
           (indices (formula-content-argument-indices parent-expression))
           (position (position index indices)))
      (when (and position (plusp position))
        (let ((previous (nth (1- position) indices)))
          (and previous (append parent (list previous))))))))

;;; ---------------------------------------------------------------------------
;;; 前向删除
;;; ---------------------------------------------------------------------------

(defun formula-editor-postfix (state name)
  "Wrap the focused cell (or the selection) in the postfix form (NAME cell)."
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (if (formula-selection-paths state)
                   (multiple-value-bind (p found-p)
                       (formula-selection-subexpression-path state)
                     (if found-p p (formula-edit-state-path state)))
                   (formula-edit-state-path state)))
         (current (formula-path-value (formula-node formula) path))
         (new (formula-path-replace
               (formula-node formula) path
               (formula-node-for-head
                (intern name (formula-variable-package))
                (list current)))))
    (with-formula-edit (state)
      (formula-edit-set-expression state new))
    (formula-editor-focus state (formula-edit-state-formula-or-error state)
                          path)
    (formula-editor-clear-mark state)
    t))

(defun formula-editor-forward-delete (state)
  "Delete to the right: a character inside a text leaf, else clear the cell.

MI1 M3：Delete 是前向删除，不再走 Backspace。 文本叶里删 offset 处的字符；
原子/空槽清成空槽；复合格不动（删除结构要用显式命令）。"
  (formula-editor-reset-completion state)
  ;; ME2：gap 不是 cell；Delete 先离开 gap、落到锚点格对应边，再走现有语义。
  (when (formula-edit-state-gap state)
    (formula-editor-resolve-gap-focus state))
  (setf (formula-edit-state-typing-session state) nil
        (formula-edit-state-typing-record-pending state) nil
        (formula-edit-state-replace-adjacent-p state) nil)
  (when (nth-value
         1
         (formula-editor-splice-character-range
          state "" :record (not (formula-edit-state-delete-run state))))
    (setf (formula-edit-state-typing state) ""
          (formula-edit-state-typing-path state) nil
          (formula-edit-state-text-run state) nil
          (formula-edit-state-delete-run state) t
          (formula-edit-state-space-pending state) nil)
    (return-from formula-editor-forward-delete t))
  (when (formula-selection-paths state)
    (formula-rewrite-selection state nil)
    (setf (formula-edit-state-typing state) ""
          (formula-edit-state-typing-path state) nil)
    (return-from formula-editor-forward-delete t))
  (setf (formula-edit-state-anchor state) nil)
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (cell-path (formula-text-cell-path formula path))
         (current (formula-editor-current-node state))
         (cell-node (formula-path-value (formula-node formula) cell-path)))
    (multiple-value-bind (text kind) (formula-text-leaf-value current)
      ;; A named math symbol (varepsilon from Tab) is one glyph: Delete removes
      ;; the whole cell instead of trimming its name (user 2026-12-26).
      (let ((offset (and text (formula-text-offset state text))))
        (when (and text (< offset (length text))
                   (not (and (eq kind :symbol)
                             (formula-named-symbol-leaf-p state current))))
          (let* ((new-text (concatenate 'string
                                        (subseq text 0 offset)
                                        (subseq text (1+ offset))))
                 (empty-p (zerop (length new-text)))
                 (new-value (if empty-p
                                (formula-empty-slot formula cell-path)
                                (formula-rebuild-text-leaf cell-node new-text))))
            ;; TEXT/UPRIGHT: replace the wrapper node, not its string argument.
            (let ((*formula-preserve-typing-session* t))
              (unless (equal cell-path path)
                (formula-editor-focus state formula cell-path 0)))
            ;; Delete is "delete content": removing the last character of a
            ;; cell removes the cell from a variadic sequence, while fixed
            ;; arity slots keep EMPTY (ME1 §3.1.1).
            (when empty-p
              (formula-editor-splice-cell
               state cell-path (not (formula-edit-state-delete-run state)))
              (setf (formula-edit-state-typing state) ""
                    (formula-edit-state-typing-path state) nil)
              (return-from formula-editor-forward-delete t))
            (formula-editor-replace-content state new-value)
            (formula-editor-focus state
                                  (formula-edit-state-formula-or-error state)
                                  path
                                  offset)
            (setf (formula-edit-state-typing state) ""
                  (formula-edit-state-typing-path state) nil)
            (return-from formula-editor-forward-delete t)))))
    (cond
      ;; Use the owning cell when the focus path addresses a TEXT/UPRIGHT
      ;; wrapper's string argument: that value is a string, while the cell
      ;; (the node) is what must be tested/cleared here.
      ((formula-empty-value-p cell-node) nil)
      ((formula-literal-delimiter-value-p cell-node)
       (let ((*formula-preserve-typing-session* t))
         (unless (equal cell-path path)
           (formula-editor-focus state formula cell-path 0))
         (formula-editor-splice-cell
          state cell-path (not (formula-edit-state-delete-run state))))
       t)
      ((or (formula-atomic-value-p cell-node)
           (formula-text-wrapper-p cell-node))
       (let ((*formula-preserve-typing-session* t))
         (unless (equal cell-path path)
           (formula-editor-focus state formula cell-path 0))
         (formula-editor-splice-cell
          state cell-path (not (formula-edit-state-delete-run state))))
       t)
      (t nil))))

;;; ---------------------------------------------------------------------------
;;; M-f / M-s：TeXmacs 的分数与根号入口
;;; ---------------------------------------------------------------------------

(api:define-user-command (formula-fraction
                          :name "Insert a fraction (M-f)"
                          :command-table api:global-table) ()
  "TeXmacs 的 M-f：把选区/当前子式包成 (FRAC …)，焦点进分子。

与 `C-c C-/` 的区别：不再在迷你缓冲里问分母；空分母就是一个可见的空槽。"
  (define-structure-command formula-fraction "fraction"
    (if (formula-selection-paths state)
        (formula-editor-wrap-selection state :frac :focus :numerator)
        (formula-editor-wrap state :frac nil :numerator))
    (structure-refresh (formula-edit-state-formula state) "已插入分数")))

(api:define-user-command (formula-square-root
                          :name "Insert a square root (M-s)"
                          :command-table api:global-table) ()
  "TeXmacs 的 M-s：把选区/当前子式包成 (SQRT …)，焦点进被开方数。"
  (define-structure-command formula-square-root "square root"
    (if (formula-selection-paths state)
        (formula-editor-wrap-selection state :sqrt)
        (formula-editor-wrap state :sqrt))
    (structure-refresh (formula-edit-state-formula state) "已插入平方根")))

(api:define-user-command (formula-forward-delete
                          :name "Delete forward in formula (DEL)"
                          :command-table api:global-table) ()
  "DEL：在公式编辑里向后删一个字符/格（ME3，用户 2026-12-28 报 DEL 未绑定）。"
  (define-structure-command formula-forward-delete "forward delete"
    (formula-editor-forward-delete state)
    (structure-refresh (formula-edit-state-formula state) "已向前删除")))

(api:define-user-command (formula-negate
                          :name "Insert a negation (M-n)"
                          :command-table api:global-table) ()
  "TeXmacs 的 M-n：把选区/当前子式包成 (NEG …)，焦点进被取反的内容。"
  (define-structure-command formula-negate "negation"
    (if (formula-selection-paths state)
        (formula-editor-wrap-selection state :neg)
        (formula-editor-wrap state :neg))
    (structure-refresh (formula-edit-state-formula state) "已插入取反")))

(api:define-user-command (formula-above
                          :name "Insert an above script (M-a)"
                          :command-table api:global-table) ()
  "TeXmacs 的 M-a：把当前子式包成 (ABOVE □ 子式)，焦点进上方脚本槽。"
  (define-structure-command formula-above "above script"
    (if (formula-selection-paths state)
        (formula-editor-wrap-selection state :above)
        (formula-editor-wrap state :above))
    (structure-refresh (formula-edit-state-formula state) "已插入上脚本")))

(api:define-user-command (formula-below
                          :name "Insert a below script (M-b)"
                          :command-table api:global-table) ()
  "TeXmacs 的 M-b：把当前子式包成 (BELOW □ 子式)，焦点进下方脚本槽。"
  (define-structure-command formula-below "below script"
    (if (formula-selection-paths state)
        (formula-editor-wrap-selection state :below)
        (formula-editor-wrap state :below))
    (structure-refresh (formula-edit-state-formula state) "已插入下脚本")))

(api:define-user-command (formula-table
                          :name "Insert a table (M-t)"
                          :command-table api:global-table) ()
  "M-t：插入一个 2×2 表格（MATRIX 模板），焦点进第一个单元格。"
  (define-structure-command formula-table "table"
    (formula-editor-insert-template state "matrix")
    (structure-refresh (formula-edit-state-formula state) "已插入表格")))


;;; ---------------------------------------------------------------------------
;;; Esc：公式焦点下先退出公式
;;; ---------------------------------------------------------------------------

(defun formula-focus-escape-handler ()
  "Esc handler for the formula structural editor (registered below)."
  (let ((state (structure-state)))
    (when state
      (formula-editor-exit state)
      'formula-editor-exit)))

(api:register-focus-escape-handler
 'formula-focus-escape-handler)

;;; ---------------------------------------------------------------------------
;;; Shift+方向键：公式内扩选
;;; ---------------------------------------------------------------------------

(defmethod api:inline-object-extend-selection ((object formula) direction)
  "Shift+arrow inside a focused formula adds to the structural selection.

The first Shift+arrow marks the current cell; each move extends the anchor..
focus range, so Shift+Right selects the next sibling cell."
  (let ((state (current-formula-edit-state)))
    (when (and state (eq object (formula-edit-state-formula state)))
      (unless (formula-edit-state-anchor state)
        (formula-editor-mark state))
      (formula-editor-move state direction)
      t)))
