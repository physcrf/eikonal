;;; 审计：Phase 3 的第一块 —— 节点渲染注册表与 document 绘制。
;;;
;;; 验的是（documentation/document-model.md §6 Phase 3）：
;;;
;;;   * `NODE-METRICS` / `RENDER-NODE` 按节点类型分派：text-run、line-break、
;;;     inline-object、block；编辑区的文本/对象绘制也走同一组原语；
;;;   * `DRAW-DOCUMENT` 直接从节点序列画：按行先量后排，注解按 span 解析成
;;;     样式/颜色/底色，文本 run 在注解端点处切开；
;;;   * 同一个 document 画到两个独立的流上，像素与度量一致，document 本身不被
;;;     修改（没有第二份正文）；
;;;   * 行内对象（公式/图片的机制）的度量与绘制仍然走既有的 INLINE-OBJECT 协议。
;;;
;;;   sbcl --non-interactive --load check-render-nodes.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defun make-document (text)
  (eikonal.document:make-text-document text))

(defun node (document index)
  (eikonal.document:document-node-at document index))

(defun empty-context ()
  (eikonal.editor.base:make-render-context))

(defun paint-document (document stream &key (x 0) (y 0) (width 800))
  "把 DOCUMENT typeset 后画到 STREAM；回答 (values 宽 高)。"
  (let ((layout (eikonal.typesetting:typeset-document
                 document
                 (eikonal.editor.base:make-clim-metrics stream)
                 :width width)))
    (eikonal.editor.base:paint-typeset-layout layout stream :x x :y y)
    (values (eikonal.typesetting:layout-width layout)
            (eikonal.typesetting:layout-height layout))))

(defun render-document (document width height &key (x 10) (y 10) wrap-width)
  "把 DOCUMENT 画进位图。回答 (values pattern 画出的宽 画出的高 行高)。"
  (let (drawn-width drawn-height line-height)
    (let ((pattern
            (eikonal.clim.raster-image:with-output-to-rgba-pattern
                (stream :width width :height height)
              (setf line-height
                    (eikonal.clim:text-style-height
                     (eikonal.clim:medium-text-style stream) stream))
              (multiple-value-setq (drawn-width drawn-height)
                (paint-document document stream :x x :y y
                                :width (or wrap-width 800))))))
      (values pattern drawn-width drawn-height line-height))))

(defun count-colour (pattern predicate)
  (let ((array (climi::pattern-array pattern))
        (width (climi::pattern-width pattern))
        (height (climi::pattern-height pattern))
        (count 0))
    (dotimes (y height)
      (dotimes (x width)
        (when (funcall predicate (aref array y x))
          (incf count))))
    count))

(defun dark-p (pixel)
  (and (< (ldb (byte 8 16) pixel) 128)
       (< (ldb (byte 8 8) pixel) 128)
       (< (ldb (byte 8 0) pixel) 128)))

(defun red-p (pixel)
  (and (> (ldb (byte 8 16) pixel) 180)
       (< (ldb (byte 8 8) pixel) 100)
       (< (ldb (byte 8 0) pixel) 100)))

(defun yellow-p (pixel)
  (and (> (ldb (byte 8 16) pixel) 180)
       (> (ldb (byte 8 8) pixel) 180)
       (< (ldb (byte 8 0) pixel) 100)))

;;; ---------------------------------------------------------------------------
;;; 1. text-run：度量与绘制
;;; ---------------------------------------------------------------------------

