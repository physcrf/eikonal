;;; 审计：块内位置的 surface 换算（UD1 1.5 第三片 / Stage 4.1 前置）。
;;;
;;; 验的是带块版面上 `DOCUMENT-SURFACE-CARET-PIXELS` 与
;;; `DOCUMENT-SURFACE-POSITION-AT-PIXEL-POSITION` 走路径，扁平文档仍走扁平换算。
;;;
;;;   sbcl --non-interactive --load check-block-caret.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.markdown" :silent t))

(defun typeset (document)
  (eikonal.typesetting:typeset-document
   document (eikonal.typesetting:make-fixed-metrics) :width 400))

(defun surface-caret (layout position)
  (eikonal.editor.base::document-surface-caret-pixels
   nil layout
   (eikonal.document:document-position-index position)
   (eikonal.document:document-position-offset position)
   nil position))

;;; ---------------------------------------------------------------------------
;;; 1. 表格单元格里的位置：光标像素、像素反查
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:document-parse
                  (format nil "| a | bb |~%| --- | --- |~%| c | d |")
                  :markdown))
       (layout (typeset document))
       (path #(0 0 0 0))
       (position (eikonal.document:document-position-from-path document path 0)))
  (check "树文档：块内路径位置能构造"
         (and position (equalp path (eikonal.document:document-position-path position)))
         (format nil "~s" position))
  (check "带块版面被识别"
         (eikonal.editor.base::document-layout-has-blocks-p layout)))

(let* ((document (eikonal.document:document-parse
                  (format nil "| a | bb |~%| --- | --- |~%| c | d |")
                  :markdown))
       (layout (typeset document))
       (path #(0 0 0 0))
       (position (eikonal.document:document-position-from-path document path 0))
       (layout-x (nth-value 0 (eikonal.typesetting:layout-path-caret layout path 0)))
       (layout-y (nth-value 1 (eikonal.typesetting:layout-path-caret layout path 0)))
       (surface-x (nth-value 0 (surface-caret layout position)))
       (surface-y (nth-value 1 (surface-caret layout position))))
  (check "块内位置：光标像素与 LAYOUT-PATH-CARET 一致"
         (and surface-x surface-y
              (= surface-x (+ layout-x
                              eikonal.editor.base::+document-surface-inset+))
              (= surface-y layout-y))
         (format nil "surface=(~s ~s) layout=(~s ~s)"
                 surface-x surface-y layout-x layout-y)))

(let* ((document (eikonal.document:document-parse
                  (format nil "| a | bb |~%| --- | --- |~%| c | d |")
                  :markdown))
       (layout (typeset document))
       (path #(0 0 0 0))
       (position (eikonal.document:document-position-from-path document path 0))
       (surface-x (nth-value 0 (surface-caret layout position)))
       (surface-y (nth-value 1 (surface-caret layout position)))
       (ascent (nth-value 2 (surface-caret layout position)))
       (found (eikonal.editor.base::document-surface-position-at-pixel-position
               document layout (+ surface-x 2) (+ surface-y (floor ascent 2)))))
  (check "块内位置：像素反查回同一路径"
         (and found (equalp path (eikonal.document:document-position-path found)))
         (format nil "~s" (and found
                               (eikonal.document:document-position-path found)))))

;;; ---------------------------------------------------------------------------
;;; 2. 扁平文档：不误判、结果与 LAYOUT-CARET 一致
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:make-text-document "hello world"))
       (layout (typeset document))
       (position (eikonal.document:make-document-position 0 2)))
  (check "扁平文档：不误判成带块版面"
         (not (eikonal.editor.base::document-layout-has-blocks-p layout)))
  (multiple-value-bind (layout-x layout-y)
      (eikonal.typesetting:layout-caret layout position)
    (multiple-value-bind (x y)
        (surface-caret layout position)
      (check "扁平文档：光标像素与 LAYOUT-CARET 一致"
             (and x y
                  (= x (+ layout-x
                          eikonal.editor.base::+document-surface-inset+))
                  (= y layout-y))
             (format nil "surface=(~s ~s) layout=(~s ~s)" x y layout-x layout-y)))))

;;; ---------------------------------------------------------------------------
;;; 3. 选区：块里跨单元格的矩形（UD1 4.1 前置）
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:document-parse
                  (format nil "| a | bb |~%| --- | --- |~%| c | d |")
                  :markdown))
       (layout (typeset document))
       (start (eikonal.document:document-position-from-path
               document #(0 0 0 0) 0))
       (end (eikonal.document:document-position-from-path
             document #(0 0 1 0) 1))
       (rects (eikonal.typesetting:layout-selection-rects
               layout (eikonal.document:make-document-range start end))))
  (check "块内选区：跨单元格拆成多个矩形"
         (>= (length rects) 2)
         (format nil "~d 个" (length rects)))
  (check "块内选区：矩形按单元格左右排列、宽度为正"
         (let ((first-rect (first rects))
               (last-rect (car (last rects))))
           (and (plusp (third first-rect))
                (plusp (third last-rect))
                (>= (first last-rect) (first first-rect)))))
  (check "块内选区：矩形都在版面坐标里"
         (every (lambda (rect)
                  (and (>= (first rect) 0)
                       (>= (second rect) 0)
                       (plusp (third rect))
                       (plusp (fourth rect))))
                rects)))

;; 扁平文档：仍按行拆分（单行一段 = 一个矩形）。
(let* ((document (eikonal.document:make-text-document "hello world"))
       (layout (typeset document))
       (range (eikonal.document:make-document-range
               (eikonal.document:make-document-position 0 1)
               (eikonal.document:make-document-position 0 4)))
       (rects (eikonal.typesetting:layout-selection-rects layout range)))
  (check "扁平选区：一个矩形、宽 3 格"
         (and (= 1 (length rects))
              (= 24 (third (first rects))))
         (format nil "~s" rects)))

(unless (report-audit :label "块内位置检查") (uiop:quit 1))
(format t "@@@ BLOCK-CARET-OK~%")
(finish-output)
