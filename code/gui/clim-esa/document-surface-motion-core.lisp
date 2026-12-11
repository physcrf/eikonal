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

(defparameter +display-row-cell-tolerance+ 0.5
  "上/下移动判「还在同一屏幕格」的像素容差。")

(defun %document-surface-same-display-cell-p (x1 y1 x2 y2)
  "两个版面几何点（列 X、行 Y）是否同一屏幕格。

判据是**屏幕几何**，不是文档位置/索引/亲和：表格单元格里同一索引可以有多个 offset 落
点（`1217:0` 与 `1217:1` 文档位置不同、屏幕上是同一格），按位置判重会放过这种「原地转
圈」。
"
  (and (numberp x1) (numberp y1) (numberp x2) (numberp y2)
       (<= (abs (- x1 x2)) +display-row-cell-tolerance+)
       (<= (abs (- y1 y2)) +display-row-cell-tolerance+)))

(defun %document-surface-move-display-row (pane direction affinity &key goal-x)
  "Move to the previous/next **content line**, preserving the goal column.

CM3 T3: the content-line index is the only vertical geometry.  Mixed text/blocks/
tables/code cards are all lines in document order, so there is no separate
block-row or table-row walk any more.  Returns (values index offset side
position x); NIL when there is no line in that direction.

**纵向移动只走「严格更靠上/更靠下」的行**（用户 2026-12-11：表格里「截图」两个字处按上/
下进出循环 A→B→A，光标块来回跳）。表格一行的多个单元格 y 相同，单元格折行时同一行的后
面几行在文档顺序里还会排在**上一行**之后：「文档顺序的下一行」因此可能是同一行的另一格
甚至上面一行，落点回到同一个屏幕格。所以候选行必须与当前行 y 不同、且方向一致。

**落点必须真的换一格**（用户 2026-12-11：「按上先到 EDITOR，然后到 EIKONAL 的 I 或
者 E，就卡住了」）：块的每一行都从**同一个缝隙**起算（代码卡片、多行块的行首
`LINE-BOX-START-POSITION` 都是块的起点），在那种行上按列找落点会一直算回**当前这个缝隙**
—— 位置不变、亲和也不变，屏幕上那根光标一动不动，再按也一样。这里遇到「落点和起点是同
一屏幕格」就继续往同方向走一行，直到真的动了或不走了（文档头/尾给 NIL）。位置相同但亲
和变了不算卡住：那是软换行边界两侧的可见切换（光标从下一行行首跳到上一行行尾）。
"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (layout (document-surface-layout pane))
         (caret (eikonal.editor.surface:document-surface-caret pane))
         (lines (and layout (eikonal.typesetting:layout-content-lines layout))))
    (when (and layout caret lines (plusp (length lines)))
      (let* ((line (eikonal.typesetting:layout-line-index layout caret affinity))
             (here (and line (cl:position line lines :test #'eq)))
             (step (if (eq direction :up) -1 1))
             ;; X 必须和当前**细胞**同一侧：软换行行首的 :next 与行尾的 nil 在
             ;; 同一个缝隙上 X 差一整行（2026-12-11：上下移动从行首算成上一行行尾）。
             (x (or goal-x
                    (nth-value 0 (eikonal.typesetting:layout-stop-geometry
                                  layout caret affinity)))))
        (when here
          (multiple-value-bind (from-x from-y)
              (eikonal.typesetting:layout-stop-geometry layout caret affinity)
            (loop for next = (+ here step) then (+ next step)
                  while (and (<= 0 next) (< next (length lines)))
                  do (let* ((target (aref lines next))
                            (target-y (eikonal.typesetting:content-line-y target)))
                       (when (if (eq direction :up)
                                 (< target-y from-y)
                                 (> target-y from-y))
                         (let* ((hit (eikonal.typesetting:layout-gap-at-pixel
                                      layout x (+ target-y 1.0)))
                                (hit-position
                                  (if (consp hit)
                                      (second hit)
                                      ;; 命中给的是盒的原始拼法；落进 view state 之前
                                      ;; 折成规范缝隙，否则 up 再 down 会停在同一个
                                      ;; 屏幕格、却是另一个 state（2026-12-11 红例）。
                                      (document-surface-fold-block-gap
                                       document
                                       (eikonal.typesetting:layout-canonical-position
                                        layout hit)))))
                           (when hit-position
                             (let ((side (and (eikonal.document:position=
                                               hit-position
                                               (eikonal.typesetting:line-box-start-position
                                                (eikonal.typesetting:content-line-line
                                                 target)))
                                              (nth-value 4
                                                         (eikonal.typesetting:layout-stop-geometry
                                                          layout hit-position))
                                              :next)))
                               (multiple-value-bind (to-x to-y)
                                   (eikonal.typesetting:layout-stop-geometry
                                    layout hit-position side)
                                 (unless (or (and
                                              (eikonal.document:position=
                                               hit-position caret)
                                              (eql side
                                                   (and (eq affinity :next) :next)))
                                             (%document-surface-same-display-cell-p
                                              from-x from-y to-x to-y)
                                             ;; 落点必须真的在方向上：候选行在上面，
                                             ;; 命中的缝隙却可能属于同一 y 的另一个块
                                             ;; 行（嵌套块的行首共用块起点）。只看
                                             ;; 「同一屏幕格」挡不住 x 变了、y 没变
                                             ;; 的落点——用户看到的是「按上不动/在块里
                                             ;; 来回」（2026-12-11 嵌套引用块复现）。
                                             (not (and (numberp from-y)
                                                       (numberp to-y)
                                                       (if (eq direction :up)
                                                           (< to-y (- from-y
                                                                      +display-row-cell-tolerance+))
                                                           (> to-y (+ from-y
                                                                      +display-row-cell-tolerance+))))))
                                   (return (values
                                            (eikonal.document:document-position-index
                                             hit-position)
                                            (eikonal.document:document-position-offset
                                             hit-position)
                                            side hit-position x)))))))))
                  finally (return nil))))))))


