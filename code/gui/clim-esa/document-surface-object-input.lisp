;;; 行内对象的编辑键入口：插入字符、退格/删除、Enter。
;;;
;;; 三个动作都先问光标处的对象；对象吃掉就按它的来，没吃才走文本编辑。
;;; 文档面与缓冲区两条前端共用同一句规则（见 DOCUMENTATION/EXTENSION-PROTOCOL.MD）。
(cl:in-package #:eikonal.editor.surface)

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
      ;; RD1.0：公式连打和正文一样合并到队列空后的最后一帧。
      (document-surface-request-refresh pane)
      t)))

(defun document-surface-try-inline-object-delete (pane direction)
  "光标处的行内对象先吃掉退格/删除（DIRECTION 为 :BACKWARD / :FORWARD）。

Backspace 还要看光标**前面**紧挨着的对象：公式右侧的光标通常落在下一个节点
的 0 列，`INLINE-OBJECT-AT-CARET` 找不到它；不补这一眼，普通退格就会删掉整个
公式（用户 2026-11-24）。"
  (let ((object nil)
        (node nil)
        (before-p nil))
    (multiple-value-setq (object node)
      (document-surface-inline-object-at-caret pane))
    (when (and (null object) (eq direction :backward))
      (multiple-value-setq (object node)
        (document-surface-inline-object-before-caret pane))
      (setf before-p t))
    (when (and object node
               (document-surface-object-editable-p pane node)
               (inline-object-delete object
                                     (if before-p :backward-enter direction)))
      (document-surface-invalidate-layout pane :keep-metrics t)
      (document-surface-request-refresh pane)
      t)))

(defun document-surface-try-inline-object-newline (pane)
  "光标处的行内对象先处理 Enter；吃掉时由对象收尾并把文档光标交到自己后面。
默认可编辑对象什么都不做，换行仍在光标处插入（用户 2026-11-22）。"
  (multiple-value-bind (object node) (document-surface-inline-object-at-caret pane)
    (when (and object node
               (document-surface-object-editable-p pane node)
               (inline-object-newline object))
      t)))

