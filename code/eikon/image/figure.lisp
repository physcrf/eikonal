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
   (%display-caption :initform nil :accessor figure-display-caption))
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

(defun figure-resolved-caption (object &key document index)
  "题注文字：编号由索引派生（图 2.1），没有索引时退化为纯题注。"
  (let* ((index (or index (and document (eikon-cross-reference-index document))))
         (entry (and index
                     (cross-reference-entry-by-identity
                      index (eikonal.document:document-object-identity object)))))
    (let ((caption (figure-caption object)))
      (cond
        (entry
         (let ((label (cross-reference-display-label entry)))
           (if (plusp (length caption))
               (format nil "~a  ~a" label caption)
               label)))
        ((plusp (length caption)) caption)
        (t "")))))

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

(defmethod api:inline-object-p ((object figure-object)) t)

(defmethod api:inline-object-metrics ((object figure-object) stream)
  (figure-metrics object stream))

(defmethod api:inline-object-typeset-box ((object figure-object)
                                          &key stream width document numbering
                                            metrics)
  "Figure box: image above, caption below; the box is painted by DRAW-INLINE-OBJECT."
  (declare (ignore width numbering))
  (let* ((caption (figure-resolved-caption object :document document)))
    (setf (figure-display-caption object) caption)
    (multiple-value-bind (box-width ascent depth)
        (figure-metrics object stream :metrics metrics)
      (eikonal.typesetting:make-hbox
       :width (max 0.0 box-width)
       :height (max 0.0 ascent)
       :depth (max 0.0 depth)))))

(defmethod api:draw-inline-object ((object figure-object) stream x y ascent)
  "Draw the image at the baseline, then the caption below it."
  (let* ((image (figure-image object))
         (caption (or (figure-display-caption object)
                      (figure-caption object))))
    (api:draw-inline-object image stream x y ascent)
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
                                   (+ y 4 (* size 0.75))))))))

(defmethod api:inline-object-presentation-type ((object figure-object))
  'figure-object)

(eikonal.clim:define-presentation-type figure-object () :inherit-from t)

(defmethod eikonal.typesetting:typeset-display-object-p ((object figure-object))
  (declare (ignore object))
  t)

(eikonal.page:define-page-operator 'figure :provider :eikonal.eikon)
