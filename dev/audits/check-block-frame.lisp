;;; 审计：块的外框/底色（UD1 Stage 3.2）。
;;;
;;; 验的是：`PAINT-BLOCK-FRAME` 把代码卡/引用条/表格框画在**子盒下面**，位置与块盒
;;; 一致；表格的表头行用表头底色、外框盖在表头之上；`PAINT-BOX` 递归时按块/单元格的
;;; X/Y 偏移画（嵌套块不会画回版面顶部）。
;;;
;;;   sbcl --non-interactive --load check-block-frame.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

;;; ---------------------------------------------------------------------------
;;; 合成文档：code / quote / table
;;; ---------------------------------------------------------------------------

(defun make-cell (text)
  (eikonal.document:make-block
   :table-cell (list (eikonal.document:make-text-run text))))

(defun make-row (&rest cells)
  (eikonal.document:make-block :table-row cells))

(defun make-blocks-document ()
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.document:make-block
                 :code (list (eikonal.document:make-text-run "code")))
                (eikonal.document:make-block
                 :quote (list (eikonal.document:make-text-run "quoted")))
                (eikonal.document:make-block
                 :table (list (make-row (make-cell "a") (make-cell "bb"))
                              (make-row (make-cell "ccc") (make-cell "d")))))))

(defun render-blocks (document width height)
  "把 DOCUMENT 画进位图；回答 (values pattern layout)。"
  (let (layout)
    (let ((pattern
            (eikonal.clim.raster-image:with-output-to-rgba-pattern
                (stream :width width :height height)
              (setf layout
                    (eikonal.typesetting:typeset-document
                     document
                     (eikonal.editor.base:make-clim-metrics stream)
                     :width (- width 20)))
              (eikonal.editor.base:paint-typeset-layout layout stream :x 10 :y 10))))
      (values pattern layout))))

;;; ---------------------------------------------------------------------------
;;; 像素工具
;;; ---------------------------------------------------------------------------

(defun pixel-at (pattern x y)
  (let* ((array (climi::pattern-array pattern))
         (width (climi::pattern-width pattern))
         (height (climi::pattern-height pattern)))
    (let ((x (round x)) (y (round y)))
      (when (and (<= 0 x (1- width)) (<= 0 y (1- height)))
        (aref array y x)))))

(defun pixel-white-p (pixel)
  (and pixel
       (= 255 (ldb (byte 8 16) pixel))
       (= 255 (ldb (byte 8 8) pixel))
       (= 255 (ldb (byte 8 0) pixel))))

(defun pixel-dark-p (pixel)
  (and pixel
       (< (ldb (byte 8 16) pixel) 160)
       (< (ldb (byte 8 8) pixel) 160)
       (< (ldb (byte 8 0) pixel) 160)))


(defun count-dark-pixels (pattern)
  (let* ((array (climi::pattern-array pattern))
         (height (array-dimension array 0))
         (width (array-dimension array 1))
         (count 0))
    (dotimes (y height count)
      (dotimes (x width)
        (when (pixel-dark-p (aref array y x))
          (incf count))))))

(defun make-tall-table-document ()
  "一张比视口高的表：12 行，layout 里是**一个** block-box。"
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.document:make-block
                 :table (loop for index below 12
                              collect (make-row
                                       (make-cell (format nil "row ~d" index))
                                       (make-cell "x")))))))

(defun render-clipped (document width height clip-y0 clip-y1 whole-lines)
  "把 DOCUMENT 按 CLIP-Y0..CLIP-Y1 裁着画进位图；WHOLE-LINES 透传给绘制。"
  (let (layout)
    (let ((pattern
            (eikonal.clim.raster-image:with-output-to-rgba-pattern
                (stream :width width :height height)
              (setf layout
                    (eikonal.typesetting:typeset-document
                     document (eikonal.typesetting:make-fixed-metrics)
                     :width 300))
              (eikonal.editor.base:paint-typeset-layout
               layout stream :x 10 :y 10
               :clip-y0 clip-y0 :clip-y1 clip-y1
               :whole-lines whole-lines))))
      (values pattern layout))))

;;; ---------------------------------------------------------------------------
;;; 1. 三种块的外框
;;; ---------------------------------------------------------------------------

