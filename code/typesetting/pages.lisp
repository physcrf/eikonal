;;;; 分页：在已排好的 layout 上按页高切行，不改变编辑滚动语义。
(cl:in-package #:eikonal.typesetting)

(defstruct page
  (index 0 :type integer)
  (start-line 0 :type integer)
  (end-line 0 :type integer)
  (y0 0 :type real)
  (y1 0 :type real))

(defun paginate (layout page-height)
  "按 PAGE-HEIGHT 把 LAYOUT 的行切成 page 列表；行不拆，超高行独占一页。"
  (let* ((lines (layout-lines layout))
         (page-height (max 1.0 page-height))
         (pages '())
         (start 0)
         (y 0.0)
         (current 0.0))
    (labels ((flush (end y1)
               (when (< start end)
                 (push (make-page :index (length pages)
                                  :start-line start :end-line end
                                  :y0 y :y1 y1)
                       pages)
                 (setf start end y y1 current 0.0))))
      (loop for line across lines
            for index from 0
            for height = (box-height line)
            do (cond
                 ((and (> current 0) (> (+ current height) page-height))
                  (flush index (+ y current))
                  (setf current height
                        y (line-box-y line)))
                 (t
                  (incf current height)))
               (when (> current page-height)
                 (flush (1+ index) (+ (line-box-y line) height))))
      (flush (length lines) (+ y current)))
    (when (null pages)
      (push (make-page :index 0 :start-line 0 :end-line 0 :y0 0 :y1 0) pages))
    (nreverse pages)))

(defun layout-page-at-line (pages line)
  (find-if (lambda (page) (< (page-start-line page) (1+ line)
                             (1+ (page-end-line page))))
           pages))

(defun layout-page-at-y (pages y)
  (find-if (lambda (page) (<= (page-y0 page) y (page-y1 page))) pages))
