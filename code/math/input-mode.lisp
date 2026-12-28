;;;; 轻量 TeXmacs 式数学输入：插入空公式、跳空槽、退出。
;;;;
;;;; 这一层不重做公式树与排版，只把“输入一条公式”的最短路径接上：
;;;;   * INSERT-FORMULA-AT-CARET 在 document surface 的光标处插一个 (EMPTY) 公式，
;;;;     把焦点放进它的根，并把文档光标放在公式节点上（后续字符才会进公式）；
;;;;   * TAB / Shift-Tab 先展开/循环单个拉丁字母的 TeXmacs 变体（a -> alpha）
;;;;     或乘号变体（* -> times）；没有变体时在表达式的 (EMPTY) 叶子之间按
;;;;     深度优先顺序跳，到尾回头；
;;;;   * 普通方向键按版面盒中心在内容子式之间走：左右换项，上下换分子/分母、
;;;;     底/指数、矩阵行；到边就退出公式，让文档光标接管；
;;;;   * C-c C-] 退出结构编辑，把光标放到公式后面。
;;;;
;;;; 符号名（alpha、Gamma、leq）和关系（<=、>=、!=、->）的识别在 STRUCTURE.LISP
;;;; 的 typed parser 里；这里只负责“空槽”和“插入”这两个交互动作。

(in-package #:eikonal.math)

;;; ---------------------------------------------------------------------------
;;; 空槽导航
;;; ---------------------------------------------------------------------------

(defun formula-path-less-p (a b)
  "True when path A comes before path B in depth-first order.

A path is a list of argument indices; a shorter path is a prefix, so it comes
first.  NIL is the root and comes before every non-root path."
  (cond
    ((null a) (not (null b)))
    ((null b) nil)
    ((< (first a) (first b)) t)
    ((> (first a) (first b)) nil)
    (t (formula-path-less-p (rest a) (rest b)))))

(defun formula-empty-slot-paths (expression &optional path)
  "Paths of the (EMPTY) leaves in EXPRESSION, depth first."
  (cond
    ((formula-empty-value-p expression) (list path))
    ((formula-tree-p expression)
     (loop for index from 0 below (formula-child-count expression)
           append (formula-empty-slot-paths
                   (formula-child expression index)
                   (append path (list index)))))
    ((consp expression)
     (loop for index from 0 below (1- (length expression))
           append (formula-empty-slot-paths
                   (nth (1+ index) expression)
                   (append path (list index)))))
    (t nil)))

(defun formula-editor-next-empty-slot (state &key previous)
  "Focus the next (or, with PREVIOUS, previous) empty slot of STATE's formula.

The order is the formula's depth-first order; the search wraps around.  Return
the path focused, or NIL when the formula has no empty slot (or STATE has no
active formula).  A single (EMPTY) root returns NIL: there is nowhere to move."
  (formula-editor-flush-typing state)
  (when (formula-edit-state-gap state)
    (return-from formula-editor-next-empty-slot nil))
  (let ((formula (and state (formula-edit-state-formula state))))
    (when formula
      (let* ((paths (formula-empty-slot-paths (formula-node formula)))
             (current (formula-edit-state-path state))
             (choice
               (if previous
                   (or (loop for path in (reverse paths)
                             when (formula-path-less-p path current)
                               return path)
                       (first (last paths)))
                   (or (find-if (lambda (path)
                                  (formula-path-less-p current path))
                                paths)
                       (first paths)))))
        (when (and choice (not (equal choice current)))
          (formula-editor-focus state formula choice)
          choice)))))

(defun formula-editor-previous-empty-slot (state)
  "Focus the previous empty slot of STATE's formula (see
FORMULA-EDITOR-NEXT-EMPTY-SLOT)."
  (formula-editor-next-empty-slot state :previous t))

;;; ---------------------------------------------------------------------------
;;; 方向键：在公式子式之间按版面位置移动
;;; ---------------------------------------------------------------------------

