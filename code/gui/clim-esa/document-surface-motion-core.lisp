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
  "Move to the previous/next **content line**, preserving the goal column.

CM3 T3: the content-line index is the only vertical geometry.  Mixed text/blocks/
tables/code cards are all lines in document order, so there is no separate
block-row or table-row walk any more.  Returns (values index offset side
position x); NIL when there is no line in that direction.

**落点必须真的换一个位置**（用户 2026-12-11：「按上先到 EDITOR，然后到 EIKONAL 的 I 或
者 E，就卡住了」）：块的每一行都从**同一个缝隙**起算（代码卡片、多行块的行首
`LINE-BOX-START-POSITION` 都是块的起点），在那种行上按列找落点会一直算回**当前这个缝隙**
—— 位置不变、亲和也不变，屏幕上那根光标一动不动，再按也一样。这里遇到「位置和亲和都没
变」就继续往同方向走一行，直到真的动了或不走了（文档头/尾给 NIL）。位置相同但亲和变了
不算卡住：那是软换行边界两侧的可见切换（光标从下一行行首跳到上一行行尾）。

**同一次走查里回到已经到过的落点也算卡住**（用户 2026-12-11：「光标到了截图表格『截图』
两个字那里，按上下键进入了循环」）。表格单元格里相邻的内容行常常共享同一组落点，于是
A→B→A 来回跳：位置一直在变，屏幕上却不动。活窗口实测（对话区，光标 1206:0）：
DOWN 1210→1214→1217→1217→1217→1217→1217→1217、UP 1202→1202→1201→1201→1198→1198→1198。
按「本次已到过的 (位置 . 亲和)」判重后继续朝同方向走，走不到就返回 NIL。
"
  (let* ((layout (document-surface-layout pane))
         (caret (eikonal.editor.surface:document-surface-caret pane))
         (lines (and layout (eikonal.typesetting:layout-content-lines layout))))
    (when (and layout caret lines (plusp (length lines)))
      (let* ((line (eikonal.typesetting:layout-line-index layout caret affinity))
             (here (and line (cl:position line lines :test #'eq)))
             (step (if (eq direction :up) -1 1))
             (x (or goal-x
                    (nth-value 0 (eikonal.typesetting:layout-stop-geometry
                                  layout caret))))
             (seen '()))
        (when here
          (loop for next = (+ here step) then (+ next step)
                while (and (<= 0 next) (< next (length lines)))
                do (let* ((target (aref lines next))
                          (hit (eikonal.typesetting:layout-gap-at-pixel
                                layout x
                                (+ (eikonal.typesetting:content-line-y target) 1.0)))
                          (hit-position (if (consp hit) (second hit) hit)))
                     (when hit-position
                       (let ((side (and (eikonal.document:position=
                                         hit-position
                                         (eikonal.typesetting:line-box-start-position
                                          (eikonal.typesetting:content-line-line target)))
                                        (nth-value 4
                                                   (eikonal.typesetting:layout-stop-geometry
                                                    layout hit-position))
                                        :next)))
                         (if (or (and (eikonal.document:position= hit-position caret)
                                      (eql side (and (eq affinity :next) :next)))
                                 (some (lambda (pair)
                                         (and (eikonal.document:position= (car pair)
                                                                          hit-position)
                                              (eql (cdr pair) side)))
                                       seen))
                             (push (cons hit-position side) seen)
                             (return (values
                                      (eikonal.document:document-position-index hit-position)
                                      (eikonal.document:document-position-offset hit-position)
                                      side hit-position x)))))))
                finally (return nil))))))
