;;; 行内对象的方向键协议。
;;;
;;; 单独成文件是为了不把 INLINE-OBJECT.LISP 推过它的 file-size 预算；度量/绘制
;;; 与按键协议本来是两件事。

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
