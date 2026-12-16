;;; 行内对象的按键协议：插入字符、退格/删除、Enter，以及方向键进出。
;;;
;;; 单独成文件是为了不把 INLINE-OBJECT.LISP 推过它的 file-size 预算；度量/绘制
;;; 与按键协议本来是两件事。解析对象按 document position，跟 :buffer / :tree
;;; 两种后端无关（见 INLINE-OBJECT-AT-POSITION）。

(cl:in-package #:eikonal.editor.base)

(defgeneric inline-object-move (object direction)
  (:documentation
   "Let OBJECT consume a caret move at its item.

DIRECTION is :LEFT, :RIGHT, :UP or :DOWN.  Returning true means OBJECT moved its
own focus (a focused formula moving between subexpressions) and the document
caret must stay on the item; NIL lets the ordinary caret motion run.  The
default does not consume the key.")
  (:method ((object t) direction)
    (declare (ignore object direction))
    nil))

(defgeneric inline-object-extend-selection (object direction)
  (:documentation
   "Let OBJECT consume a Shift+arrow selection extension at its item.

DIRECTION is :LEFT, :RIGHT, :UP or :DOWN.  A focused formula marks the current
cell as the anchor on the first Shift+arrow and then moves its own focus, so the
anchor..focus range becomes the structural selection.  Returning true means the
object handled the key; NIL lets the ordinary document selection run.")
  (:method ((object t) direction)
    (declare (ignore object direction))
    nil))

(defgeneric inline-object-line-edge (object edge)
  (:documentation
   "Let OBJECT consume a C-a / C-e (or Home / End) at its item.

EDGE is :START or :END.  Returning true means OBJECT moved its own focus (a
formula jumping to the first/last content cell) and the document line-edge
motion must not run.  NIL lets the ordinary line-edge command run.  The default
does not consume the key.")
  (:method ((object t) edge)
    (declare (ignore object edge))
    nil))

(defgeneric inline-object-enter (object direction)
  (:documentation
   "Let OBJECT take a caret that just landed on it; NIL leaves the item alone.

DIRECTION is the arrow that moved the caret onto the item (:LEFT / :RIGHT /
:UP / :DOWN).  A formula focuses the cell at the edge the caret came from, so
typing continues in math instead of the caret walking through the object.
Links, images and embedded documents stay one item: the default does nothing.")
  (:method ((object t) direction)
    (declare (ignore object direction))
    nil))

(defgeneric inline-object-text-like-p (object)
  (:documentation
   "Is OBJECT's displayed text part of ordinary character-by-character caret motion?

Returning true means the surface enters OBJECT as soon as left/right motion
lands on it, and that leaving OBJECT at an edge continues with the ordinary
document motion, with no extra stop on the object's boundary.  OBJECT still owns
the character positions (its INTERNAL coordinate) and reports them to the
minibuffer.  The default is NIL: formulas and images stay one item with their
own boundary stops.")
  (:method ((object t))
    (declare (ignore object))
    nil))

(defgeneric inline-object-caret-p (object pane)
  (:documentation
   "Does OBJECT draw its own caret in PANE?

Returning true makes DOCUMENT-SURFACE-CARET-DECORATION skip the surface's solid block:
a focused formula draws its own narrow structural caret, so the block would sit
on top of it (user 2026-11-22).  Images, links and non-editing formulas keep the
default NIL and get the ordinary block.")
  (:method ((object t) pane)
    (declare (ignore object pane))
    nil))

(defgeneric inline-object-newline (object)
  (:documentation
   "Let OBJECT handle Enter typed at its item, before the document breaks the line.

Returning true means the object handled the key (a focused formula finishes
editing and moves the document caret past itself, so the break lands *after* the
formula); NIL leaves COM-DOCUMENT-EDITOR-NEWLINE inserting the break at the
caret.  Without this, Enter on a focused formula inserted a line-break **before**
the object and left the formula on the next line (user 2026-11-22).")
  (:method ((object t))
    (declare (ignore object))
    nil))

(defgeneric inline-object-kill (object)
  (:documentation
   "Let OBJECT consume C-k at its item before the document kills a visual line.

Returning true means the object handled the key.  The default does not consume
it.  A focused formula clears its current cell content but keeps the slot and
the structural focus (C-c C-k remains the command that deletes the cell itself);
without this hook C-k fell through to the document kill, which cannot form a
range for an inline-object node and either did nothing or, inside a block, could
look like a document edit while the formula focus stayed active (CM2.2).")
  (:method ((object t))
    (declare (ignore object))
    nil))

(defgeneric inline-object-paragraph (object direction)
  (:documentation
   "Let OBJECT answer a paragraph motion (C-UP / C-DOWN) at its item.

DIRECTION is :FORWARD or :BACKWARD.  Returning true means the object handled
the motion.  NIL lets the ordinary document paragraph motion run; an object that
leaves its own focus first may still return NIL so the document caret moves on
without a stale structural focus (a focused formula does exactly that, CM2.2).")
  (:method ((object t) direction)
    (declare (ignore object direction))
    nil))

;;; 行内对象协议：插入、退格/删除、换行都先问对象；定位见 INLINE-OBJECT-AT-POSITION。

(defgeneric inline-object-insert-character (object character)
  (:documentation
   "Let OBJECT consume CHARACTER typed at its item, before the buffer inserts it.

The editor's character commands call this for the object at point; returning true
means the object handled the key (a focused formula replacing/typing into the
selected cell), NIL means the ordinary buffer insert runs.  The default does not
consume anything.")
  (:method ((object t) character)
    (declare (ignore object character))
    nil))

(defgeneric inline-object-delete (object direction)
  (:documentation
   "Let OBJECT consume a plain item delete at its item.

DIRECTION is :BACKWARD for Backspace, :FORWARD for Delete, and :BACKWARD-ENTER
when the document caret is just to the right of an unfocused item (Backspace
should enter that item and delete one cell instead of deleting the whole node).
Returning true means the object handled the key (a focused formula deleting its
selected cell), NIL leaves the ordinary buffer delete.  The object should
consume the key even when it decides to do nothing, so Backspace on a formula's
root does not delete the formula item itself.")
  (:method ((object t) direction)
    (declare (ignore object direction))
    nil))

;;; 行内对象协议：插入、退格/删除、换行都先问对象；定位见 INLINE-OBJECT-AT-POSITION。

(defun inline-object-at-position (document position)
  "POSITION 处若是行内对象，返回 (values OBJECT NODE)；否则 NIL。

文档面（tree 与 buffer 两种 session）共用这一个解析：节点的 :INLINE-OBJECT 种类与
后端无关，光标是 document position（块内光标也带路径）。
"
  (let* ((path (doc:document-position-path position))
         (index (doc:document-position-index position))
         (count (doc:document-node-count document))
         ;; 块内位置带多级路径（例如标题 `2.1 G` 的公式是块的孩子，路径 #(block 0)）：
         ;; 先按路径取节点，不能只看顶层 INDEX（那是块节点，不是行内对象）。
         (node (if (and path (plusp (length path)))
                   (doc:document-node-at-path document path)
                   (and (< -1 index count)
                        (doc:document-node-at document index)))))
    (when (and node (eq (doc:node-kind node) :inline-object))
      (values (doc:node-object node) node))))
