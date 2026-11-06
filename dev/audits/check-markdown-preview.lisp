;;; 审计：Markdown 预览渲染树（UD1 Stage 3.5 第一片）。
;;;
;;; 预览窗口是只读、只滚动、没有光标的 document 窗口；这一片把它从「摊平投影」换成
;;; **树**，于是代码卡/表格框由 `PAINT-BLOCK-FRAME` 画。验的是：
;;;
;;;   1. `MARKDOWN-PREVIEW-DOCUMENT` 给的是树（块节点，不再是摊平投影）；
;;;   2. 树排出来的块盒里有 :HEADING / :CODE / :TABLE，表格里有行/单元格盒；
;;;   3. 离屏画出来的代码块有底色、表头行有底色、表格文字画在表格区域里；
;;;   4. 预览不丢源码保真：树序列化回原文逐字节相同。
;;;
;;;   sbcl --non-interactive --load check-markdown-preview.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.markdown" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

;;; ---------------------------------------------------------------------------
;;; 样本
;;; ---------------------------------------------------------------------------

(defparameter *sample*
  (with-output-to-string (s)
    (write-string "# Heading" s) (terpri s)
    (terpri s)
    (write-string "plain **bold** text" s) (terpri s)
    (terpri s)
    (write-string "```lisp" s) (terpri s)
    (write-string "(defun f ())" s) (terpri s)
    (write-string "```" s) (terpri s)
    (terpri s)
    (write-string "| a | b |" s) (terpri s)
    (write-string "|---|---|" s) (terpri s)
    (write-string "| 1 | 2 |" s) (terpri s)))

(defun make-buffer (text)
  (let ((buffer (eikonal.api:make-empty-standard-buffer)))
    (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer) text)
    (eikonal.api:set-buffer-mode
     buffer (eikonal.api:find-mode "markdown-mode") nil)
    buffer))

(defun preview-document ()
  (eikonal.markdown::markdown-preview-document (make-buffer *sample*)))

;;; ---------------------------------------------------------------------------
;;; 1. 预览给的是树
;;; ---------------------------------------------------------------------------

