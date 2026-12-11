;;; 光标移动：左/右/上/下、显示行、方向键目标。
(cl:in-package #:eikonal.editor.surface)

;;; ---------------------------------------------------------------------------
;;; 光标移动
;;; ---------------------------------------------------------------------------

(defun %document-surface-move-up (document index offset)
  "光标上移一个节点（聊天里就是上一条消息）；已经在开头就停住。"
  (declare (ignore document offset))
  (if (plusp index)
      (values (1- index) 0)
      (values index 0)))

(defun %document-surface-move-down (document index offset)
  "光标下移一个节点；已经在末尾就停住。"
  (let ((count (doc:document-node-count document)))
    (if (< (1+ index) count)
        (values (1+ index) 0)
        (values index offset))))

(defun %document-surface-move-left (document position)
  "左移一个缝隙（CM3 T3：DOCUMENT-GAP-PREV）。

块内/对象/换行/容器尾隙都由缝隙代数处理，不再有扁平/路径两套移动。
"
  (doc:document-gap-prev document position))

(defun %document-surface-move-right (document position)
  "右移一个缝隙（CM3 T3：DOCUMENT-GAP-NEXT）。"
  (doc:document-gap-next document position))

(defun %document-surface-move-display-row (pane direction affinity &key goal-x)
  "纵向上/下走一个细胞；目标由 `CARET-CELL-VERTICAL` 这个总函数给出。

2026-12-11 S3：这里不再自己搜索。搜索版的「候选行 y + 像素命中 + 一堆跳过规则」
需要每个调用点自己保证「判断的位置 = 写入的位置」；现在细胞函数一次算清：
落点必须在方向上、细胞 y 必须真的变、块路径先折叠。到头给 NIL（调用方不动）。
返回 (values index offset side position x)，X 是旧的 goal 列（供连续移动保持列）。
"
  (let* ((layout (document-surface-layout pane))
         (caret (eikonal.editor.surface:document-surface-caret pane)))
    (when (and layout caret)
      (let* ((cell (eikonal.typesetting:caret-cell layout caret affinity))
             (target (eikonal.typesetting:caret-cell-vertical
                      layout cell direction :goal-x goal-x)))
        (when target
          (let ((position (eikonal.typesetting:caret-cell-position target)))
            (values (eikonal.document:document-position-index position)
                    (eikonal.document:document-position-offset position)
                    (eikonal.typesetting:caret-cell-side target)
                    position
                    (or goal-x
                        (nth-value 0
                                   (eikonal.typesetting:caret-cell-geometry
                                    layout cell))))))))))