(let ((document (make-document "abc"))
      (metrics nil)
      (stream-width nil))
  (multiple-value-bind (pattern drawn-width drawn-height line-height)
      (let (drawn-width drawn-height line-height)
        (let ((pattern
                (eikonal.clim.raster-image:with-output-to-rgba-pattern
                    (stream :width 200 :height 80)
                  (setf line-height
                        (eikonal.clim:text-style-height
                         (eikonal.clim:medium-text-style stream) stream))
                  (setf metrics
                        (multiple-value-list
                         (eikonal.editor.base:node-metrics
                          (node document 0) stream (empty-context))))
                  (setf stream-width (eikonal.clim:stream-string-width stream "abc"))
                  (multiple-value-setq (drawn-width drawn-height)
                    (paint-document document stream :x 10 :y 20 :width 180)))))
          (values pattern drawn-width drawn-height line-height)))
    (check "text-run 的 metrics 是 (宽 ascent descent)"
           (and (= (length metrics) 3)
                (plusp (first metrics))
                (plusp (second metrics)))
           (format nil "~s" metrics))
    (check "text-run 的宽就是流上量出来的宽"
           (= (first metrics) stream-width)
           (format nil "~s vs ~s" (first metrics) stream-width))
    (check "DRAW-DOCUMENT 的宽等于这一行的宽"
           (= drawn-width (first metrics))
           (format nil "~s vs ~s" drawn-width (first metrics)))
    (check "DRAW-DOCUMENT 的高是一个行高"
           (< (abs (- drawn-height line-height)) 0.01)
           (format nil "~s vs ~s" drawn-height line-height))
    (check "文本真的画出了墨迹"
           (plusp (count-colour pattern #'dark-p))
           (format nil "~d 个暗像素" (count-colour pattern #'dark-p)))))

;;; ---------------------------------------------------------------------------
;;; 2. 两行：换行按行高推进
;;; ---------------------------------------------------------------------------

(multiple-value-bind (pattern drawn-width drawn-height line-height)
    (render-document (make-document (format nil "ab~%cd")) 200 40 :x 10 :y 10)
  (check "两行文档的高是两倍行高"
         (< (abs (- drawn-height (* 2 line-height))) 0.01)
         (format nil "~s vs ~s" drawn-height (* 2 line-height)))
  (check "两行都画出了墨迹（上下两半都有暗像素）"
         (let* ((array (climi::pattern-array pattern))
                (width (climi::pattern-width pattern))
                (height (climi::pattern-height pattern))
                (top 0)
                (bottom 0))
           (dotimes (y height)
             (dotimes (x width)
               (when (dark-p (aref array y x))
                 (if (< y (/ height 2))
                     (incf top)
                     (incf bottom)))))
           (and (plusp top) (plusp bottom)))
         (format nil "宽 ~s" drawn-width)))

;;; ---------------------------------------------------------------------------
;;; 3. 注解：样式/颜色/底色按 span 生效
;;; ---------------------------------------------------------------------------

(let ((document (make-document "abcdef")))
  (eikonal.document:document-add-annotation
   document
   (eikonal.document:make-annotation
    (eikonal.document:make-document-position 0 1)
    (eikonal.document:make-document-position 0 4)
    (list :ink eikonal.clim:+red+ :background-ink eikonal.clim:+yellow+)))
  (let ((pattern (render-document document 240 80 :x 10 :y 20)))
    (check "注解的 :INK 画成红字"
           (plusp (count-colour pattern #'red-p))
           (format nil "~d 个红像素" (count-colour pattern #'red-p)))
    (check "注解的 :BACKGROUND-INK 填了底色"
           (plusp (count-colour pattern #'yellow-p))
           (format nil "~d 个黄像素" (count-colour pattern #'yellow-p)))))

;;; 同一段文本，用节点属性（而不是注解）给红色也必须生效。
(let* ((run (eikonal.document:make-text-run "red"
                                            :attributes (list :ink eikonal.clim:+red+)))
       (document (eikonal.document:make-simple-document :nodes (list run)))
       (pattern (render-document document 160 60 :x 10 :y 10)))
  (check "text-run 节点自己的属性也参与渲染"
         (plusp (count-colour pattern #'red-p))
         (format nil "~d 个红像素" (count-colour pattern #'red-p))))

;;; ---------------------------------------------------------------------------
;;; 4. line-break 与 inline-object
;;; ---------------------------------------------------------------------------

(check "line-break 不占宽、不占高（行推进由调用方做）"
       (equal (multiple-value-list
               (eikonal.editor.base:node-metrics
                (node (make-document (format nil "a~%b")) 1)
                nil (empty-context)))
              '(0 0 0)))

(let* ((object (eikonal.editor.base:make-box-object
                :name "red-box" :width 30 :height 20 :ascent 20
                :draw (lambda (stream x y ascent)
                        (declare (ignore ascent))
                        (eikonal.clim:draw-rectangle* stream x (- y 20)
                                                      (+ x 30) y
                                                      :filled t
                                                      :ink eikonal.clim:+red+))))
       (object-node (eikonal.document:make-inline-object object))
       (document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "a")
                               object-node
                               (eikonal.document:make-text-run "b"))))
       (metrics nil)
       (pattern nil)
       (drawn-width nil))
  (let ((text-metrics nil))
    (setf pattern
          (eikonal.clim.raster-image:with-output-to-rgba-pattern
              (stream :width 200 :height 80)
            (setf metrics
                  (multiple-value-list
                   (eikonal.editor.base:node-metrics object-node stream
                                                     (empty-context))))
            (setf text-metrics
                  (multiple-value-list
                   (eikonal.editor.base:node-metrics
                    (node document 0) stream (empty-context))))
            (multiple-value-setq (drawn-width)
              (paint-document document stream :x 10 :y 20 :width 180))))
    (check "inline-object 的 metrics 来自 INLINE-OBJECT-METRICS"
           (equal metrics '(30 20 0)) (format nil "~s" metrics))
    (check "document 里的行内对象被画出来"
           (plusp (count-colour pattern #'red-p))
           (format nil "~d 个红像素" (count-colour pattern #'red-p)))
    (check "一行的宽度把行内对象算进去"
           (and (plusp drawn-width)
                (> drawn-width (+ 30 (first text-metrics))))
           (format nil "~s" drawn-width))))

;;; ---------------------------------------------------------------------------
;;; 5. block：子节点竖着叠
;;; ---------------------------------------------------------------------------

(let* ((block (eikonal.document:make-block
               :stack
               (list (eikonal.document:make-text-run "ab")
                     (eikonal.document:make-line-break)
                     (eikonal.document:make-text-run "cd"))))
       (document (eikonal.document:make-simple-document :nodes (list block)))
       (metrics nil)
       (line-height nil))
  (eikonal.clim.raster-image:with-output-to-rgba-pattern
      (stream :width 200 :height 120)
    (setf line-height
          (eikonal.clim:text-style-height
           (eikonal.clim:medium-text-style stream) stream))
    (setf metrics
          (multiple-value-list
           (eikonal.editor.base:node-metrics block stream (empty-context)))))
  (check "block 的 metrics：宽取最大，高是各行之和"
         (and (plusp (first metrics))
              (= (second metrics) (* 2 line-height)))
         (format nil "~s vs 2x~s" metrics line-height))
  (let ((empty-line-block
          (eikonal.document:make-block
           :stack
           (list (eikonal.document:make-text-run "a")
                 (eikonal.document:make-line-break)
                 (eikonal.document:make-line-break)
                 (eikonal.document:make-text-run "b"))))
        (metrics nil))
    (eikonal.clim.raster-image:with-output-to-rgba-pattern
        (stream :width 200 :height 120)
      (setf metrics
            (multiple-value-list
             (eikonal.editor.base:node-metrics
              empty-line-block stream (empty-context)))))
    (check "block 里的连续 LINE-BREAK 算一行空行"
           (= (second metrics) (* 3 line-height))
           (format nil "~s vs 3x~s" metrics line-height)))
  (let ((result (multiple-value-list (render-document document 200 120))))
    (destructuring-bind (pattern width height line-height) result
      (check "DRAW-DOCUMENT 能排 block：宽高"
             (and (plusp width) (>= height (* 2 line-height)))
             (format nil "w=~s h=~s lh=~s" width height line-height))
      (check "DRAW-DOCUMENT 画出 block 的墨迹"
             (plusp (count-colour pattern #'dark-p))
             (format nil "~d" (count-colour pattern #'dark-p)))))
  (check "RENDER-NODE 能画 block（子节点竖排）"
         (let ((pattern
                 (eikonal.clim.raster-image:with-output-to-rgba-pattern
                     (stream :width 200 :height 120)
                   (eikonal.editor.base:render-node
                    block stream (empty-context) 10
                    (+ 10 (* 2 (eikonal.clim:text-style-height
                                (eikonal.clim:medium-text-style stream) stream)))))))
           (plusp (count-colour pattern #'dark-p)))))

;;; ---------------------------------------------------------------------------
;;; 5b. 软换行：给了 WIDTH 才换
;;; ---------------------------------------------------------------------------

(let* ((document (make-document
                  "one two three four five six seven eight nine ten eleven twelve"))
       (plain (multiple-value-list (render-document document 600 200)))
       (wrapped (multiple-value-list
                 (render-document document 600 200 :wrap-width 100))))
  (check "没有 WIDTH 时不换行：一行高"
         (= (third plain) (fourth plain))
         (format nil "h=~s lh=~s" (third plain) (fourth plain)))
  (check "给了 WIDTH 就按词换行：行数变多"
         (> (third wrapped) (fourth wrapped))
         (format nil "h=~s lh=~s" (third wrapped) (fourth wrapped)))
  (check "换行后的行宽不超过限制"
         (<= (second wrapped) 100)
         (format nil "w=~s" (second wrapped))))

(let* ((document (make-document
                  "supercalifragilisticexpialidocious-supercalifragilisticexpialidocious"))
       (wrapped (multiple-value-list
                 (render-document document 400 200 :wrap-width 80))))
  (check "比整行还宽的一个词按字符断"
         (> (third wrapped) (fourth wrapped))
         (format nil "h=~s lh=~s" (third wrapped) (fourth wrapped)))
  (check "按字符断后行宽仍不超过限制"
         (<= (second wrapped) 80)
         (format nil "w=~s" (second wrapped))))

;;; ---------------------------------------------------------------------------
;;; 6. 同一个 document 画两遍：像素/度量一致，document 不变
;;; ---------------------------------------------------------------------------

(let* ((document (make-document "same"))
       (revision (eikonal.document:document-revision document))
       (count (eikonal.document:document-node-count document)))
  (multiple-value-bind (first-pattern first-width first-height)
      (render-document document 200 80 :x 10 :y 10)
    (multiple-value-bind (second-pattern second-width second-height)
        (render-document document 200 80 :x 10 :y 10)
      (check "同一个 document 画两次，暗像素数相同"
             (= (count-colour first-pattern #'dark-p)
                (count-colour second-pattern #'dark-p))
             (format nil "~d vs ~d"
                     (count-colour first-pattern #'dark-p)
                     (count-colour second-pattern #'dark-p)))
      (check "同一个 document 画两次，度量相同"
             (and (= first-width second-width)
                  (= first-height second-height)))))
  (check "画两遍不改 document 的节点数与 revision"
         (and (= (eikonal.document:document-revision document) revision)
              (= (eikonal.document:document-node-count document) count))))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

(report-audit :label "Phase 3 渲染检查")
(if (zerop *failures*)
    (progn (format t "~&@@@ RENDER-NODES-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ RENDER-NODES-FAILED~%") (uiop:quit 1)))
