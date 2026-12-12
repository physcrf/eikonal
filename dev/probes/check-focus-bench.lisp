;;; check-focus-bench.lisp --- FM1.1 微基准：10MB 文档 + 4 分窗、1000 行 picker。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-focus-bench.lisp
;;;
;;; 记录（不设门禁）：
;;;   * 每键 cursor-delta（移动 + 几何 + damage）的 p50/p95；
;;;   * 编辑映射所有 cursor（4 分窗）+ 投影所有 cursor 的成本；
;;;   * 1000 行 picker 的打开/过滤/滚动成本；
;;;   * 每键不构造 focus-transition/focus-plan（计数断言，失败则非零退出）。
;;;
;;; 数字是当前机器的基线，不抄进 status/README 当门禁。

(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp"
                       (uiop:pathname-directory-pathname *load-truename*)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.focus" :silent t))

(defparameter *document-length* (* 10 1000 1000)
  "10MB 文档（字符数）的假 navigable；不分配 10MB 字符串，只记长度。")

;;; ---------------------------------------------------------------------------
;;; 1. 假文本 navigable / view（10MB 文档 + N 分窗）
;;; ---------------------------------------------------------------------------

(defclass bench-text ()
  ((length :initarg :length :reader bench-text-length)
   (revision :initform 0 :accessor bench-text-revision)))

(defmethod eikonal.focus:navigable-next ((navigable bench-text) position
                                         (unit (eql :character)))
  (when (< position (1- (bench-text-length navigable)))
    (1+ position)))

(defmethod eikonal.focus:navigable-prev ((navigable bench-text) position
                                         (unit (eql :character)))
  (when (plusp position)
    (1- position)))

(defmethod eikonal.focus:navigable-revision ((navigable bench-text))
  (bench-text-revision navigable))

(defmethod eikonal.focus:position= ((navigable bench-text) first second)
  (declare (ignore navigable))
  (= first second))

(defclass bench-text-view (eikonal.focus:view)
  ((navigable :initarg :navigable :reader bench-text-view-navigable)
   (columns :initform 80 :reader bench-text-view-columns)
   (char-width :initform 8 :reader bench-text-view-char-width)
   (line-height :initform 20 :reader bench-text-view-line-height)
   (scroll :initform 0 :accessor bench-text-view-scroll)))

(defmethod eikonal.focus:view-location-geometry ((view bench-text-view) location)
  (let* ((position (eikonal.focus:location-position location))
         (columns (bench-text-view-columns view))
         (row (floor position columns))
         (column (mod position columns))
         (height (bench-text-view-line-height view)))
    (list (eikonal.focus:make-geometry-rect
           :rect (eikonal.focus:make-rect
                  (* column (bench-text-view-char-width view))
                  (- (* row height) (bench-text-view-scroll view))
                  (bench-text-view-char-width view)
                  height)
           :space :content
           :clip (eikonal.focus:make-rect 0 0 800 600)
           :role :caret))))

(defmethod eikonal.focus:view-rect->cursor ((view bench-text-view) geometry-rect)
  (let* ((rect (eikonal.focus:geometry-rect-rect geometry-rect))
         (row (floor (+ (eikonal.focus:rect-y rect) (bench-text-view-scroll view))
                     (bench-text-view-line-height view)))
         (column (floor (eikonal.focus:rect-x rect)
                        (bench-text-view-char-width view))))
    (eikonal.focus:make-location
     :navigable (bench-text-view-navigable view)
     :position (+ (* row (bench-text-view-columns view)) column)
     :revision 0)))

;;; ---------------------------------------------------------------------------
;;; 2. 时间小工具
;;; ---------------------------------------------------------------------------

(defun now-ns ()
  "纳秒级单调时钟；GET-INTERNAL-REAL-TIME 在本机只有 ~1ms 分辨率。"
  (multiple-value-bind (seconds nanoseconds)
      (sb-unix:clock-gettime sb-unix:clock-monotonic-raw)
    (+ (* seconds 1000000000) nanoseconds)))

(defun ns->us (nanoseconds)
  (/ nanoseconds 1000.0))

(defun percentile (vector fraction)
  (let* ((sorted (sort (copy-seq vector) #'<))
         (index (min (1- (length sorted))
                     (floor (* fraction (length sorted))))))
    (aref sorted index)))

(defun report-timing (label vector)
  (let ((p50 (ns->us (percentile vector 0.50)))
        (p95 (ns->us (percentile vector 0.95)))
        (worst (ns->us (reduce #'max vector))))
    (format t "~&@@@ ~a: p50=~,2fµs p95=~,2fµs max=~,2fµs（n=~d）~%"
            label p50 p95 worst (length vector))
    (list :label label :p50 p50 :p95 p95 :max worst)))

;;; ---------------------------------------------------------------------------
;;; 3. 每键 + 编辑映射所有 cursor（10MB + 4 分窗）
;;; ---------------------------------------------------------------------------

(let* ((navigable (make-instance 'bench-text :length *document-length*))
       (views (loop repeat 4
                    collect (make-instance 'bench-text-view :navigable navigable)))
       (cursors (loop for index below 4
                      for position = (floor (* index *document-length*) 4)
                      collect (make-instance 'eikonal.focus:text-cursor
                                             :location (eikonal.focus:make-location
                                                        :navigable navigable
                                                        :position position
                                                        :revision 0))))
       (active (first cursors))
       (iterations 2000)
       (transitions eikonal.focus::*focus-transition-count*)
       (plans eikonal.focus::*focus-plan-count*)
       (key-times (make-array iterations))
       (map-times (make-array iterations)))
  ;; 预热
  (dotimes (index 100)
    (declare (ignore index))
    (eikonal.focus:view-location-geometry
     (first views) (eikonal.focus:cursor-location active)))
  (dotimes (iteration iterations)
    (let ((start (now-ns)))
      ;; 每键：移动活动 cursor + cursor-delta
      (let* ((old (eikonal.focus:cursor-location active))
             (new (eikonal.focus:cursor-moved
                   active
                   (eikonal.focus:make-move-operation
                    :unit :character :direction :next))))
        (eikonal.focus:cursor-move
         active
         (eikonal.focus:make-move-operation
          :unit :character :direction :next))
        (eikonal.focus:make-cursor-delta-between (first views) old new))
      (setf (aref key-times iteration) (- (now-ns) start))
      ;; 编辑映射所有 cursor（4 分窗）+ 投影所有 cursor
      (let ((start (now-ns))
            (revision (incf (bench-text-revision navigable))))
        (dolist (cursor cursors)
          (let* ((location (eikonal.focus:cursor-location cursor))
                 (position (min (eikonal.focus:location-position location)
                                (1- *document-length*))))
            (eikonal.focus:cursor-jump
             cursor
             (eikonal.focus:make-location :navigable navigable
                                          :position position
                                          :revision revision))))
        (loop for view in views
              for cursor in cursors
              do (eikonal.focus:view-cursor-geometry view cursor))
        (setf (aref map-times iteration) (- (now-ns) start)))))
  (report-timing "10MB+4分窗 每键 key→caret+delta" key-times)
  (report-timing "10MB+4分窗 编辑映射 4 cursor + 投影 4 view" map-times)
  (format t "~&@@@ 每键 2000 次 cursor-delta 计数：~d~%"
          eikonal.focus::*cursor-delta-count*)
  (format t "~&@@@ 每键 2000 次 damage 条数：~d~%"
          eikonal.focus::*damage-count*)
  (format t "~&@@@ ~:[失败~;通过~] 每键不构造 focus-transition~%"
          (= transitions eikonal.focus::*focus-transition-count*))
  (format t "~&@@@ ~:[失败~;通过~] 每键不构造 focus-plan~%"
          (= plans eikonal.focus::*focus-plan-count*))
  (when (or (/= transitions eikonal.focus::*focus-transition-count*)
            (/= plans eikonal.focus::*focus-plan-count*))
    (uiop:quit 1)))

;;; ---------------------------------------------------------------------------
;;; 4. 1000 行 picker：打开/过滤/滚动
;;; ---------------------------------------------------------------------------

(defclass bench-picker ()
  ((items :initarg :items :reader bench-picker-items)
   (row-height :initform 22 :reader bench-picker-row-height)
   (viewport :initform 550 :reader bench-picker-viewport)
   (scroll :initform 0 :accessor bench-picker-scroll)))

(defun make-bench-picker (&key (count 1000))
  (make-instance 'bench-picker
                 :items (coerce (loop for index below count
                                      collect (format nil "candidate-~4,'0d"
                                                      index))
                                'vector)))

(defmethod eikonal.focus:view-location-geometry ((view bench-picker) location)
  (let* ((index (eikonal.focus:location-position location))
         (height (bench-picker-row-height view)))
    (list (eikonal.focus:make-geometry-rect
           :rect (eikonal.focus:make-rect
                  0 (- (* index height) (bench-picker-scroll view)) 320 height)
           :space :content
           :clip (eikonal.focus:make-rect 0 0 320 (bench-picker-viewport view))
           :role :selection))))

(defun picker-visible-geometry (picker)
  "只排可见行（虚拟化）：从 scroll 算首/末行。"
  (let* ((height (bench-picker-row-height picker))
         (first (floor (bench-picker-scroll picker) height))
         (last (min (1- (length (bench-picker-items picker)))
                    (+ first (ceiling (bench-picker-viewport picker) height)))))
    (loop for index from first to last
          collect (eikonal.focus:make-geometry-rect
                   :rect (eikonal.focus:make-rect
                          0 (* index height) 320 height)
                   :space :content
                   :clip (eikonal.focus:make-rect
                          0 0 320 (bench-picker-viewport picker))
                   :role :selection))))

(let* ((picker (make-bench-picker :count 1000))
       (open-times (make-array 100))
       (filter-times (make-array 20))
       (scroll-times (make-array 100)))
  ;; 打开/关闭
  (dotimes (iteration 100)
    (let ((start (now-ns)))
      (let ((view (make-instance 'bench-picker
                                 :items (bench-picker-items picker))))
        (picker-visible-geometry view)
        (setf (bench-picker-scroll view) 0)
        (picker-visible-geometry view))
      (setf (aref open-times iteration) (- (now-ns) start))))
  ;; 过滤
  (dotimes (iteration 20)
    (let ((start (now-ns)))
      (let ((query (format nil "~4,'0d" (+ 100 iteration))))
        (length (remove-if-not (lambda (item) (search query item))
                               (bench-picker-items picker))))
      (setf (aref filter-times iteration) (- (now-ns) start))))
  ;; 滚动
  (dotimes (iteration 100)
    (let ((start (now-ns)))
      (incf (bench-picker-scroll picker) 22)
      (picker-visible-geometry picker)
      (setf (aref scroll-times iteration) (- (now-ns) start))))
  (report-timing "1000 行 picker 打开/关闭（含可见行）" open-times)
  (report-timing "1000 行 picker 过滤" filter-times)
  (report-timing "1000 行 picker 内滚动一步" scroll-times))

(format t "~&@@@ FOCUS-BENCH-OK~%")
(uiop:quit 0)
