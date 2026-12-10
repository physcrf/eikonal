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
"
  (let* ((layout (document-surface-layout pane))
         (caret (eikonal.editor.surface:document-surface-caret pane))
         (lines (and layout (eikonal.typesetting:layout-content-lines layout))))
    (when (and layout caret lines (plusp (length lines)))
      (let* ((line (eikonal.typesetting:layout-line-index layout caret affinity))
             (here (and line (cl:position line lines :test #'eq))))
        (when here
          (let ((next (+ here (if (eq direction :up) -1 1))))
            (when (and (<= 0 next) (< next (length lines)))
              (let* ((target (aref lines next))
                     (x (or goal-x
                            (nth-value 0 (eikonal.typesetting:layout-stop-geometry
                                          layout caret))))
                     (hit (eikonal.typesetting:layout-gap-at-pixel
                           layout x (+ (eikonal.typesetting:content-line-y target) 1.0)))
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
                    (values (eikonal.document:document-position-index hit-position)
                            (eikonal.document:document-position-offset hit-position)
                            side hit-position x)))))))))))

