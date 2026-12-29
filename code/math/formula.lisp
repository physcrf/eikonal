;;; 公式作为缓冲区里的行内对象：布局通过 INLINE-OBJECT-METRICS / DRAW-INLINE-OBJECT
;;; 询问尺寸与画法，两者都由排版引擎 eikonal.math.typesetting 产出的 TeX box 回答。
(cl:in-package #:eikonal.math)

;;; A formula as an inline object.
;;;
;;; The buffer holds one item - this object - where the formula is.  The layout
;;; asks it how much room it needs (INLINE-OBJECT-METRICS) and how to draw
;;; itself (DRAW-INLINE-OBJECT), exactly like an image.
;;;
;;; Both answers come from eikonal.math.typesetting: TYPESET-MATH-TREE turns a math tree into
;;; a TeX box whose width/height/depth are exact (the library's snapshot tests
;;; compare them against real TeX), and DRAW-TEX-BOX walks that box with CLIM
;;; instead of emitting SVG - hlist children left to right, vlist children
;;; stacked, rules as filled rectangles, characters as text.
;;;
;;; Coordinates: TeX measures in scaled points (1pt = 65536sp) with y up; CLIM
;;; measures in pixels with y down.  SCALE is pixels per scaled point, so a
;;; formula typeset at 10pt is (round (* 10 65536 scale)) pixels tall.  When a
;;; caller does not give one, the formula follows the stream it is drawn on (see
;;; FORMULA-SCALE-FOR-STREAM), so it comes out as large as the text around it; a
;;; caller that wants a fixed size passes SCALE and keeps it.

(defun next-formula-identity ()
  "Allocate a FORMULA-IDENTITY from the shared document-object id space.

The identity is a *logical* formula id: an in-place edit keeps it, and an
explicit node replacement (presentation replace, FORMULA-REPLACE-IN-DOCUMENT)
copies it, so an edit state keeps following the same formula across document
undo/redo and edits made in another view.

XR1 keys the reference index by document-object identity, so formula ids must
not collide with the default weak-table ids of headings, figures and other
document objects.  One shared counter in EIKONAL.DOCUMENT is the cheapest way
to guarantee that; both allocators are single-threaded like the document model.
It is deliberately not serialised: a formula read back from a page is a new
formula with a new id, and no edit state survives a file load."
  (eikonal.document:next-document-object-identity))

(defclass formula ()
  ((%identity :initarg :identity :initform (next-formula-identity)
              :reader formula-identity
              :documentation "Logical formula id; copied by FORMULA-FROM-SIBLING
when a commit replaces the node, so the id survives the replacement.")
   (%box :initarg :box :accessor formula-box
         :documentation "The TeX box TYPESET-MATH-TREE produced.")
   (%scale :initarg :scale :initform nil :reader formula-scale
           :documentation "Pixels per scaled point, or NIL to follow the text
size of the stream the formula is drawn on (see FORMULA-EFFECTIVE-SCALE).")
   (%ink :initarg :ink :initform nil :reader formula-ink
         :documentation "The ink to draw in, or NIL for the stream's own.  A
TeXmacs formula can be wrapped in <with|color|red|...>, and that is the one
setting a display can honour.")
   (%source :initarg :source :initform nil :accessor formula-node
            :documentation "公式的真相：MC1 起是一棵 FORMULA-TREE 语义节点；
低层 MAKE-FORMULA 仍可放 math-tree struct。FORMULA-EXPRESSION 只是旧 list 视图。")
   (%expression-view :initform nil :accessor formula-expression-view
            :documentation "由 FORMULA-NODE 派生并缓存的表达式视图（短 s-expression），
给测试/审计读；不是第二份真相，也不参与编辑。")
   (%label :initarg :label :initform nil :accessor formula-label
           :documentation "公式标签（LaTeX \\label 的名字），NIL 表示没有。")
   (%number :initarg :number :initform nil :accessor formula-number
            :documentation "公式编号（显式字符串，如 \"3\" 或 \"4.2\"），NIL 表示自动/无。")
   (%style :initarg :style :initform nil :accessor formula-style
           :documentation "TeX math style at creation (display/text/...); NIL
means the caller did not choose one.")
   (%mnsymbol-p :initarg :mnsymbol-p :initform nil :reader formula-mnsymbol-p
                :documentation "True when this formula was created in the
optional MnSymbol mode; its box fonts carry the MnSymbol outlines.")
   (%mnsymbol-p-explicit-p :initarg :mnsymbol-p-explicit-p :initform nil
                           :accessor formula-mnsymbol-p-explicit-p
                           :documentation "True when :mnsymbol-p was explicitly
supplied, even as NIL; page serialization preserves such an override.")
   (%mnsymbol-design-size :initarg :mnsymbol-design-size :initform 10
                          :accessor formula-mnsymbol-design-size
                          :documentation "MnSymbol base optical design (5-10pt)
for this box; 10 is the original 10/7/5 design.  A stream-following formula
retargets this lazily to the stream's effective text size.")
   (%cell-index :initform nil :accessor formula-cell-index-cache
                :documentation "Lazily built cell path -> (node . x) hash for the
current box, including composite cells synthesized from descendants; cleared by
RETYPESET-FORMULA.  See FORMULA-CELL-INDEX.")
   (%cell-paths :initform nil :accessor formula-cell-paths-cache
                :documentation "Document-order cell paths for the current box;
cached with FORMULA-CELL-INDEX.")))

(defun formula-normalize-label (value)
  "标签：字符串去首尾空白，空串/ NIL -> NIL；其它类型报错。"
  (typecase value
    (null nil)
    (string (let ((trimmed (string-trim '(#\Space #\Tab #\Newline #\Return)
                                        value)))
              (when (find-if (lambda (char) (member char '(#\{ #\} #\\)))
                             trimmed)
                (error "公式标签 ~s 不能包含花括号或反斜杠。" value))
              (and (plusp (length trimmed)) trimmed)))
    (symbol (formula-normalize-label (string value)))
    (t (error "~s 不是公式标签（要字符串）。" value))))

(defun formula-normalize-number (value)
  "编号：字符串/整数/符号 -> 非空字符串；NIL/空串 -> NIL。"
  (typecase value
    (null nil)
    (string (let ((trimmed (string-trim '(#\Space #\Tab #\Newline #\Return)
                                        value)))
              (when (find-if (lambda (char) (member char '(#\{ #\} #\\)))
                             trimmed)
                (error "公式编号 ~s 不能包含花括号或反斜杠。" value))
              (and (plusp (length trimmed)) trimmed)))
    (integer (princ-to-string value))
    (symbol (formula-normalize-number (string value)))
    (t (error "~s 不是公式编号（要字符串或整数）。" value))))

(defun formula-expression (formula)
  "FORMULA 的表达式视图（短 s-expression）。节点是真相；视图从节点派生，
只读，给测试/审计用。低层 MAKE-FORMULA 的 math-tree 原样返回。"
  (let ((source (formula-node formula)))
    (if (formula-tree-p source)
        (or (formula-expression-view formula)
            (setf (formula-expression-view formula) (node->expression-root-form source)))
        source)))

(defun (setf formula-expression) (value formula)
  "把旧 list VALUE 转成节点装进 FORMULA（MC1a 过渡写路径）。

VALUE 是旧 list 时把它原样缓存成视图：测试/旧代码按 `equal` 比较符号身份，
重新从节点派生会把 head 换成 eikonal.math 的符号。"
  (setf (formula-node formula) (coerce-formula-node value)
        (formula-expression-view formula) nil)
  value)

;;; The formula kind belongs to this package, not to the core document model.
(defmethod api:document-object-kind ((object formula))
  :math-formula)

(defmethod eikonal.document:document-object-reference-kind ((object formula))
  (declare (ignore object))
  :equation)

(defmethod eikonal.document:document-object-label ((object formula))
  (formula-label object))

(defmethod (setf eikonal.document:document-object-label) (value (object formula))
  (setf (formula-label object) value))

(api:register-document-object-kind :math-formula :package "eikonal.math"
                                       :documentation "数学公式对象：一棵 Lisp 表达式树，可做结构编辑。")

(api:defface formula
  '((((background light)) (:foreground "#4778ff" :background "#eaf1ff"))
    (((background dark))  (:foreground "#4778ff" :background "#20304f"))
    (t (:foreground "#4778ff" :background "#eaf1ff")))
  "公式对象的编辑光标、聚焦底色与默认 ink。

   底色是聚焦时的蓝底（用户 2026-12-05：底色用蓝色；光标每进一层子结构，那一层
   自己的矩形再深一档，最多三档——后两档由 FORMULA-FOCUS-BACKGROUND-INK 往蓝里混）。
   foreground 三档都一样，免得改底色顺手改掉字色。")

;;; ---------------------------------------------------------------------------
;;; Per-view structural editor state
;;;
;;; The focused path, the typed run and the local undo stacks belong to a *view*,
;;; not to the formula object: the same formula can be drawn by a preview, a
;;; help window or a second pane, and those must not light a structural cursor
;;; or share a typed run.  The state lives in DOCUMENT-VIEW-STATE's package
;;; slot (see FORMULA-EDIT-STATE-OF); nothing is stored on the formula and no
;;; global variable remembers the current formula.
;;; ---------------------------------------------------------------------------

(defclass formula-input-context ()
  (
   (%typing :initform "" :accessor formula-input-typing
             :documentation "Characters typed at the focused atom since it became focused.")
   (%pending-text :initform "" :accessor formula-input-pending-text
             :documentation "The typed run with no complete parse (status line).")
   (%typing-path :initform nil :accessor formula-input-typing-path
             :documentation "The path %TYPING belongs to.")
   (%delete-run :initform nil :accessor formula-input-delete-run
             :documentation "One continuous Backspace run in a text leaf.")
   (%delete-session :initform nil :accessor formula-input-delete-session
             :documentation "Identity object of the current delete run; the
document undo coalesces object edits by EQ key, so a new run gets a new cons.")
   (%space-pending :initform nil :accessor formula-input-space-pending
             :documentation "A space was just typed; next adjacent atom gets (SPACING :SPACE).")
   (%factor-active-p :initform nil :accessor formula-input-factor-active-p
             :documentation "The current token is an adjacent factor.")
   (%factor-left-path :initform nil :accessor formula-input-factor-left-path
             :documentation "Left operand path for the adjacent factor.")
   (%factor-left-value :initform nil :accessor formula-input-factor-left-value
             :documentation "Left operand value before the factor was appended.")
   (%factor-list-p :initform nil :accessor formula-input-factor-list-p
             :documentation "The factor was appended to an existing (LIST ...).")
   (%factor-args-added :initform 0 :accessor formula-input-factor-args-added
             :documentation "How many elements were appended to that LIST.")
   (%last-postfix-path :initform nil :accessor formula-input-last-postfix-path
             :documentation "Path of the just-created factorial/prime node.")
   (%last-postfix-value :initform nil :accessor formula-input-last-postfix-value
             :documentation "Its operand, for the `!` -> `!=` upgrade.")
   (%script-sign :initform nil :accessor formula-input-script-sign
             :documentation "Pending Unicode script sign (SUP/SUB dotted with a sign).")
   (%typing-record-pending :initform nil :accessor formula-input-typing-record-pending
             :documentation "This typing run has not recorded undo yet.")
   (%typing-session :initform nil :accessor formula-input-typing-session
             :documentation "One continuous typing run shares one undo entry.")
   (%pending-double-bar-close :initform nil :accessor formula-input-pending-double-bar-close
             :documentation "First closing bar of a norm.")
   (%text-entry :initform nil :accessor formula-input-text-entry
             :documentation "Empty text leaf just created by text/upright.")
   (%text-run :initform nil :accessor formula-input-text-run
             :documentation "One continuous insert in a text leaf.")
   (%completion-prefix :initform nil :accessor formula-input-completion-prefix
             :documentation "Symbol-name prefix being completed.")
   (%completion-candidates :initform '() :accessor formula-input-completion-candidates
             :documentation "Sorted candidates for the prefix.")
   (%completion-index :initform 0 :accessor formula-input-completion-index
             :documentation "Next candidate index (modulo length).")
   (%variant-key :initform nil :accessor formula-input-variant-key
             :documentation "The Latin letter whose Tab variant cycle is active.")
   (%variant-candidates :initform '() :accessor formula-input-variant-candidates
             :documentation "Variant symbol names for the active Tab cycle.")
   (%variant-index :initform nil :accessor formula-input-variant-index
             :documentation "Index of the variant last installed, or NIL before the
first Tab of a cycle.")
   (%variant-path :initform nil :accessor formula-input-variant-path
             :documentation "Cell path the active Tab variant cycle belongs to.")
   (%replace-adjacent-p :initform nil :accessor formula-input-replace-adjacent-p
             :documentation "The focused atom was just replaced by a variant or
completion; the next character starts an adjacent factor instead of replacing
the new symbol."))
  (:documentation "Transient formula input state: the current typed run, the
adjacent-factor context, postfix/Unicode-script pending flags, text-run and
completion bookkeeping.  One per view's FORMULA-EDIT-STATE; reset together by
FORMULA-EDITOR-RESET-INPUT-SUBSTATE / RECOVER."))

(defmacro define-formula-input-accessors (&body pairs)
  "Define the public FORMULA-EDIT-STATE-* accessors over the nested context."
  `(progn
     ,@(loop for (name accessor) on pairs by #'cddr
             collect
             `(progn
                (defun ,name (state)
                  (,accessor (formula-edit-state-input state)))
                (defun (setf ,name) (value state)
                  (setf (,accessor (formula-edit-state-input state)) value))))))

(define-formula-input-accessors
  formula-edit-state-typing formula-input-typing
  formula-edit-state-pending-text formula-input-pending-text
  formula-edit-state-typing-path formula-input-typing-path
  formula-edit-state-delete-run formula-input-delete-run
  formula-edit-state-delete-session formula-input-delete-session
  formula-edit-state-space-pending formula-input-space-pending
  formula-edit-state-factor-active-p formula-input-factor-active-p
  formula-edit-state-factor-left-path formula-input-factor-left-path
  formula-edit-state-factor-left-value formula-input-factor-left-value
  formula-edit-state-factor-list-p formula-input-factor-list-p
  formula-edit-state-factor-args-added formula-input-factor-args-added
  formula-edit-state-last-postfix-path formula-input-last-postfix-path
  formula-edit-state-last-postfix-value formula-input-last-postfix-value
  formula-edit-state-script-sign formula-input-script-sign
  formula-edit-state-typing-record-pending formula-input-typing-record-pending
  formula-edit-state-typing-session formula-input-typing-session
  formula-edit-state-pending-double-bar-close formula-input-pending-double-bar-close
  formula-edit-state-text-entry formula-input-text-entry
  formula-edit-state-text-run formula-input-text-run
  formula-edit-state-completion-prefix formula-input-completion-prefix
  formula-edit-state-completion-candidates formula-input-completion-candidates
  formula-edit-state-completion-index formula-input-completion-index
  formula-edit-state-variant-key formula-input-variant-key
  formula-edit-state-variant-candidates formula-input-variant-candidates
  formula-edit-state-variant-index formula-input-variant-index
  formula-edit-state-variant-path formula-input-variant-path
  formula-edit-state-replace-adjacent-p formula-input-replace-adjacent-p
)

(defclass formula-edit-gap ()
  ((%parent-path :initarg :parent-path :reader formula-gap-parent-path)
   (%index :initarg :index :reader formula-gap-index)
   (%virtual-p :initarg :virtual-p :initform nil :reader formula-gap-virtual-p))
  (:documentation
   "A transient insertion gap in a formula sequence (ME2).

PARENT-PATH is the sequence node path for a materialized gap, or the
single-cell path for a virtual one-cell sequence.  INDEX is the insertion slot
among the sequence's content cells; a virtual sequence has index 0 (before its
cell) or 1 (after it).  VIRTUAL-P records which layer the gap belongs to, so a
gap around a cell whose node is itself a LIST is never mistaken for a gap inside
that LIST."))

(defun make-formula-gap (&key parent-path index virtual-p)
  (make-instance 'formula-edit-gap
                 :parent-path parent-path
                 :index index
                 :virtual-p virtual-p))

(defstruct formula-caret
  "ME3.1: the math editor's caret as one value.

PATH and OFFSET are the character-leaf address (NIL is the whole formula).
AT-START-P is the left-edge affinity for glyph cells whose offset cannot say
which side of the glyph the caret is on.  GAP, when present, is a transient
deletion gap (ME2) attached to the same address.  History entries and focus
snapshots carry this value instead of copying its fields separately."
  (path nil)
  (offset 0)
  (at-start-p nil)
  (gap nil))

(defclass formula-edit-state ()
  ((%formula :initform nil :accessor formula-edit-state-formula-slot
             :documentation "这个编辑状态拥有的公式对象（槽；读它请用
FORMULA-EDIT-STATE-FORMULA，它会先按文档重新对一次）。")
   (%identity :initform nil :accessor formula-edit-state-identity
              :documentation "目标公式的逻辑 id（FORMULA-IDENTITY）。节点下标会因前文
插入/删除而漂移，对象会因提交换节点而更换；id 不变，所以状态先按 id 找，index 只是
一个用来就近搜索的提示。")
   (%node-index :initform nil :accessor formula-edit-state-node-index
                :documentation "公式在文档里的**顶层**行内对象节点下标（提示，不是身份）；
文档 undo/redo 换掉节点里的对象之后，靠它把状态重新对到文档里的那一个。块内公式
没有顶层下标，靠 %NODE-PATH。")
   (%node-path :initform nil :accessor formula-edit-state-node-path
               :documentation "公式节点在 document 里的完整路径（simple-vector）。

顶层公式是 #(index)，块内公式是 #(块 …, inline-object index)。位置同步、光标
是否仍在公式上、退出时清 internal 都用这条路径；它让块内公式和顶层公式走同一套
document position，而不是回落成只能服务顶层的 node-index。")
   (%view-state :initform nil :initarg :view-state
                :accessor formula-edit-state-view-state
                :documentation "这个编辑状态所属的 document view state。

焦点是否仍在公式上要靠它判断：状态挂在 view 上，但文档光标可以移到公式外。
没有这个引用时，公式编辑状态会在光标离开后继续“活着”，画结构光标、抢命令表
（用户 2026-11-23 报的“光标已经走了公式还挂着”）。")
   (%caret :initform (make-formula-caret)
           :accessor formula-edit-state-caret-value
           :documentation "ME3.1: one FORMULA-CARET value for the focused path,
offset, left-edge affinity and optional deletion gap.

When the state belongs to a view whose document caret is on the formula, the
path/offset are read from the caret's INTERNAL coordinate; this value is the
fallback for headless states and the value written by the setters before the
document caret is updated.  NIL path is the whole formula; (0) is its first
argument.")
   (%extra-selections :initform nil :accessor formula-edit-state-extra-selections
                      :documentation "已加入的附加选区路径列表；与当前 anchor/focus 选区合并。")
   (%anchor :initform nil :accessor formula-edit-state-anchor
            :documentation "结构选区的锚点路径；NIL 表示没有选区。焦点路径是另一端。")
   (%anchor-offset :initform 0 :accessor formula-edit-state-anchor-offset
                   :documentation "锚点所在叶的字符偏移（text/符号/数字叶）。")
   (%clipboard :initform nil :accessor formula-edit-state-clipboard
               :documentation "结构剪贴板：最近一次 copy/cut 的公式子式（每个 view 独立）。")
   (%undo :initform '() :accessor formula-edit-state-undo-stack
          :documentation "Expressions before the structural editor's in-place
edits, newest first; C-_ inside the formula restores one.")
   (%draft :initform nil :accessor formula-edit-state-draft
           :documentation "K1b-2c：本轮结构编辑算出的**新表达式**（值），提交时用；
不清空就表示 BODY 走的是「算新值」而不是「原地改公式对象」。")
   (%redo :initform '() :accessor formula-edit-state-redo-stack
          :documentation "Expressions undone from the structural editor,
newest first; C-? re-applies one.")
   (%input :initform (make-instance 'formula-input-context)
           :reader formula-edit-state-input
           :documentation "The transient input state machine (typing run, factor
context, postfix/completion runs).  View state lives on the edit state itself;
these slots belong to one key sequence and are reset together."))
  (:documentation
   "一个 view state 的公式结构编辑状态：目标公式、焦点路径、键入串与本地撤销栈。

它是每窗的：同一个公式在两个窗格里可以各有焦点/键入/撤销历史。状态挂在
   DOCUMENT-VIEW-STATE 的包私有槽里（键 `:formula-edit`），不挂在公式对象上，
   也没有全局“当前公式”。"))

;; ME3.1: the old path/offset/gap/at-start slots are views of the one
;; FORMULA-CARET value.  These function names stay as the internal spelling so
;; the input/navigation code keeps addressing the same concepts.
(defun formula-edit-state-path-slot (state)
  "Stored focus path (the fallback/cache side of FORMULA-EDIT-STATE-CARET)."
  (formula-caret-path (formula-edit-state-caret-value state)))

(defun (setf formula-edit-state-path-slot) (value state)
  (setf (formula-caret-path (formula-edit-state-caret-value state)) value))

(defun formula-edit-state-offset-slot (state)
  "Stored character offset (the fallback/cache side of the caret value)."
  (formula-caret-offset (formula-edit-state-caret-value state)))

(defun (setf formula-edit-state-offset-slot) (value state)
  (setf (formula-caret-offset (formula-edit-state-caret-value state)) value))

(defun formula-edit-state-gap (state)
  "The transient deletion gap carried by the caret value, or NIL."
  (formula-caret-gap (formula-edit-state-caret-value state)))

(defun (setf formula-edit-state-gap) (value state)
  (setf (formula-caret-gap (formula-edit-state-caret-value state)) value))

(defun formula-edit-state-atom-caret-start-p (state)
  "Left-edge affinity carried by the caret value (ME3.1)."
  (formula-caret-at-start-p (formula-edit-state-caret-value state)))

(defun (setf formula-edit-state-atom-caret-start-p) (value state)
  (setf (formula-caret-at-start-p (formula-edit-state-caret-value state))
        value))

(defparameter +formula-edit-state-key+ :formula-edit
  "View state 的包私有槽里公式编辑状态的键。")

;; FORMULA-NODES.LISP is loaded after this file; the resolver needs it at run
;; time only.
(declaim (ftype (function (t t &optional t) t) formula-node-index-by-identity)
         (ftype (function (t t) t) formula-node-path-by-identity))

(defvar *formula-edit-document* nil
  "动态覆盖：没有当前 session 的调用（审计、批处理）用它指定文档。")

(defun formula-edit-document ()
  "The document an in-place formula edit should report to.

A document surface has a session; a plain audit buffer is itself a text-buffer,
which implements the document protocol.  NIL outside both.
`*FORMULA-EDIT-DOCUMENT*` wins when bound (headless tests, batch jobs)."
  (or *formula-edit-document*
      ; swallow-ok: 公式编辑文档上下文探测回落；无上下文时返回 NIL
      (let ((session (ignore-errors (api:current-document-session))))
        (if session
            (api:session-document session)
            ; swallow-ok: 公式编辑文档上下文探测回落；无上下文时返回 NIL
            (ignore-errors (api:current-buffer))))))

(defun formula-edit-state-node-object (state &optional document)
  "STATE 的节点下标在 DOCUMENT（缺省当前文档）里指向的对象；对不上就 NIL。

The identity check is what makes the index a hint instead of an identity: a stale
index that now points at a *different* formula must not revive this edit state."
  (let* ((index (formula-edit-state-node-index state))
         ; swallow-ok: 编辑状态节点身份探测回落
         (document (or document (ignore-errors (formula-edit-document))))
         (identity (formula-edit-state-identity state))
         (count (and document index (api:document-node-count document))))
    (when (and document index count (<= 0 index) (< index count))
      ; swallow-ok: 编辑状态节点身份探测回落
      (let ((node (ignore-errors (api:document-node-at document index))))
        (when (and node (eq (api:node-kind node) :inline-object))
          (let ((object (api:node-object node)))
            ;; The index may have shifted to another object kind after a
            ;; document undo; only a formula can revive this edit state.
            (when (and (typep object 'formula)
                       (or (null identity)
                           (eql (formula-identity object) identity)))
              object)))))))

(defun formula-edit-state-formula (state &optional document)
  "STATE 现在编辑的公式，按逻辑 id 在 DOCUMENT（缺省当前文档）里解析；NIL
表示目标已不在文档里。  Callers that already hold the document (the
command-table override) pass it, so resolution never falls back to
CURRENT-DOCUMENT-SESSION and cannot recurse through the focus target back into
that override.

Why not just follow the node index: K1b replaces the formula object on every
commit, document undo/redo puts the old object back, and another view (or an
insertion before the formula) moves the index.  The index alone therefore points
at *the wrong formula* in exactly the cases that matter.  The identity survives
all of those: it is copied onto the replacement, kept by the restored object,
and the index hint only decides which duplicate (a pasted copy) is nearest.

With a document, a state whose identity cannot be found is *finished*: the
formula was deleted, or an old object was replaced without copying the id.  It
must not fall back to the cached object, or Tab/typing would act on a ghost.
Without a document (preview/headless audits) the cached slot is the only truth."
  ; swallow-ok: 编辑状态公式对象探测回落
  (let* ((document (or document (ignore-errors (formula-edit-document))))
         (identity (formula-edit-state-identity state))
         (index (formula-edit-state-node-index state))
         (cached (formula-edit-state-formula-slot state)))
    (cond
      ((null identity)
       ;; A state built by hand before IDs existed: keep the old positional
       ;; behaviour for tests and callers that set the slot directly.
       (if index (formula-edit-state-node-object state document) cached))
      ((and document index (formula-edit-state-node-object state document)))
      (document
       (or (let ((found (formula-node-index-by-identity document identity index)))
             (when found
               (setf (formula-edit-state-node-index state) found
                     (formula-edit-state-node-path state)
                     (coerce (list found) 'simple-vector))
               (formula-edit-state-node-object state document)))
           ;; A formula inside a block has no top-level node index; keep the
           ;; index NIL (the commit then uses the object-edit fallback) but do
           ;; resolve both the object and its full document path.  The path is
           ;; what lets the caret use MAKE-DOCUMENT-POSITION-PATH and still be
           ;; one document location, not a cached fallback.
           (let ((path (formula-node-path-by-identity document identity)))
             (when path
               ; swallow-ok: 编辑状态公式对象探测回落
               (let ((node (ignore-errors (api:document-node-at-path document path))))
                 (when (and node
                            (eq (api:node-kind node) :inline-object)
                            (let ((object (api:node-object node)))
                              (and (typep object 'formula)
                                   (eql (formula-identity object) identity))))
                   (setf (formula-edit-state-formula-slot state)
                         (api:node-object node)
                         (formula-edit-state-node-index state) nil
                         (formula-edit-state-node-path state) path)
                   (api:node-object node)))))))
      ((and cached (eql (formula-identity cached) identity)) cached)
      (t nil))))

(defun (setf formula-edit-state-formula) (formula state)
  "把 STATE 的目标公式设成 FORMULA；id 跟着公式走，节点下标由调用方重算。"
  (setf (formula-edit-state-formula-slot state) formula
        (formula-edit-state-identity state)
        (and formula (formula-identity formula)))
  formula)

;; FORMULA-NODES.LISP defines the internal-coordinate codec after this file; these
;; declarations keep the dependency one-way and the compiler quiet.
(declaim (ftype (function (t t) t) formula-internal-coordinate
                rule-width)
         (ftype (function (t) t) formula-internal-decode)
         (ftype (function (t t t t t) t) draw-tex-box))

(defun formula-edit-state-caret-at-node-p (state caret)
  "True when CARET's document path names STATE's formula node.

Top-level formulas use the cached node index; block-nested formulas use the
full NODE-PATH.  Keeping both here means the rest of the file does not grow a
second “is this the same node?” comparison."
  (let ((path (formula-edit-state-node-path state))
        (index (formula-edit-state-node-index state)))
    (cond
      ((and path caret)
       (equalp (api:document-position-path caret) path))
      ((and index caret)
       (= (api:document-position-index caret) index))
      (t nil))))

(defun formula-edit-state-document-location (state)
  "The formula location stored in STATE's document caret, or NIL.

Returns (values PATH OFFSET T) when the caret points at STATE's formula and its
INTERNAL coordinate decodes to a valid path.  The document position is the
shared vocabulary (paths, selections, scrolling); the math state only adds the
typed run and per-view history on top.  Works for top-level and block-nested
formulas because it compares full document paths."
  (let* ((view-state (formula-edit-state-view-state state))
         (caret (and view-state (api:view-state-caret view-state)))
         (internal (and caret (api:document-position-internal caret)))
         (formula (and internal (formula-edit-state-formula state))))
    (when (and formula caret internal
               (formula-edit-state-caret-at-node-p state caret))
      (handler-case
          (multiple-value-bind (path offset)
              (formula-internal-decode internal)
            (when (formula-path-valid-p (formula-node formula) path)
              (values path offset t)))
        (error () nil)))))

(defun %write-view-caret (view-state position &optional session)
  "Write POSITION to VIEW-STATE; prefer SESSION-SET-CARET when VIEW-STATE is live.

Math structural editing writes the document caret directly for
formula-internal positions.  When the view belongs to the current session,
going through SESSION-SET-CARET also lets the surface clear its presentation
state; detached/background view states keep the direct write so headless
formula audits remain valid."
  (when view-state
    (let* ((session (or session
                        (let ((current (api:current-document-session)))
                          (and current
                               (eq view-state (api:session-view-state current))
                               current))))
           (session (and session
                         (eq view-state (api:session-view-state session))
                         session)))
      (if session
          (api:session-set-caret session position)
          (setf (api:view-state-caret view-state) position)))))

(defun formula-edit-state-sync-view-caret (state &key force)
  "Make STATE's document caret carry the formula's INTERNAL coordinate.

The document model already reserves `document-position-internal` for an inline
object's own coordinate (CORE only compares it, the object interprets it).  A
formula focus is therefore represented twice unless we keep the caret in sync:
the state's cached path/offset and the document position would drift.  This
writes the cache into the document caret whenever it is on the formula node; a
caret that has moved elsewhere is left alone unless FORCE is true (an explicit
formula focus is allowed to put the caret on the formula).  NODE-PATH is used
when present, so a formula inside a block gets a block-internal path too."
  (let* ((view-state (formula-edit-state-view-state state))
         (index (formula-edit-state-node-index state))
         (node-path (formula-edit-state-node-path state))
         (formula (formula-edit-state-formula state))
         (caret (and view-state (api:view-state-caret view-state))))
    (when (and view-state formula (or node-path index)
               (or force
                   (null caret)
                   (formula-edit-state-caret-at-node-p state caret)))
      (let ((internal (formula-internal-coordinate
                       (formula-edit-state-path-slot state)
                       (formula-edit-state-offset-slot state))))
        (%write-view-caret
         view-state
         (if node-path
             (api:make-document-position-path node-path 0 internal)
             (api:make-document-position index 0 internal)))))))

(defun formula-edit-state-clear-view-caret-internal (state)
  "Drop the formula INTERNAL coordinate from the caret, keeping its node.

Called when the structural editor really leaves: an inactive formula must not
leave a caret that still claims a subexpression position."
  (let* ((view-state (formula-edit-state-view-state state))
         (index (formula-edit-state-node-index state))
         (node-path (formula-edit-state-node-path state))
         (caret (and view-state (api:view-state-caret view-state))))
    (when (and view-state (or node-path index) caret
               (formula-edit-state-caret-at-node-p state caret)
               (api:document-position-internal caret))
      (%write-view-caret
       view-state
       (if node-path
           (api:make-document-position-path node-path 0)
           (api:make-document-position index 0))))))

;; Focus lives in two places by necessity: the typed run/selection state is
;; math-specific, while the document caret is what scrolling, selections and the
;; rest of the editor read.  The public accessors therefore *read the document
;; caret first* and fall back to the cached slot only when there is no document
;; location (headless audits, a preview, a formula that is not in a session).
;; Writers update the cache and then rewrite the document caret's INTERNAL
;; coordinate; the document position stays the shared coordinate, not a copy.
(defun formula-edit-state-path (state)
  "Focused path: the document caret's INTERNAL coordinate when available."
  (multiple-value-bind (path offset found-p)
      (formula-edit-state-document-location state)
    (declare (ignore offset))
    (if found-p
        path
        (formula-edit-state-path-slot state))))

(defun (setf formula-edit-state-path) (value state)
  (setf (formula-edit-state-path-slot state) value)
  (formula-edit-state-sync-view-caret state)
  value)

(defun formula-edit-state-offset (state)
  "Focused character offset from the document caret, or the cached value."
  (multiple-value-bind (path offset found-p)
      (formula-edit-state-document-location state)
    (declare (ignore path))
    (if found-p
        offset
        (formula-edit-state-offset-slot state))))

(defun (setf formula-edit-state-offset) (value state)
  (setf (formula-edit-state-offset-slot state) value)
  (formula-edit-state-sync-view-caret state)
  value)

(defun formula-edit-state-caret (state)
  "The current math caret as one FORMULA-CARET value.

The document caret's INTERNAL coordinate wins when it still points into the
formula; the stored value is the headless/fallback source.  The returned value
owns a fresh shell, so history entries and snapshots are not changed by later
typing."
  (multiple-value-bind (path offset found-p)
      (formula-edit-state-document-location state)
    (let ((stored (formula-edit-state-caret-value state)))
      (if found-p
          (make-formula-caret
           :path path
           :offset offset
           :at-start-p (formula-caret-at-start-p stored)
           :gap (formula-caret-gap stored))
          (copy-formula-caret stored)))))

(defun formula-edit-state-refresh (state)
  "文档变过之后把 STATE 的焦点收敛到文档现状：对象按下标重对，路径失效就清掉。

返回现在编辑的公式（没有就 NIL）。

The document caret's INTERNAL coordinate wins when it still points into the
formula; this is the direction that makes a caret move outside math commands
(Shift+click, a document command that sets the caret) visible to the formula
without inventing a third position."
  (let ((formula (formula-edit-state-formula state)))
    ;; Read the document's internal coordinate *before* cleaning a stale path:
    ;; the cleanup writes the caret and would otherwise overwrite the very
    ;; coordinate that should win.
    (when formula
      (multiple-value-bind (path offset found-p)
          (formula-edit-state-document-location state)
        (when found-p
          (let ((previous-path (formula-edit-state-path-slot state))
                (previous-offset (formula-edit-state-offset-slot state)))
            (setf (formula-edit-state-path state) path
                  (formula-edit-state-offset state) offset)
            ;; A deletion gap lives at a caret position its anchor wrote itself.
            ;; An external caret move (mouse, document command) to another
            ;; coordinate is not that gap anymore.
            (when (and (formula-edit-state-gap state)
                       (or (not (equal path previous-path))
                           (not (eql offset previous-offset))))
              (setf (formula-edit-state-gap state) nil))))))
    (when (and formula (formula-edit-state-path state)
               (not (formula-path-valid-p
                     (formula-node formula)
                     (formula-edit-state-path state))))
      (setf (formula-edit-state-path state) nil))
    (when formula
      (setf (formula-edit-state-formula-slot state) formula))
    formula))

(defun formula-edit-state-of (view-state)
  "VIEW-STATE 的公式编辑状态；没有就 NIL（不自动创建）。"
  (and view-state
       (api:view-state-package-state view-state +formula-edit-state-key+)))

(defun ensure-formula-edit-state (view-state)
  "VIEW-STATE 的公式编辑状态；没有就造一个挂上去。"
  (or (formula-edit-state-of view-state)
      (setf (api:view-state-package-state view-state +formula-edit-state-key+)
            (make-instance 'formula-edit-state :view-state view-state))))

(defun current-formula-edit-state (&optional (view-state (api:current-view-state)))
  "当前 view state 的公式编辑状态；没有 session（审计/纯缓冲区）时 NIL。

每次取状态都先收敛一次：文档 undo/redo、别的窗格换掉公式对象、前文插入节点之后，
状态按逻辑 id 重新对到文档现状；焦点路径失效就清掉，不让下一次按键反复报错。
这是 O(1) 的（id 命中时只查一个节点），不改变“状态属于 view”的所有权。"
  (let ((state (and view-state (ensure-formula-edit-state view-state))))
    (when state
      (formula-edit-state-refresh state))
    state))

(defun formula-edit-state-for-view (context &key create)
  "CONTEXT（一个 document surface 窗格或它的 view）的公式编辑状态。

不是编辑 surface 就 NIL。CREATE 为真时没有状态就造一个并挂到该 session 的
view state 上（点击进入结构编辑时用）。"
  ; swallow-ok: 公式编辑视图状态探测回落；编辑数据不受影响
  (let* ((session (or (ignore-errors (api:view-document-session context))
                      ; swallow-ok: 公式编辑视图状态探测回落；编辑数据不受影响
                      (let ((view (ignore-errors
                                    (eikonal.clim:stream-default-view context))))
                        ; swallow-ok: 公式编辑视图状态探测回落；编辑数据不受影响
                        (and view (ignore-errors
                                   (api:view-document-session view))))))
         (view-state (and session (api:session-view-state session))))
    (and view-state
         (if create
             (ensure-formula-edit-state view-state)
             (formula-edit-state-of view-state)))))

(defun formula-editor-ink ()
  "Structural caret ink for the formula editor, from the theme's `formula' face."
  ; swallow-ok: 公式编辑器 ink 查询回落默认
  (or (ignore-errors (api:theme-face-ink :formula :foreground nil))
      (eikonal.clim:make-rgb-color 0.28 0.47 1.00)))

(defparameter +default-formula-scale+ 1/32768
  "Pixels per scaled point when neither the formula nor a stream says.  A
formula typeset at 10pt is then 20 pixels tall.  Formulas normally follow the
text size of the stream they are drawn on (FORMULA-SCALE-FOR-STREAM); this is
only the fallback for callers that have no stream, such as PRINT-OBJECT.")

(defmethod print-object ((object formula) stream)
  (print-unreadable-object (object stream :type t)
    (multiple-value-bind (width ascent descent)
        (formula-size object)
      (format stream "~,1fx~,1f (+~,1f -~,1f)"
              width (+ ascent descent) ascent descent))))

(defun formula-style-keyword (style)
  "Normalise STYLE to :DISPLAY or :INLINE (accepting the engine's integers too)."
  (cond ((member style '(:display :inline :text) :test #'eq)
         (if (eq style :display) :display :inline))
        ((eql style tex:display-style) :display)
        ((eql style tex:text-style) :inline)
        (t :display)))

(defun formula-style-tex (style)
  (if (eq (formula-style-keyword style) :display)
      tex:display-style
      tex:text-style))

(defun make-formula-from-box (box &key scale source ink style identity label number
                                  mnsymbol-p (mnsymbol-design-size 10)
                                  mnsymbol-p-explicit-p)
  "A formula that draws BOX (a TeX box from the typesetting engine) at SCALE
pixels per scaled point, in INK when one is given.  Without SCALE the formula
follows the text size of the stream it is drawn on.  STYLE records the math
style the box was typeset with (NIL means the caller did not choose one)."
  (make-instance 'formula :box box :scale scale :source source :ink ink
                          :label label :number number
                          :style (formula-style-keyword style)
                          :mnsymbol-p mnsymbol-p
                          :mnsymbol-p-explicit-p mnsymbol-p-explicit-p
                          :mnsymbol-design-size mnsymbol-design-size
                          ;; An explicit NIL must not defeat the slot's initform:
                          ;; every formula needs an id, and a caller that wants
                          ;; to copy one passes the id it wants.
                          :identity (or identity (next-formula-identity))))

(defun retypeset-formula (formula expression &key mnsymbol-design-size)
  "Re-run the math typesetter on EXPRESSION and install the new box.

Only a Lisp math tree (what MAKE-MATH-FORMULA takes) is supported; a formula read
from TeXmacs markup keeps its original source, which this function does not parse.
The object identity is preserved, so a buffer item keeps its place.  When
MNSYMBOL-DESIGN-SIZE is given for an MnSymbol formula, the box is typeset with the
optical design sizes for that base design; otherwise the formula's current base
design is kept."
  (let* ((node (coerce-formula-node expression))
         (mnsymbol-p (formula-mnsymbol-p formula))
         (design-size (if mnsymbol-p
                          (or mnsymbol-design-size
                              (formula-mnsymbol-design-size formula)
                              10)
                          10))
         (box (let ((*math-mnsymbol-p* mnsymbol-p))
                (math-formula-box node
                                  :style (formula-style-tex (formula-style formula))
                                  :fonts (formula-fonts
                                          (formula-scale formula)
                                          mnsymbol-p
                                          (if mnsymbol-p
                                              (mnsymbol-optical-sizes-for-base
                                               design-size)
                                              '(10 7 5)))))))
    (setf (formula-box formula) box
          (formula-mnsymbol-design-size formula) design-size
          (formula-node formula) node
          (formula-expression-view formula) nil
          (formula-cell-index-cache formula) nil
          (formula-cell-paths-cache formula) nil)
    formula))

(defun formula-refresh-current-surface ()
  "RD8.2: repaint the document surface after an in-place formula edit.

Math commands only change one formula object; the old path forced every current
pane of the frame (chat input, transcript, info panes included) to re-record and
replay.  The API entry returns NIL when no document-surface pane shows the
current session (headless, buffer frontend), in which case the old forced
refresh remains the safe fallback."
  (let ((session ; swallow-ok: surface refresh is best-effort; the force-refresh fallback below still runs
                  (ignore-errors (api:current-document-session))))
    (unless (and session
                 (api:refresh-document-surface-for-session session))
      ; swallow-ok: final forced-refresh fallback is display-only
      (ignore-errors
        (api:refresh-current-pane eikonal.clim:*application-frame*))))
  nil)

(defun formula-refresh-focus-object (formula)
  "RD8.2: repaint only FORMULA's box after a focus/structural-cursor change.

Falls back to the old forced refresh when no document pane shows the current
session (headless callers, buffer frontend)."
  (let ((session ; swallow-ok: object repaint is best-effort; the force-refresh fallback below still runs
                  (ignore-errors (api:current-document-session))))
    (unless (and session
                 (api:repaint-document-surface-object formula session))
      ; swallow-ok: final forced-refresh fallback is display-only
      (ignore-errors
        (api:refresh-current-pane eikonal.clim:*application-frame*))))
  nil)

(defun formula-scale-for-stream (stream)
  "The scale that draws a formula at the size of STREAM's own text.

The engine's design size is 10pt = 655360 scaled points and DRAW-CHAR asks CLIM
for a font of SCALE * <that> units, so a stream whose text style has size S
wants SCALE = S/655360 times *MATH-X-HEIGHT-SCALE*: math fonts have a smaller
x-height than the body face at the same nominal size, and the lowercase letters
should end up as tall as the text around them.  Decimal digits do not share that
x-height factor: the digit family in CM-FONTS is pre-scaled by
*MATH-DIGIT-SCALE* / *MATH-X-HEIGHT-SCALE*, so they end up at body digit height.
Streams that do not answer for their text style get the default."
  ; swallow-ok: 公式字号/缩放探测回落默认
  (let ((size (ignore-errors
                (eikonal.clim:text-style-size (eikonal.clim:medium-text-style stream)))))
    (if (numberp size)
        (/ (* size *math-x-height-scale*) 655360)
        +default-formula-scale+)))

(defun formula-optical-design-size-for-stream (stream)
  "The base optical design size (5-10pt) for STREAM's effective text size."
  ; swallow-ok: 公式光学字号探测回落默认
  (let ((size (ignore-errors
                (eikonal.clim:text-style-size
                 (eikonal.clim:medium-text-style stream)))))
    (when (numberp size)
      (max 5 (min 10 (round size))))))

(defun formula-ensure-optical-design (formula stream)
  "Retarget a stream-following MnSymbol formula to STREAM's optical design.

The available MnSymbol data covers 5-10pt.  Formulas with an explicit SCALE or
CM formulas keep their existing boxes."
  (when (and stream
             (formula-mnsymbol-p formula)
             (null (formula-scale formula)))
    (let ((desired (formula-optical-design-size-for-stream stream)))
      (when (and desired
                 (/= desired (formula-mnsymbol-design-size formula)))
        (handler-case
            (retypeset-formula formula (formula-node formula)
                               :mnsymbol-design-size desired)
          (error () nil))))))

(defun formula-effective-scale (formula &optional stream)
  "The scale to measure and draw FORMULA with: the one its caller gave it when
there is one, otherwise STREAM's text size, otherwise +DEFAULT-FORMULA-SCALE+.

An MnSymbol box built with a smaller optical design is scaled by 10/design so
that its physical size still follows the stream; the design only changes the
glyph shapes and metrics."
  (formula-ensure-optical-design formula stream)
  (let* ((base (or (formula-scale formula)
                   (and stream (formula-scale-for-stream stream))
                   +default-formula-scale+))
         (design (if (formula-mnsymbol-p formula)
                     (formula-mnsymbol-design-size formula)
                     10)))
    (* base (/ 10 (if (and design (plusp design)) design 10)))))

(defun make-formula (math-tree &key scale
                                    (environment nil)
                                    (mnsymbol-p *math-mnsymbol-p*
                                                mnsymbol-p-supplied-p))
  "A formula for MATH-TREE (see the TYPESETTING constructors such as
TREE-CHAR / MAKE-SUPERSCRIPT-TREE / MAKE-FRACTION-TREE), drawn at SCALE pixels
per scaled point - or, without SCALE, at the text size of the stream it is drawn
on.  MNSYMBOL-P explicitly selects the optional MnSymbol mode; its default is
the current *MATH-MNSYMBOL-P* value."
  (let* ((environment
           (or environment
               (tex:make-env
                :fonts (formula-fonts scale mnsymbol-p)))))
    (let ((*math-mnsymbol-p* mnsymbol-p))
      (make-formula-from-box (tex:typeset-math-tree math-tree environment)
                             :scale scale
                             :source math-tree
                             :mnsymbol-p mnsymbol-p
                             :mnsymbol-p-explicit-p mnsymbol-p-supplied-p
                             :style (formula-style-keyword
                                     (tex:env-math-style environment))))))

(defun formula-size (formula &optional stream)
  "The formula's box as (values width ascent descent) in pixels.  Pass STREAM
when the formula follows the stream's text size, so that the numbers are the
ones the layout will use."
  (let* ((scale (formula-effective-scale formula stream))
         (box (formula-box formula)))
    (values (* scale (tex:n-width box))
            (* scale (tex:n-height box))
            (* scale (tex:n-depth box)))))

;;; The inline object protocol.

;;; XR1 X1: a formula's logical identity survives a document-node replacement
;;; (FORMULA-FROM-SIBLING copies %IDENTITY), so references keep pointing at it.
(defmethod eikonal.document:document-object-identity ((object formula))
  (formula-identity object))

(defmethod api:inline-object-p ((object formula)) t)

(defmethod api:inline-object-metrics ((object formula) stream)
  (formula-size object stream))

(defun formula-typeset-box (formula &optional stream)
  "公式的 TeX 盒 -> eikonal.typesetting:box，供 v6 盒协议消费者复用。"
  (multiple-value-bind (width ascent descent)
      (formula-size formula stream)
    (api:make-box :width width :height ascent :depth descent)))

(declaim (ftype (function (t) t) formula-cell-index))
(declaim (ftype (function (t) t) formula-cell-paths))

(defun formula-sub-boxes (formula &optional stream)
  "FORMULA 的子式盒，按 cell 文档顺序返回 (PATH . BOX)。

盒来自 FORMULA-CELL-INDEX：真实排版盒，或复合格（fence/with content、sequence）
的合成并集盒。几何按公式缩放换算；:CHAR 的宽高深来自字体，不在节点槽里。

根不返回：它的路径是 NIL，整盒由 INLINE-OBJECT-TYPESET-BOX 负责。"
  (let* ((scale (formula-effective-scale formula stream))
         (index (formula-cell-index formula))
         (result '()))
    (dolist (path (formula-cell-paths formula))
      (let ((entry (gethash path index)))
        (when entry
          (let ((node (car entry)) (x (cdr entry)))
            (push (cons path
                        (api:make-box
                         :x (* scale x)
                         :width (* scale (formula-box-width node))
                         :height (* scale (formula-box-height node))
                         :depth (* scale (formula-box-depth node))
                         :source path))
                  result)))))
    (nreverse result)))

(defmethod api:inline-object-typeset-box ((object formula) &key stream width
                                          document numbering metrics)
  "公式的盒来自 TeX 排版器：宽/高/深不用 CLIM 的文本度量重算一遍。

返回 hbox：几何与 `FORMULA-TYPESET-BOX` 逐项相同，CHILDREN 是带 `BOX-SOURCE`
路径的子式盒（K1c-2b），供 core 的命中/绘制递归。

WIDTH 是排版给行内对象的最大宽度；公式不吸入宽度（等比缩放是图片的事），忽略它。"
  (declare (ignore width document numbering metrics))
  (let ((box (formula-typeset-box object stream))
        (children (mapcar #'cdr (formula-sub-boxes object stream))))
    (api:make-hbox :width (api:box-width box)
                   :height (api:box-height box)
                   :depth (api:box-depth box)
                   :children children)))

(defmethod eikonal.typesetting:typeset-display-object-p ((object formula))
  "DISPLAY 样式的公式独占一行并居中；inline/text 仍随文字流排。"
  (eq (formula-style-keyword (formula-style object)) :display))

(defmethod eikonal.typesetting:typeset-numbered-equation-p ((object formula))
  "只有 display 公式消耗公式号；图/表虽然也是 display 对象，但不算公式。"
  (eq (formula-style-keyword (formula-style object)) :display))

;;; ---------------------------------------------------------------------------
;;; Presenting a formula
;;; ---------------------------------------------------------------------------
;;; A formula is a Lisp object that sits in the buffer like a character, and it
;;; reaches the screen as a CLIM presentation: the view presents it (see
;;; PRESENT-INLINE-OBJECT in the framework), a command can point at it, and
;;; PRESENT can put one into any CLIM stream -- at the cursor, which is where
;;; PRESENT draws.

;; EVAL-WHEN so that the type is registered while this file is
;; *compiled*: a presentation method specialises on it, and the
;; compiler otherwise warns that it cannot find the type.
(eval-when (:compile-toplevel :load-toplevel :execute)
  (eikonal.clim:define-presentation-type math-formula ()
  :inherit-from t))

(defmethod api:inline-object-presentation-type ((object formula))
  'math-formula)

;;; PRESENT is CLIM's presentation method (defined with DEFINE-PRESENTATION-
;;; METHOD, not DEFMETHOD): (eikonal.clim:present formula 'math-formula :stream s)
;;; draws it at the stream's cursor and steps over it, the way PRESENT works for
;;; any object.
(eikonal.clim:define-presentation-method eikonal.clim:present
    ((object formula) (type math-formula) stream view &key)
  (declare (ignore view))
  (multiple-value-bind (width ascent descent)
      (api:inline-object-metrics object stream)
    (declare (ignore descent))
    (multiple-value-bind (x y) (eikonal.clim:stream-cursor-position stream)
      (api:draw-inline-object object stream x (+ y ascent) ascent)
      (eikonal.clim:stream-increment-cursor-position stream width 0))))

(declaim (ftype (function (t t t &optional t t t) t) formula-caret-local-box))

(defparameter +formula-caret-line-ascent-em+ 3/4
  "Caret ascent as a fraction of the cell's font em, in TeX units.

ME3.2: every caret at one script level gets the same line-height box.  Before
this the box came from the focused cell's own ink (a letter's 0.69em, an
operator's 0.45em, an empty placeholder's 3pt), so the caret changed height
while moving across `=` (user 2026-12-28).  The baseline still comes from the
cell; only the top and bottom are normalised.")

(defparameter +formula-caret-line-descent-em+ 1/4
  "Caret descent as a fraction of the cell's font em, in TeX units.")

(defun formula-caret-script-level (formula path)
  "How many script levels PATH's cell is under FORMULA.

The caret's em follows the TeX style level.  Sup/sub arguments and fraction
parts step down a level; a composite cell has no font of its own to ask, so the
level recovers the right em for its line-height box."
  (let ((expression (formula-node formula))
        (level 0))
    (loop for child = path then parent
          for parent = (butlast child)
          while (consp child)
          for index = (first (last child))
          for parent-value = (formula-path-value expression parent)
          for indices = (and (formula-tree-p parent-value)
                             (formula-content-argument-indices parent-value))
          when (and indices
                    (or (and (or (typep parent-value 'math-superscript)
                                 (typep parent-value 'math-subscript))
                             (second indices)
                             (eql index (second indices)))
                        (typep parent-value 'math-fraction)))
            do (setf level (min 2 (1+ level)))
          finally (return level))))

(defparameter +formula-caret-level-em+
  '(655360 458752 327680)
  "TeX em at text/script/scriptscript level, in scaled points (10/7/5pt).")

(defun formula-caret-em (formula path source-box)
  "The em used for PATH's line-height caret box.

A leaf/source box knows its own font.  A structure cell's box may not, so fall
back to the formula's script level."
  ;; swallow-ok: 公式 caret 局部盒度量回落
  (or (ignore-errors (tex:math-font-size (tex:n-font source-box)))
      (nth (formula-caret-script-level formula path)
           +formula-caret-level-em+)
      655360))

(defun formula-operator-symbol-cell-p (value)
  "非字母的单字符算符原子（`=`、`+`、`<`、`∈`、`∞`）返回真。

这类格没有文本：它是**一个字形**，光标只能落在它前面或后面，没有「格内」的位置。
所以它有两处落点（右边 / 左边），而文本叶是偏移量扫过去。以前它只有右边一处：
焦点在等号右边按左，直接跨过整格落到前一叶的右边缘——中间那段关系间距（`ε=µ` 里
5.5px）整个跳过去，看起来像跑到「更左边」去了（用户 2026-12-05）。

它的 caret 也不该只有字形那么高：`ε=µ` 里等号那格 4.7px，旁边字母 8.6px、行高
12.5px，光标在等号右侧时只有旁边字母一半高（用户 2026-12-05：太矮了）。按字体 em
撑到一行高见 FORMULA-CARET-LOCAL-BOX。"
  (and (formula-tree-p value)
       (typep value 'math-symbol)
       (let ((name (first (node-arguments value))))
         (and (stringp name)
              (= 1 (length name))
              (not (alpha-char-p (char name 0)))))))

(defun formula-caret-cell-x (value text offset source-width
                             &optional (kind :text) at-start-p)
  "X offset (formula units, before SCALE) of the structural caret inside a cell.

The caret marks **where the next character goes**, so it normally sits at the
right edge of the cell's own source box: an atom (`f', `92') after its glyph, a
structure after its content.  Putting it on the left edge made it sit on the
first glyph and never move (user 2026-11-22).  An `(EMPTY)` slot is the one case
where \"type here\" is the left edge.

KIND/AT-START-P disambiguate offset 0 on a symbol/number leaf: 0 is both \"before
the first character\" (click/Left) and \"after the whole atom\" (the end of a
typed run).  AT-START-P true means the former; otherwise offset 0 on an atom is
the right edge.  A text leaf (`(TEXT ...)`/string) keeps 0 = left edge and
interpolates OFFSET across the leaf.

SOURCE-WIDTH must be the focused cell's box, never the whole formula's: adding
the formula width put a fence's content caret outside the object, where the pane
clipped it (user 2026-11-23)."
  (cond
    ((and text (plusp (length text)))
     (cond
       ((and (member kind '(:symbol :number))
             (zerop offset)
             (not at-start-p))
      source-width)
       (t
        (* (/ offset (max 1 (length text))) source-width))))
    ((empty-formula-root-p value) 0)
    ;; 算符格（`=`、`+`…）的左落点：光标在等号左边时贴它的左边缘，不是右边缘。
    ((and at-start-p (formula-operator-symbol-cell-p value)) 0)
    (t source-width)))

(defun formula-caret-position (formula path)
  "Approximate cell position for PATH, as (values x-fraction y-fraction).

This is the fallback for a form whose source box is not tagged (a TeXmacs markup
string, or a structure the annotator does not know): fractions put the numerator
at 0.25 and the denominator at 0.75, scripts put the base at 0.3 and the script
at 0.75, linear forms divide the width evenly.  When FORMULA-SOURCE-BOX finds the
path, DRAW-INLINE-OBJECT uses the real box instead."
  (if (null path)
      ;; The root is where a factor is appended, so its caret belongs at the
      ;; right edge, not the middle of the formula (a root caret in the middle
      ;; looked like it was sitting on the glyphs / disappeared).
      (values 1.0 0.5)
      (let* ((parent (butlast path))
             (index (first (last path)))
             (expression (formula-path-value (formula-node formula) parent))
             (head (string-downcase
                    (or (formula-form-head-name expression) "")))
             (count (formula-child-count expression)))
        (multiple-value-bind (fraction-x fraction-y)
            (cond
              ((member head '("frac" "/") :test #'string=)
               (values 0.5 (if (zerop index) 0.25 0.75)))
              ((member head '("sqrt") :test #'string=)
               (values 0.5 0.5))
              ((member head '("sup" "^") :test #'string=)
               (values (if (zerop index) 0.3 0.75)
                       (if (zerop index) 0.5 0.3)))
              ((member head '("sub" "_") :test #'string=)
               (values (if (zerop index) 0.3 0.75)
                       (if (zerop index) 0.5 0.7)))
              ((and (plusp count) (< -1 index count))
               (values (/ (+ index 0.5) count) 0.5))
              (t (values 0.5 0.5)))
          ;; Fractions above are relative to the **parent** box, not the whole
          ;; formula.  A nested path used to multiply them by the formula width:
          ;; `(0 1)` in `(* (* f (fence …)) …)` put the fallback caret far to the
          ;; right of its own fence.  Map through the parent source box when it
          ;; has one; the root (no parent) is formula-relative already.
          (multiple-value-bind (parent-box parent-x parent-baseline)
              (and parent
                   (formula-source-box (formula-box formula) parent))
            (if parent-box
                (let* ((box (formula-box formula))
                       (formula-width (formula-box-width box)))
                  (multiple-value-bind (left top right bottom)
                      (formula-source-box-rect box parent-box
                                               parent-x parent-baseline)
                    (values (/ (+ parent-x
                                  (* fraction-x (formula-box-width parent-box)))
                               formula-width)
                            (if (plusp (- bottom top))
                                (/ (+ top (* fraction-y (- bottom top)))
                                   (max 1 (formula-box-height box)))
                                fraction-y))))
                (values fraction-x fraction-y)))))))

(declaim (ftype (function (&optional t) t) formula-at-point))

(defun empty-formula-root-p (expression)
  "True when EXPRESSION is the visible empty slot, `(EMPTY)`.

The root of a freshly inserted formula is this: it has no glyph, so the drawing
code gives it a visible editing area and the typesetter gives it a real box
(see EIKONAL.MATH::+EMPTY-FORMULA-WIDTH+)."
  (if (formula-tree-p expression)
      (typep expression 'math-empty)
      (and (consp expression)
           (null (rest expression))
           (symbolp (first expression))
           (string= "EMPTY" (symbol-name (first expression))))))

(defun formula-edit-state-caret-on-formula-p (state)
  "True when STATE's document caret is still on the formula being edited.

STATE can outlive the caret's stay in the formula: clicking text, moving with a
command, or switching a buffer moves the document caret without touching the
math state.  In that case the formula must stop drawing its structural caret
and must stop overriding the document command table.  Full document paths are
used, so a block-nested formula gets the same answer as a top-level one.  A
hand-built audit state with neither path nor index has no reliable contradiction
to act on, so the answer is T."
  (let* ((view-state (formula-edit-state-view-state state))
         (caret (and view-state (api:view-state-caret view-state)))
         (path (formula-edit-state-node-path state))
         (index (formula-edit-state-node-index state)))
    (cond
      ((and caret (or path index))
       (formula-edit-state-caret-at-node-p state caret))
      (t t))))

(defun formula-editor-visible-p (state formula)
  "True when STATE's structural editor owns FORMULA for the view being drawn.

The structural cursor is per view: only the view whose view state points at
FORMULA draws the structural caret.  A preview, a help/document window or a second
pane has its own view state (usually none), so it never lights a cursor on an
object it merely displays.  This is also why nothing is stored on FORMULA.

The caret must still be on the formula's document node.  Without that check a
formula kept its structural caret after the document caret moved
into the surrounding text, so the surface drew a block caret at the new place
while the formula drew another one inside itself (user 2026-11-23)."
  (and state
       (eq formula (formula-edit-state-formula state))
       (formula-edit-state-caret-on-formula-p state)
       ;; 2026-12-15：光标停在公式两侧的「光标在公式外面」边界位时，文档位置没有
       ;; INTERNAL —— 公式不能接管光标：否则公式还在旧格里画结构光标、还盖着焦点
       ;; 底色，两缘那条细竖条就表示不出「光标在公式外面」。INTERNAL 是「光标在
       ;; 公式里面」的唯一标志。
       (let* ((view-state (or (formula-edit-state-view-state state)
                              ; swallow-ok: 公式编辑器可见性探测回落
                              (ignore-errors (api:current-view-state))))
              (caret (and view-state (api:view-state-caret view-state))))
         (and caret (eikonal.document:document-position-internal caret)))))

(defparameter +formula-selection-fallback-ink+
  (eikonal.clim:make-rgb-color 0.84 0.90 1.00)
  "Selection background when the theme gives no region ink.")

(defparameter +formula-focus-background-fallback+
  (eikonal.clim:make-rgb-color 0.918 0.945 1.00)
  "聚焦公式的蓝底 #eaf1ff：主题没有 `formula' 面时的兜底（用户 2026-12-05：底色用蓝色）。")

(defparameter +formula-focus-background-levels+ 3
  "底色最多分几档（用户 2026-12-05：每进一层子结构深一点，最多三层）。")

(defparameter +formula-focus-deepen-blue+
  (eikonal.clim:make-rgb-color 0.62 0.75 1.00)
  "每加深一档时混向的蓝 #9ec0ff。

   往蓝里混而不是往黑里混：蓝底压暗会变成灰（#e2e5ec、#cfd2d9 那样），既不蓝也
   不像“更深”，用户 2026-12-05 一眼就看出来了。往这个蓝里混，蓝通道一直顶在 1.0，
   深一档仍然是蓝的，而且深色主题里是“更亮更蓝”，不会越深越看不见。")

(defparameter +formula-focus-deepen+ 0.22
  "每深入一层子结构，底色往 +FORMULA-FOCUS-DEEPEN-BLUE+ 混多少。

   0.22 试出来的：第 1 档 #eaf1ff，第 2 档 #dfe7ff，第 3 档 #d3dcff——三档都还是
   蓝的，和选区底 #d6e6ff 差不多同族但不至于混起来。")

(defun formula-deepen-ink (ink amount)
  "把 INK 往蓝色方向加深 AMOUNT（0..1）。

   取不到 RGB 分量（图案之类的墨）时返回 NIL，调用方退回原色。"
  (multiple-value-bind (red green blue)
      ; swallow-ok: 公式 ink 提亮/变暗计算回落默认
      (ignore-errors (eikonal.clim:color-rgb ink))
    (when (and red green blue)
      (multiple-value-bind (tred tgreen tblue)
          (eikonal.clim:color-rgb +formula-focus-deepen-blue+)
        (flet ((mix (component target)
                 (+ (* component (- 1 amount)) (* target amount))))
          (eikonal.clim:make-rgb-color (mix red tred)
                                       (mix green tgreen)
                                       (mix blue tblue)))))))

(defun formula-focus-background-ink (&optional (level 1))
  "第 LEVEL 档聚焦底色：1 = 主题（或兜底）给的蓝底，每深一档再蓝一点。

   到 +FORMULA-FOCUS-BACKGROUND-LEVELS+ 封顶（用户 2026-12-05：最多三层）。"
  ; swallow-ok: 公式焦点背景 ink 查询回落默认
  (let ((base (or (ignore-errors (api:theme-face-ink :formula :background nil))
                  +formula-focus-background-fallback+))
        (level (max 1 (min level +formula-focus-background-levels+))))
    (if (= level 1)
        base
        (or (formula-deepen-ink base (* +formula-focus-deepen+ (1- level)))
            base))))

(defun formula-selection-ink ()
  "The theme's region background, or a light fallback."
  ; swallow-ok: 公式选区 ink 查询回落默认
  (or (ignore-errors (api:theme-face-ink :region :background nil))
      +formula-selection-fallback-ink+))

(defparameter +formula-array-grid-fallback-ink+
  (eikonal.clim:make-rgb-color 0.75 0.75 0.75)
  "array 格框（结构光标不在公式里时）的浅灰 #bfbfbf。

   来路：用户 2026-12-04 嫌 1px #b0b0b0 看不见，照 TeXmacs 换成青色；看到青格线
   之后 2026-12-05 又要“浅灰色”——青色太吵。可见度靠 1px 实心和 FOCUS 那档补：
   光标进了公式就换深一档的灰，仍能指出阵列的边界。")

(defparameter +formula-array-grid-focus-fallback-ink+
  (eikonal.clim:make-rgb-color 0.55 0.55 0.55)
  "array 格框（结构光标在公式里时）的中灰 #8c8c8c：比平时那档深，看得出焦点在公式里。")

(defvar *formula-array-grid-ink-override* nil
  "非 NIL 时格线用这个墨色（一个颜色，或 (外层 . 最内层) 两个颜色）。
   审计用：把格线和字墨按颜色分开量像素——主题改色不该让“格线离字几像素”的测量
   跟着变；给一对颜色时还能分出两层。")

(defvar *formula-array-grid-caret-path-override* nil
  "非 NIL 时把它当成结构光标的位置（离屏画布上没有编辑状态）。

   语义和 DRAW-FORMULA-ARRAY-GRID 的 CARET-PATH 一样：T = 停在公式自己身上，
   列表 = 停在那个源路径里。审计和导出靠它决定画几层格线。")

(defun formula-array-grid-ink (&optional focused)
  "array 格框的墨色：外层浅灰，结构光标所在的那一层深一档。

   两档都由主题面给（:formula-grid / :formula-grid-focus），这里是 headless 渲染
   （导出、审计）的兜底；*FORMULA-ARRAY-GRID-INK-OVERRIDE* 可以整体盖掉。"
  (let ((override *formula-array-grid-ink-override*))
    (cond ((consp override) (if focused (second override) (first override)))
          (override override)
          (focused
           ; swallow-ok: 公式阵列网格 ink 查询回落默认
           (or (ignore-errors (api:theme-face-ink :formula-grid-focus :foreground nil))
               +formula-array-grid-focus-fallback-ink+))
          ; swallow-ok: 公式阵列网格 ink 查询回落默认
          (t (or (ignore-errors (api:theme-face-ink :formula-grid :foreground nil))
                 +formula-array-grid-fallback-ink+)))))

(defun formula-array-cell-paths (array-path array)
  "ARRAY 每个格子的绝对路径：ARRAY-PATH + (行 格)。

  ARRAY-FORM 的参数表是 `(alignments . rows)`，所以行下标从 1 起、格下标从 0 起。"
  (loop for row in (rest (node-arguments array))
        for row-index from 1
        append (loop for cell in (node-arguments row)
                     for column from 0
                     collect (append array-path (list row-index column)))))

(defun formula-array-paths (node &optional (path nil))
  "NODE 里每一个 math-array 的路径（递归嵌套，含内层 array）。"
  (let ((result '()))
    (when (typep node 'math-array)
      (push path result))
    (loop for child in (node-arguments node)
          for index from 0
          when (and (typep child 'math-node) (not (eq child node)))
            do (setf result
                     (nconc result
                            (formula-array-paths child (append path (list index))))))
    result))

(defun formula-array-grid-paths (node &optional (path nil))
  "NODE 里每一个 array 的每一个格子的路径，递归嵌套（含内层 array）。

  用户 2026-12-04：TeXmacs 的编辑视图能清楚看见 array 的块，光标在不在里面都画，
  而且每一层 array 都画。“包住公式的框”（聚焦底色）是另一回事。格子的路径本身
  仍按层收（结构光标/选区要按格寻址）；画的是每层的框 + 行/列分隔线
  （DRAW-FORMULA-ARRAY-GRID）。"
  (let ((result '()))
    (dolist (array-path (formula-array-paths node path))
      (let ((array (formula-path-value node array-path)))
        (setf result (nconc result (formula-array-cell-paths array-path array)))))
    (sort (remove-duplicates result :test #'equal) #'formula-path-less-p)))

;;; ---------------------------------------------------------------------------
;;; Array grid overlay: the layout plans it, the editor only draws it
;;; ---------------------------------------------------------------------------

(defun formula-grid-boxes (box)
  "Every grid box inside BOX, outermost first, as (BOX LEFT BASELINE SOURCE).

LAYOUT-GRID records an array's inner boundaries in the box it returns (N-GRID);
the historical :PAD arrays also pad that box by half a colsep on every side, so
the overlay draws the frame and the inner lines the layout actually chose.  Deriving them from glyph ink
instead ran the line through the subscript of `G_12', through the big brace and
one pixel from the inner cases glyphs (user 2026-12-05, equation (6)).  LEFT and
BASELINE follow FORMULA-SOURCE-BOX-RECT's convention, relative to BOX; SOURCE is
the source path the typesetter stamped on the array, which is how the overlay
knows whether the structural caret sits in this array (FORMULA-GRID-ARRAY-DRAWN-P).

The frame can be the box itself because the box now bounds what it draws: the
layout widens its vlist's depth to cover every row (GRID-VERTICAL-EXTENT) and
MAKE-MATRIX centres the array on the axis with a shift instead of rewriting its
height/depth, so a frame on the box has equal air above and below and lands on
the same rectangle as the focused formula's backing."
  (let ((result '()))
    (labels ((advance (child parent)
               "How far CHILD advances its hlist, in TeX units."
               (case (tex:n-type child)
                 (:char (formula-box-width child))
                 (:glue (tex:glue-width-in-box (tex:n-glue child) parent))
                 (:rule (rule-width child parent))
                 (t (tex:n-width child))))
             (drop (child parent)
               "How far CHILD advances its vlist downward, in TeX units."
               (case (tex:n-type child)
                 (:kern (tex:n-width child))
                 (:glue (tex:glue-width-in-box (tex:n-glue child) parent))
                 (:rule (+ (rule-height child parent) (rule-depth child parent)))
                 (t (+ (tex:n-height child) (tex:n-depth child)))))
             (record (node x baseline)
               (when (tex:n-grid node)
                 (push (list node x baseline (tex:n-source node)) result)))
             (walk-hlist (node x baseline)
               (record node x baseline)
               (let ((offset 0))
                 (loop for child = (tex:n-list node) then (tex:n-link child)
                       while child
                       do (walk child (+ x offset) (- baseline (tex:n-shift child)))
                          (incf offset (advance child node)))))
             (walk-vlist (node x baseline)
               (record node x baseline)
               (let ((cursor (+ baseline (tex:n-height node))))
                 (loop for child = (tex:n-list node) then (tex:n-link child)
                       while child
                       do (walk child (+ x (tex:n-shift child))
                                (- cursor (tex:n-height child)))
                          (decf cursor (drop child node)))))
             (walk (node x baseline)
               (cond ((eq (tex:n-type node) :hlist) (walk-hlist node x baseline))
                     ((eq (tex:n-type node) :vlist) (walk-vlist node x baseline)))))
      (walk box 0 0))
    (nreverse result)))

(defun formula-source-prefix-p (prefix path)
  "True when PREFIX is PATH or one of its ancestors (both are source paths)."
  (and (listp path)
       (listp prefix)
       (<= (length prefix) (length path))
       (equal prefix (subseq path 0 (length prefix)))))

(defun formula-grid-array-drawn-p (source caret-path)
  "Does the array at SOURCE get grid lines while the caret is at CARET-PATH?

CARET-PATH is NIL when the structural caret is not in this formula, T when it
sits on the formula itself, and a source path when it is inside one of its
arguments.  Only the array the caret is in and the arrays enclosing it are
framed: with the caret in (6)'s outer array the cases stay unframed, and they get
a frame as soon as the caret moves inside them (user 2026-12-05)."
  (cond ((null caret-path) nil)
        ((eq caret-path t) (null source))
        (t (formula-source-prefix-p source caret-path))))

(defun formula-grid-regions (box caret-path)
  "(BOX LEFT BASELINE SOURCE) 里光标套着的那几层，由外向内。

   格线（DRAW-FORMULA-ARRAY-GRID）和底色（DRAW-FORMULA-FOCUS-BACKGROUND）都走这一个
   列表，所以「多一层框」和「那一层自己深一档」永远同时发生（用户 2026-12-05）。"
  (if (null caret-path)
      '()
      (remove-if-not (lambda (entry)
                       (formula-grid-array-drawn-p (fourth entry) caret-path))
                     (formula-grid-boxes box))))

(defun formula-wide-region-p (box entry)
  "这一层 array 的矩形就是整条公式的盒（公式自己就是个 array 时）。

   这种“层”不算子结构：它的矩形和公式的底完全重合，单独给它深一档只会让整条公式
   一起变深，用户看不到“进了子结构”（用户 2026-12-05）——而且会白占掉三档里的一档。"
  (destructuring-bind (node gx baseline source) entry
    (declare (ignore source))
    (multiple-value-bind (left top right bottom)
        (formula-source-box-rect box node gx baseline)
      (and (< (abs left) 2) (< (abs top) 2)
           (< (abs (- right (formula-box-width box))) 2)
           (< (abs (- bottom (+ (formula-box-height box) (formula-box-depth box)))) 2)))))

(defun formula-substructure-regions (box caret-path)
  "CARET-PATH 真正“进了”的那几层子结构，由外向内（整条公式大的那层不算）。"
  (remove-if (lambda (entry) (formula-wide-region-p box entry))
             (formula-grid-regions box caret-path)))

(defun formula-grid-level (box caret-path)
  "底色该用第几档：1 = 只有公式自己的蓝底，每进一层真子结构 +1（0 = 光标不在公式里）。"
  (if (null caret-path)
      0
      (1+ (length (formula-substructure-regions box caret-path)))))

(defun %draw-h-line (stream left y right ink)
  "1px 实心横线（整数像素：描边会被反锯齿摊成两行半透明灰）。"
  (let ((l (round left)) (r (max (round right) (1+ (round left)))) (y (round y)))
    (eikonal.clim:draw-rectangle* stream l y r (1+ y) :filled t :ink ink)))

(defun %draw-v-line (stream x top bottom ink)
  "1px 实心竖线。"
  (let ((x (round x)) (t0 (round top)) (b (max (round bottom) (1+ (round top)))))
    (eikonal.clim:draw-rectangle* stream x t0 (1+ x) b :filled t :ink ink)))

(defun draw-formula-array-grid (stream object box x formula-top scale &optional caret-path)
  "画当前该显示的 array 网格：光标所在的那层 + 包着它的那几层。

   几何全来自排版（FORMULA-GRID-BOXES）：列方向用格盒——LAYOUT-GRID 让每格各占
   半个列距、盒的左右也留同样的半列距，所以外框和内部列线离字的距离一样；竖向
   就是盒本身，盒的上下一律留半个列距（MAKE-MATRIX 的 pad），而且盒现在真的罩住
   自己的行，所以外框上下留白相等、也正落在公式蓝色底色的那个矩形上。

   CARET-PATH 决定显示几层（用户 2026-12-05：平时不显示；光标在外层 array 时内层
   不显示，进到内层才两层都显示）：NIL = 结构光标不在这个公式里，什么都不画；T =
   停在公式自己身上，只画最外层；源路径 = 光标停在那个参数里，画它所在的 array 和
   包着它的所有外层 array。光标所在的那一层用深一档的灰，外层用浅灰。
   1px 实心，画在字的下面，不参与导出。"
  (declare (ignore object))
  (when caret-path
    (let ((entries (formula-grid-boxes box)))
      (flet ((drawn-p (entry) (formula-grid-array-drawn-p (fourth entry) caret-path))
             (h-line (left right y ink)
               (%draw-h-line stream (+ x (* left scale))
                             (+ formula-top (* y scale))
                             (+ x (* right scale)) ink))
             (v-line (vx top bottom ink)
               (%draw-v-line stream (+ x (* vx scale))
                             (+ formula-top (* top scale))
                             (+ formula-top (* bottom scale)) ink)))
        ;; 光标所在的最内层：显示出来的那些里源路径最长的一个（一条都不显示时
        ;; 就什么都不画——比如公式里只有一个 array，而光标在 array 外面）。
        (let ((shown (remove-if-not #'drawn-p entries)))
          (when shown
            (let ((innermost (reduce (lambda (a b)
                                       (if (> (length (fourth a)) (length (fourth b)))
                                           a b))
                                     shown)))
              (dolist (entry shown)
                (destructuring-bind (node gx baseline source) entry
                  (declare (ignore source))
                  (multiple-value-bind (left top right bottom)
                      (formula-source-box-rect box node gx baseline)
                    (let ((grid (tex:n-grid node))
                          (ink (formula-array-grid-ink (eq entry innermost))))
                      (h-line left right top ink)
                      (h-line left right bottom ink)
                      (v-line left top bottom ink)
                      (v-line right top bottom ink)
                      (dolist (line (getf grid :column-lines))
                        (v-line (+ left line) top bottom ink))
                      (dolist (line (getf grid :row-lines))
                        (h-line left right (+ top line) ink)))))))))))))


(declaim (ftype (function (t) t) formula-selection-paths
                formula-character-range))

(defmethod api:inline-object-caret-p ((object formula) stream)
  "A focused formula draws its own thin caret; the surface's block would cover it.

TWO ways to find the state, because the caller is the painter: during drawing the
stream carries the view (`STREAM-DEFAULT-VIEW`), but the paint-time caller may
hand us the pane itself, whose default view is not the editing view.  Falling
back to `CURRENT-FORMULA-EDIT-STATE` keeps the check honest either way — and the
comparison is by object identity, so a preview or a second pane still gets its
block caret."
  ; swallow-ok: 公式内联对象 caret 状态探测回落
  (let ((state (or (ignore-errors (formula-edit-state-for-view stream))
                   ; swallow-ok: 公式内联对象 caret 状态探测回落
                   (ignore-errors (current-formula-edit-state)))))
    (formula-editor-visible-p state object)))

(defun draw-formula-selection (stream object box x formula-top scale state)
  "Paint STATE's character range or subexpression selection under the glyphs."
  (multiple-value-bind (char-start char-end)
      ; swallow-ok: 公式选区绘制范围探测回落
      (ignore-errors (formula-character-range state))
    (if (and char-start char-end)
        ;; A character range in one text leaf: slice the cell by width ratio
        ;; (proportional fonts are approximate here; the endpoints are exact).
        (let* ((path (formula-edit-state-path state))
               (value (formula-path-value (formula-node object) path))
               (text (nth-value 0 (formula-text-leaf-value value))))
          (when (and text (plusp (length text)))
            (multiple-value-bind (source-box bx by)
                ;; The character range is inside the glyph run, not the
                ;; reboxed cell (fraction part / display limit).
                (formula-ink-box object path)
              (when source-box
                (multiple-value-bind (source-left cell-top source-right cell-bottom)
                    (formula-source-box-rect box source-box bx by)
                  (let* ((pixel-left (+ x (* source-left scale)))
                         (leaf-width (* (- source-right source-left) scale))
                         (left (+ pixel-left
                                  (* leaf-width (/ char-start (length text)))))
                         (right (+ pixel-left
                                   (* leaf-width (/ char-end (length text)))))
                         (top (+ formula-top (* cell-top scale)))
                         (bottom (+ formula-top (* cell-bottom scale))))
                    (eikonal.clim:draw-rectangle*
                     stream left top right bottom
                     :filled t :ink (formula-selection-ink))))))))
        ;; Structural selection: one background per selected subexpression.
        ; swallow-ok: 公式选区绘制范围探测回落
        (dolist (selection-path (ignore-errors (formula-selection-paths state)))
          (multiple-value-bind (source-box bx by)
              (formula-cell-box object selection-path)
            (when source-box
              (multiple-value-bind (left top right bottom)
                  (formula-source-box-rect box source-box bx by)
                (eikonal.clim:draw-rectangle*
                 stream (+ x (* left scale))
                 (+ formula-top (* top scale))
                 (+ x (* right scale))
                 (+ formula-top (* bottom scale))
                 :filled t :ink (formula-selection-ink)))))))))

(defun draw-formula-focus-background (stream object x y &optional caret-path)
  "画聚焦公式的蓝底，以及光标进到的每一层子结构自己的、更深一档的蓝底。

   整条公式先铺一档蓝，然后按 FORMULA-GRID-REGIONS 由外向内，把光标所在那几层
   array 的矩形各加深一档（最多 +FORMULA-FOCUS-BACKGROUND-LEVELS+ 档）。矩形就是
   那一层 array 的盒，和它的格线外框是同一个矩形，所以底色和框不会错位。
   变深的只有子结构自己那块，公式其余部分保持第 1 档（用户 2026-12-05）。"
  (flet ((paint (left top right bottom ink)
           (eikonal.clim:draw-rectangle* stream left top right bottom
                                         :filled t :ink ink)))
    (let* ((box (formula-box object))
           (scale (formula-effective-scale object stream)))
      ;; 整条公式一档蓝
      (multiple-value-bind (width ascent-here descent)
          (formula-size object stream)
        (paint x (- y ascent-here) (+ x (max 1 width)) (+ y descent)
               (formula-focus-background-ink 1)))
      ;; 光标进到的每一层子结构：它自己的矩形再深一档
      (let ((formula-top (- y (* scale (formula-box-height box)))))
        (loop for (node gx baseline) in (formula-substructure-regions box caret-path)
              for level from 2
              do (multiple-value-bind (left top right bottom)
                     (formula-source-box-rect box node gx baseline)
                   (paint (+ x (* left scale))
                          (+ formula-top (* top scale))
                          (+ x (* right scale))
                          (+ formula-top (* bottom scale))
                          (formula-focus-background-ink level))))))))

(defun draw-formula-empty-background (stream object x y)
  "The stronger backing of an empty formula (the visible editing area)."
  (multiple-value-bind (width ascent-here descent)
      (formula-size object stream)
    (eikonal.clim:draw-rectangle*
     stream (- x 2) (- y ascent-here 2)
     (+ x (max 1 width) 2) (+ y descent 2)
     :filled t :ink (formula-selection-ink))))

(defun draw-formula-caret (stream object x y formula-top width ascent descent state)
  "Draw the 1px structural caret for STATE on OBJECT.

There is deliberately no frame around the whole formula: the blue box competed
with the glyphs and made inline formulas hard to read.  The caret is the only
focus indicator; selections still paint their own background."
  (multiple-value-bind (gap-path gap-side)
      (if (formula-edit-state-gap state)
          (formula-gap-anchor-cell object (formula-edit-state-gap state))
          (values nil nil))
    (let* ((path (if gap-side gap-path (formula-edit-state-path state)))
           (offset (if gap-side 0 (formula-edit-state-offset state)))
           (at-start (if gap-side
                         (eq gap-side :before)
                         (formula-edit-state-atom-caret-start-p state))))
      (multiple-value-bind (caret-x cell-top cell-bottom)
          (formula-caret-local-box object path offset stream at-start gap-side)
        (if caret-x
            (let* ((caret-left (+ x caret-x))
                   ;; The right edge is a valid insertion point, but a 1px bar
                   ;; starting exactly at the formula's right edge falls outside
                   ;; the object's box; keep it inside so the caret stays
                   ;; visible at the end of an atom/fence.
                   (caret-left (min (max caret-left x)
                                    (max x (+ x width -1))))
                   (top (+ formula-top (min cell-top cell-bottom)))
                   (bottom (+ formula-top (max cell-top cell-bottom))))
              (eikonal.clim:draw-rectangle* stream caret-left top
                                            (+ caret-left 1) bottom
                                            :filled t :ink (formula-editor-ink)))
            (multiple-value-bind (fx fy)
                (formula-caret-position object path)
              (declare (ignore fy))
              (let* ((fx (if (and gap-side (null path))
                             (if (eq gap-side :before) 0.0 1.0)
                             fx))
                     (caret-x (min (+ x (* width fx))
                                   (max x (+ x width -1))))
                     (top (- y ascent))
                     (bottom (+ y descent)))
                ;; A real cell source box is missing (the usual root focus);
                ;; use the full formula height and keep the 1px bar inside.
                (eikonal.clim:draw-rectangle* stream caret-x top
                                              (+ caret-x 1) bottom
                                              :filled t
                                              :ink (formula-editor-ink)))))))))

(defmethod api:draw-inline-object ((object formula) stream x y ascent)
  "Draw the formula with its left edge at X and its baseline at Y.  ASCENT is
the ascent we reported; the structural editor draws its caret from it."
  (declare (ignore ascent))
  (let* ((ink (formula-ink object))
         (scale (formula-effective-scale object stream))
         (box (formula-box object))
         (formula-top (- y (* scale (formula-box-height box))))
         ;; `FORMULA-EDIT-STATE-FOR-VIEW` 收的是**窗格或 view**，所以直接把 STREAM
         ;; 交给它；以前先绕一道 `STREAM-DEFAULT-VIEW`（窗格上没有），答案是 NIL，
         ;; 结构光标因此从来没画出来（用户 2026-11-22）。再退一步是当前
         ;; view 的状态（离屏画布/预览）。
         ; swallow-ok: 公式内联对象绘制状态探测回落
         (state (or (ignore-errors (formula-edit-state-for-view stream))
                    ; swallow-ok: 公式内联对象绘制状态探测回落
                    (ignore-errors (current-formula-edit-state))))
         ;; Resolve visibility once: this used to run three times per paint, and
         ;; each run resolves the state against the document.
         (visible (formula-editor-visible-p state object)))
    ;; 光标在哪决定两件事：底色分几档（越深越明显）和格线画几层——同一个数
    ;; FORMULA-GRID-LEVEL，所以两者永远同步。
    (let ((caret-path (or *formula-array-grid-caret-path-override*
                          (and visible (or (formula-edit-state-path state) t)))))
      (when visible
        (draw-formula-focus-background stream object x y caret-path)
        (when (empty-formula-root-p (formula-node object))
          (draw-formula-empty-background stream object x y)))
      ;; 格线跟着结构光标走：平时不画，光标所在的那层和包着它的外层才画。
      (draw-formula-array-grid stream object box x formula-top scale caret-path))
    (when visible
      (draw-formula-selection stream object box x formula-top scale state))
    ;; A stream-scale formula is typeset with CM-FONTS, whose digit family is
    ;; pre-scaled to *MATH-DIGIT-SCALE*; the plus/minus glyphs stay at the full
    ;; *MATH-X-HEIGHT-SCALE* design, so shrink them to the digit ratio.  An
    ;; explicit-SCALE formula keeps the unscaled digit fonts and is left alone.
    (let ((*operator-glyph-size-factor*
           (and (null (formula-scale object)) *math-operator-scale*)))
      (if ink
          (eikonal.clim:with-drawing-options (stream :ink ink)
            (draw-tex-box stream box x y scale))
          (draw-tex-box stream box x y scale)))
    (when visible
      (multiple-value-bind (width ascent-here descent)
          (formula-size object stream)
        (draw-formula-caret stream object x y formula-top
                            width ascent-here descent state)))))

;;; ---------------------------------------------------------------------------
;;; Source-to-box lookup for the structural editor
;;; ---------------------------------------------------------------------------

(defun formula-box-width (box)
  "Width of BOX in TeX units.  A :CHAR keeps its width in the font, not in the
node slot, so the traversal must ask the font."
  (case (tex:n-type box)
    (:char (tex:char-width-of (tex:n-font box) (tex:n-character box)))
    (t (tex:n-width box))))

(defun formula-box-height (box)
  "Height of BOX in TeX units, asking the font for a :CHAR."
  (case (tex:n-type box)
    (:char (tex:char-height-of (tex:n-font box) (tex:n-character box)))
    (t (tex:n-height box))))

(defun formula-box-depth (box)
  "Depth of BOX in TeX units, asking the font for a :CHAR."
  (case (tex:n-type box)
    (:char (tex:char-depth-of (tex:n-font box) (tex:n-character box)))
    (t (tex:n-depth box))))

(defun formula-source-box-exact (box source &optional (x 0) (baseline 0))
  "Find the box/char in BOX tagged with SOURCE; return (values node x baseline).
X and BASELINE are relative to BOX's left edge and reference point.

The walk follows the same geometry as DRAW-TEX-BOX: an hlist advances X and a
vlist advances downward from its top edge.  A child box's SHIFT is perpendicular
to its list -- vertical in an hlist, horizontal in a vlist -- which is why the
two branches subtract or add it in different places.

The **outermost** match wins: an argument's cell is its typeset box (a reboxed
fraction denominator spans the fraction width, a limit spans the operator
width), and callers compare cell edges (numerator/denominator left alignment,
caret at the cell's edge).  Nested boxes with the same source are the glyphs
inside that cell; they are not a second cell."
  (when (equal (tex:n-source box) source)
    (return-from formula-source-box-exact (values box x baseline)))
  (case (tex:n-type box)
    (:hlist
     (let ((offset 0))
       (loop for node = (tex:n-list box) then (tex:n-link node)
             while node
             do (when (equal (tex:n-source node) source)
                  (return-from formula-source-box-exact
                    (values node (+ x offset)
                            (if (member (tex:n-type node) '(:hlist :vlist))
                                (- baseline (tex:n-shift node))
                                baseline))))
                (case (tex:n-type node)
                  (:char (incf offset (formula-box-width node)))
                  (:wide-char (incf offset (tex:n-width node)))
                  (:glue (incf offset (tex:glue-width-in-box (tex:n-glue node) box)))
                  (:kern (incf offset (tex:n-width node)))
                  (:rule (incf offset (rule-width node box)))
                  ((:hlist :vlist)
                   (multiple-value-bind (found bx by)
                       (formula-source-box-exact node source
                                           (+ x offset)
                                           (- baseline (tex:n-shift node)))
                     (when found (return-from formula-source-box-exact
                                   (values found bx by))))
                   (incf offset (tex:n-width node)))
                  (:placeholder (incf offset (tex:n-width node)))))))
    (:vlist
     ;; The vlist's reference point is the LAST child's baseline; walk top-down
     ;; from the top edge, exactly like RENDER-VLIST.
     (let ((cursor (+ baseline (tex:n-height box))))
       (loop for node = (tex:n-list box) then (tex:n-link node)
             while node
             do (when (equal (tex:n-source node) source)
                  (return-from formula-source-box-exact
                    (values node
                            (+ x (tex:n-shift node))
                            (- cursor (tex:n-height node)))))
                (case (tex:n-type node)
                  (:glue (decf cursor (tex:glue-width-in-box (tex:n-glue node) box)))
                  (:kern (decf cursor (tex:n-width node)))
                  (:rule (decf cursor (+ (rule-height node box) (rule-depth node box))))
                  ((:hlist :vlist)
                   (multiple-value-bind (found bx by)
                       (formula-source-box-exact node source
                                           (+ x (tex:n-shift node))
                                           (- cursor (tex:n-height node)))
                     (when found (return-from formula-source-box-exact
                                   (values found bx by))))
                   (decf cursor (+ (tex:n-height node) (tex:n-depth node))))
                  (:placeholder
                   (decf cursor (+ (tex:n-height node) (tex:n-depth node))))))))
    (:char
     (when (equal (tex:n-source box) source)
       (values box x baseline)))))


(defun formula-synthesize-source-box (box source)
  "Union box for a composite SOURCE whose argument boxes have no single box.

A fence's content, a sequence's content or a WITH cell is a list of noads
inlined into the parent hlist; there is no argument container to tag.  Build a
synthetic hlist covering the boxes of SOURCE's descendants so caret, selection
and hit-test code can still treat it as one cell.  Return (values NODE X
BASELINE) in BOX coordinates, or NIL."
  (when (and (consp source) box)
    (let ((left nil) (top nil) (right nil) (bottom nil) (found nil)
          (root-height (formula-box-height box))
          (prefix-length (length source)))
      (dolist (path (formula-source-paths box))
        (when (and (consp path)
                   (> (length path) prefix-length)
                   (equal (subseq path 0 prefix-length) source))
          (multiple-value-bind (node x baseline)
              (formula-source-box-exact box path)
            (when node
              (multiple-value-bind (l cell-top r b)
                  (formula-source-box-rect box node x baseline)
                (setf left (if left (min left l) l)
                      top (if top (min top cell-top) cell-top)
                      right (if right (max right r) r)
                      bottom (if bottom (max bottom b) b)
                      found t))))))
      (when found
        (let ((node (tex:new-hlist)))
          (setf (tex:n-width node) (- right left)
                (tex:n-height node) (- bottom top)
                (tex:n-depth node) 0
                (tex:n-source node) source)
          (values node left (- root-height bottom)))))))

(defun formula-source-box-deepest (box source &optional (x 0) (baseline 0))
  "Deepest box/char in BOX tagged with SOURCE; (values node x baseline) or NIL.

A cell box may be wider than its text: a display big operator reboxes its
limit to the operator width, and an accent's nucleus box carries the accent
skew.  Cell code (selection, fraction alignment) wants that outer box, while
caret and character-offset code wants the text's own ink box.  This returns the
inner one; FORMULA-SOURCE-BOX keeps the outermost cell box."
  (let ((best nil) (best-depth -1))
    (labels ((walk (node nx nb depth)
               (when (and (equal (tex:n-source node) source)
                          (> depth best-depth))
                 (setf best (list node nx nb)
                       best-depth depth))
               (case (tex:n-type node)
                 (:hlist
                  (let ((offset 0))
                    (loop for child = (tex:n-list node) then (tex:n-link child)
                          while child
                          do (walk child
                                   (+ nx offset)
                                   (if (member (tex:n-type child) '(:hlist :vlist))
                                       (- nb (tex:n-shift child))
                                       nb)
                                   (1+ depth))
                             (case (tex:n-type child)
                               (:char (incf offset (formula-box-width child)))
                               (:wide-char (incf offset (tex:n-width child)))
                               (:glue (incf offset (tex:glue-width-in-box
                                                    (tex:n-glue child) node)))
                               (:kern (incf offset (tex:n-width child)))
                               (:rule (incf offset (rule-width child node)))
                               ((:hlist :vlist)
                                (incf offset (tex:n-width child)))
                               (:placeholder
                                (incf offset (tex:n-width child)))))))
                 (:vlist
                  (let ((cursor (+ nb (tex:n-height node))))
                    (loop for child = (tex:n-list node) then (tex:n-link child)
                          while child
                          do (walk child
                                   (+ nx (tex:n-shift child))
                                   (- cursor (tex:n-height child))
                                   (1+ depth))
                             (case (tex:n-type child)
                               (:glue
                                (decf cursor (tex:glue-width-in-box
                                              (tex:n-glue child) node)))
                               (:kern (decf cursor (tex:n-width child)))
                               (:rule
                                (decf cursor (+ (rule-height child node)
                                                (rule-depth child node))))
                               ((:hlist :vlist)
                                (decf cursor (+ (tex:n-height child)
                                                (tex:n-depth child))))
                               (:placeholder
                                (decf cursor (+ (tex:n-height child)
                                                (tex:n-depth child))))))))
                 (t nil))))
      (walk box x baseline 0)
      (when best (values-list best)))))

(defun formula-source-box (box source &optional (x 0) (baseline 0))
  "Find the box/char for SOURCE; exact box first, composite union otherwise.

Exact source paths are stamped by the typesetter (MATH-NOADS and the field
source in CLEAN-BOX).  A composite argument with no container box is synthesized
from its descendants, so callers do not need a second form traversal."
  (multiple-value-bind (node bx by)
      (formula-source-box-exact box source x baseline)
    (if node
        (values node bx by)
        (formula-synthesize-source-box box source))))

(defun formula-source-box-rect (box node x baseline)
  "Rectangle of a source NODE in BOX, in formula units, Y growing down.

X and BASELINE are what FORMULA-SOURCE-BOX returns: the node's left edge and
TeX baseline (y growing **up** from BOX's baseline).  The returned values are
\(LEFT TOP RIGHT BOTTOM) measured from BOX's top-left corner, so callers can
draw and hit-test without redoing the y-up/y-down conversion.  The earlier
caret/selection code added BASELINE instead of subtracting it, which mirrored a
fraction's numerator and denominator around the main baseline (user 2026-11-23:
the cursor appeared in the wrong cell and sometimes outside the formula)."
  (values x
          (- (formula-box-height box)
             (+ baseline (formula-box-height node)))
          (+ x (formula-box-width node))
          (- (formula-box-height box)
             (- baseline (formula-box-depth node)))))

(defun formula-caret-script-resolve (formula path)
  "When PATH is a sup/sub script cell, the path its caret is measured with.

The script cell's stop sits **after the exponent/subscript**, at that argument's
own height.  The sup/sub node's own source box is the base width on the baseline
(the script hangs outside it), so measuring the cell directly put the caret back
after the base and across both rows (user 2026-12-17: 上下标附近的光标).  The
caret therefore follows the script argument (content argument 1); nested scripts
resolve to their innermost argument."
  (let ((value (formula-path-value (formula-node formula) path)))
    (when (and (formula-tree-p value)
               (member (string-upcase (or (formula-form-head-name value) ""))
                       '("SUP" "^" "SUB" "_")
                       :test #'string=))
      (let ((indices (formula-content-argument-indices value)))
        (when (second indices)
          (let ((child (append path (list (second indices)))))
            (or (formula-caret-script-resolve formula child) child)))))))

(defun formula-caret-local-box (formula path offset &optional stream at-start-p
                                gap-side)
  "Caret for PATH/OFFSET in FORMULA, as (values X TOP BOTTOM) local pixels.

X is measured from the formula's left edge; TOP and BOTTOM grow downward from
its top edge.  NIL when the path has no tagged source box (the drawing code
then falls back to `FORMULA-CARET-POSITION`).

STREAM is needed when the formula has no fixed SCALE (the normal document
case): the formula follows the text size of the stream, so the caret must use
the same `FORMULA-EFFECTIVE-SCALE` as drawing.  Using the default scale here
made the caret drift from the glyphs in every nil-scale formula.

The horizontal position is the right edge of a structure or atom (that is where
the next character goes) and the left edge of an `(EMPTY)` slot.  The old code
added the *whole formula's* width for a structure cell, which put the caret past
the formula's right edge where the pane clipped it (user 2026-11-23: “有时候都
看不到光标”)."
  (let* ((requested-path path)
         (path (if (eq gap-side :before)
                   path
                   (or (formula-caret-script-resolve formula path) path)))
         (script-resolved-p (not (equal requested-path path)))
         (box (formula-box formula))
         (scale (formula-effective-scale formula stream))
         (value (formula-path-value (formula-node formula) path)))
    (multiple-value-bind (text kind) (formula-text-leaf-value value)
      (multiple-value-bind (source-box sx sy)
          ;; The caret lives in the leaf's ink: a display big operator reboxes
          ;; its limit to the operator width and an accent nucleus carries skew.
          (formula-ink-box formula path)
        (when source-box
          (let* ((offset
                   ;; A script cell's stop is *after* the exponent/subscript.
                   ;; When that argument is a literal TEXT/UPRIGHT leaf, offset
                   ;; 0 is the leaf's left edge, so resolving the path alone
                   ;; still put the composite stop back at the script's start
                   ;; (ME3 group A: Right from S's end jumped back).  Use the
                   ;; resolved argument's end, matching the last-leaf stop.
                   (cond
                     (script-resolved-p
                      (if text (length text) 0))
                     ((and text (plusp (length text)))
                      (min (max 0 offset) (length text)))
                     (t 0)))
                 (at-start-p (and at-start-p (not script-resolved-p)))
                 (cell-x (if gap-side
                             (+ sx (if (eq gap-side :before)
                                       0
                                       (formula-box-width source-box)))
                             (+ sx (formula-caret-cell-x
                                    value text offset
                                    (formula-box-width source-box)
                                    (or kind :text)
                                    at-start-p)))))
          (multiple-value-bind (left top right bottom)
              (formula-source-box-rect box source-box sx sy)
            (declare (ignore left right))
            (let* (;; The baseline is the focused cell's own; only the vertical
                   ;; extent is normalised, and `em` follows the script level.
                   (pixel-top (* scale top))
                   (baseline (+ pixel-top
                                (* scale (formula-box-height source-box))))
                   (em (formula-caret-em formula path source-box))
                   (line-ascent (round (* em +formula-caret-line-ascent-em+)))
                   (line-descent (round (* em
                                           +formula-caret-line-descent-em+))))
              (declare (ignore bottom))
              (values (* scale cell-x)
                      (- baseline (* scale line-ascent))
                      (+ baseline (* scale line-descent)))))))))))

(defun formula-source-paths (box)
  "Every expression path tagged in BOX, as a list; the root is not tagged."
  (let ((paths '()))
    (labels ((walk (node)
               (when (consp (tex:n-source node))
                 (pushnew (tex:n-source node) paths :test #'equal))
               (when (member (tex:n-type node) '(:hlist :vlist))
                 (loop for child = (tex:n-list node) then (tex:n-link child)
                       while child do (walk child)))))
      (walk box))
    paths))

(defun formula-cell-operator-p (value)
  "True for BIG / named-operator / limits-operator nodes (MC2 P2)."
  (eq (formula-node-editing-role value) :operator-head))

(defun formula-cell-big-sequence-p (value)
  "True for a sequence whose first child is a BIG operator (folded paths)."
  (and (typep value 'math-sequence)
       (let ((children (node-arguments value)))
         (and children (typep (first children) 'math-big)))))

(defun formula-cell-value-p (value)
  "True when VALUE is an addressable cell.

A cell is a text/character leaf, a visible empty slot, a literal delimiter, or a
form with typed content (a composite cell: a sequence, a fence/with content, a
fraction part, a script node...).  A form with no content and no glyph of its
own (MID, SPACING, REF) is metadata, not a cell."
  (or (not (formula-tree-p value))
      (node-leaf-p value)
      (formula-empty-value-p value)
      (formula-literal-delimiter-value-p value)
      (plusp (length (formula-content-argument-indices value)))))

(defun formula-cell-paths (formula)
  "FORMULA 的 cell path，按文档顺序。

文本叶、字符算符、空槽和所有有内容的形式都算 cell；复合格（fence/with content、
fraction 分子、script 节点）也是一格。metadata（fence kind、accent name、
operator name、ref label…）与缺失的可选参数不是 cell；根 NIL 不在这里，整条
公式的盒由行内对象负责。"
  (or (formula-cell-paths-cache formula)
      (let ((result '()))
        (labels ((walk (value path)
                   (when (formula-tree-p value)
                     ;; MC2 P2: the operator atom is the head cell (PATH 0) of
                     ;; the operator node or of a BIG-first sequence.
                     (when (or (formula-cell-operator-p value)
                               (formula-cell-big-sequence-p value))
                       (push (append path '(0)) result))
                     (dolist (index (formula-content-argument-indices value))
                       (let* ((child (formula-child value index))
                              (child-path (append path (list index))))
                         (when child
                           (cond
                             ;; The operator's own node path is not a cell; its
                             ;; head is, and WALK adds it.
                             ((or (formula-cell-operator-p child)
                                  (formula-cell-big-sequence-p child))
                              (walk child child-path))
                             ((formula-cell-value-p child)
                              (push child-path result)
                              (walk child child-path))
                             (t (walk child child-path)))))))))
          (walk (formula-node formula) nil))
        (setf (formula-cell-paths-cache formula) (nreverse result)))))

(defun formula-cell-index (formula)
  "Hash cell path -> (node . x) for FORMULA's current box, built once per box.

One table for every addressable cell: the typesetter's real source-tagged boxes
and composite cells whose argument box was inlined (fence/with content, a
sequence).  The composite entry is a synthetic union node from
FORMULA-SYNTHESIZE-SOURCE-BOX, so \"has a cell path\" and \"has a box\" are the
same set.  RETYPESET-FORMULA clears the cache."
  (or (formula-cell-index-cache formula)
      (let ((box (formula-box formula))
            (table (make-hash-table :test #'equal)))
        (dolist (path (formula-cell-paths formula))
          (multiple-value-bind (node x)
              (formula-source-box box path)
            (when node
              (setf (gethash path table) (cons node x)))))
        (setf (formula-cell-index-cache formula) table))))

(defun formula-source-index (formula)
  "Compatibility wrapper: the source index is now FORMULA-CELL-INDEX."
  (formula-cell-index formula))

(defun formula-cell-box (formula path)
  "PATH 的外层 cell 盒，返回 (values NODE X BASELINE)。

真实排版盒优先；fence/with content 这类没有容器盒的复合格用统一 cell 索引里的
合成并集盒。cell 盒用于选区、分数对齐、display limit 的 rebox 宽度；字符
offset/caret 要的是 FORMULA-INK-BOX。"
  (formula-source-box (formula-box formula) path))

(defun formula-ink-box (formula path)
  "PATH 的 ink 盒（字形自己的盒），返回 (values NODE X BASELINE)。

文本叶用最深的 source 盒：accent 的 nucleus cell 会带上 accent skew、display
limit 会被 rebox 到算符宽，拿它做 caret/字符 offset/命中会把点算到相邻格。
非文本 cell（空槽、字符算符、复合格）没有更深的字形，返回 cell 盒。"
  (let ((box (formula-box formula)))
    (multiple-value-bind (text kind)
        ; swallow-ok: 公式 ink 盒探测回落
        (ignore-errors
          (formula-text-leaf-value
           (formula-path-value (formula-node formula) path)))
      (declare (ignore kind))
      (if text
          (if (null path)
              ;; 根路径 NIL 不携带 TAG-NOADS source（NIL 也表示“无 source”），
              ;; 最深匹配会落到无 source 的字符，把整条根文本的 offset 算成
              ;; 末尾。根 cell 的盒就是整个公式盒。
              (formula-source-box box path)
              (multiple-value-bind (node x baseline)
                  (formula-source-box-deepest box path)
                (if node
                    (values node x baseline)
                    ;; A text node's own path may be a wrapper (TEXT inside a
                    ;; STYLE field): the glyph box is tagged at the leaf (PATH 0),
                    ;; so fall back to the union cell box.
                    (formula-source-box box path))))
          (formula-source-box box path)))))

(defun formula-path-at-position (formula x y &optional stream)
  "The deepest expression path under the pixel (X, Y) in FORMULA, or NIL.

X is pixels from the formula's left edge and Y pixels down from its top, which
is what a presentation's bounding rectangle and a pointer position give.  The
position is matched against every source-tagged box; the longest matching path
wins, so clicking the `b' of `(frac (+ a b) c)' focuses `(0 1)', not `(0)'.
A point inside the formula that no tagged box covers is the root (NIL).

Text leaves are hit-tested with their ink box (FORMULA-INK-BOX); composite cells
with their cell box.  Candidates come from FORMULA-CELL-PATHS, not from every
source-tagged box, so a synthetic style path can never be returned."
  (let* ((box (formula-box formula))
         (scale (formula-effective-scale formula stream))
         (node (formula-node formula))
         (cells (formula-cell-paths formula))
         (best nil)
         (best-depth -1)
         (best-area nil))
    (flet ((contains-p (hit-node bx by)
             (multiple-value-bind (left top right bottom)
                 (formula-source-box-rect box hit-node bx by)
               (and (<= (* scale left) x) (< x (* scale right))
                    (<= (* scale top) y) (< y (* scale bottom))
                    (values (- right left) (- bottom top)))))
           (better-p (path depth area)
             (or (> depth best-depth)
                 (and (= depth best-depth)
                      (or (null best-area) (< area best-area))))))
      ;; Pass 1: glyph ink.  A text leaf's own ink decides when the pointer is
      ;; on a glyph; a stretched parent cell must not capture a neighbour.
      (dolist (path cells)
        (multiple-value-bind (text kind)
            ; swallow-ok: 公式位置路径探测回落
            (ignore-errors
              (formula-text-leaf-value (formula-path-value node path)))
          (declare (ignore kind))
          (when text
            (multiple-value-bind (hit-node bx by)
                (formula-source-box-deepest box path)
              (when hit-node
                (multiple-value-bind (width height) (contains-p hit-node bx by)
                  (when (and width
                             (formula-path-valid-p node path)
                             (or (> (length path) best-depth)
                                 (and (= (length path) best-depth)
                                      (or (null best-area)
                                          (< (* width height) best-area)))))
                    (setf best path
                          best-depth (length path)
                          best-area (* width height)))))))))
      ;; Pass 2: cell boxes.  A click on the padding of a reboxed limit/script
      ;; still belongs to that cell; the smallest containing cell wins ties.
      (when (null best)
        (dolist (path cells)
          (multiple-value-bind (hit-node bx by)
              (formula-cell-box formula path)
            (when hit-node
              (multiple-value-bind (width height) (contains-p hit-node bx by)
                (when (and width
                           (formula-path-valid-p node path)
                           (or (> (length path) best-depth)
                               (and (= (length path) best-depth)
                                    (or (null best-area)
                                        (< (* width height) best-area)))))
                  (setf best path
                        best-depth (length path)
                        best-area (* width height))))))))
      best)))
