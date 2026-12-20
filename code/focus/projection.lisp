;;; projection.lisp --- FM1.1 damage 代数与 cursor-delta。
;;; 设计理由见 documentation/focus-model.md；文中的 FM/UC/DE/EL 等前缀是历史任务标识，不用于定位设计理由。
;;;
;;; geometry 与 damage 分开：VIEW-LOCATION-GEOMETRY 返回当前几何；
;;; DAMAGE-BETWEEN 用旧/新几何 + 显式 invalidate 算差。每键只产生 cursor-delta
;;; （old/new location + damage），不构造 focus-transition/focus-plan。
;;;
;;; 坐标空间（:device/:pane/:content/:layout）由 view-services 负责；damage 只带
;;; space 标签，不自己猜。

(cl:in-package #:eikonal.focus)

;;; ---------------------------------------------------------------------------
;;; 1. 几何列表的归一化
;;; ---------------------------------------------------------------------------

(defun %geometry-list (geometry)
  (cond ((null geometry) '())
        ((geometry-rect-p geometry) (list geometry))
        ((listp geometry) geometry)
        (t (error 'projection-error
                  :message (format nil "geometry 既不是 geometry-rect 也不是列表：~s"
                                   geometry)))))

;;; ---------------------------------------------------------------------------
;;; 2. damage 代数
;;; ---------------------------------------------------------------------------

(defmethod damage-between ((view view) old-geometry new-geometry
                           &key revision extra)
  "默认实现：旧/新几何的对称差 + EXTRA；相同几何不重复产生 damage。
REVISION 由调用方给（layout revision）；缺省 0。"
  (let* ((revision (or revision 0))
         (old-list (%geometry-list old-geometry))
         (new-list (%geometry-list new-geometry))
         (old-changed
           (remove-if (lambda (old)
                        (some (lambda (new) (geometry= old new)) new-list))
                      old-list))
         (new-changed
           (remove-if (lambda (new)
                        (some (lambda (old) (geometry= old new)) old-list))
                      new-list))
         (entries
           (append
            (mapcar (lambda (geometry)
                      (make-damage-rect :geometry geometry :revision revision))
                    old-changed)
            (mapcar (lambda (geometry)
                      (make-damage-rect :geometry geometry :revision revision))
                    new-changed)
            (mapcar (lambda (geometry)
                      (make-damage-rect :geometry geometry :revision revision))
                    (%geometry-list extra)))))
    (incf *damage-count* (length entries))
    entries))

(defun damage-union (&rest damage-lists)
  "合并 damage 集合，按 DAMAGE= 去重；顺序是先出现的在前。"
  (let ((result '()))
    (dolist (list damage-lists)
      (dolist (damage list)
        (unless (member damage result :test #'damage=)
          (push damage result))))
    (nreverse result)))

(defun damage-empty-p (damage)
  (null damage))

(defun damage-contains-p (damage x y &key (space :content))
  "DAMAGE 里是否有一条在 SPACE 坐标里包含 (X, Y)。"
  (some (lambda (entry)
          (let ((geometry (damage-rect-geometry entry)))
            (and (eql (geometry-rect-space geometry) space)
                 (rect-contains-p (geometry-rect-rect geometry) x y))))
        damage))

(defun damage-cover (damage &key (space :content))
  "DAMAGE 在 SPACE 里的包围盒（rect）；空集给 NIL。
只用于 trace/金图比对，不是重画入口。"
  (let ((entries (remove-if-not
                  (lambda (entry)
                    (eql (geometry-rect-space (damage-rect-geometry entry)) space))
                  damage)))
    (when entries
      (let* ((rects (mapcar (lambda (entry)
                              (geometry-rect-rect (damage-rect-geometry entry)))
                            entries))
             (x0 (reduce #'min rects :key #'rect-x))
             (y0 (reduce #'min rects :key #'rect-y))
             (x1 (reduce #'max rects
                         :key (lambda (rect) (+ (rect-x rect) (rect-width rect)))))
             (y1 (reduce #'max rects
                         :key (lambda (rect) (+ (rect-y rect) (rect-height rect))))))
        (make-rect x0 y0 (- x1 x0) (- y1 y0))))))

;;; ---------------------------------------------------------------------------
;;; 3. cursor-delta：每键的产物
;;; ---------------------------------------------------------------------------

(defun make-cursor-delta-between (view old-location new-location &key extra)
  "用 VIEW 的当前几何算 OLD/NEW 的 damage，包成 cursor-delta。
这条路径**不**递增 *FOCUS-TRANSITION-COUNT* / *FOCUS-PLAN-COUNT*；
热路径断言见 dev/probes/check-focus-bench.lisp。"
  (let* ((revision (or (and new-location (location-revision new-location))
                       (and old-location (location-revision old-location))
                       0))
         (old-geometry (and old-location
                           (view-location-geometry view old-location)))
         (new-geometry (and new-location
                           (view-location-geometry view new-location)))
         (damage (damage-between view old-geometry new-geometry
                                 :revision revision :extra extra)))
    (incf *cursor-delta-count*)
    (make-cursor-delta :old old-location :new new-location :damage damage)))

;;; ---------------------------------------------------------------------------
;;; 4. view 协议的安全默认
;;; ---------------------------------------------------------------------------
;;;
;;; 子类必须实现 LOOKUP/命中；没实现就报 PROJECTION-ERROR 并给 restart，不静默
;;; 返回假几何。VIEW-CURSOR-GEOMETRY 默认退到 VIEW-LOCATION-GEOMETRY（cursor 的
;;; projection 提示由子类自己加）。

(defmethod view-location-geometry ((view view) location)
  (declare (ignore location))
  (restart-case (error 'projection-error :view view)
    (retry-projection () nil)
    (use-empty-damage () nil)))

(defmethod view-cursor-geometry ((view view) cursor)
  (view-location-geometry view (cursor-location cursor)))

(defmethod view-cursor-at-point ((view view) x y space)
  (declare (ignore x y space))
  (restart-case (error 'projection-error :view view)
    (retry-projection () nil)
    (use-empty-damage () nil)))

(defmethod view-rect->cursor ((view view) geometry-rect)
  (declare (ignore geometry-rect))
  (restart-case (error 'projection-error :view view)
    (retry-projection () nil)
    (use-empty-damage () nil)))

(defmethod view-ensure-visible ((view view) cursor)
  (declare (ignore cursor))
  nil)

(defmethod view-scroll ((view view) cursor delta space)
  (declare (ignore cursor delta space))
  nil)

(defmethod view-preferred-cell ((view view) cursor hint)
  (declare (ignore cursor hint))
  nil)
