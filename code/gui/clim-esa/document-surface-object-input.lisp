;;; 行内对象的编辑键入口：插入字符、退格/删除、Enter。
;;;
;;; 三个动作都先问光标处的对象；对象吃掉就按它的来，没吃才走文本编辑。
;;; 文档面与缓冲区两条前端共用同一句规则（见 DOCUMENTATION/EXTENSION-PROTOCOL.MD）。
(cl:in-package #:eikonal.editor.base)

(defun document-surface-try-inline-object-insert (pane character)
  "光标处的行内对象先吃掉 CHARACTER；吃掉就重画并返回 T。

对象改了内容也就改了尺寸（公式变宽），所以先丢布局缓存再重画。插入、退格、删除、
换行四个动作走同一组 `DOCUMENT-SURFACE-TRY-INLINE-OBJECT-*`：漏一个就是「第二个字符
变成正文」那一类 bug（用户 2026-11-22）。"
  (multiple-value-bind (object node) (document-surface-inline-object-at-caret pane)
    (when (and object node
               (document-surface-object-editable-p pane node)
               (inline-object-insert-character object character))
      (document-surface-invalidate-layout pane :keep-metrics t)
      (document-surface-refresh pane)
      t)))

(defun document-surface-try-inline-object-delete (pane direction)
  "光标处的行内对象先吃掉退格/删除（DIRECTION 为 :BACKWARD / :FORWARD）。"
  (multiple-value-bind (object node) (document-surface-inline-object-at-caret pane)
    (when (and object node
               (document-surface-object-editable-p pane node)
               (inline-object-delete object direction))
      (document-surface-invalidate-layout pane :keep-metrics t)
      (document-surface-refresh pane)
      t)))

(defun document-surface-try-inline-object-newline (pane)
  "光标处的行内对象先处理 Enter；吃掉时由对象收尾并把文档光标交到自己后面。
默认可编辑对象什么都不做，换行仍在光标处插入（用户 2026-11-22）。"
  (multiple-value-bind (object node) (document-surface-inline-object-at-caret pane)
    (when (and object node
               (document-surface-object-editable-p pane node)
               (inline-object-newline object))
      t)))

