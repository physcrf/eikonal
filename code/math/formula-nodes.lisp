;;;; 公式在文档里的节点辅助：逻辑定位、内部坐标、提交与选区范围。
;;;;
;;;; K1a 的只读节点树（MATH-NODE / FORMULA-NODE、合成文本偏移、文档内省）已退役：
;;;; 它只是第二套位置表示，排版/编辑实际用的是 document 位置 + 公式内部 path/offset。
;;;; 本文件保留真正在用的部分：按 identity/路径找节点、内部坐标编解码、结构选区
;;;; -> document range、显式换节点提交。

(in-package #:eikonal.math)

;;; ---------------------------------------------------------------------------
;;; 节点类
;;; ---------------------------------------------------------------------------

;;; K1b 的第一步：把公式**作为节点**替换，而不是原地改对象
;;; ---------------------------------------------------------------------------
;;;
;;; 现在结构编辑是「改 formula 对象的 expression，再用 object-edit 闭包让撤销重排
;;; 同一个对象」。K1b 要的是「旧对象不动，文档里的节点换成新对象」，撤销就是
;;; document undo 恢复旧节点。
;;;
;;; 这一步只提供替换原语（FORMULA-REPLACE-IN-DOCUMENT）与测试；命令切过去是下一步
;;; —— 切之前要确认 view state 的公式焦点能跟到新对象上。

(defun formula-node-index-in (document formula)
  "FORMULA 作为行内对象在 DOCUMENT 里的节点下标；找不到给 NIL。"
  (and document
       (loop for index from 0 below (api:document-node-count document)
             for node = (api:document-node-at document index)
             when (and (eq (api:node-kind node) :inline-object)
                       (eq (api:node-object node) formula))
               return index)))

(defun %formula-node-path-matching (document match-p)
  "Full document path (simple-vector) of the first node satisfying MATCH-P."
  (when document
    (labels ((walk (node path)
               (cond
                 ((funcall match-p node) path)
                 ((eq (api:node-kind node) :block)
                  (loop for child in (api:node-children node)
                        for index from 0
                        for found = (walk child (append path (list index)))
                        when found return found))
                 (t nil))))
      (loop for index from 0 below (api:document-node-count document)
            for node = (api:document-node-at document index)
            for found = (walk node (list index))
            when found return (coerce found 'simple-vector)))))

(defun formula-node-path-in (document formula)
  "Full document path of FORMULA's inline-object node, top-level or in a block."
  (%formula-node-path-matching
   document
   (lambda (node)
     (and (eq (api:node-kind node) :inline-object)
          (eq (api:node-object node) formula)))))

(defun formula-node-path-by-identity (document identity)
  "Full document path of the formula with IDENTITY, including block-nested ones."
  (%formula-node-path-matching
   document
   (lambda (node)
     (and (eq (api:node-kind node) :inline-object)
          (let ((object (api:node-object node)))
            (and (typep object 'formula)
                 (eql (formula-identity object) identity)))))))

(defun formula-node-index-by-identity (document identity &optional hint)
  "DOCUMENT 里 identity 为 IDENTITY 的公式节点下标，优先靠近 HINT 的那个。

Pasted copies share an object, and a commit copies the id, so duplicates are
possible; HINT (the state's previous index) picks the nearest one, which is the
formula the state was already editing.  NIL when the identity is gone."
  (when document
    (let ((count (api:document-node-count document))
          (best nil)
          (best-distance nil))
      (loop for index from 0 below count
            for node = (api:document-node-at document index)
            when (and (eq (api:node-kind node) :inline-object)
                      (let ((object (api:node-object node)))
                        (and (typep object 'formula)
                             (eql (formula-identity object) identity))))
              do (let ((distance (abs (- index (or hint 0)))))
                   (when (or (null best) (< distance best-distance))
                     (setf best index
                           best-distance distance))))
      best)))

(defun formula-node-object-by-identity (document identity)
  "The formula with IDENTITY anywhere in DOCUMENT, including inside blocks.

Block-level formulas are deliberately not node replacement targets yet (their
range is not a top-level node range), but the edit state still has to find them:
otherwise focusing a formula inside a quote/table would immediately resolve to
NIL.  The deep walk is only the fallback after the top-level index misses."
  (when document
    (labels ((walk-node (node)
               (cond
                 ((and (eq (api:node-kind node) :inline-object)
                       (let ((object (api:node-object node)))
                         (and (typep object 'formula)
                              (eql (formula-identity object) identity))))
                  (api:node-object node))
                 ((eq (api:node-kind node) :block)
                  (loop for child in (api:node-children node)
                        for found = (walk-node child)
                        when found return found))
                 (t nil))))
      (loop for index from 0 below (api:document-node-count document)
            for found = (walk-node (api:document-node-at document index))
            when found return found))))

(defun formula-node-index-valid-p (document index formula)
  "DOCUMENT 的 INDEX 处是否就是 FORMULA 那个行内对象节点。"
  (and document index formula
       (<= 0 index)
       (< index (api:document-node-count document))
       ; swallow-ok: 节点下标校验探测回落
       (let ((node (ignore-errors (api:document-node-at document index))))
         (and node
              (eq (api:node-kind node) :inline-object)
              (eq (api:node-object node) formula)))))

(defun formula-internal-coordinate (path offset)
  "Encode a formula path + character offset as an integer vector.

The encoding is prefix-free and **order-preserving**: each path index is
incremented by one, then a 0 terminator, then OFFSET.  Root at offset 2 is
#(0 2); (0) at offset 0 is #(1 0 0); (0 1) at offset 0 is #(1 2 0 0).

Why not the old [depth, path..., offset]: DOCUMENT-POSITION's %INTERNAL<
compares lexicographically, and depth-first order does not sort by depth first
((1) sorted before (0 0)).  With the terminator, a parent ends with 0 where a
child has its next index+1, so parents sort before children and siblings sort by
index, matching document order."
  (coerce (append (mapcar #'1+ path) (list 0 offset)) 'simple-vector))

(defun formula-internal-decode (vector)
  "Decode FORMULA-INTERNAL-COORDINATE; return (values PATH OFFSET)."
  (let* ((zero (position 0 vector))
         (path (loop for index below zero
                     collect (1- (aref vector index))))
         (offset (aref vector (1+ zero))))
    (values path offset)))

(defun formula-copy-value-for-internal (object start end)
  "The copy value for the internal coordinate range START..END on OBJECT.

START or END may be NIL for an open side (a mixed selection that begins or ends
inside the formula).  Only a text leaf is clipped here; a compound path returns
NIL and the caller falls back to the whole node."
  (when (or start end)
    (multiple-value-bind (start-path start-offset)
        (if start (formula-internal-decode start) (values nil 0))
      (multiple-value-bind (end-path end-offset)
          (if end (formula-internal-decode end) (values nil 0))
        (let ((path (or start-path end-path)))
          (when (or (null start) (null end)
                    (equal start-path end-path))
            (let ((text (nth-value 0
                                  (formula-text-leaf-value
                                   (formula-path-value (formula-node object)
                                                       path)))))
              (when text
                (let ((from (if start start-offset 0))
                      (to (if end end-offset (length text))))
                  (when (/= from to)
                    (subseq text (min from to) (max from to))))))))))))

(defun formula-document-range (state &optional (document (formula-edit-document)))
  "STATE's structural selection as a document range, or NIL.

Both endpoints point at the formula's node; their INTERNAL coordinates are the
formula path + character offset.  This is the bridge the mixed-selection work
needs: core can compare/order the endpoints without understanding TeX, while a
formula can still decode them."
  (let* ((formula (formula-edit-state-formula state))
         (path (and formula document
                    (or (formula-edit-state-node-path state)
                        (formula-node-path-in document formula))))
         (anchor (formula-edit-state-anchor state))
         (focus (formula-edit-state-path state)))
    (when (and formula document path anchor focus)
      (flet ((doc-position (internal)
               (api:make-document-position-path path 0 internal)))
        (values (doc-position (formula-internal-coordinate
                               anchor (formula-edit-state-anchor-offset state)))
                (doc-position (formula-internal-coordinate
                               focus (formula-edit-state-offset state))))))))

(defun formula-node-range-for-path (document path)
  "PATH 处行内对象节点的 document range；路径失效/节点没有后继给 NIL。"
  (when (and document path)
    (let ((start (api:make-document-position-path path 0)))
      ; swallow-ok: 节点路径范围探测回落
      (let ((after (ignore-errors
                     (eikonal.document:document-gap-next document start))))
        (when after
          (api:make-document-range start after))))))

(defun formula-node-range-in (document formula)
  "FORMULA 作为行内对象在 DOCUMENT 里的节点范围；找不到给 NIL。"
  (formula-node-range-for-path document (formula-node-path-in document formula)))

(defun formula-edit-state-node-range (state document formula)
  "STATE 的公式节点范围：完整路径或顶层下标仍有效时 O(1)，失效才回落到按对象扫描。

The steady state after a commit has a valid cached path (or top-level index),
so a keystroke does not scan the document twice just to find the node it is
editing.  An external insertion before the formula makes the hint stale; the
scan then refreshes it, and the next keystroke is O(1) again."
  (let ((path (formula-edit-state-node-path state))
        (index (formula-edit-state-node-index state)))
    (or (and path document
             ; swallow-ok: 编辑状态节点范围探测回落
             (let ((node (ignore-errors
                           (api:document-node-at-path document path))))
               (and node
                    (eq (api:node-kind node) :inline-object)
                    (eq (api:node-object node) formula)
                    (formula-node-range-for-path document path))))
        (if (formula-node-index-valid-p document index formula)
            (api:make-document-range
             (api:make-document-position index 0)
             (api:make-document-position (1+ index) 0))
            (formula-node-range-in document formula)))))

(defun formula-from-sibling (formula expression)
  "按 FORMULA 的缩放/墨色/数学样式重排 EXPRESSION，得到一个新公式对象。

The replacement copies FORMULA's logical identity: it is the same formula, only
its expression (and box) changed.  An edit state in another view therefore keeps
following it across the commit instead of going stale."
  (let ((*math-mnsymbol-p* (formula-mnsymbol-p formula)))
    (make-math-formula expression
                       :scale (formula-scale formula)
                       :ink (formula-ink formula)
                       :label (formula-label formula)
                       :number (formula-number formula)
                       :style (or (formula-style formula) :display)
                       :identity (formula-identity formula)
                       :mnsymbol-p (formula-mnsymbol-p formula)
                       :mnsymbol-p-explicit
                       (formula-mnsymbol-p-explicit-p formula))))

(defun formula-replace-in-document (formula expression &key session)
  "把 FORMULA 的文档节点换成 EXPRESSION 排版出的新对象，返回新对象。

需要可编辑的 SESSION（缺省取 api:current-document-session）；没有 session、或公式
不在文档里时退回**原地重排**（返回 FORMULA 本身，行为与 K1a 之前相同）。替换是
一次 document 事务，所以撤销/重做由 document undo 承担。"
  (let* ((session (or session
                      ; swallow-debt: 公式替换主路径的 session 探测失败会漏替换，需报告
                      (ignore-errors (api:current-document-session))))
         (document (and session (api:session-document session)))
         (range (and document (formula-node-range-in document formula))))
    (if (and session range)
        (let ((replacement (formula-from-sibling formula expression)))
          (api:session-edit session :insert-object
                            :range range
                            :nodes (list (api:make-inline-object replacement)))
          replacement)
        (progn (retypeset-formula formula expression)
               formula))))

;;; ---------------------------------------------------------------------------
;;; K1b-2a：编辑提交 = 换节点 + 焦点跟到新对象（历史）
;;; 2026-11-24 起 WITH-FORMULA-EDIT 统一走原地 object-edit；FORMULA-COMMIT-EDIT
;;; 保留为显式换节点原语（presentation/replace API 与 check-formula-nodes）。
;;; ---------------------------------------------------------------------------
;;;
;;; 结构编辑的 BODY 仍然是「原地改对象」（K1b-2b 才把 BODY 改成值式编辑）。在这一步
;;; 里，提交时做三件事：
;;;   1. 用新表达式排一个新对象，替换文档里的节点（一次 document 事务）；
;;;   2. 旧对象的表达式退回 BEFORE —— 撤销恢复旧节点时，看到的内容必须是编辑前；
;;;   3. 编辑状态里的 FORMULA 指向新对象，路径/键入串不动（子式位置没变）。
;;;
;;; 为什么不能省第 2 步：旧对象被 BODY 改成了 AFTER，撤销虽然把节点放回来了，但那个
;;; 节点里的对象内容还是 AFTER，屏幕上看不出撤销。
;;;
;;; 已知边界（K1b-2b 处理）：文档级 undo/redo 之后，STATE 仍然指向「上一次提交的新
;;; 对象」，而文档里换成了别的对象；下一次编辑会找不到节点范围、退回原地重排。真机
;;; 上由命令循环在 undo 后重建编辑状态来兜（见 FORMULA-EDIT-STATE 的重取）。

(defun formula-commit-edit (state before &key session (after nil after-p))
  "把 STATE 这一轮编辑提交成**换节点**文档事务；返回新对象（退化时 NIL）。

显式换节点原语：WITH-FORMULA-EDIT 自 2026-11-24 起走 FORMULA-COMMIT-OBJECT-EDIT，
presentation 的 replace API 与 check-formula-nodes 仍用这条路径。

BEFORE/AFTER 是节点（不是 quoted-list）；AFTER 不给就取公式对象的当前节点。"
  (let* ((formula (formula-edit-state-formula-or-error state))
         (after (if after-p after (formula-node formula)))
         ; swallow-debt: 公式提交上下文/光标同步探测失败会漏提交或丢光标，需报告
         (session (or session (ignore-errors (api:current-document-session))))
         (document (and session (api:session-document session)))
         (range (and document (formula-edit-state-node-range state document formula)))
         ;; The range starts on the formula's node; its index is the state's new
         ;; index.  Saving it after the commit keeps the next keystroke O(1).
         (index (and range (api:document-position-index
                            (api:document-range-start range))))
         ;; The replacement transaction normally records "after the inserted
         ;; node" as its redo caret.  A formula commit knows better: the caret
         ;; must go back *inside* the formula, so pass that position through the
         ;; session edit and into the document transaction.
         (caret-after
           (and index
                (api:make-document-position
                 index 0
                 (formula-internal-coordinate
                  (formula-edit-state-path-slot state)
                  (formula-edit-state-offset-slot state))))))
    (if (and session range
             (not (formula-expression-equal
                   (formula-editing-node before)
                   (formula-editing-node after))))
        (let ((replacement (formula-from-sibling formula after)))
          (handler-case
              (api:session-edit session :insert-object
                                :range range
                                :nodes (list (api:make-inline-object replacement))
                                :caret-after caret-after)
            ;; 模式没声明 `:INLINE.OBJECT` 时不能换节点。以前这里悄悄退回 object-edit
            ;; （就地改对象 + 闭包撤销）：那种编辑不进文档事务、撤销与文档不一致，
            ;; 也绕过了能力边界。K1d：明确报错，让调用方知道这个模式不支持结构编辑。
            (api:document-operation-not-allowed ()
              ;; BODY may have mutated the object in place before the commit
              ;; was rejected; the node must not keep a half-applied expression
              ;; that never entered a document transaction.
              (unless (formula-expression-equal
                       (formula-node formula)
                       (formula-editing-node before))
                (retypeset-formula formula before))
              (error "这个模式不允许行内对象，公式结构编辑不可用。")))
          ;; 旧对象回到编辑前；它已经不在文档里，但撤销会把它放回来。
          ;; 值式编辑（AFTER 不是对象的当前表达式）没有改过旧对象，不用回滚。
          (unless (formula-expression-equal
                   (formula-node formula)
                   (formula-editing-node before))
            (retypeset-formula formula before))
          (setf (formula-edit-state-formula state) replacement
                (formula-edit-state-node-index state) index
                (formula-edit-state-node-path state)
                (and index (coerce (list index) 'simple-vector))
                (formula-edit-state-undo-stack state) '()
                (formula-edit-state-redo-stack state) '())
          ;; 替换事务把文档光标挪到了区间之后（%SESSION-NOTE-EDIT 的「编辑后位置」）；
          ;; 公式编辑的字必须继续进这个对象，所以把光标放回节点上。不放回的话下一次
          ;; 按键找不到行内对象，就当成普通文本插到公式后面（用户 2026-11-22：
          ;; 「只有第一个字符在数学模式里面」）。
          ; swallow-debt: 公式提交上下文/光标同步探测失败会漏提交或丢光标，需报告
          (let ((view-state (and session (ignore-errors
                                           (api:session-view-state session)))))
            (when (and view-state index)
              (setf (api:view-state-caret view-state)
                    (api:make-document-position index 0))
              ;; Keep the document position's INTERNAL coordinate: the commit
              ;; replaced the node, not the subexpression the caret is in.
              (formula-edit-state-sync-view-caret state)))
          replacement)
        (progn
          ;; 没有 session：值式编辑要把新表达式装回旧对象，才能让撤销闭包看到 AFTER。
          (unless (formula-expression-equal
                   (formula-node formula)
                   (formula-editing-node after))
            (retypeset-formula formula after))
          (formula-note-object-edit state before)
          nil))))

(defmethod api:inline-object-position-at ((object formula) x y &optional stream)
  "Formula-internal coordinate under the local pixel (X, Y).

The path comes from the deepest source box that covers the point; a text leaf
also contributes its character offset.  This is what Shift+click stores in the
document position's INTERNAL slot."
  (let* ((path (formula-path-at-position object x y stream))
         (offset (or (formula-text-offset-at-x object path x stream) 0)))
    (formula-internal-coordinate path offset)))

(defun formula-select-internal-in (state object internal side)
  "Apply INTERNAL/SIDE to STATE's formula selection; split for headless tests."
  (let ((paths (and state (formula-content-leaf-paths
                           (formula-node object)))))
    (when (and state paths)
      (multiple-value-bind (path offset) (formula-internal-decode internal)
        (when (formula-path-valid-p (formula-node object) path)
          (activate-structure-formula state object)
          (ecase side
            (:prefix
             (formula-editor-focus state object (first paths) 0)
             (formula-editor-mark state)
             (formula-editor-focus state object path offset))
            (:suffix
             (formula-editor-focus state object path offset)
             (formula-editor-mark state)
             (formula-editor-focus state object (first (last paths)) 0))
            (:cell
             (formula-editor-focus state object path offset)))
          t)))))

(defmethod api:inline-object-select-internal ((object formula) pane internal side)
  "Mirror a mixed document selection's formula endpoint into the formula state.

The document selection stays authoritative; this only updates the per-view
structural selection so the formula draws its prefix/suffix/cell highlight."
  (formula-select-internal-in
   (formula-edit-state-for-view pane :create t) object internal side))
