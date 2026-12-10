;;; CM3 T2：行携带位置、内容行索引与缝隙几何/命中的纯层测试。
;;;
;;; 用固定度量排一棵含软换行/块/嵌套块/对象/行首节号的最小文档，然后：
;;;   1. 每个内容行的 start/end 都写了、按文档顺序、相邻行 end <= start；
;;;   2. 对文档的每个 caret 缝隙，新 LAYOUT-STOP-GEOMETRY 与旧 LAYOUT-PATH-CARET
;;;      给出同一 (x y ascent descent)（旧几何答不出的缝隙只要求新几何答得出）；
;;;   3. 几何 → 命中往返回到同一个缝隙（软换行边界允许同一缝隙的两行）；
;;;   4. 软换行边界上 AFFINITY 选另一行；
;;;   5. 行首生成前缀的字符位停靠点只在有前缀时出现，且落在前缀盒里。
(in-package #:eikonal.typesetting.tests)

(in-suite :typesetting)

(defun content-lines-document ()
  "A document with a top-level run, a numbered heading block (soft wrap,
object, nested list) and a trailing paragraph."
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.document:make-text-run "title")
                (eikonal.document:make-block
                 :heading
                 (list (eikonal.document:make-text-run "Head")
                       (eikonal.document:make-line-break)
                       (eikonal.document:make-text-run
                        "some long body text here")
                       (eikonal.document:make-line-break)
                       (eikonal.document:make-inline-object 42)
                       (eikonal.document:make-text-run "tail")
                       (eikonal.document:make-line-break)
                       (eikonal.document:make-block
                        :list-item
                        (list (eikonal.document:make-text-run "item"))))
                 :attributes (list :level 1))
                (eikonal.document:make-text-run "after"))))

(defun content-lines-layout ()
  (let ((*typeset-section-numbers-p* t)
        (*preserve-blank-lines* t))
    (typeset-document (content-lines-document)
                      (make-fixed-metrics) :width 80)))