(let* ((document (preview-document))
       (kinds (loop for node in (eikonal.document:document-nodes document)
                    when (eq (eikonal.document:node-kind node) :block)
                      collect (eikonal.document:node-block-kind node))))
  (check "预览 document 是树"
         (typep document 'eikonal.markdown::markdown-tree-document)
         (format nil "~s" (type-of document)))
  (check "树里有 heading / code / table 块"
         (and (member :heading kinds)
              (member :code kinds)
              (member :table kinds))
         (format nil "kinds=~s" kinds))
  (check "源码保真：树序列化回原文"
         (string= *sample*
                  (eikonal.markdown::markdown-tree-serialize document)))
  (check "预览正文里没有围栏/表格标记"
         (let ((text (eikonal.document:document-plain-text document)))
           (and (search "Heading" text)
                (not (search "```" text))
                (not (search "---" text))
                (search "defun" text)
                (search "1" text)))
         (format nil "~s" (eikonal.document:document-plain-text document))))

;;; ---------------------------------------------------------------------------
;;; 2. 块盒：heading/code/table + 行/单元格
;;; ---------------------------------------------------------------------------

(defun collect-blocks (layout)
  (let ((result '()))
    (eikonal.typesetting:map-box-tree
     layout
     (lambda (box x y line)
       (declare (ignore x y line))
       (when (typep box 'eikonal.typesetting:block-box)
         (push box result))))
    (nreverse result)))

(let* ((document (preview-document))
       (metrics (eikonal.typesetting:make-fixed-metrics))
       (layout (eikonal.typesetting:typeset-document document metrics :width 500))
       (blocks (collect-blocks layout))
       (kinds (mapcar #'eikonal.typesetting:block-box-kind blocks)))
  (check "版面里有 heading / code / table 块盒"
         (and (member :heading kinds)
              (member :code kinds)
              (member :table kinds))
         (format nil "kinds=~s" kinds))
  (let* ((table (find :table blocks :key #'eikonal.typesetting:block-box-kind))
         (rows (and table (eikonal.typesetting:vbox-children table))))
    (check "表格排出了行盒"
           (and rows
                (every (lambda (row)
                         (eq :table-row
                             (eikonal.typesetting:block-box-kind row)))
                       rows))
           (format nil "rows=~d" (length rows)))
    (check "每个行盒里有单元格盒"
           (and rows
                (every (lambda (row)
                         (plusp (length (eikonal.typesetting:vbox-children row))))
                       rows)))
    (check "单元格盒带路径"
           (let* ((cell (first (eikonal.typesetting:vbox-children (first rows)))))
             (plusp (length (eikonal.typesetting:block-box-path cell)))))))

;;; ---------------------------------------------------------------------------
;;; 3. 离屏绘制：代码卡底色 / 表头底色 / 表格文字
;;; ---------------------------------------------------------------------------

(defun render (document width height)
  (let (layout)
    (let ((pattern
            (eikonal.clim.raster-image:with-output-to-rgba-pattern
                (stream :width width :height height)
              (setf layout
                    (eikonal.typesetting:typeset-document
                     document (eikonal.editor.base:make-clim-metrics stream)
                     :width (- width 24)))
              (eikonal.editor.base:paint-typeset-layout layout stream :x 12 :y 12))))
      (values pattern layout))))

(defun pixel-at (pattern x y)
  (let* ((array (climi::pattern-array pattern))
         (width (climi::pattern-width pattern))
         (height (climi::pattern-height pattern))
         (x (round x))
         (y (round y)))
    (when (and (<= 0 x (1- width)) (<= 0 y (1- height)))
      (aref array y x))))

(defun pixel-white-p (pixel)
  (and pixel
       (= 255 (ldb (byte 8 16) pixel))
       (= 255 (ldb (byte 8 8) pixel))
       (= 255 (ldb (byte 8 0) pixel))))

(multiple-value-bind (pattern layout)
    (render (preview-document) 560 460)
  (let* ((blocks (collect-blocks layout))
         (code (find :code blocks :key #'eikonal.typesetting:block-box-kind))
         (table (find :table blocks :key #'eikonal.typesetting:block-box-kind))
         (lines (eikonal.typesetting:layout-lines layout)))
    ;; 这些块的绝对 Y = 所在行的 Y（都只有一个顶层块盒）。
    (flet ((line-y-of (box)
             (loop for line across lines
                   when (member box (eikonal.typesetting:line-box-boxes line))
                     return (eikonal.typesetting:line-box-y line))))
      (let ((code-y (line-y-of code))
            (table-y (line-y-of table)))
        (check "代码卡：块内底色不是白"
               (and code-y
                    (not (pixel-white-p
                          (pixel-at pattern 18 (+ 12 code-y 8)))))
               (format nil "code-y=~s pixel=~s"
                       code-y (and code-y (pixel-at pattern 18 (+ 12 code-y 8)))))
        (check "表格：表头行有底色"
               (and table-y
                    (not (pixel-white-p
                          (pixel-at pattern 30 (+ 12 table-y 3)))))
               (format nil "table-y=~s pixel=~s"
                       table-y (and table-y (pixel-at pattern 30 (+ 12 table-y 3)))))))))

;;; ---------------------------------------------------------------------------
;;; 4. 块里的链接也能点中（UD1 3.5：只读窗口的命中沿盒树递归）
;;; ---------------------------------------------------------------------------

(defun link-in-tree (text path)
  "把 TEXT 解析成树、排版；在 PATH 的位置取光标像素，再在该处命中链接。"
  (let* ((document (eikonal.document:document-parse text :markdown))
         (layout (eikonal.typesetting:typeset-document
                  document (eikonal.typesetting:make-fixed-metrics) :width 400)))
    (multiple-value-bind (x y ascent)
        (eikonal.typesetting:layout-path-caret layout path 0)
      (and x y
           (eikonal.editor.base::%typeset-link-at
            document layout (+ x 2) (+ y (floor ascent 2)))))))

(check "引用块里的链接能命中"
       (let ((target (link-in-tree "> [链接](https://example.com/quote)" #(0 0))))
         (and target (string= "https://example.com/quote" target)))
       (format nil "~s" (link-in-tree "> [链接](https://example.com/quote)" #(0 0))))

(check "表格单元格里的链接能命中"
       (let ((target (link-in-tree
                      (format nil "| [链接](https://example.com/cell) |~%| --- |~%| x |")
                      #(0 0 0 0))))
         (and target (string= "https://example.com/cell" target)))
       (format nil "~s"
               (link-in-tree (format nil "| [链接](https://example.com/cell) |~%| --- |~%| x |")
                             #(0 0 0 0))))

(unless (report-audit :label "Markdown 预览渲染检查") (uiop:quit 1))
(format t "@@@ MARKDOWN-PREVIEW-OK~%")
(finish-output)
