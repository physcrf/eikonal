;;;; 排版与分页：把 document 变成一组 page。
;;;;
;;;; 先 `TYPESET-DOCUMENT`（宽度 = 内容宽）再 `PAGINATE`（页高 = 内容高）；只做
;;;; 行分页，块级分页/孤行寡行规则不在 EX1 范围（§6）。
(cl:in-package #:eikonal.export)

(defun export-style-context (stream &key (base-font-size tsclim:*typeset-base-font-size*))
  "导出用的 STYLE-CONTEXT：与 GUI 同一条规则（标题/粗斜体/行内代码/代码块行高）。"
  (lambda (node start end attributes)
    (tsclim:clim-style-context node start end attributes
                               :stream stream
                               :base-font-size base-font-size)))

(defun layout-document (document metrics &key (width 800) style-context
                                            (line-break :greedy) justify cjk-spacing
                                            equation-numbers)
  "按 WIDTH 排版 DOCUMENT。KEY 与 `TYPESET-DOCUMENT` 一致，供后端复用。"
  (ts:typeset-document document metrics
                       :width width
                       :style-context style-context
                       :line-break line-break
                       :justify justify
                       :cjk-spacing cjk-spacing
                       :equation-numbers equation-numbers))

(defun document-pages (document &key (page-size *default-page-size*) margins
                                    stream metrics style-context
                                    (line-break :greedy) justify cjk-spacing
                                    equation-numbers)
  "把 DOCUMENT 排成一页页，返回 page 列表（页码从 1 开始）。

STREAM 是量文字用的 CLIM 流/图页（PNG 后端传离屏设备的 sheet）；也可以直接给
METRICS。两者至少一个。"
  (multiple-value-bind (width height) (page-size page-size)
    (let* ((margins (normalize-margins margins))
           (top (first margins))
           (right (second margins))
           (bottom (third margins))
           (left (fourth margins))
           (content-width (- width left right))
           (content-height (- height top bottom)))
      (when (or (<= content-width 0) (<= content-height 0))
        (error 'export-error
               :message (format nil "页边距吃掉了内容区：页面 ~ax~a，边距 ~s"
                                width height margins)))
      (let ((metrics (or metrics
                         (and stream (tsclim:make-clim-metrics stream)))))
        (unless metrics
          (error 'export-error
                 :message "document-pages 需要 :stream 或 :metrics 来量文字"))
        (let* ((style-context (or style-context
                                  (and stream (export-style-context stream))))
               (layout (layout-document document metrics
                                        :width content-width
                                        :style-context style-context
                                        :line-break line-break
                                        :justify justify
                                        :cjk-spacing cjk-spacing
                                        :equation-numbers equation-numbers))
               (ts-pages (ts:paginate layout content-height)))
          (loop for ts-page in ts-pages
                for index from 1
                collect (make-page :index index
                                   :width width
                                   :height height
                                   :margins margins
                                   :layout layout
                                   :y0 (ts:page-y0 ts-page)
                                   :y1 (ts:page-y1 ts-page)
                                   :document document)))))))
