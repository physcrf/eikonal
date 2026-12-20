;;; DOCUMENT-CURSOR-MOVE：document cursor 的纯层运动 / 区间 / 删除适配器（DC1）。
;;;
;;; 位置语义全部由 DOCUMENT-MOTION.LISP 回答；这里只做三件事：
;;;
;;;   1. 把「目标位置 / NIL」翻译成 edit:move 的原子写（先算目标，成功后才写
;;;      cursor；边界 signal DOCUMENT-CURSOR-BOUNDARY-ERROR）；
;;;   2. 把 text.editing 的 apply-from-cursor / map-items / items / delete 接到
;;;      引擎上（apply 按 **item 步数** 走，不用固定端点位置——删除会让节点
;;;      下标移动，固定端点会指到错误的位置）；
;;;   3. 修 compute-region-arguments 的分派，让 site 的 region 单位能排成
;;;      (start, end)。
;;;
;;; 单位矩阵、目标公式与逆操作断言见
;;; dev/probes/check-document-cursor-units.lisp。
(cl:in-package #:eikonal.buffer)

;;; ---------------------------------------------------------------------------
;;; cursor → 位置 / 原子写
;;; ---------------------------------------------------------------------------

(defun %document-cursor-gap (cursor &optional (operation 'move))
  "CURSOR 的 canonical gap；detach / 非法位置分别给明确条件。"
  (let ((position (document-cursor-position cursor)))
    (unless position
      (error 'document-cursor-detached :operation operation))
    (or (document-position-gap (document-cursor-document cursor) position)
        (error 'document-cursor-range-error
               ; swallow-ok: cursor gap 查询回落默认值；实际移动由调用方完成
               :line (or (ignore-errors (edit:cursor-line-number cursor)) 0)
               ; swallow-ok: cursor gap 查询回落默认值；实际移动由调用方完成
               :column (or (ignore-errors (edit:cursor-column cursor)) 0)))))

(defun %document-cursor-set-gap (cursor target)
  "把 CURSOR 写到 TARGET（已 canonical）。返回值仍是 CURSOR。"
  (setf (document-cursor-position cursor) target)
  cursor)

(defun %document-cursor-clamped-unit-p (unit)
  "这些单位在文档端点上是 no-op，不是 boundary error（DC1 §2.3）。"
  (or (eq unit t)
      (typep unit 'edit:buffer)
      (typep unit 'edit:semi-buffer)
      (typep unit 'edit:buffer-boundary)
      (typep unit 'edit:line-boundary)))

(defun %document-cursor-move (cursor unit direction)
  (let* ((document (document-cursor-document cursor))
         (position (%document-cursor-gap cursor))
         (target (document-position-move document position unit direction)))
    (cond
      ((null target)
       (error 'document-cursor-boundary-error :direction direction))
      ((and (doc:position-same-gap-p document position target)
            (not (%document-cursor-clamped-unit-p unit)))
       (error 'document-cursor-boundary-error :direction direction))
      (t
       (%document-cursor-set-gap cursor target)))))

(defmethod edit:move ((cursor document-cursor) (unit t)
                      (direction (eql :forward)))
  (%document-cursor-move cursor unit :forward))

(defmethod edit:move ((cursor document-cursor) (unit t)
                      (direction (eql :backward)))
  (%document-cursor-move cursor unit :backward))

;;; ---------------------------------------------------------------------------
;;; 覆盖区间：距离 + 文档顺序（不保存固定端点位置）
;;; ---------------------------------------------------------------------------

(defun %document-cursor-range (cursor unit direction)
  "返回 (values distance effective-direction order-start order-end)。

DISTANCE 是 item 步数；NIL 表示「按 UNIT 走不到下一步」（边界）。ORDER-START/
ORDER-END 是 canonical gap 的文档顺序端点。UNIT 是 document-cursor 时按两个
cursor 的区间（region 的 target/mark 就是这样传进来的）。"
  (let* ((document (document-cursor-document cursor))
         (start (%document-cursor-gap cursor)))
    (if (typep unit 'document-cursor)
        (let ((other (%document-cursor-gap unit 'region)))
          (if (doc:position< other start)
              (values (document-motion-item-distance document other start)
                      :backward other start)
              (values (document-motion-item-distance document start other)
                      :forward start other)))
        (let ((target (document-position-move document start unit direction)))
          (cond
            ((null target) (values nil direction nil nil))
            ((eq direction :forward)
             (let ((target (if (doc:position< start target) target start)))
               (values (document-motion-item-distance document start target)
                       :forward start target)))
            (t
             (let ((target (if (doc:position< target start) target start)))
               (values (document-motion-item-distance document target start)
                       :backward target start))))))))

;;; ---------------------------------------------------------------------------
;;; apply-from-cursor：按 ITEM 步数跑 continuation
;;; ---------------------------------------------------------------------------

(defun %document-cursor-apply (continuation cursor unit direction)
  "让 CONTINUATION 处理 UNIT 覆盖的每个 item；CONTINUATION 自己负责消费
（delete 的 delete-item-forward、changing-case 的 delete+insert 都会前进）。
按步数而不是固定端点停：删除会让节点下标移动，端点位置会失真。"
  (multiple-value-bind (distance effective-direction order-start order-end)
      (%document-cursor-range cursor unit direction)
    (declare (ignore order-start order-end))
    (unless distance
      (error 'document-cursor-boundary-error :direction direction))
    (let ((document (document-cursor-document cursor)))
      (loop repeat distance
            do (let* ((before (%document-cursor-gap cursor))
                      (revision (doc:document-revision document))
                      (item (if (eq effective-direction :forward)
                                (document-motion-item-after document before)
                                (document-motion-item-before document before))))
                 (funcall continuation cursor item)
                 ;; revision 变了 = continuation 真的改了文档（删除/替换常常让
                 ;; 位置坐标不动），这时不能再比较 BEFORE：它可能已经指向被删
                 ;; 掉的节点，canonical 化会报 DOCUMENT-BOUNDARY-ERROR。
                 (when (= revision (doc:document-revision document))
                   ; swallow-ok: cursor gap 查询回落默认值；实际移动由调用方完成
                   (let ((after (ignore-errors (%document-cursor-gap cursor))))
                     (when (or (null after)
                               (doc:position-same-gap-p document before after))
                       ;; 契约是 continuation 消费 item；它真没动时兜底走一步，
                       ;; 避免把死循环藏进单位实现里。
                       (if (eq direction :forward)
                           (edit:move-item-forward cursor)
                           (edit:move-item-backward cursor)))))))
      cursor)))

(defmethod edit:apply-from-cursor ((continuation t) (cursor document-cursor)
                                   (unit t) (direction (eql :forward)))
  (%document-cursor-apply continuation cursor unit :forward))

(defmethod edit:apply-from-cursor ((continuation t) (cursor document-cursor)
                                   (unit t) (direction (eql :backward)))
  (%document-cursor-apply continuation cursor unit :backward))

;;; ---------------------------------------------------------------------------
;;; map-items / items / (setf items)
;;; ---------------------------------------------------------------------------

(defmethod edit:map-items (function (cursor document-cursor) (unit t)
                           (direction t))
  "按 UNIT/DIRECTION 把覆盖的 item 逐个交给 FUNCTION（item 单参数）。"
  (multiple-value-bind (distance effective-direction order-start order-end)
      (%document-cursor-range cursor unit direction)
    (when distance
      (let* ((document (document-cursor-document cursor))
             (forward-p (eq effective-direction :forward))
             (gap (if forward-p order-start order-end)))
        (loop repeat distance
              do (funcall function
                          (if forward-p
                              (document-motion-item-after document gap)
                              (document-motion-item-before document gap)))
                 (setf gap (if forward-p
                               (doc:document-gap-next document gap)
                               (doc:document-gap-prev document gap)))))))
  nil)

(defun %document-cursor-items (cursor unit direction)
  (multiple-value-bind (distance effective-direction order-start order-end)
      (%document-cursor-range cursor unit direction)
    (when distance
      (let* ((document (document-cursor-document cursor))
             (forward-p (eq effective-direction :forward))
             (gap (if forward-p order-start order-end))
             (items '()))
        (loop repeat distance
              do (push (if forward-p
                           (document-motion-item-after document gap)
                           (document-motion-item-before document gap))
                       items)
                 (setf gap (if forward-p
                               (doc:document-gap-next document gap)
                               (doc:document-gap-prev document gap))))
        (coerce (nreverse items) 'vector)))))

(defmethod edit:items ((cursor document-cursor) (unit t) (direction t))
  "UNIT 覆盖的 item 序列。

UNIT 是符号 T 时保持旧调用 (items cursor t t) 的语义：整篇文档。"
  (if (eq unit t)
      (let* ((document (document-cursor-document cursor))
             (start (document-position-start document))
             (end (document-position-end document))
             (distance (document-motion-item-distance document start end))
             (items '()))
        (loop with gap = start
              repeat distance
              do (push (document-motion-item-after document gap) items)
                 (setf gap (doc:document-gap-next document gap)))
        (coerce (nreverse items) 'vector))
      (%document-cursor-items cursor unit direction)))

(defmethod (setf edit:items) (new-value (cursor document-cursor) (unit t)
                              (direction t))
  "用 NEW-VALUE 替换 UNIT/DIRECTION 覆盖的 item 序列（删除后在新位置插入）。"
  (multiple-value-bind (distance effective-direction order-start)
      (%document-cursor-range cursor unit direction)
    (declare (ignore effective-direction))
    (if (or (null distance) (eq unit t))
        (when (eq unit t)
          (let* ((document (document-cursor-document cursor))
                 (start (document-position-start document))
                 (end (document-position-end document))
                 (all (document-motion-item-distance document start end))
                 (temp (edit:clone-cursor cursor)))
            (setf (document-cursor-position temp) start)
            (loop repeat all do (edit:delete-item-forward temp))
            (edit:insert-items temp new-value)))
        (let ((temp (edit:clone-cursor cursor)))
          (setf (document-cursor-position temp) order-start)
          (loop repeat distance do (edit:delete-item-forward temp))
          (edit:insert-items temp new-value))))
  new-value)

;;; ---------------------------------------------------------------------------
;;; region：site 的 point/mark 排序
;;; ---------------------------------------------------------------------------

(defmethod edit::compute-region-arguments ((target document-cursor)
                                           (operation t) (unit t))
  (declare (ignore operation))
  (values target unit))

(defmethod edit::compute-region-arguments ((target document-cursor)
                                           (operation t) (unit document-cursor))
  "region 单位：按 document 顺序把两端排成 (start, end)。"
  (declare (ignore operation))
  (if (edit:cursor-before-p unit target)
      (values unit target)
      (values target unit)))

(defmethod edit::compute-region-arguments ((target document-cursor)
                                           (operation t) (unit edit:region))
  (declare (ignore operation unit))
  (error "document-cursor 没有 mark：region 单位只能在 edit:site 上用。"))

;;; ---------------------------------------------------------------------------
;;; delete：覆盖 text.editing 的 prose 方法
;;;
;;; text.editing 的 prose 删除用「克隆 cursor + move + delete-range」，端点位置
;;; 会在节点被删掉后失真；这里统一走 apply-from-cursor 的步数模型。
;;; ---------------------------------------------------------------------------

(defmethod edit:delete ((cursor document-cursor) (unit t)
                        (direction (eql :forward)))
  (edit:apply-from-cursor
   (lambda (cursor item)
     (declare (ignore item))
     (edit:delete-item-forward cursor))
   cursor unit :forward))

(defmethod edit:delete ((cursor document-cursor) (unit t)
                        (direction (eql :backward)))
  (edit:apply-from-cursor
   (lambda (cursor item)
     (declare (ignore item))
     (edit:delete-item-backward cursor))
   cursor unit :backward))
;;; FM1-LEGACY: direct caret/point writes remain; see dev/cursor-writes.json.
