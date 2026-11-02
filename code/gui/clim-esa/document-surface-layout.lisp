;;; 布局缓存：typeset metrics、annotation key、layout 与内容高度。
;;; pane 类见 DOCUMENT-SURFACE.LISP。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 布局缓存
;;; ---------------------------------------------------------------------------

(defun document-surface-invalidate-layout (pane)
  "丢掉 PANE 的版面缓存；下一次 display / 命中测试重新量。"
  (setf (document-surface-pane-layout pane) nil
        (slot-value pane 'layout-document) nil
        (slot-value pane 'layout-revision) :none
        (slot-value pane 'layout-width) :none
        (slot-value pane 'layout-annotation-count) :none
        (slot-value pane 'layout-typeset-p) nil
        (slot-value pane 'layout-line-break) :none
        (slot-value pane 'layout-justify) :none
        (slot-value pane 'layout-cjk-spacing) :none
        ;; 度量缓存也一起丢：字号/字体/主题变了，旧的 metrics 对象会一直量回旧值。
        (slot-value pane 'typeset-metrics) nil)
  ;; 版面重排/换 session 后旧动画链作废；下一次显示重新登记并排时钟。
  (incf (document-surface-animation-generation pane))
  (setf (document-surface-animation-pending-p pane) nil
        (document-surface-animation-objects pane) nil)
  pane)

(defun document-surface-typeset-metrics (pane)
  (or (slot-value pane 'typeset-metrics)
      (setf (slot-value pane 'typeset-metrics) (make-clim-metrics pane))))

(defun %document-surface-annotation-key (document)
  "版面缓存用的注解指纹：位置变了就得重排（样式按 span 生效）。"
  (mapcar (lambda (annotation)
            (list (eikonal.document:document-position-index
                   (eikonal.document:annotation-start annotation))
                  (eikonal.document:document-position-offset
                   (eikonal.document:annotation-start annotation))
                  (eikonal.document:document-position-index
                   (eikonal.document:annotation-end annotation))
                  (eikonal.document:document-position-offset
                   (eikonal.document:annotation-end annotation))))
          (eikonal.document:document-annotations document)))

(defun document-surface-layout (pane)
  "PANE 的版面；document 身份 / revision / 宽度 / 注解指纹没变就复用上一次的。

版面量在内容原点（x = inset, y = 0）；滚动只改绘制原点，所以滚动一格不会重新排版。
document 身份也必须进缓存键：流式刷新会换一个 revision 仍为 0 的新 document，
只看 revision 会命中旧几何；注解决定样式，span 位置变了也要重排。
"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session))))
    (when document
      (let* ((revision (eikonal.document:document-revision document))
             (width (document-surface-wrap-width pane))
             (annotation-key (%document-surface-annotation-key document)))
        (if (and (document-surface-pane-layout pane)
                 (eq document (slot-value pane 'layout-document))
                 (eql revision (slot-value pane 'layout-revision))
                 (equal width (slot-value pane 'layout-width))
                 (equal annotation-key
                        (slot-value pane 'layout-annotation-count))
                 (eql *document-surface-line-break*
                      (slot-value pane 'layout-line-break))
                 (eql *document-surface-justify-p*
                      (slot-value pane 'layout-justify))
                 (eql *document-surface-cjk-spacing-p*
                      (slot-value pane 'layout-cjk-spacing)))
            (document-surface-pane-layout pane)
            (let ((layout
                    (eikonal.typesetting:typeset-document
                     document
                     (document-surface-typeset-metrics pane)
                     :width (or width 800)
                     :line-break *document-surface-line-break*
                     :justify *document-surface-justify-p*
                     :cjk-spacing *document-surface-cjk-spacing-p*
                     :paragraph-style (document-surface-paragraph-style pane))))
              (setf (document-surface-pane-layout pane) layout
                    (slot-value pane 'layout-document) document
                    (slot-value pane 'layout-revision) revision
                    (slot-value pane 'layout-width) width
                    (slot-value pane 'layout-typeset-p) t
                    (slot-value pane 'layout-annotation-count) annotation-key
                    (slot-value pane 'layout-line-break)
                    *document-surface-line-break*
                    (slot-value pane 'layout-justify)
                    *document-surface-justify-p*
                    (slot-value pane 'layout-cjk-spacing)
                    *document-surface-cjk-spacing-p*)
              layout))))))

(defun document-surface-content-height-for (layout)
  (+ (eikonal.typesetting:layout-height layout)
     (* 2 +document-surface-inset+)))