(defun formula-content-leaf-paths (expression &optional path)
  "Paths of the content atoms/empty slots in EXPRESSION, depth first.

Structural arguments (a fence's kind, an accent's name, ...) are skipped, and a
spacing-only form contributes nothing.  MC1c：list 与节点两种形态都支持。

ME2：分类统一读 FORMULA-NODE-EDITING-ROLE；TEXT/UPRIGHT 的字符串参数与
literal delimiter 的字符串参数都不是可停叶，包装节点本身才是。

A missing optional argument is NIL, not a cell: `\\prod_k` has no upper limit to
put a caret in.  Treating NIL as a leaf made arrows stop on a cell with no text
and no source box, so the caret vanished and the next key fell back to the
formula geometry (user 2026-11-26, formula (7))."
  (cond
    ((null expression) nil)
    ((formula-tree-p expression)
     (let ((role (formula-node-editing-role expression)))
       (cond
         ((eq role :metadata) nil)
         ((or (formula-operator-node-p expression)
              (node-big-sequence-p expression))
          ;; MC2 P2: the operator glyph is an atom cell at the head path (PATH 0);
          ;; its scripts/body stay child cells.  For a BIG-first sequence PATH is
          ;; the sequence path, so PATH 0 is the folded operator header.
          (cons (append path '(0))
                (loop for index in (formula-content-argument-indices expression)
                      append (formula-content-leaf-paths
                              (formula-child expression index)
                              (append path (list index))))))
         ((formula-node-path-leaf-role-p role) (list path))
         (t
          (loop for index in (formula-content-argument-indices expression)
                append (formula-content-leaf-paths
                        (formula-child expression index)
                        (append path (list index))))))))
    ((formula-empty-value-p expression) (list path))
    ((formula-literal-delimiter-value-p expression) (list path))
    ((consp expression)
     (let ((role (formula-node-editing-role expression)))
       (cond
         ((member role '(:char-atom :text-atom :empty :literal-delimiter))
          (list path))
         ((eq role :metadata) nil)
         (t
          (let ((head (string-downcase (princ-to-string (first expression)))))
            (unless (string= head "spacing")
              (loop for index from 0 below (1- (length expression))
                    unless (formula-metadata-argument-p head index)
                      append (formula-content-leaf-paths
                              (nth (1+ index) expression)
                              (append path (list index))))))))))
    (t (list path))))

(defun formula-text-leaf-entry-offset (value direction)
  "Offset for a caret entering the text leaf VALUE from DIRECTION.

From the right the caret lands after the leaf's last character, from the left
before its first one.  NIL means \"keep the default offset 0\": a structure is
not a text leaf at all, and vertical motion passes NIL.

Entering from the left always asks for an **explicit** 0.  Without it
FORMULA-EDITOR-FOCUS keeps the offset but clears the atoms' AT-START-P flag, and
offset 0 with that flag off is drawn at the atom's **right** edge (it is where a
typed run ends) - so a Right that arrived in a cell from its left looked like it
had already stepped over the glyph: leaving the `{cases}` array landed on `=` in
item (6) with the caret on the equals sign's right side (user 2026-12-06).  The
explicit 0 sets the flag, which is the documented left-side stop
(FORMULA-CARET-CELL-X), and a following Right then still walks one cell at a
time.

The same explicit 0 used to be reserved for multi-character leaves to fix the
back-step inside `G_12`: entering it from the left put the caret on the end of
the run, and the next Right moved to offset 1, half a glyph to the LEFT."
  (multiple-value-bind (text)
      (formula-text-leaf-value value)
    (when text
      (case direction
        ;; 从右边进来落在词尾（一直是这个行为，别改）：显式 offset 也让「接着打字」
        ;; 接在这个原子后面，而不是另起一项。
        (:left (length text))
        ;; 从左边进来落在词首：单字符原子也要显式 0（靠 at-start-p 画在左沿）。
        (:right 0)))))

(defun formula-editor-focus-leaf (state formula path direction)
  "Focus leaf PATH, landing on the side DIRECTION came from.

Horizontal motion uses FORMULA-TEXT-LEAF-ENTRY-OFFSET so the caret lands on the
end of the leaf it came from; every other case keeps the plain focus (offset 0),
which is also what vertical motion needs.

算符格（`=`、`+`、关系符）**没有文字**，offset 说不清「左边」还是「右边」：
它的左落点由 AT-START-P 决定（FORMULA-CARET-CELL-X），而普通焦点会把这一位清
掉，于是从左边进来也画在等号右边——(6) 里右移离开 `{cases}` 后，光标看着像一步
跨过了等号（用户 2026-12-06）。这里从左边进来时把这一位重新点上。"
  (let* ((value (formula-path-value (formula-node formula) path))
         (offset (and (member direction '(:left :right))
                      (formula-text-leaf-entry-offset value direction))))
    (if offset
        (formula-editor-focus state formula path offset)
        (formula-editor-focus state formula path))
    (when (and (eq direction :right)
               (formula-operator-symbol-cell-p value)
               (not (formula-edit-state-atom-caret-start-p state)))
      (setf (formula-edit-state-atom-caret-start-p state) t)
      (formula-edit-state-sync-view-caret state :force t))
    state))

(defun formula-path-under-p (path ancestor)
  "True when PATH is ANCESTOR itself or lies below it."
  (and (<= (length ancestor) (length path))
       (equal ancestor (subseq path 0 (length ancestor)))))

(defun formula-path-first-difference (first second)
  "Index of the first path component where FIRST and SECOND differ, or NIL."
  (loop for a in first
        for b in second
        for index from 0
        unless (eql a b)
          do (return index)))

(defun formula-row-crossing-array (formula from to)
  "The array whose **rows** FROM and TO sit in, when they differ.

A table row is a structure cell: horizontal motion walks the cells of one row,
and changing rows is the Down/Up key's job.  Returns (values ARRAY-PATH T) so
the caller can leave that array instead of dropping into the row below (user
2026-12-06: Right at the rightmost column jumped to the first cell of the next
row, and Left at the leftmost column onto the previous row's last cell).
(values NIL NIL) when both leaves are in the same row; ARRAY-PATH may itself be
NIL for an array that is the whole formula, so the flag is what tells them
apart."
  (let ((depth (formula-path-first-difference from to)))
    (if (and depth
             ;; 走进自己的内部（TO 在 FROM 下面）不是跨行：从 array 本身接着往右
             ;; 是要**出格**，交给几何和下面的规则，不能算成又跨了一行。
             (not (formula-path-under-p to from))
             (typep (formula-path-value (formula-node formula)
                                        (subseq from 0 depth))
                    'math-array))
        (values (subseq from 0 depth) t)
        (values nil nil))))

(defun formula-leaf-beyond-array (paths path array-path direction)
  "First leaf outside ARRAY-PATH's subtree, walking from PATH in DIRECTION."
  (let* ((position (position path paths :test #'equal))
         (candidates (and position
                          (ecase direction
                            (:right (nthcdr (1+ position) paths))
                            (:left (reverse (subseq paths 0 position)))))))
    (find-if (lambda (candidate)
               (not (formula-path-under-p candidate array-path)))
             candidates)))

(defun formula-content-leaf-path-p (formula path)
  "True when PATH is one of FORMULA's content leaves."
  (member path (formula-content-leaf-paths (formula-node formula))
          :test #'equal))

(defun formula-editor-clear-mark (state)
  "Drop STATE's structural selection anchor and any extra ranges."
  (setf (formula-edit-state-anchor state) nil
          (formula-edit-state-anchor-offset state) 0
        (formula-edit-state-extra-selections state) nil)
  state)

(defun formula-editor-add-selection (state)
  "Add the current anchor/focus range to STATE's extra ranges."
  (formula-editor-flush-typing state)
  (let ((paths (formula-selection-paths state)))
    (when paths
      (setf (formula-edit-state-extra-selections state)
            (remove-duplicates
             (append (formula-edit-state-extra-selections state) paths)
             :test #'equal))
      (setf (formula-edit-state-anchor state) nil
          (formula-edit-state-anchor-offset state) 0)
      paths)))

(defun formula-editor-select-parent (state)
  "Select every content leaf under the focused node's parent; return the paths.

At the root this selects the whole formula.  The anchor goes to the first leaf
and the focus to the last, so the existing leaf-range selection covers them."
  (formula-editor-flush-typing state)
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state))
         (parent (and path (butlast path)))
         (parent-expression (if parent
                                (formula-path-value (formula-node formula)
                                                    parent)
                                (formula-node formula)))
         (leaves (formula-content-leaf-paths parent-expression parent)))
    (when leaves
      (formula-editor-focus state formula (first leaves))
      (setf (formula-edit-state-anchor state) (first leaves)
            (formula-edit-state-anchor-offset state) 0)
      (formula-editor-focus state formula (car (last leaves)))
      leaves)))

(defun formula-editor-mark (state)
  "Set STATE's selection anchor to the focused subexpression; return the path.

Any non-root subtree can be an endpoint (a fraction, a script, a single
symbol): the range is the slice of sibling arguments under the two endpoints'
common parent.  NIL for the root, or an invalid path."
  (formula-editor-flush-typing state)
  (let* ((formula (formula-edit-state-formula-or-error state))
         (path (formula-edit-state-path state)))
    (when (and path
               (formula-path-valid-p (formula-node formula) path))
      (setf (formula-edit-state-anchor state) path
            (formula-edit-state-anchor-offset state)
            (formula-edit-state-offset state))
      path)))

(defun formula-path-common-prefix (a b)
  "The common prefix of paths A and B."
  (loop while (and a b (equal (first a) (first b)))
        collect (first a) into prefix
        do (setf a (rest a) b (rest b))
        finally (return prefix)))

(defun formula-selection-paths (state)
  "Paths covered by STATE's current and extra selections, in document order.

Two content-leaf endpoints select the leaf range between them, even across
parents.  If either endpoint is a compound subtree, the common parent's
sibling slice is selected instead, preserving whole subtrees.  Ranges added
with FORMULA-EDITOR-ADD-SELECTION are merged in."
  (let ((anchor (formula-edit-state-anchor state))
        (focus (formula-edit-state-path state))
        (extra (formula-edit-state-extra-selections state)))
    (let ((current
            (when (and anchor focus)
              (let* ((formula (formula-edit-state-formula state))
                     (leaves (and formula
                                  (formula-content-leaf-paths
                                   (formula-node formula))))
                     (a (and leaves (position anchor leaves :test #'equal)))
                     (f (and leaves (position focus leaves :test #'equal))))
                (if (and a f)
                    (subseq leaves (min a f) (1+ (max a f)))
                    (let ((prefix (formula-path-common-prefix anchor focus)))
                      (cond
                        ((equal anchor prefix) (list anchor))
                        ((equal focus prefix) (list focus))
                        (t
                         ;; The sibling slice must use the parent's **content**
                         ;; arguments, not raw argument indices: fence kinds,
                         ;; accent names, BIG names and NIL optional arguments
                         ;; are arguments too, and selecting a compound cell
                         ;; used to put `:paren`/NIL into the clipboard.
                         (let* ((formula (formula-edit-state-formula state))
                                (parent (formula-path-value
                                         (formula-node formula) prefix))
                                (indices (formula-content-argument-indices parent))
                                (a-index (nth (length prefix) anchor))
                                (b-index (nth (length prefix) focus))
                                (a-pos (position a-index indices))
                                (b-pos (position b-index indices)))
                           (if (and a-pos b-pos)
                               (loop for index in
                                       (subseq indices
                                               (min a-pos b-pos)
                                               (1+ (max a-pos b-pos)))
                                     collect (append prefix (list index)))
                               (let ((start-index (min a-index b-index))
                                     (end-index (max a-index b-index)))
                                 (loop for index from start-index to end-index
                                       collect (append prefix (list index))))))))))))))
      (when (or current extra)
        (sort (remove-duplicates (append extra current) :test #'equal)
              #'formula-path-less-p)))))

(defun formula-selection-values (state)
  "The focused subexpressions covered by STATE's selection, in order.

兼容边界：clipboard/kill ring 仍要旧 quoted-list 值。算符格的值是整个算符节点
（旧视图形式），并且它已经包含 scripts/body 时不再重复列出子格。"
  (let* ((formula (formula-edit-state-formula state)))
    (when formula
      (let* ((node (formula-node formula))
             (paths (formula-selection-paths state))
             (operator-paths
               (loop for path in paths
                     when (nth-value 0 (formula-operator-head-cell node path))
                       collect path))
             (paths (remove-if
                     (lambda (path)
                       (some (lambda (operator)
                               (let ((parent (butlast operator))
                                     (index (first (last operator))))
                                 (and (equal (butlast path) parent)
                                      (> (first (last path)) index)
                                      ;; A BIG-first sequence's body siblings are
                                      ;; not part of the operator atom; named /
                                      ;; limits operators carry their body.
                                      (or (not (formula-cell-big-sequence-p
                                                (formula-path-value node parent)))
                                          (<= (first (last path)) 2)))))
                             operator-paths))
                     paths)))
        (when paths
          (mapcar (lambda (path) (formula-path-value node path)) paths))))))

(defun formula-source-box-center (formula path)
  "Pixel center of PATH in FORMULA as (values X Y), or NIL.

Y grows downwards from the formula's top; the scale is the same one the object
draws with, so a caller can compare centers from one typeset box tree."
  (handler-case
      (multiple-value-bind (node x baseline)
          (formula-ink-box formula path)
        (when node
          (let* ((scale (or (formula-scale formula) +default-formula-scale+))
                 (box (formula-box formula)))
            (values (* scale (+ x (/ (formula-box-width node) 2)))
                    (* scale (- (formula-box-height box)
                                baseline
                                (/ (- (formula-box-depth node)
                                      (formula-box-height node))
                                   2)))))))
    (error () nil)))

(defun formula-bracket-group-expression-p (value)
  "True when VALUE is a bracketed group: a fence or a delimiter pair (⟨…⟩, (…))."
  (if (formula-tree-p value)
      (or (typep value 'math-fence)
          (typep value 'math-delimiter))
      (and (consp value)
           (symbolp (first value))
           (member (symbol-name (first value)) '("FENCE" "DELIM")
                   :test #'string=))))

(defun formula-script-expression-p (value)
  "True when VALUE is a superscript or subscript node (SUP/SUB, ^/_)."
  (let ((name (and (formula-tree-p value) (formula-form-head-name value))))
    (and name (member (string-upcase name) '("SUP" "^" "SUB" "_")
                      :test #'string=))))

(defun formula-sup-expression-p (value)
  "True when VALUE is a superscript node (SUP, ^)."
  (let ((name (and (formula-tree-p value) (formula-form-head-name value))))
    (and name (member (string-upcase name) '("SUP" "^") :test #'string=))))

(defun formula-frac-expression-p (value)
  "True when VALUE is a fraction node (FRAC/DIVIDE) with content arguments.

A plain `/` symbol in a sequence is a leaf, not a fraction: it has no
arguments.  Treating it as a composite cell gave it a phantom caret stop
whose :left neighbour was the stop itself, so Left focused the same path
again, returned T and swallowed the key (user 2026-12-28: caret stuck on
`/` in `e^{-βH_bath}/Z_B`)."
  (let ((name (and (formula-tree-p value) (formula-form-head-name value)))
        (arguments (and (formula-tree-p value)
                        (formula-content-argument-indices value))))
    (and name
         (member (string-upcase name) '("FRAC" "/" "DIVIDE") :test #'string=)
         (rest arguments)
         t)))

(defun formula-editor-composite-cell-p (value)
  "True for a composite cell that owns a caret stop of its own.

A bracketed group (the stop is just after its closing delimiter), a sup/sub
script node (just after the exponent/subscript) and a fraction (just after the
denominator) are each one cell with one caret stop."
  (or (formula-bracket-group-expression-p value)
      (formula-script-expression-p value)
      (formula-frac-expression-p value)))

(defun formula-editor-enclosing-cell-chain (formula path)
  "Paths of the composite cells that end at PATH, innermost first.

A cell ends at PATH when every step from PATH up to the cell enters the parent's
**last content argument**: `⟨T b_1 b_2^†⟩` ends at the dagger, so its group cell
is the stop to the dagger's right; the script `b_2^†` ends at the dagger too, so
the script cell sits between the dagger and the group cell."
  (let ((expression (formula-node formula))
        (cells '()))
    (loop for child = path then parent
          while (consp child)
          for parent = (butlast child)
          for parent-value = (formula-path-value expression parent)
          for content = (formula-content-argument-indices parent-value)
          while (eql (first (last child)) (first (last content)))
          when (formula-editor-composite-cell-p parent-value)
            do (push parent cells))
    (nreverse cells)))

(defun formula-editor-enclosing-group-path (formula path)
  "Path of the innermost bracketed group PATH ends, or NIL."
  (find-if (lambda (cell)
             (formula-bracket-group-expression-p
              (formula-path-value (formula-node formula) cell)))
           (formula-editor-enclosing-cell-chain formula path)))

(defun formula-editor-path-prefix-p (prefix path)
  (and (<= (length prefix) (length path))
       (equal prefix (subseq path 0 (length prefix)))))

(defun formula-editor-script-ancestors (formula path)
  "PATH 的每一层上下标归属，最内层在前；每项 (SCRIPT BASE SCRIPT-ARG SUP-P)。

SCRIPT 是 sup/sub 节点的路径，BASE / SCRIPT-ARG 是它的基与指数（下标）的内容
路径。上下键靠这份归属在基与脚本之间直上直下，不再比较盒中心。"
  (let ((expression (formula-node formula))
        (result '()))
    (loop for prefix = (butlast path) then (butlast prefix)
          while prefix
          for value = (formula-path-value expression prefix)
          when (formula-script-expression-p value)
            do (let ((indices (formula-content-argument-indices value)))
                 (when (second indices)
                   (push (list prefix
                               (append prefix (list (first indices)))
                               (append prefix (list (second indices)))
                               (formula-sup-expression-p value))
                         result))))
    (nreverse result)))

(defun formula-editor-cell-neighbors (paths cell)
  "Reading-order neighbours of the composite CELL in PATHS.

Returns (values LAST-LEAF NEXT-LEAF): CELL's last content leaf and the first
leaf after CELL (NIL when CELL ends the formula).  The cell's own caret stop
sits between the two, so Right from LAST-LEAF stops at the cell before reaching
NEXT-LEAF."
  (let* ((leaves (remove-if-not (lambda (path) (formula-path-under-p path cell))
                                paths))
         (last-leaf (first (last leaves)))
         (position (and last-leaf
                        (> (length last-leaf) (length cell))
                        (position last-leaf paths :test #'equal)))
         (next (and position (nth (1+ position) paths))))
    (values last-leaf
            (and next (not (formula-path-under-p next cell)) next))))

(defun formula-editor-spatial-move (state direction)
  "Move STATE's focus to the nearest content leaf in DIRECTION.

Uses the typeset sub-box centers, so left/right follow the page and up/down move
between a numerator and denominator or a base and script.  A cell without a box
falls back to the leaf order (and NIL at the end, which lets the caret leave)."
  (formula-editor-flush-typing state)
  (let* ((formula (formula-edit-state-formula-or-error state))
         (current (formula-edit-state-path state))
         (current-value (formula-path-value (formula-node formula) current))
         (paths (formula-content-leaf-paths (formula-node formula))))
    ;; 复合格（括号组、上下标脚本、分式）各有一个自己的停靠格：组格在右括号
    ;; 之后，脚本格在指数/下标之后，分式格在分母之后。焦点停在格上时不能再往
    ;; 自己的内容叶里钻（旧的中心搜索会把光标送回左括号内）。
    ;;   右：先走同末叶的外层复合格（由内向外），再走格后的第一叶，都没有才
    ;;       离开公式，让文档光标接管；
    ;;   左：回到格内紧前面的停靠点——内层复合格，或格内最后一叶；
    ;;   下：没有格内目标，离开公式（与旧行为一致）。
    (when (formula-editor-composite-cell-p current-value)
      (when (eq direction :left)
        (multiple-value-bind (last next)
            (formula-editor-cell-neighbors paths current)
          (declare (ignore next))
          (when last
            (let* ((chain (formula-editor-enclosing-cell-chain formula last))
                   (inner (loop for cell in chain
                                until (equal cell current)
                                collect cell)))
              (if inner
                  (formula-editor-focus state formula (first (last inner)))
                  (formula-editor-focus-leaf state formula last direction))
              (return-from formula-editor-spatial-move t)))))
      (when (eq direction :right)
        (let ((outer (formula-editor-enclosing-cell-chain formula current)))
          (when outer
            (formula-editor-focus state formula (first outer))
            (return-from formula-editor-spatial-move t)))
        (multiple-value-bind (last next)
            (formula-editor-cell-neighbors paths current)
          (declare (ignore last))
          (when next
            (formula-editor-focus-leaf state formula next direction)
            (return-from formula-editor-spatial-move t))))
      (when (member direction '(:up :down))
        ;; 脚本格的光标画在脚本自己那一行：朝基那一下（上标的 :down、下标的 :up）
        ;; 回到基的最后一叶，反方向离开公式，与普通叶的上下一致。
        (when (formula-script-expression-p current-value)
          (let* ((indices (formula-content-argument-indices current-value))
                 (base (and (first indices) (append current (list (first indices)))))
                 (toward-base (if (formula-sup-expression-p current-value) :down :up))
                 (last (and (eq direction toward-base)
                            (first (last (remove-if-not
                                          (lambda (path)
                                            (formula-editor-path-prefix-p base path))
                                          paths))))))
            (when last
              (formula-editor-focus-leaf state formula last direction)
              (return-from formula-editor-spatial-move t))))
        (return-from formula-editor-spatial-move nil)))
    (when (and current (member direction '(:up :down)))
      ;; 上下键在基与上下标之间直上直下。量盒中心会把光标带到隔壁格的上下标
      ;; （x^a 的 a 往下落在 y_b 的 y 上，因为 y 的中心更近），下标又常常矮到过不了
      ;; 「竖向为主」的门槛（a_k 的 k 往上去不了自己的基 a）。所以按归属走：
      ;; 脚本叶朝基 → 基的最后一叶；基的最后一叶朝脚本 → 脚本的第一叶。
      (dolist (entry (formula-editor-script-ancestors formula current))
        (destructuring-bind (script base script-arg sup-p) entry
          (declare (ignore script))
          (let* ((base-leaves (remove-if-not
                               (lambda (path)
                                 (formula-editor-path-prefix-p base path))
                               paths))
                 (script-leaves (remove-if-not
                                 (lambda (path)
                                   (formula-editor-path-prefix-p script-arg path))
                                 paths))
                 (toward-base (if sup-p :down :up))
                 (around (if sup-p :up :down))
                 (target (cond
                           ((and (eq direction toward-base)
                                 (formula-editor-path-prefix-p script-arg current))
                            (first (last base-leaves)))
                           ((and (eq direction around)
                                 (equal current (first (last base-leaves)))
                                 script-leaves)
                            (first script-leaves)))))
            (when target
              (formula-editor-focus-leaf state formula target direction)
              (return-from formula-editor-spatial-move t))))))
    ;; 复合格（括号组、上下标脚本、分式）的最后一叶按右：在阅读顺序里还有自己
    ;; Inside a text leaf, left/right are character motions; only at the ends
    ;; does the spatial move take over.
    (multiple-value-bind (text kind)
        (formula-text-leaf-value (formula-path-value
                                  (formula-node formula) current))
      (let* ((offset (and text (formula-text-offset state text)))
             ;; `alpha`/`beta`/`pi` are single glyphs in the math font even
             ;; though their Lisp symbol names are several characters.  Walking
             ;; their name one character at a time leaves the caret on the same
             ;; rendered glyph for several presses (user 2026-11-24: `cos
             ;; alpha` right moved in place).  Known named symbols are one cell;
             ;; ordinary identifiers and numbers keep character motion.
             (named-symbol-p
               (and (eq kind :symbol)
                    text
                    (known-symbol-p (string-downcase text)))))
        (case direction
          (:left
           (when (and text (plusp offset)
                      ;; Multi-character atoms (numbers, identifiers, strings)
                      ;; are traversed character by character through both
                      ;; endpoints.  The old `< 1 offset' guard stopped at
                      ;; offset 1 and made `123` unreachable from the left;
                      ;; the right guard stopped before the final offset.
                      ;; One-character symbols/numbers still leave the cell on
                      ;; the first press (no extra stop at offset 0).
                      (not named-symbol-p)
                      (or (member kind '(:string :text))
                          (> (length text) 1)))
             (formula-editor-focus state formula current (1- offset))
             (return-from formula-editor-spatial-move t)))
          (:right
           (when (and text (< offset (length text))
                      (not named-symbol-p)
                      (or (member kind '(:string :text))
                          (> (length text) 1)))
             (formula-editor-focus state formula current (1+ offset))
             (return-from formula-editor-spatial-move t))))))
    ;; 复合格（括号组、上下标脚本、分式）的最后一叶按右：在阅读顺序里还有自己
    ;; 的停靠格，由内向外逐格停（a_k 的 k → 脚本格 → 组格 → 句点；b_2^† 的 † →
    ;; 脚本格 → 组格；分母末叶 → 分式格）。少了这一站，格内最后一叶按右就直接
    ;; 跳过右括号/退出数学环境（用户 2026-12-17 / 2026-12-16）。放在算符格两落点
    ;; 之前，格内末尾的算符字形（如 †）按右也是先到脚本格/组格。
    (when (and (eq direction :right) current)
      (let ((chain (formula-editor-enclosing-cell-chain formula current)))
        (when chain
          (formula-editor-focus state formula (first chain))
          (return-from formula-editor-spatial-move t))))
    ;; 算符格（`=`、`+`、关系符）是一个字形，没有「格内」的偏移可走，但它有**两处**
    ;; 落点：字的右边和左边。左/右键先在这两处之间走，再跨到相邻叶——以前只有右边
    ;; 一处，焦点在等号右边按左会直接跨过整格，跳过中间那段关系间距（`ε=µ` 里
    ;; 5.5px），看起来像跑到「更左边」（用户 2026-12-05）。
    (when (and current
               ;; Shift+方向键是在扩选区：锚点已经落下，按键该按「整格」走，
               ;; 不要在这两处落点之间多停一次。
               (null (formula-edit-state-anchor state))
               (formula-operator-symbol-cell-p
                (formula-path-value (formula-node formula) current)))
      (let ((start-p (formula-edit-state-atom-caret-start-p state)))
        (case direction
          (:left
           (unless start-p
             (setf (formula-edit-state-atom-caret-start-p state) t)
             (formula-edit-state-sync-view-caret state :force t)
             (return-from formula-editor-spatial-move t)))
          (:right
           (when start-p
             (setf (formula-edit-state-atom-caret-start-p state) nil)
             (formula-edit-state-sync-view-caret state :force t)
             (return-from formula-editor-spatial-move t))))))
    ;; Left/Right walk the **leaf list order**, not the nearest box centre.
    ;; The leaves are emitted depth-first in typesetting order, which is the
    ;; reading order; box centres skip any cell whose source box is missing
    ;; (an accented nucleus, a nested script) and can jump over a whole nested
    ;; subexpression, so `〈a|a′〉=∏_k(1+…)` went `1` → first `a` and skipped
    ;; cells (user 2026-11-26).  Up/Down stay geometric (rows, base/script).
    (when (and current (member direction '(:left :right)))
      (let* ((position (position current paths :test #'equal))
             (crossed nil)
             (target (and position
                          (ecase direction
                            (:right (nth (1+ position) paths))
                            (:left (and (plusp position)
                                        (nth (1- position) paths)))))))
        (when (eq direction :left)
          ;; 复合格外第一叶按左：先停在复合格（由外向内，与右键对称）。
          (when target
            (let ((chain (formula-editor-enclosing-cell-chain formula target)))
              (when chain
                (formula-editor-focus state formula (first (last chain)))
                (return-from formula-editor-spatial-move t)))))
        ;; 表格的行不靠左右键换：最右列再按右**离开这一行的格子**；换行是下/上键
        ;; 的事（用户 2026-12-06）。离开时先停在**这一格自己的末尾**——焦点落到
        ;; array 上，光标贴在它的右沿，仍然在外层表格的同一个格里；再按一次才出格
        ;; （用户 2026-12-06 第二次：以前直接跳到下一格 `=`）。array 本身就是整条
        ;; 公式时没有外层格子可停，直接离开公式。
        ;; 左移这边结构焦点只能画在右沿，停在 array 上会横跨整块，所以直接跨到
        ;; array 外面按顺序最近的一叶，外层 array 再逐层跨。
        (loop
          (multiple-value-bind (array crossing)
              (and target (formula-row-crossing-array formula current target))
            (unless crossing (return))
            (case direction
              (:right
               (when array
                 (formula-editor-focus state formula array)
                 (return-from formula-editor-spatial-move t))
               (return-from formula-editor-spatial-move nil))
              (:left
               (setf crossed t
                     target (formula-leaf-beyond-array
                             paths target array direction))))))
        (when target
          (formula-editor-focus-leaf state formula target direction)
          (return-from formula-editor-spatial-move t))
        ;; 跨行说明这一行已经到头：array 外面也没有格子时就是离开公式，不能让后面
        ;; 的几何兜底再把光标塞进外层表格的下一行。
        (when crossed
          (return-from formula-editor-spatial-move nil))))
    (if (null current)
        ;; The root caret sits at the formula's right edge (FORMULA-CARET-POSITION
        ;; uses 1.0 for the root).  Right/Down from there must leave the formula;
        ;; only Left/Up walk back into the last cell.  The old fallback made Root
        ;; always jump to the first cell, so after typing `)` (which focuses the
        ;; root of a top-level fence) the next Right went back inside the
        ;; parentheses instead of leaving them.
        (let ((target (case direction
                        ((:left :up) (first (last paths))))))
          (when target
            (formula-editor-focus-leaf state formula target direction)
            t))
        (multiple-value-bind (current-x current-y)
            (formula-source-box-center formula current)
          (if (null current-x)
              (let* ((descendants
                       (and current
                            (remove-if-not
                             (lambda (path)
                               (and (> (length path) (length current))
                                    (equal (subseq path 0 (length current))
                                           current)))
                             paths)))
                     (target (cond
                               (descendants
                                (case direction
                                  ((:right :down)
                                   (first descendants))
                                  ((:left :up)
                                   (first (last descendants)))))
                               ;; 当前格和它的子孙都没有 source box：几何上没有
                               ;; 可走的方向。以前这里回落到**整条公式的第一/
                               ;; 最后一叶**，于是右键从中间某格跳回公式开头、
                               ;; 再往右又回到中间，在两格之间死循环（用户
                               ;; 2026-11-26 报公式 (7)）。改成按**表达式顺序**
                               ;; 取下一/上一叶；没有下一叶就返回 NIL，让
                               ;; FORMULA-EDITOR-MOVE 正常退出公式。
                               (t
                                (let ((position
                                        (and current
                                             (position current paths
                                                       :test #'equal))))
                                  (and position
                                       (case direction
                                         ((:right :down)
                                          (nth (1+ position) paths))
                                         ((:left :up)
                                          (and (plusp position)
                                               (nth (1- position) paths))))))))))
                ;; If the current path is already the fallback target and it has
                ;; no source box, focusing it again would swallow the key
                ;; forever: the caret cannot move, the formula never deactivates,
                ;; and every arrow press returns T.  This is especially visible in
                ;; an empty fence just after typing `(`: the `(EMPTY)` slot has no
                ;; tagged box.  Returning NIL lets FORMULA-EDITOR-MOVE deactivate
                ;; and the document caret leave the formula.
                (when (and target (not (equal target current)))
                  (formula-editor-focus-leaf state formula target direction)
                  t))
              (let ((best nil)
                    (best-distance nil))
            (dolist (path paths)
              (unless (or (equal path current)
                          ;; 从一个**结构**（array、分式…）往右走出去，不能再钻回它
                          ;; 自己的格子：停在 array 末尾的那一下会被几何又送回最后
                          ;; 一格，来回抽搐（用户 2026-12-06）。
                          (and (eq direction :right)
                               (formula-path-under-p path current)))
                (multiple-value-bind (x y) (formula-source-box-center formula path)
                  (when (and x
                             (let ((dx (abs (- x current-x)))
                                   (dy (abs (- y current-y))))
                               (and (ecase direction
                                      (:left (< x current-x))
                                      (:right (> x current-x))
                                      (:up (< y current-y))
                                      (:down (> y current-y)))
                                    ;; A cell beside the current one in a
                                    ;; matrix can sit a couple of pixels lower
                                    ;; because rows have their own baseline; a
                                    ;; vertical move must be more vertical than
                                    ;; horizontal (and vice versa).
                                    (ecase direction
                                      ((:left :right) (> dx (* 1/2 dy)))
                                      ((:up :down) (> dy (* 1/2 dx)))))))
                    (let ((distance (+ (expt (- x current-x) 2)
                                       (expt (- y current-y) 2))))
                      (when (or (null best-distance)
                                (< distance best-distance))
                        (setf best path
                              best-distance distance)))))))
                (when best
                  ;; 几何挑中的那一叶在另一行：横向移动同样先停在那一层 array 的
                  ;; 末尾，不横跨到下一行（上/下键本来就是换行，不能拦）。
                  (multiple-value-bind (array crossing)
                      (and (member direction '(:left :right))
                           (formula-row-crossing-array formula current best))
                    (when crossing
                      (when array
                        (formula-editor-focus state formula array)
                        (return-from formula-editor-spatial-move t))
                      (return-from formula-editor-spatial-move nil)))
                  (formula-editor-focus-leaf state formula best direction)
                  t)))))))

(defun formula-editor-goto-edge (state edge)
  "Move STATE's focus to the first/last content leaf of the whole formula.

C-a/C-e inside a formula must not silently walk the document caret out of the
formula and leave the structural state behind: the formula owns the caret while
focused, and its own edges are the formula's first/last cell.  Entering a cell
uses the edge the caller came from (offset 0 at the start, end of text at the
end), mirroring FORMULA-TEXT-LEAF-ENTRY-OFFSET.
"
  (let ((formula (and state (formula-edit-state-formula state))))
    (when formula
      (formula-editor-clear-gap state)
      (let* ((paths (formula-content-leaf-paths (formula-node formula)))
             (path (if (eq edge :start) (first paths) (first (last paths)))))
        (when paths
          (formula-editor-flush-typing state)
          (let* ((value (formula-path-value (formula-node formula) path))
                 (text (nth-value 0 (formula-text-leaf-value value)))
                 (offset (if (and (eq edge :end) text) (length text) 0)))
            (formula-editor-focus state formula path offset)
            (when (and (eq edge :end)
                       (formula-operator-symbol-cell-p value))
              ;; 算符格没有文字，offset 说不清左右；C-e 落在它的右边缘。
              (setf (formula-edit-state-atom-caret-start-p state) nil))
            t))))))

(defun formula-editor-move (state direction)
  "Move STATE's focus with an arrow key; NIL means leave the formula.

If there is no content leaf in DIRECTION, deactivate the structural editor so
the document caret can move past the formula instead of leaving a stale focus
frame drawn inside it."
  (when (formula-edit-state-gap state)
    (formula-editor-resolve-gap-focus state))
  (or (formula-editor-spatial-move state direction)
      (progn
        (deactivate-structure-formula state)
        nil)))

(defmethod api:inline-object-move ((object formula) direction)
  "Arrow keys move inside a focused formula; NIL lets the document caret move."
  (let ((state (current-formula-edit-state)))
    (when (and state (eq object (formula-edit-state-formula state)))
      (formula-editor-move state direction))))

(defmethod api:inline-object-line-edge ((object formula) edge)
  "C-a/C-e 在公式里是「整条公式的首/末内容格」，不是把文档光标移出去。"
  (let ((state (current-formula-edit-state)))
    (when (and state
               (eq object (formula-edit-state-formula state))
               (formula-edit-state-caret-on-formula-p state))
      (formula-editor-goto-edge state edge))))

(defmethod api:inline-object-enter ((object formula) direction)
  "The caret just landed on OBJECT: enter the formula at the edge it came from.

Moving right onto a formula focuses its first cell, moving left onto it focuses
its last cell — so arrows walk into and (via INLINE-OBJECT-MOVE at the edges)
back out of the inline math area, the way TeXmacs does (user 2026-11-22).
Entering from the right puts the caret at the END of the last cell, not at its
start: offset 0 drew the caret one atom to the left of the edge the arrow came
from, and the next Left left the formula without walking through that atom.
Entering from the left mirrors it: a multi-character cell is entered at its
first character, so the next Right advances inside the cell instead of dragging
the caret back to its middle (FORMULA-TEXT-LEAF-ENTRY-OFFSET).
Vertical motion does not enter: a formula is one item on its line."
  (when (member direction '(:left :right))
    ; swallow-ok: 公式内联对象进入时的 view-state 探测回落
    (let ((view-state (ignore-errors (api:current-view-state))))
      (when view-state
        (let ((state (ensure-formula-edit-state view-state)))
          ;; Landing on a formula ends the previous cell's typed run, even
          ;; when it is the same formula (the caret moved to its edge).
          (formula-editor-flush-typing state)
          (let* ((current (formula-edit-state-formula state))
                 (object (if (and current
                                  (eql (formula-identity current)
                                       (formula-identity object)))
                             current
                             object))
                 (paths (formula-content-leaf-paths
                         (formula-node object)))
                 (path (if (eq direction :left)
                            (first (last paths))
                            (first paths))))
            (formula-editor-reset-run state)
            ;; Both edges use FORMULA-TEXT-LEAF-ENTRY-OFFSET: the cell is entered
            ;; on the side the arrow came from, so the next arrow walks through
            ;; the cell instead of stepping back over it (see that function).
            (formula-editor-focus-leaf state object path direction)
            ;; 边界位（对象左缘/右缘）已经被方向键停过了。从边界进公式时若只落到内容的
            ;; 第一个/最后一个位置，屏幕上和边界是同一处，这一下按键看着像没动
            ;; （用户 2026-12-27：在公式前按右，「没有到 d 后面，只在 d 前面稍微动了
            ;; 一下」）。所以进入后再往同方向走一格；只有那一步会离开公式时才退回
            ;; 进入位（单格公式没有别的落点）。
            (let ((entry-path (formula-edit-state-path state))
                  (entry-offset (formula-edit-state-offset state))
                  (entry-start (formula-edit-state-atom-caret-start-p state)))
              (unless (formula-editor-spatial-move state direction)
                (formula-editor-focus state object entry-path entry-offset)
                (setf (formula-edit-state-atom-caret-start-p state) entry-start)
                (formula-edit-state-sync-view-caret state :force t)))
            t))))))

;;; ---------------------------------------------------------------------------
;;; 退出
;;; ---------------------------------------------------------------------------

(defun formula-editor-exit (state &key view-state)
  "Leave STATE's structural editor and put the document caret after the formula.

With VIEW-STATE, update that view; otherwise use the current view.  Return true
when a formula was active.  The caret update is what makes the next typed
character go to the document instead of back into the formula."
  (let* ((formula (formula-edit-state-formula state))
         (node-path (formula-edit-state-node-path state))
         (index (formula-edit-state-node-index state))
         (document (formula-edit-document))
         ; swallow-ok: 公式编辑器退出时的 view-state/刷新回落；编辑数据已在文档
         (view-state (or view-state (ignore-errors (api:current-view-state)))))
    (when formula
      (deactivate-structure-formula state)
      (when view-state
        (let ((after (cond
                       ((and document node-path)
                        ; swallow-ok: 公式编辑器退出时的 view-state/刷新回落；编辑数据已在文档
                        (ignore-errors
                          (eikonal.document:document-gap-next
                           document
                           (api:make-document-position-path node-path 0))))
                       ((and document index)
                        ; swallow-ok: 公式编辑器退出时的 view-state/刷新回落；编辑数据已在文档
                        (ignore-errors
                          (eikonal.document:document-gap-next
                           document (api:make-document-position index 0)))))))
          (when after
            (%write-view-caret view-state after))))
      ;; RD8.2：退出只改焦点/对象内光标，重画这条公式的盒即可。
      (formula-refresh-focus-object formula)
      t)))

;;; ---------------------------------------------------------------------------
;;; 插入
;;; ---------------------------------------------------------------------------

(defun %document-mnsymbol-p (document)
  ; swallow-ok: 文档 mnsymbol 样式探测是可选元数据
  (let ((value (ignore-errors
                (eikonal.eikon:eikon-document-field
                 document "mnsymbol-p"))))
    (and value t)))

(defun insert-formula-at-caret (&key (expression (empty))
                                     (style :display)
                                     session
                                     (mnsymbol-p nil mnsymbol-p-p))
  "Insert EXPRESSION as a formula at SESSION's caret and enter its editor.

SESSION defaults to the current document session.  Return the formula, or NIL
when there is no editable document session.  The formula is inserted as one
inline-object node (a document transaction), the document caret is placed on
that node so subsequent characters reach INLINE-OBJECT-INSERT-CHARACTER, and
the view's formula edit state is focused on the formula root.

STYLE is the TeX math style the formula is typeset in: `:DISPLAY` (the
default, and what every existing caller got) or `:INLINE` (text style:
smaller, limits beside the operator).  It is a property of the formula
object, not of the insertion path, so both variants are still one
inline-object node."
  ;; A session lookup failure must reach the command boundary, not look like
  ;; "no editable surface".
  (let* ((session (or session (api:current-document-session)))
         (view-state (and session (api:session-view-state session)))
         (caret (and view-state (api:view-state-caret view-state))))
    (when (and session view-state caret)
      (let* ((document (api:session-document session))
             (*formula-edit-document* document)
             (formula (make-math-formula
                       expression :style style
                       :mnsymbol-p (if mnsymbol-p-p
                                       mnsymbol-p
                                       (or (%document-mnsymbol-p document)
                                           *math-mnsymbol-p*))
                       :mnsymbol-p-explicit mnsymbol-p-p))
             (range (api:make-document-range caret caret)))
        (api:session-edit session :insert-object
                          :range range
                          :nodes (list (api:make-inline-object formula)))
        ;; The caret must sit *on* the object, not after it: the document
        ;; editor dispatches a typed character to the inline object at the
        ;; caret, and the formula only receives it when it is that object.
        (let ((index (formula-node-index-in document formula)))
          (when index
            (%write-view-caret
             view-state (api:make-document-position index 0) session)))
        (let ((state (ensure-formula-edit-state view-state)))
          ;; 新公式是干净的一轮输入：状态按节点下标重对对象，同一个下标上的新公式会被
          ;; 认成「还是那一个」，上一轮的键入串就会接上去（用户 2026-11-22）。
          (formula-editor-reset-run state)
          (formula-editor-focus state formula nil))
        (formula-refresh-session-pane session)
        formula))))

;;; ---------------------------------------------------------------------------
;;; 命令与键
;;; ---------------------------------------------------------------------------

(api:define-user-command (insert-formula
                          :name "Insert an empty formula"
                          :command-table api:global-table) ()
  "插入空公式并进入输入模式：直接键入，Tab/Shift-Tab 跳空槽，C-c C-] 退出。"
  (let ((formula (insert-formula-at-caret)))
    (api:display-message
     (if formula
         "公式输入：直接键入；Tab 展开/循环字母或乘号变体或跳空槽；C-c C-] 退出。"
         "当前没有可编辑的 document surface。"))))

(defun formula-refresh-after-variant ()
  "Redraw the pane after Tab installed a variant.

Variant cycling is a direct edit, the way TeXmacs Tab works: the glyph changes,
the minibuffer stays free of a candidate list.  The completion/typing hints are
shown by the character-insertion path, not by Tab."
  ; swallow-ok: 公式显示变体探测回落
  (ignore-errors
    (formula-refresh-session-pane (api:current-document-session))))

(api:define-user-command (formula-next-empty-slot
                          :name "Next formula placeholder or variant"
                          :command-table api:global-table) ()
  "Tab：空格之后先把分隔符变成有宽度的空格；否则展开/循环变体或跳空槽。"
  (let ((state (current-formula-edit-state)))
    (when (and state (formula-edit-state-formula state))
      (cond
        ((formula-editor-confirm-space state)
         (formula-refresh-current-surface)
         (api:display-message "已插入空格"))
        (t
         (multiple-value-bind (name)
             (formula-editor-complete-variant state)
           (cond
             (name
              (formula-refresh-after-variant)
              (api:display-message
               "变体 ~a" (or (symbol-char name) name)))
             (t
              (multiple-value-bind (op-name)
                  (formula-editor-cycle-operator-variant state)
                (cond
                  (op-name
                   (formula-refresh-after-variant)
                   (api:display-message
                    "变体 ~a" (or (symbol-char op-name) op-name)))
                  (t
                   (let ((path (formula-editor-next-empty-slot state)))
                     (if path
                         (progn
                           (formula-refresh-focus-object
                            (formula-edit-state-formula state))
                           (api:display-message
                            "空槽 ~a" (formula-path-string path)))
                         (api:display-message "没有下一个空槽。"))))))))))))))

(api:define-user-command (formula-previous-empty-slot
                          :name "Previous formula placeholder or variant"
                          :command-table api:global-table) ()
  "Shift-Tab：反向循环字母/乘号变体；没有变体时跳上一个空槽。"
  (let ((state (current-formula-edit-state)))
    (when (and state (formula-edit-state-formula state))
      (multiple-value-bind (name)
          (formula-editor-complete-variant state :previous t)
        (cond
          (name
           (formula-refresh-after-variant)
           (api:display-message
            "变体 ~a" (or (symbol-char name) name)))
          (t
           (multiple-value-bind (op-name)
               (formula-editor-cycle-operator-variant state :previous t)
             (cond
               (op-name
                (formula-refresh-after-variant)
                (api:display-message
                 "变体 ~a" (or (symbol-char op-name) op-name)))
               (t
                (let ((path (formula-editor-previous-empty-slot state)))
                  (if path
                      (progn
                        (formula-refresh-focus-object
                         (formula-edit-state-formula state))
                        (api:display-message
                         "空槽 ~a" (formula-path-string path)))
                      (api:display-message "没有上一个空槽。"))))))))))))

(api:define-user-command (formula-choose-symbol
                          :name "Choose a formula symbol from a menu"
                          :command-table api:global-table) ()
  "按当前前缀弹出符号候选菜单（C-c C-|），选中即替换当前格。"
  (let ((state (current-formula-edit-state)))
    (if (and state (formula-edit-state-formula state))
        (let ((prefix (formula-completion-prefix state)))
          (cond
            ((or (null prefix) (zerop (length prefix)))
             (api:display-message
              "先在公式里键入符号名前缀。"))
            (t
             (let ((candidates (formula-symbol-candidates prefix)))
               (cond
                 ((null candidates)
                  (api:display-message
                   "没有匹配的符号名。"))
                 ((null (rest candidates))
                  (formula-editor-insert-symbol state (first candidates))
                  ; swallow-ok: 公式显示运算符变体探测回落
                  (ignore-errors
                    (formula-refresh-current-surface))
                  (api:display-message
                   "已插入符号 ~a" (first candidates)))
                 (t
                  (let* ((frame eikonal.clim:*application-frame*)
                         (choice
                           (handler-case
                               (eikonal.clim:menu-choose
                                candidates
                                :associated-window
                                (and frame
                                     (eikonal.clim:frame-top-level-sheet frame))
                                :label (format nil "Symbols: ~a" prefix)
                                :default-item (first candidates))
                             (error (condition)
                               (api:display-message
                                "符号菜单打不开：~a" condition)
                               nil))))
                    (when choice
                      (formula-editor-insert-symbol state choice)
                      ; swallow-ok: 公式显示运算符变体探测回落
                      (ignore-errors
                        (formula-refresh-current-surface))
                      (api:display-message
                       "已插入符号 ~a" choice)))))))))
        (api:display-message
         "当前没有活动的公式编辑。"))))

(defun formula-template-category (name)
  "A short human category for the template NAME."
  (cond
    ((member name '("text" "upright") :test #'string-equal) "Text")
    ((member name '("cancel" "boxed" "overbrace" "underbrace")
             :test #'string-equal) "Decoration")
    ((member name '("frac" "binom") :test #'string-equal) "Fraction")
    ((string-equal name "sqrt") "Root")
    ((member name '("abs" "floor" "ceil" "angle" "norm") :test #'string-equal)
     "Delimiter")
    ((member name '("matrix" "matrix3" "pmatrix" "pmatrix3" "bmatrix"
                    "bmatrix3" "vmatrix" "vmatrix3" "cases" "cases3")
             :test #'string-equal) "Matrix")
    ((member name '("sum" "prod" "int") :test #'string-equal) "Big operator")
    ((member name +formula-limit-template-names+ :test #'string-equal) "Limit")
    ((member name +formula-binary-function-template-names+ :test #'string-equal)
     "Binary function")
    ((member name +formula-function-template-names+ :test #'string-equal)
     "Function")
    (t "Other")))

(api:define-user-command (formula-choose-template
                          :name "Choose a formula template from a palette"
                          :command-table api:global-table) ()
  "弹出按类别分组的模板菜单（C-c C-}），选中即插入当前焦点。"
  (let ((state (current-formula-edit-state)))
    (if (and state (formula-edit-state-formula state))
        (progn
          (formula-editor-flush-typing state)
          (let* ((frame eikonal.clim:*application-frame*)
                 (items (mapcar (lambda (name)
                                (list (format nil "~a — ~a"
                                              (formula-template-category name)
                                              name)
                                      :value name))
                              +formula-template-names+))
                 (choice (handler-case
                           (eikonal.clim:menu-choose
                            items
                            :associated-window
                            (and frame
                                 (eikonal.clim:frame-top-level-sheet frame))
                            :label "Formula templates"
                            :default-item "frac")
                         (error (condition)
                           (api:display-message
                            "模板菜单打不开：~a" condition)
                           nil))))
          (when choice
            (formula-editor-insert-template state choice)
            ; swallow-ok: 公式模板分类探测是可选 UI 元数据
            (ignore-errors
              (formula-refresh-current-surface))
            (api:display-message
             "已插入模板 ~a" choice))))
        (api:display-message
         "当前没有活动的公式编辑。"))))

(api:define-user-command (formula-insert-symbol
                          :name "Insert a formula symbol"
                          :command-table api:global-table) ()
  "从补全列表选一个符号名替换当前格（C-c C-'）。"
  (let ((state (current-formula-edit-state)))
    (if (and state (formula-edit-state-formula state))
        (let* ((frame eikonal.clim:*application-frame*)
               (name (and frame
                          (api:read-minibuffer-line
                           (eikonal.clim:frame-standard-input frame)
                           "Symbol: "
                           :completions +formula-completion-names+))))
          (cond
            ((null name)
             (api:display-message "取消。"))
            ((formula-editor-insert-symbol state name)
             ; swallow-ok: 公式模板分类探测是可选 UI 元数据
             (ignore-errors
               (formula-refresh-current-surface))
             (api:display-message
              "已插入符号 ~a" name))
            (t
             (api:display-message
              "没有这个符号：~a" name))))
        (api:display-message
         "当前没有活动的公式编辑。"))))

(api:define-user-command (formula-mark-subexpression
                          :name "Mark formula subexpression"
                          :command-table api:global-table) ()
  "在内容格上设置/取消结构选区锚点（C-c C-@）。

锚点设好后，焦点移动到另一个内容格就形成选区；copy/cut 会作用于选区。"
  (let ((state (current-formula-edit-state)))
    (cond
      ((null state)
       (api:display-message "当前没有活动的公式编辑。"))
      ((null (formula-edit-state-formula state))
       (api:display-message "当前没有活动的公式编辑。"))
      ((formula-edit-state-anchor state)
       (formula-editor-clear-mark state)
       (api:display-message "已取消结构选区。"))
      ((formula-editor-mark state)
       (api:display-message
        "已标记 ~a；移到另一个子式形成选区。"
        (formula-path-string (formula-edit-state-path state))))
      (t
       (api:display-message
        "当前焦点不能作为选区端点（根不能标记）。")))))

(api:define-user-command (formula-add-selection
                          :name "Add the current formula range to the selection"
                          :command-table api:global-table) ()
  "把当前锚点/焦点选区加入附加选区（C-c C-+），之后可继续选另一段。"
  (let ((state (current-formula-edit-state)))
    (cond
      ((null state)
       (api:display-message "当前没有活动的公式编辑。"))
      ((formula-editor-add-selection state)
       (api:display-message
        "已加入选区；现在共 ~d 段。"
        (length (formula-edit-state-extra-selections state))))
      (t
       (api:display-message "当前没有可加入的选区。")))))

(api:define-user-command (formula-select-parent
                          :name "Select formula parent"
                          :command-table api:global-table) ()
  "选中当前焦点所在父节点下的全部内容格（C-c C-A）；根上就是整条公式。"
  (let ((state (current-formula-edit-state)))
    (cond
      ((null state)
       (api:display-message "当前没有活动的公式编辑。"))
      ((formula-editor-select-parent state)
       (api:display-message
        "已选中父节点下的 ~d 个内容格。"
        (length (formula-selection-paths state))))
      (t
       (api:display-message "当前父节点没有内容格。")))))

(defun formula-input-state-or-message ()
  (let ((state (current-formula-edit-state)))
    (if (and state (formula-edit-state-formula state))
        state
        (progn
          (api:display-message
           "当前没有活动的公式编辑。")
          nil))))

(api:define-user-command (formula-copy-subexpression
                          :name "Copy formula subexpression"
                          :command-table api:global-table) ()
  "把当前公式子式复制到本 view 的结构剪贴板（C-c C-a）。"
  (let ((state (formula-input-state-or-message)))
    (when state
      (formula-editor-flush-typing state)
      (let ((value (formula-editor-copy state)))
        (api:display-message "已复制：~s" value)))))

(api:define-user-command (formula-cut-subexpression
                          :name "Cut formula subexpression"
                          :command-table api:global-table) ()
  "复制当前公式子式并把这一格清成空槽（C-c C-x）。"
  (let ((state (formula-input-state-or-message)))
    (when state
      (formula-editor-flush-typing state)
      (let ((value (formula-editor-cut state)))
        ; swallow-ok: 公式输入状态/提示探测回落
        (ignore-errors
          (formula-refresh-current-surface))
        (api:display-message "已剪切：~s" value)))))

(api:define-user-command (formula-paste-subexpression
                          :name "Paste formula subexpression"
                          :command-table api:global-table) ()
  "用结构剪贴板替换当前公式子式（C-c C-v）。"
  (let ((state (formula-input-state-or-message)))
    (when state
      (formula-editor-flush-typing state)
      (multiple-value-bind (value reason) (formula-editor-paste state)
        (if value
            (progn
              ; swallow-ok: 公式输入状态/提示探测回落
              (ignore-errors
                (formula-refresh-current-surface))
              (api:display-message "已粘贴：~s" value))
            (ecase reason
              (:empty
               (api:display-message "结构剪贴板是空的。"))
              (:unparsed
               (api:display-message
                "剪贴板里是文本，但不是可解析的公式。"))))))))

(api:define-user-command (formula-insert-template
                          :name "Insert a formula template"
                          :command-table api:global-table) ()
  "从补全列表选一个模板插到当前焦点（C-c C-;）。"
  (let ((state (current-formula-edit-state)))
    (if (and state (formula-edit-state-formula state))
        (let* ((frame eikonal.clim:*application-frame*)
               (name (and frame
                          (api:read-minibuffer-line
                           (eikonal.clim:frame-standard-input frame)
                           "Template: "
                           :completions +formula-template-names+))))
          (cond
            ((null name)
             (api:display-message "取消。"))
            ((and (plusp (length name))
                  (formula-editor-insert-template state name))
             ; swallow-ok: 公式输入状态/提示探测回落
             (ignore-errors
               (formula-refresh-current-surface))
             (api:display-message
              "已插入模板 ~a" name))
            (t
             (api:display-message
              "没有这个模板：~a" name))))
        (api:display-message
         "当前没有活动的公式编辑。"))))

;;; 矩阵向导：问行列数，插一个每个格都是空槽的矩阵/定界矩阵。

(defun matrix-template-node (rows columns &optional (delimiter "pmatrix"))
  "造一个 ROWS × COLUMNS、每格为 EMPTY 的矩阵；DELIMITER 为 pmatrix/bmatrix/
vmatrix/matrix。行列数限制 1..10，避免误输入造出巨大的公式。
"
  (unless (and (integerp rows) (<= 1 rows 10))
    (error "矩阵行数要在 1..10，收到 ~s。" rows))
  (unless (and (integerp columns) (<= 1 columns 10))
    (error "矩阵列数要在 1..10，收到 ~s。" columns))
  (let* ((row-nodes (loop repeat rows
                          collect (apply #'row
                                         (loop repeat columns collect (empty)))))
         (kind (string-downcase (string delimiter))))
    (cond
      ((string= kind "matrix") (apply #'matrix row-nodes))
      ((string= kind "pmatrix") (apply #'pmatrix row-nodes))
      ((string= kind "bmatrix") (apply #'bmatrix row-nodes))
      ((string= kind "vmatrix") (apply #'vmatrix row-nodes))
      (t (error "不认识的矩阵定界符 ~s（要 matrix/pmatrix/bmatrix/vmatrix）。"
                delimiter)))))

(api:define-user-command (formula-insert-matrix-wizard
                          :name "Insert matrix wizard"
                          :command-table api:global-table
                          :safety :write :approval :never) ()
  "问行数/列数/定界符，插一个每格为空槽的矩阵（M-x formula-insert-matrix-wizard）。"
  (let ((state (current-formula-edit-state)))
    (if (and state (formula-edit-state-formula state))
        (labels ((read-count (prompt default)
                   (let* ((frame eikonal.clim:*application-frame*)
                          (text (and frame
                                     (api:read-minibuffer-line
                                      (eikonal.clim:frame-standard-input frame)
                                      prompt :completions '("2" "3" "4" "5")))))
                     (cond ((null text) nil)
                           ((string= (string-trim '(#\Space #\Tab) text) "")
                            default)
                           (t (parse-integer text :junk-allowed t))))))
          (let ((rows (read-count "Rows (1-10): " 2))
                (columns (read-count "Columns (1-10): " 2))
                (delimiter (let ((frame eikonal.clim:*application-frame*))
                             (and frame
                                  (api:read-minibuffer-line
                                   (eikonal.clim:frame-standard-input frame)
                                   "Delimiter: "
                                   :completions '("pmatrix" "bmatrix" "vmatrix" "matrix"))))))
            (cond
              ((or (null rows) (null columns))
               (api:display-message "取消。"))
              ((or (null delimiter) (string= delimiter ""))
               (setf delimiter "pmatrix"))
              ((handler-case
                     (progn
                       (formula-editor-replace-content
                        state (matrix-template-node rows columns delimiter))
                       t)
                   (error (condition)
                     (api:display-message "插入矩阵失败：~a" condition)
                     nil))
               ; swallow-ok: 矩阵模板的当前 pane 刷新失败不影响数据
               (ignore-errors (formula-refresh-current-surface))
               (api:display-message "已插入 ~d×~d ~a。" rows columns delimiter)))))
        (api:display-message "当前没有活动的公式编辑。"))))

;;; 图形模板调色板：CLIM 菜单，列出模板名 + 一行说明。

(defparameter +formula-template-descriptions+
  '(("frac" . "分式 a/b")
    ("sqrt" . "根号")
    ("root" . "n 次根")
    ("binom" . "二项式系数")
    ("abs" . "绝对值")
    ("floor" . "向下取整")
    ("ceil" . "向上取整")
    ("cancel" . "斜线消去")
    ("boxed" . "方框")
    ("overbrace" . "上花括号")
    ("underbrace" . "下花括号")
    ("angle" . "夹角")
    ("norm" . "范数")
    ("matrix" . "矩阵")
    ("pmatrix" . "圆括号矩阵")
    ("bmatrix" . "方括号矩阵")
    ("vmatrix" . "行列式")
    ("array" . "对齐阵列")
    ("aligned" . "等号对齐阵列")
    ("cases" . "分段函数")
    ("sum" . "求和")
    ("prod" . "求积")
    ("int" . "积分"))
  "模板名 -> 调色板里的一行中文说明；没列出的用通用说明。")

(defun formula-template-palette-items ()
  "调色板菜单项：(("说明 — name" :value "name") ...)。

重音模板只在这里和显式命令里出现，不进 +FORMULA-TEMPLATE-NAMES+（自动识别），
所以键入 `hat` 仍然是普通标识符。
"
  (loop for name in (append +formula-template-names+
                           +formula-accent-template-names+)
        collect (list (format nil "~a — ~a"
                              (or (cdr (assoc name +formula-template-descriptions+
                                              :test #'string=))
                                  "插入模板")
                              name)
                      :value name)))

;;; 符号补全浮层：按当前前缀弹一个 CLIM 菜单，选一个符号替换焦点。

(defun formula-symbol-palette-items (prefix &optional (limit 60))
  "PREFIX 的符号候选菜单项，最多 LIMIT 个；没有前缀给 NIL。"
  (let ((names (and (stringp prefix) (formula-symbol-candidates prefix))))
    (loop for name in (subseq names 0 (min limit (length names)))
          collect (list name :value name))))

(api:define-user-command (formula-template-palette
                          :name "Formula template palette"
                          :command-table api:global-table
                          :safety :write :approval :never) ()
  "弹出模板调色板（CLIM 菜单），选一个插到当前焦点。"
  (let ((state (current-formula-edit-state)))
    (if (and state (formula-edit-state-formula state))
        (let* ((frame eikonal.clim:*application-frame*)
               (name (and frame
                          (eikonal.clim:menu-choose
                           (formula-template-palette-items)
                           :associated-window (eikonal.clim:frame-top-level-sheet frame)
                           :label "公式模板（选择插入）"))))
          (cond
            ((null name) (api:display-message "取消。"))
            ((formula-editor-insert-template state name)
             ; swallow-ok: 公式符号面板条目探测回落
             (ignore-errors
               (formula-refresh-current-surface))
             (api:display-message "已插入模板 ~a" name))
            (t (api:display-message "没有这个模板：~a" name))))
        (api:display-message "当前没有活动的公式编辑。"))))

(api:define-user-command (formula-symbol-palette
                          :name "Formula symbol palette"
                          :command-table api:global-table
                          :safety :write :approval :never) ()
  "按当前键入前缀弹出符号候选菜单，选一个替换焦点（C-c C-\\ 的图形版）。"
  (let ((state (current-formula-edit-state)))
    (if (and state (formula-edit-state-formula state))
        (let* ((prefix (formula-completion-prefix state))
               (items (formula-symbol-palette-items prefix))
               (frame eikonal.clim:*application-frame*)
               (name (and items frame
                          (eikonal.clim:menu-choose
                           items
                           :associated-window (eikonal.clim:frame-top-level-sheet frame)
                           :label (format nil "符号候选~@[（~a…）~]" prefix)))))
          (cond
            ((null items)
             (api:display-message "当前没有可补全的符号前缀（先键入几个字母）。"))
            ((null name) (api:display-message "取消。"))
            ((formula-editor-insert-symbol state name)
             ; swallow-ok: 公式符号面板条目探测回落
             (ignore-errors
               (formula-refresh-current-surface))
             (api:display-message "已补全符号 ~a" name))
            (t (api:display-message "没有这个符号：~a" name))))
        (api:display-message "当前没有活动的公式编辑。"))))

(api:define-user-command (formula-complete-symbol
                          :name "Complete formula symbol"
                          :command-table api:global-table) ()
  "补全当前原子/键入串的符号名（C-c C-\\）；重复按循环候选。"
  (let ((state (current-formula-edit-state)))
    (if (and state (formula-edit-state-formula state))
        (multiple-value-bind (name count index candidates)
            (formula-editor-complete-symbol state)
          (if name
              (progn
                (formula-refresh-current-surface)
                (api:display-message
                 "符号 ~a（~a/~a）：~{~a~^ | ~}~:[~; …~]"
                 (or (symbol-char name) name) index count
                 (mapcar (lambda (candidate)
                           (let ((char (symbol-char candidate)))
                             (if (and char (> (char-code char) 127))
                                 (format nil "~c ~a" char candidate)
                                 candidate)))
                         (subseq candidates 0 (min 6 (length candidates))))
                 (> (length candidates) 6)))
              (api:display-message
               "没有匹配的符号名。")))
        (api:display-message
         "当前没有活动的公式编辑。"))))

(defun formula-select-document-range-in (state session)
  "Set SESSION's view selection to STATE's structural range; return T/NIL.

The selection endpoints carry the formula's internal coordinates, so document
copy asks the formula to clip at the same range instead of copying the whole
node.  Split from the command for headless tests."
  (let* ((document (api:session-document session))
         (view-state (api:session-view-state session)))
    (multiple-value-bind (start end) (formula-document-range state document)
      (when (and start end view-state)
        (setf (api:view-state-selection view-state)
              (api:make-document-range start end))
        t))))

(api:define-user-command (formula-select-document-range
                            :name "Select the formula range as a document selection"
                            :command-table api:global-table) ()
  "把当前公式结构选区设为 document selection（端点带内部坐标）。

之后的文档级 C-c C-w / 复制会按这个内部范围裁剪，而不是复制整条公式。"
  (let ((state (current-formula-edit-state))
        (session (api:current-document-session)))
    (if (and state session (formula-select-document-range-in state session))
        (progn
          ;; RD8.2 保留：选区跨越整条公式/文档，属于页面级选择状态。
          (api:refresh-current-pane eikonal.clim:*application-frame*)
          (api:display-message "已把公式选区设为文档选区"))
        (api:display-message "当前没有可选的公式结构选区"))))

(api:define-user-command (formula-exit
                          :name "Exit formula input"
                          :command-table api:global-table) ()
  "退出公式输入，把光标放到公式后面（C-c C-]）。"
  (let ((state (current-formula-edit-state)))
    (if (and state (formula-edit-state-formula state))
        (progn
          (formula-editor-exit state)
          (api:display-message "已退出公式编辑。"))
        (api:display-message "当前没有活动的公式编辑。"))))