(defun content-lines-document-gaps (document)
  "All caret gaps in document order (document-gap-next traversal)."
  (let ((gaps '())
        (gap (eikonal.document:make-document-position 0 0)))
    (loop while gap
          do (push gap gaps)
             (setf gap (eikonal.document:document-gap-next document gap)))
    (nreverse gaps)))

(defun close-enough-p (left right)
  (and (numberp left) (numberp right)
       (< (abs (- left right)) 0.01)))

(test content-line-positions-are-written
  "Every content line carries start/end; order is monotonic; wraps share a gap."
  (let* ((document (content-lines-document))
         (layout (content-lines-layout))
         (lines (layout-content-lines layout)))
    (is (plusp (length lines)))
    (loop for line across lines
          for start = (line-box-start-position (content-line-line line))
          for end = (line-box-end-position (content-line-line line))
          do (is (not (null start)))
             (is (not (null end)))
             (is (or (eikonal.document:position= start end)
                     (eikonal.document:position< start end))))
    (loop for index below (1- (length lines))
          for line = (aref lines index)
          for next = (aref lines (1+ index))
          for end = (line-box-end-position (content-line-line line))
          for next-start = (line-box-start-position (content-line-line next))
          do (is (or (eikonal.document:position= end next-start)
                     (eikonal.document:position< end next-start))))))

(test stop-geometry-matches-the-old-paths
  "For every gap the old path geometry answers, the new stop geometry agrees."
  (let* ((document (content-lines-document))
         (layout (content-lines-layout))
         (compared 0))
    (dolist (gap (content-lines-document-gaps document))
      (multiple-value-bind (old-x old-y old-ascent old-descent)
          (test-path-caret layout
                             (eikonal.document:document-position-path gap)
                             (eikonal.document:document-position-offset gap))
        (when (and (numberp old-x) (numberp old-y))
          (incf compared)
          (multiple-value-bind (x y ascent descent)
              (layout-stop-geometry layout gap)
            (is (and (close-enough-p old-x x)
                     (close-enough-p old-y y)
                     (close-enough-p old-ascent ascent)
                     (close-enough-p old-descent descent)))))))
    (is (> compared 20))))

(test stop-geometry-covers-gaps-the-old-one-could-not
  "Line-break/object/tail gaps still get finite geometry."
  (let* ((document (content-lines-document))
         (layout (content-lines-layout)))
    (dolist (gap (content-lines-document-gaps document))
      (multiple-value-bind (x y ascent descent)
          (layout-stop-geometry layout gap)
        (is (and (numberp x) (numberp y)
                 (not (minusp ascent)) (not (minusp descent))))))))

(test gap-at-pixel-roundtrip
  "Geometry(gap) hit-tests back to the same gap (soft-wrap twins allowed)."
  (let* ((document (content-lines-document))
         (layout (content-lines-layout))
         (misses 0))
    (dolist (gap (content-lines-document-gaps document))
      (multiple-value-bind (x y)
          (layout-stop-geometry layout gap)
        (let ((hit (layout-gap-at-pixel layout x (+ y 1.0))))
          (unless (and hit
                       (not (and (consp hit) (eq (first hit) :prefix)))
                       (or (eikonal.document:position= gap hit)
                           ;; 块尾隙与父层「块之后」在像素上是同一点（没有可区分的
                           ;; 位置）；往返只需要回到同一个**视觉**停靠点。
                           (multiple-value-bind (hit-x hit-y)
                               (layout-stop-geometry layout hit)
                             (and (close-enough-p x hit-x)
                                  (close-enough-p y hit-y)))))
            (incf misses)))))
    (is (zerop misses))))

(test line-index-affinity-at-soft-wrap
  "At a shared soft-wrap gap, AFFINITY picks the requested line."
  (let* ((layout (content-lines-layout))
         (lines (layout-content-lines layout))
         (boundary nil))
    (loop for index below (1- (length lines))
          for line = (aref lines index)
          for next = (aref lines (1+ index))
          for end = (line-box-end-position (content-line-line line))
          do (when (eikonal.document:position=
                    end (line-box-start-position (content-line-line next)))
               (setf boundary end)
               (return)))
    (when boundary
      (is (eq (aref lines (position boundary lines
                                    :test (lambda (gap line)
                                            (eikonal.document:position=
                                             gap
                                             (line-box-start-position
                                              (content-line-line line))))))
              (layout-line-index layout boundary :next))))))

(test prefix-stops-exist-when-numbered
  "A numbered heading line has prefix stops inside its prefix box."
  (let* ((layout (content-lines-layout))
         (lines (layout-content-lines layout))
         (with-prefix (find-if #'content-line-prefix lines)))
    (is (not (null with-prefix)))
    (when with-prefix
      (let* ((position (line-box-start-position
                        (content-line-line with-prefix)))
             (stops (layout-line-prefix-stops layout position)))
        (is (plusp (length stops)))
        (dolist (stop stops)
          (multiple-value-bind (x y)
              (layout-stop-geometry layout stop)
            (is (numberp x))
            (is (numberp y))))
        ;; 点在前缀第一个字符格里回到前缀停靠位。
        (multiple-value-bind (x y)
            (layout-stop-geometry layout (first stops))
          (let ((hit (layout-gap-at-pixel layout x (+ y 1.0))))
            (is (and (consp hit) (eq (first hit) :prefix)))))))))

;;; 2026-12-10：编号 display 公式的行尾缝隙。公式行里除了对象盒还有**公式编号**文字盒
;;; （SOURCE :EQUATION-NUMBER、PATH #()）。它不指向任何 document 节点，几何查询必须
;;; 跳过；以前 LAYOUT-STOP-GEOMETRY 对它调用 MAKE-DOCUMENT-POSITION-PATH，报
;;; 「document-position 的路径不能为空」。用户看到的是打开 mnd.eikon 后按 Esc
;;; 重画 INFO-PANE / AI-STATUS-PANE 出错。
(defclass content-lines-display-object () ())

(defmethod typeset-display-object-p ((object content-lines-display-object))
  (declare (ignore object))
  t)

(defmethod typeset-numbered-equation-p ((object content-lines-display-object))
  (declare (ignore object))
  t)

(defun content-lines-equation-document ()
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.document:make-text-run "before")
                (eikonal.document:make-inline-object
                 (make-instance 'content-lines-display-object))
                (eikonal.document:make-text-run "after"))))

(test stop-geometry-skips-the-equation-number
  "The gap after a numbered display object must not feed its #() number box in."
  (let* ((document (content-lines-equation-document))
         (layout (typeset-document document (make-fixed-metrics)
                                   :width 120 :equation-numbers t))
         (gaps (content-lines-document-gaps document))
         (errs 0)
         (number-box
           (loop for line across (layout-content-lines layout)
                 thereis (find-if (lambda (box)
                                    (and (text-box-p box)
                                         (eq (box-source box) :equation-number)))
                                  (line-box-boxes
                                   (content-line-line line))))))
    (is (not (null number-box))
        "test setup needs a numbered display equation")
    (dolist (gap gaps)
      (handler-case (layout-stop-geometry layout gap)
        (error () (incf errs))))
    (is (zerop errs))
    ;; 公式后的缝隙（对象节点之后那个兄弟）照样答得出几何。
    (let ((after (eikonal.document:make-document-position 2 0)))
      (multiple-value-bind (x y)
          (layout-stop-geometry layout after)
        (is (numberp x))
        (is (numberp y))))))

;;; 2026-12-10：行尾空白的停靠几何。成行时空白盒被裁进 LINE-BOX-TRAILING（不占行宽、
;;; 也不在 CONTENT-LINE-BOXES 里），几何查询以前只认内容行盒 —— 光标落在被裁掉的行尾
;;; 空白里时一律算成「行尾」，于是在聊天输入框里按空格：字进了文档、光标一动不动，
;;; 要等下一个可见字符整段跳过去（用户报「按空格无响应，多次空格只显示一个」）。
;;; 旧版 LAYOUT-CARET 有一条 %TRAILING-CARET-X 专职处理，CM3 T2 搬进内容行时没跟过来。
(defun content-lines-trailing-layout (&rest runs)
  "A paragraph made of RUNS, typeset with fixed metrics (8px per ASCII char)."
  (let ((*preserve-blank-lines* t))
    (typeset-document
     (eikonal.document:make-simple-document
      :nodes (mapcar #'eikonal.document:make-text-run runs))
     (make-fixed-metrics) :width 200)))

(defun content-lines-run-stop-x (layout node offsets)
  (loop for offset in offsets
        collect (multiple-value-bind (x y)
                    (layout-stop-geometry
                     layout (eikonal.document:make-document-position-path
                             (vector node) offset))
                  (declare (ignore y))
                  x)))

(test stop-geometry-walks-trailing-whitespace
  "Gaps inside the trimmed trailing whitespace advance one character cell each."
  (let ((layout (content-lines-trailing-layout "ab" "   ")))
    ;; "ab" 占 16；行尾三个空格被裁掉，停靠位仍要一格一格往右走。
    (loop for x in (content-lines-run-stop-x layout 1 '(0 1 2 3))
          for expected in '(16.0 24.0 32.0 40.0)
          do (is (close-enough-p x expected)))))

(test stop-geometry-keeps-an-all-whitespace-line
  "A line of nothing but spaces still answers geometry for every gap."
  (let* ((layout (content-lines-trailing-layout "   "))
         (lines (layout-content-lines layout)))
    (is (= 1 (length lines)))
    (loop for x in (content-lines-run-stop-x layout 0 '(0 1 2 3))
          for expected in '(0.0 8.0 16.0 24.0)
          do (is (close-enough-p x expected)))
    ;; 一个内容盒都没有的行，度量仍来自空白盒（否则光标没有 y、画不出来）。
    (multiple-value-bind (x y ascent descent)
        (layout-stop-geometry
         layout (eikonal.document:make-document-position-path #(0) 2))
      (is (numberp x))
      (is (numberp y))
      (is (plusp ascent))
      (is (>= descent 0)))))

;;; CG3.0：装饰盒（节号/公式编号）是类型，不再是「文字盒 + 空路径」的口头约定。
(test decoration-boxes-are-not-document-boxes
  "Line prefixes and equation numbers are DECORATION-BOXes without a document position."
  (let* ((layout (typeset-document
                  (content-lines-equation-document) (make-fixed-metrics)
                  :width 120 :equation-numbers t))
         (decorations '()))
    (loop for line across (layout-lines layout)
          do (dolist (box (line-box-boxes line))
               (when (decoration-box-p box)
                 (push box decorations))))
    (is (plusp (length decorations))
        "test setup needs a generated prefix or equation number")
    (dolist (box decorations)
      (is (member (box-source box) '(:line-prefix :equation-number)))
      (is (equalp #() (text-box-path box)))
      (is (= -1 (text-box-node-index box)))
      (is (not (text-box-document-p box)))
      (is (not (box-document-p box))))))
