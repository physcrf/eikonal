;;;; figure.lisp --- 图对象（XR1 X3）。
;;;;
;;;; 图 = 图片 + 题注 + label，作为 display 对象独占一行（编辑器里不做浮动体；
;;;; PDF 的浮动是导出时的事）。编号由引用索引按 style 的 :cross-references 派生，
;;;; 不在对象里存号；题注文字在排版时写入 %DISPLAY-CAPTION 供绘制复用。
(in-package #:eikonal.eikon)

(defclass figure-object ()
  ((%image :initarg :image :reader figure-image)
   (%caption :initarg :caption :initform "" :accessor figure-caption)
   (%label :initarg :label :initform nil :accessor figure-label)
   (%display-caption :initform nil :accessor figure-display-caption)
   ;; 折行后的题注行（排版时按可用宽算好，绘制复用），以及行高/行距。
   (%caption-lines :initform nil :accessor figure-caption-lines)
   (%caption-ascent :initform 0 :accessor figure-caption-ascent)
   (%caption-descent :initform 0 :accessor figure-caption-descent)
   (%caption-step :initform 0 :accessor figure-caption-step))
  (:documentation "An image with a caption and a serialization label."))

(defmethod eikonal.document:document-object-reference-kind ((object figure-object))
  (declare (ignore object))
  :figure)

(defmethod eikonal.document:document-object-label ((object figure-object))
  (figure-label object))

(defmethod (setf eikonal.document:document-object-label) (value (object figure-object))
  (setf (figure-label object) value))

(defmethod eikonal.document:document-object-caption ((object figure-object))
  (figure-caption object))

(defun %figure-image (source &key width max-width)
  "SOURCE 是 IMAGE-OBJECT 时直接复用；否则按路径/字节造一个。

IMG1：figure 不再只认路径/字节，PDF/SVG/DSL 的 image-object 都能进来。"
  (if (typep source 'eikonal.image:image-object)
      (progn
        (when width (setf (eikonal.image:image-object-width source) width))
        (when max-width
          (setf (eikonal.image:image-object-max-width source) max-width))
        source)
      (eikonal.image:make-image source :width width :max-width max-width)))

(defun make-figure (source &key caption label width max-width)
  "A figure from SOURCE (path/bytes or an IMAGE-OBJECT), with CAPTION and LABEL."
  (make-instance 'figure-object
                 :image (%figure-image source :width width :max-width max-width)
                 :caption (or caption "")
                 :label (cross-reference-normalize-label label)))

(defun figure (source &key caption label width max-width)
  "Page operator and script constructor for a figure (see MAKE-FIGURE)."
  (make-figure source :caption caption :label label
                       :width width :max-width max-width))

;;; ---------------------------------------------------------------------------
;;; 可编辑题注：旧 figure-object ↔ figure block
;;; ---------------------------------------------------------------------------

(defmethod figure-object-node ((object figure-object))
  "旧页面的 figure-object 展开成图片块：图片节点 + 可编辑的题注文本块。"
  (make-figure-block-node (figure-image object)
                          (figure-label object)
                          (figure-caption object)))

(defun %figure-block-page-caption (caption-block)
  "把题注块页面元素的纯文字孩子拼成字符串；有样式/行内对象就返回 NIL。"
  (let ((pieces '()))
    (dolist (child (getf (rest caption-block) :children))
      (cond
        ((stringp child) (push child pieces))
        ((eq child :line) (push (string #\Newline) pieces))
        (t (return-from %figure-block-page-caption nil))))
    (apply #'concatenate 'string (nreverse pieces))))

(defun %figure-block-page-label-only-p (attributes)
  "图片块的属性只有 :LABEL（或没有）；别的属性不能折回旧 figure-object。"
  (loop for (key value) on attributes by #'cddr
        always (and (eq key :label)
                    (or (null value) (stringp value)))))

(defmethod figure-block-page-object ((kind (eql :figure)) element)
  "纯文字题注的 figure block 页面元素 → 旧式 figure-object；不适合就给 NIL。

写端借此保留旧页面的 `(figure … :caption "…")` 写法。题注里有样式、行内对象、
换行以外的块等不能塞进字符串的内容时，返回 NIL，写端继续写块形式。"
  (when (and (eikonal.page:block-page-element-p element)
             (eq (getf (rest element) :kind) :figure))
    (let ((children (getf (rest element) :children))
          (attributes (getf (rest element) :attributes)))
      (when (and (= (length children) 2)
                 (%figure-block-page-label-only-p attributes))
        (let ((image (first children))
              (caption-block (second children))
              (label (getf attributes :label)))
          (when (and (typep image 'eikonal.image:image-object)
                     (eikonal.page:block-page-element-p caption-block)
                     (eq (getf (rest caption-block) :kind) :figure-caption)
                     (null (getf (rest caption-block) :attributes)))
            (let ((caption (%figure-block-page-caption caption-block)))
              (when caption
                (make-instance 'figure-object
                               :image image
                               :caption caption
                               :label (cross-reference-normalize-label label))))))))))

(defmethod print-object ((object figure-object) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~@[~a ~]\"~a\""
            (figure-label object)
            (figure-caption object))))

(defmethod make-load-form ((object figure-object) &optional environment)
  (declare (ignore environment))
  (let* ((image (figure-image object))
         (format (eikonal.image:image-object-format image)))
    `(eikonal.eikon:figure
      (eikonal.image:image
       ,(api:document-value-form (eikonal.image:image-object-source image))
       :format ,(api:document-value-form format)
       ,@(when (eq format :pdf)
           (list :page (eikonal.image:image-object-page image)))
       ,@(when (eikonal.image:image-object-alt image)
           (list :alt (api:document-value-form
                       (eikonal.image:image-object-alt image))))
       ,@(when (eikonal.image:image-object-width image)
           (list :width (eikonal.image:image-object-width image)))
       ,@(when (eikonal.image:image-object-max-width image)
           (list :max-width
                 (eikonal.image:image-object-max-width image))))
      :caption ,(figure-caption object)
      :label ,(figure-label object))))

(defmethod api:document-object-kind ((object figure-object))
  :figure)

(api:register-document-object-kind :figure :package "eikonal.eikon"
                                         :capability :inline.object
                                         :documentation "图：图片 + 题注 + label。")

;;; ---------------------------------------------------------------------------
;;; Rendering
;;; ---------------------------------------------------------------------------

(defun %figure-caption-entry (object document index)
  "OBJECT（旧 figure-object 或新 figure block）在索引里的条目。"
  (let ((index (or index (and document (eikon-cross-reference-index document)))))
    (and index
         (cond
           ((typep object 'figure-object)
            (cross-reference-entry-by-identity
             index (eikonal.document:document-object-identity object)))
           ((figure-block-p object)
            (cross-reference-entry-by-node index object))))))

(defun %figure-caption-text (object)
  "OBJECT 的题注内容（不含编号/前缀）。"
  (cond
    ((typep object 'figure-object) (figure-caption object))
    ((figure-block-p object) (or (figure-block-caption-text object) ""))
    (t "")))

(defun figure-resolved-caption (object &key document index)
  "题注文字：编号由索引派生（图 2.1），没有索引时退化为纯题注。

OBJECT 可以是旧式 figure-object，也可以是含可编辑题注块的 figure block。
题注前缀可来自 style 的 :CROSS-REFERENCES 图项 :CAPTION-FORMAT（~a 处填编号），
例如 numeric 的 \"FIG. ~a.\"；没有时用 CROSS-REFERENCE-DISPLAY-LABEL。"
  (let* ((index (or index (and document (eikon-cross-reference-index document))))
         (entry (%figure-caption-entry object document index))
         (caption (%figure-caption-text object)))
    (cond
      (entry
       (let* ((style (and document
                          (ignore-errors (eikon-document-style document))))
              (label (cross-reference-caption-label entry style)))
         (if (plusp (length caption))
             (format nil "~a  ~a" label caption)
             label)))
      ((plusp (length caption)) caption)
      (t ""))))

(defun figure-caption-metrics (object stream metrics)
  "Values (CAPTION WIDTH ASCENT DESCENT), measured by METRICS or STREAM."
  (let* ((text (or (figure-display-caption object)
                   (figure-caption object)))
         (size (or (ignore-errors
                     (eikonal.clim:text-style-size
                      (eikonal.clim:medium-text-style stream)))
                   10)))
    (if metrics
        (multiple-value-bind (width ascent descent)
            (eikonal.typesetting:measure-run metrics nil text)
          (values text width ascent descent))
        (values text
                (or (ignore-errors
                      (eikonal.clim:stream-string-width stream text))
                    (* size (length text) 0.5))
                (* size 0.75)
                (* size 0.25)))))

(defun figure-metrics (object stream &key metrics document)
  "Values (WIDTH ASCENT DESCENT) for the figure including its caption."
  (declare (ignore document))
  (multiple-value-bind (image-width image-ascent image-depth)
      (api:inline-object-metrics (figure-image object) stream)
    (multiple-value-bind (text caption-width caption-ascent caption-descent)
        (figure-caption-metrics object stream metrics)
      (declare (ignore text))
      (let ((caption-height (+ caption-ascent caption-descent 4)))
        (values (max image-width caption-width)
                (+ image-ascent)
                (+ image-depth caption-height))))))

(defun figure-wrap-caption (text measure wrap)
  "贪心按空白把 TEXT 折成不超过 WRAP 的行，返回 ((行 . 宽) ...)。

  MEASURE 量字符串宽；WRAP 不是正数时不折。单词比 WRAP 还宽就让它独占一行。"
  (let ((lines '())
        (current '())
        (current-width 0)
        (wrap-p (and (realp wrap) (plusp wrap))))
    (dolist (segment (loop with start = 0
                           for newline = (position #\Newline text :start start)
                           collect (subseq text start (or newline (length text)))
                           while newline
                           do (setf start (1+ newline))))
      (setf current '() current-width 0)
      (loop for s = 0 then (1+ j)
            for j = (position-if (lambda (c)
                                   (or (char= c #\Space) (char= c #\Tab)))
                                 segment :start s)
            for word = (subseq segment s (or j (length segment)))
            when (plusp (length word))
              do (let ((width (or (funcall measure word) 0))
                       (space (if current (or (funcall measure " ") 0) 0)))
                   (cond ((null current)
                          (setf current (list word) current-width width))
                         ((and wrap-p (<= (+ current-width space width) wrap))
                          (push word current)
                          (setf current-width (+ current-width space width)))
                         (t
                          (push (cons (format nil "~{~a~^ ~}" (nreverse current))
                                      current-width)
                                lines)
                          (setf current (list word) current-width width))))
            while j)
      (when current
        (push (cons (format nil "~{~a~^ ~}" (nreverse current)) current-width)
              lines)))
    (nreverse lines)))

(defun figure-caption-layout (object stream metrics width)
  "在可用宽 WIDTH 内折题注；values (LINES WIDTH ASCENT DESCENT STEP)。

  LINES 是 ((行 . 宽) ...)。不再折的时候只有一行 —— 修复前图题注永远是一行，
  比版心宽就被窗格裁掉（用户 2026-12-16 报「图片的 caption 不换行」）。"
  (let* ((text (or (figure-display-caption object) ""))
         (size (or (ignore-errors
                     (eikonal.clim:text-style-size
                      (eikonal.clim:medium-text-style stream)))
                   10))
         (measure (if metrics
                      (lambda (string)
                        (eikonal.typesetting:measure-run metrics nil string))
                      (lambda (string)
                        (or (ignore-errors
                              (eikonal.clim:stream-string-width stream string))
                            (* size (length string) 0.5)))))
         (lines (when (plusp (length text))
                  (figure-wrap-caption text measure width)))
         (line-width (reduce #'max lines :key #'cdr :initial-value 0)))
    (multiple-value-bind (run-width ascent descent)
        (if metrics
            (eikonal.typesetting:measure-run metrics nil "Ag")
            (values (* size 0.5) (* size 0.75) (* size 0.25)))
      (declare (ignore run-width))
      (values lines line-width ascent descent (+ ascent descent 2)))))

(defmethod api:inline-object-p ((object figure-object)) t)

(defmethod api:inline-object-metrics ((object figure-object) stream)
  (figure-metrics object stream))

(defmethod api:inline-object-typeset-box ((object figure-object)
                                          &key stream width document numbering
                                            metrics)
  "Figure box: image above, wrapped caption below; painted by DRAW-INLINE-OBJECT."
  (declare (ignore numbering))
  (let* ((caption (figure-resolved-caption object :document document)))
    (setf (figure-display-caption object) caption)
    (multiple-value-bind (image-width image-ascent image-depth)
        (api:inline-object-metrics (figure-image object) stream)
      (multiple-value-bind (lines caption-width caption-ascent caption-descent caption-step)
          (figure-caption-layout object stream metrics width)
        (setf (figure-caption-lines object) (mapcar #'car lines)
              (figure-caption-ascent object) caption-ascent
              (figure-caption-descent object) caption-descent
              (figure-caption-step object) caption-step)
        (let* ((line-count (length lines))
               (caption-height (if (plusp line-count)
                                   (+ 4 (* (1- line-count) caption-step)
                                      caption-ascent caption-descent)
                                   0)))
          (eikonal.typesetting:make-hbox
           :width (max 0.0 (max image-width caption-width))
           :height (max 0.0 image-ascent)
           :depth (max 0.0 (+ image-depth caption-height))))))))

(defmethod api:draw-inline-object ((object figure-object) stream x y ascent)
  "Draw the image at the baseline, then the caption lines below it."
  (let* ((image (figure-image object))
         (lines (figure-caption-lines object))
         (caption-ascent (figure-caption-ascent object))
         (step (max 1 (figure-caption-step object))))
    (api:draw-inline-object image stream x y ascent)
    (cond
      (lines
       (eikonal.clim:with-drawing-options
           (stream :text-style (eikonal.clim:medium-text-style stream)
                   :ink eikonal.clim:+black+)
         (loop for line in lines
               for i from 0
               do (eikonal.clim:draw-text* stream line x
                                           (+ y 4 caption-ascent (* i step))))))
      (t
       (let ((caption (or (figure-display-caption object)
                          (figure-caption object))))
         (when (plusp (length caption))
           (let ((size (or (ignore-errors
                            (eikonal.clim:text-style-size
                             (eikonal.clim:medium-text-style stream)))
                           10)))
             (eikonal.clim:with-drawing-options
                 (stream :text-style (eikonal.clim:medium-text-style stream)
                         :ink eikonal.clim:+black+)
               (eikonal.clim:draw-text* stream caption
                                        x
                                        (+ y 4 (* size 0.75)))))))))))

(defmethod api:inline-object-presentation-type ((object figure-object))
  'figure-object)

(eikonal.clim:define-presentation-type figure-object () :inherit-from t)

(defmethod eikonal.typesetting:typeset-display-object-p ((object figure-object))
  (declare (ignore object))
  t)

(eikonal.page:define-page-operator 'figure :provider :eikonal.eikon)
