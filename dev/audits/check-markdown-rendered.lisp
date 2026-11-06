;;; 审计：Markdown 只读渲染视图（UD1 Stage 3.5 / 4.4 的树 surface 第一步）。
;;;
;;; 验的是 `com-markdown-view-rendered` 背后那套 session：树 document + 只读 +
;;; path 光标/命中，以及渲染出来的块框（代码卡底色）。
;;;
;;;   sbcl --non-interactive --load check-markdown-rendered.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.markdown" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defparameter *sample*
  (format nil "# H~%~%```lisp~%(a)~%```~%~%| x | y |~%|---|---|~%| 1 | 2 |~%"))

(defun session-document ()
  (eikonal.document:document-parse *sample* :markdown))

(defun make-rendered-session ()
  (eikonal.base:make-document-session
   (session-document)
   :mode (eikonal.api:find-mode "markdown-mode")
   :backend :tree
   :read-only t))

(let* ((session (make-rendered-session))
       (document (eikonal.base:session-document session)))
  (check "渲染视图 session：tree backend"
         (eq :tree (eikonal.base:session-backend session)))
  (check "渲染视图 session：只读"
         (eikonal.base:session-read-only-p session))
  (check "渲染视图 document：是树"
         (typep document 'eikonal.markdown::markdown-tree-document)
         (format nil "~s" (type-of document)))
  (check "渲染视图 document：有代码块"
         (some (lambda (node)
                 (and (eq (eikonal.document:node-kind node) :block)
                      (eq (eikonal.document:node-block-kind node) :code)))
               (eikonal.document:document-nodes document)))
  (check "渲染视图 session：编辑被拒绝"
         (handler-case
             (progn
               (eikonal.base:session-edit
                session :insert-text
                :range (eikonal.document:make-document-range
                        (eikonal.document:make-document-position 0 0)
                        (eikonal.document:make-document-position 0 0))
                :nodes "X")
               nil)
           (error () t)))
  (check "渲染视图命令已登记"
         (and (fboundp 'eikonal.markdown::com-markdown-view-rendered)
              (fboundp 'eikonal.markdown::markdown-view-rendered))))

;;; 渲染：块框画出来（代码卡底色）。
(let* ((session (make-rendered-session))
       (document (eikonal.base:session-document session))
       (layout (eikonal.typesetting:typeset-document
                document (eikonal.typesetting:make-fixed-metrics) :width 400))
       (pattern (eikonal.clim.raster-image:with-output-to-rgba-pattern
                    (stream :width 440 :height 320)
                  (let ((eikonal.typesetting:*paint-block-frames* t))
                    (eikonal.editor.base:paint-typeset-layout
                     layout stream :x 10 :y 10))))
       (array (climi::pattern-array pattern)))
  (check "渲染视图：画出了块（非白像素）"
         (loop for y below (climi::pattern-height pattern)
               thereis (loop for x below (climi::pattern-width pattern)
                             thereis (not (equal (aref array y x)
                                                 #xFFFFFFFF)))))
  (check "渲染视图：代码卡有底色"
         (let ((code (find-if
                      (lambda (line)
                        (some (lambda (box)
                                (eq :code (eikonal.typesetting:block-box-kind box)))
                              (eikonal.typesetting:line-box-boxes line)))
                      (eikonal.typesetting:layout-lines layout))))
           (and code
                (let* ((box (first (eikonal.typesetting:line-box-boxes code)))
                       (pixel (aref array
                                    (round (+ 10 (eikonal.typesetting:line-box-y code)
                                              6))
                                    (round (+ 10 (eikonal.typesetting:box-x box) 6)))))
                  (not (equal pixel #xFFFFFFFF))))))

  ;; 表格单元格里的路径位置：只读也能算光标像素、也能命中回路径。
  (let* ((document (eikonal.base:session-document session))
         (layout (eikonal.typesetting:typeset-document
                  document (eikonal.typesetting:make-fixed-metrics) :width 400))
         (table-index (position-if
                       (lambda (node)
                         (and (eq (eikonal.document:node-kind node) :block)
                              (eq (eikonal.document:node-block-kind node) :table)))
                       (eikonal.document:document-nodes document)))
         (path (vector table-index 0 1 0))
         (position (eikonal.document:document-position-from-path document path 0)))
    (multiple-value-bind (x y ascent)
        (eikonal.typesetting:layout-path-caret layout path 0)
      (check "渲染视图：表格单元格有光标像素"
             (and x y (plusp ascent)))
      ;; 命中函数按窗格坐标收（内部减 inset），版面坐标要加上 10。
      (let ((found (eikonal.editor.base::document-surface-position-at-pixel-position
                    document layout (+ 10 x 2) (+ y (floor ascent 2)))))
        (check "渲染视图：单元格像素命中回同一路径"
               (and found (equalp path (eikonal.document:document-position-path found)))
               (format nil "~s" (and found
                                     (eikonal.document:document-position-path found))))))))

(unless (report-audit :label "Markdown 渲染视图检查") (uiop:quit 1))
(format t "@@@ MARKDOWN-RENDERED-OK~%")
(finish-output)