(multiple-value-bind (pattern layout)
    (render-blocks (make-blocks-document) 420 420)
  (let* ((lines (eikonal.typesetting:layout-lines layout))
         (code-line (aref lines 0))
         (quote-line (aref lines 1))
         (table-line (aref lines 2))
         (code (first (eikonal.typesetting:line-box-boxes code-line)))
         (quote (first (eikonal.typesetting:line-box-boxes quote-line)))
         (table (first (eikonal.typesetting:line-box-boxes table-line)))
         (code-y (+ 10 (eikonal.typesetting:line-box-y code-line)))
         (quote-y (+ 10 (eikonal.typesetting:line-box-y quote-line)))
         (table-y (+ 10 (eikonal.typesetting:line-box-y table-line))))
    (check "代码块：块盒 kind 是 :code"
           (eq :code (eikonal.typesetting:block-box-kind code)))
    (check "代码块：底色画出来了（块内左上不是白）"
           (not (pixel-white-p (pixel-at pattern (+ 10 6) (+ code-y 6))))
           (format nil "pixel=~s" (pixel-at pattern (+ 10 6) (+ code-y 6))))
    (check "代码块：框外仍是白"
           (pixel-white-p (pixel-at pattern 2 2)))
    (check "引用：左侧强调条画出来了"
           (not (pixel-white-p (pixel-at pattern (+ 10 1)
                                         (+ quote-y (floor (eikonal.typesetting:box-height quote) 2)))))
           (format nil "height=~s" (eikonal.typesetting:box-height quote)))
    (check "表格：左侧强调条画出来了"
           (not (pixel-white-p (pixel-at pattern (+ 10 1)
                                         (+ table-y (floor (eikonal.typesetting:box-height table) 2))))))
    (check "表格：表头行有底色"
           (not (pixel-white-p (pixel-at pattern (+ 10 30) (+ table-y 4))))
           (format nil "pixel=~s" (pixel-at pattern (+ 10 30) (+ table-y 4)))))
  ;; 嵌套绘制：表格的单元格文字确实画在表格下面，而不是画回版面顶部。
  (let* ((lines (eikonal.typesetting:layout-lines layout))
         (table-line (aref lines 2))
         (table-y (+ 10 (eikonal.typesetting:line-box-y table-line)))
         (top-area-dark 0)
         (table-area-dark 0)
         (array (climi::pattern-array pattern)))
    (dotimes (y (climi::pattern-height pattern))
      (dotimes (x (climi::pattern-width pattern))
        (when (pixel-dark-p (aref array y x))
          (if (< y table-y)
              (incf top-area-dark)
              (incf table-area-dark)))))
    ;; 顶部那一带本来就有代码/引用的文字；这里只要求表格带里**有**表格自己的
    ;; 文字（161 个暗像素），而不是整块被画到版面顶部。
    (check "表格文字画在表格区域内（没有画回顶部）"
           (> table-area-dark 50)
           (format nil "top=~d table=~d" top-area-dark table-area-dark))))

;;; ---------------------------------------------------------------------------
;;; 2. 代码卡抬头：有语言标签时画一条抬头带
;;; ---------------------------------------------------------------------------

(defun render-boxes (layout)
  (let (pattern)
    (setf pattern
          (eikonal.clim.raster-image:with-output-to-rgba-pattern
              (stream :width 320 :height 200)
            (eikonal.editor.base:paint-typeset-layout layout stream :x 10 :y 10)))
    pattern))

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-block
                                :code (list (eikonal.document:make-text-run "x"))
                                :attributes '(:language "lisp")))))
       (layout (eikonal.typesetting:typeset-document
                document (eikonal.typesetting:make-fixed-metrics) :width 300))
       (line (aref (eikonal.typesetting:layout-lines layout) 0))
       (box (first (eikonal.typesetting:line-box-boxes line)))
       (pattern (render-boxes layout))
       (x (+ 10 (eikonal.typesetting:box-x box) 6))
       (top (+ 10 (eikonal.typesetting:line-box-y line))))
  (check "代码块盒带语言"
         (equal "lisp" (eikonal.typesetting:block-box-language box)))
  (check "代码卡抬头带画出来了（抬头与正文底色不同）"
         (let ((header (pixel-at pattern x (+ top 6)))
               (body (pixel-at pattern x (+ top (- (eikonal.typesetting:box-height box) 5)))))
           (and header body (not (equal header body))))
         (format nil "header=~s body=~s"
                 (pixel-at pattern x (+ top 6))
                 (pixel-at pattern x (+ top (- (eikonal.typesetting:box-height box) 5))))))

;;; ---------------------------------------------------------------------------
;;; 回归：whole-lines 不能把比视口高的块整块跳过
;;; ---------------------------------------------------------------------------
;;;
;;; 聊天转录的 whole-lines 会跳过「底边超过 clip-y1」的行，避免末行残线。整张表格
;;; 在 layout 里是一行（一个 block-box），旧判据要求整行放得下，于是比视口高的表格
;;; 永远不画：空间不够整块空白、够了才冒出来（用户 2026-11-10 报的）。

(let* ((document (make-tall-table-document))
       (clipped (render-clipped document 320 100 0 60 t))
       (partial (count-dark-pixels clipped))
       (full (count-dark-pixels (render-clipped document 320 320 0 400 t))))
  (check "比视口高的表格仍画出可见部分（whole-lines 不整块跳过）"
         (plusp partial)
         (format nil "dark=~d" partial))
  (check "整表放得下时照常画"
         (plusp full)
         (format nil "dark=~d" full)))

(unless (report-audit :label "块框绘制检查") (uiop:quit 1))
(format t "@@@ BLOCK-FRAME-OK~%")
(finish-output)
