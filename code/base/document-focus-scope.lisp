;;; document-focus-scope.lisp --- FM2 S4b/S4c CE1：位置派生 scope 的入口。
;;;
;;; `DOCUMENT-NAVIGABLE-AT` 是「这个位置属于哪个 navigable」的唯一答案：
;;; provider 由拥有内容类型的包注册（表格在 eikonal.base 的
;;; document-focus-table，公式在 eikonal.math），eikonal.focus 只按优先级问。
;;; 没有 provider 认领时就是 document 本身。
;;;
;;; 为什么不用 manager 的 navigable 栈（FM2 D1）：位置已经是唯一真相，scope 可以
;;; 从位置现算；栈会多一份状态，history/恢复时还要同步两份。
(cl:in-package #:eikonal.base)

(defun document-navigable-at (document position &key view-state)
  "POSITION 所在的最内层 navigable（document / table / formula）。"
  (eikonal.focus:navigable-at document position :view-state view-state))
