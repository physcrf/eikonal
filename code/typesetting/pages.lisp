;;;; 分页：在已排好的 layout 上按页高切行，不改变编辑滚动语义。
;;;;
;;;; 分页必须用**行的绝对 Y** 判断，不能把行高累加起来当页高：块间距写在下一行的
;;;; `LINE-BOX-Y` 里，不在 `BOX-HEIGHT` 里。旧实现只累加行高，于是页的 `Y1` 落在
;;;; 最后一行的上方；导出按 [Y0, Y1) 裁行时，页尾几行既不属于本页也不属于下一页，
;;;; 直接丢了（EX1.2 多页实测：页 1 `Y1=726`，下一页 `Y0=879`，775/827 两行无页可归）。
(cl:in-package #:eikonal.typesetting)

(defstruct page
  (index 0 :type integer)
  (start-line 0 :type integer)
  (end-line 0 :type integer)
  (y0 0 :type real)
  (y1 0 :type real))

(defun paginate (layout page-height)
  "按 PAGE-HEIGHT 把 LAYOUT 的行切成 page 列表；行不拆，超高行独占一页。

页区间是 [Y0, Y1]：Y0 是本页第一行的 Y，Y1 是本页最后一行的底边
（`Y + BOX-HEIGHT`）。块间距造成的空档不属于任何页（那里没有行），所以相邻页的
Y1 与下一页 Y0 之间可能有一段空白；**不会重叠**，每行恰好属于一页。"
  (let* ((lines (layout-lines layout))
         (line-count (length lines))
         (page-height (max 1.0 page-height))
         (pages '()))
    (when (zerop line-count)
      (return-from paginate
        (list (make-page :index 0 :start-line 0 :end-line 0 :y0 0 :y1 0))))
    (let ((start 0))
      (loop while (< start line-count)
            do (let* ((first-line (aref lines start))
                      (y0 (line-box-y first-line))
                      (end start)
                      (bottom y0))
                 (loop while (< end line-count)
                       do (let* ((line (aref lines end))
                                 (line-bottom (+ (line-box-y line)
                                                 (box-height line))))
                            (when (and (> end start)
                                       (> (- line-bottom y0) page-height))
                              (return))
                            (setf bottom line-bottom)
                            (incf end)
                            ;; 超高行（或刚好填满一页）独占本页，不再塞下一行。
                            (when (>= (- bottom y0) page-height)
                              (return))))
                 (push (make-page :index (length pages)
                                  :start-line start :end-line end
                                  :y0 y0 :y1 bottom)
                       pages)
                 (setf start end))))
    (nreverse pages)))

(defun layout-page-at-line (pages line)
  (find-if (lambda (page) (< (page-start-line page) (1+ line)
                             (1+ (page-end-line page))))
           pages))

(defun layout-page-at-y (pages y)
  (find-if (lambda (page) (<= (page-y0 page) y (page-y1 page))) pages))
