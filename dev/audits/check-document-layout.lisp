;;; 审计：document 节点布局 —— 文本框/对象框/块框，以及像素 ↔ 节点位置。
;;;
;;; 验的是「按 document 节点量版面」这一层（不是 Cluffer 行）：
;;;   * 一行文本得到一个文本框，点击能还原到 (节点下标, run 内偏移)；
;;;   * 宽度不够时同一个 text-run 折成多个框，偏移连续；
;;;   * 行内对象占一个原子框，点左右半分别落到对象前/后；
;;;   * LINE-BREAK 推进行、BLOCK 占一个块框；
;;;   * 光标位置 (节点, 偏移) 能反算回像素，并能被同一套命中测试读回来。
;;;
;;;   sbcl --non-interactive --load check-document-layout.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defun doc (&rest nodes)
  (eikonal.document:make-simple-document :nodes nodes))

(defun boxes-of (layout node-index &optional kind)
  (remove-if-not (lambda (box)
                   (and (= (eikonal.editor.base:document-layout-box-node-index box)
                           node-index)
                        (or (null kind)
                            (eq (eikonal.editor.base:document-layout-box-kind box)
                                kind))))
                 (eikonal.editor.base:document-layout-boxes layout)))

(defun box-center (box)
  (values (+ (eikonal.editor.base:document-layout-box-x box)
             (/ (eikonal.editor.base:document-layout-box-width box) 2))
          (+ (eikonal.editor.base:document-layout-box-y box)
             (/ (+ (eikonal.editor.base:document-layout-box-ascent box)
                   (eikonal.editor.base:document-layout-box-descent box))
                2))))

(defun layout-in (stream document &key width x y)
  (eikonal.editor.base:layout-document document stream
                                       :x (or x 0) :y (or y 0)
                                       :width width))

(eikonal.clim.raster-image:with-output-to-rgba-pattern
    (stream :width 600 :height 500)

  ;; 1. 一行文本 + 点击/光标往返
  (let* ((document (doc (eikonal.document:make-text-run "hello")))
         (layout (layout-in stream document)))
    (check "一行文本得到一个文本框"
           (and (= (length (boxes-of layout 0 :text)) 1)
                (plusp (eikonal.editor.base:document-layout-width layout))
                (plusp (eikonal.editor.base:document-layout-height layout)))
           (format nil "~s" layout))
    (let ((box (first (boxes-of layout 0 :text))))
      (multiple-value-bind (x y) (box-center box)
        (declare (ignore y))
        (multiple-value-bind (node offset)
            (eikonal.editor.base:document-layout-position-at-pixel
             layout (+ (eikonal.editor.base:document-layout-box-x box) 2)
             (+ (eikonal.editor.base:document-layout-box-y box)
                (/ (eikonal.editor.base:document-layout-box-ascent box) 2))
             stream)
          (declare (ignore x))
          (check "点第一个字符还原成节点 0 的偏移"
                 (and (eql node 0) (integerp offset) (< offset 5))
                 (format nil "node=~a offset=~a" node offset))))
      (multiple-value-bind (x y ascent descent)
          (eikonal.editor.base:document-layout-position-pixels layout 0 2 stream)
        (check "光标 (0,2) 有像素位置"
               (and x y (plusp ascent) (>= descent 0))
               (format nil "~a,~a ~a/~a" x y ascent descent))
        (check "光标位置能被命中测试读回偏移 2"
               (multiple-value-bind (node offset)
                   (eikonal.editor.base:document-layout-position-at-pixel
                    layout (+ x 0.1) (+ y (/ ascent 2)) stream)
                 (and (eql node 0) (eql offset 2)))
               (format nil "x=~a" x)))))

  ;; 2. 同一 run 按宽度折行
  (let* ((text "alpha beta gamma delta")
         (document (doc (eikonal.document:make-text-run text)))
         (layout (layout-in stream document :width 70))
         (boxes (boxes-of layout 0 :text)))
    (check "窄宽度把同一个 run 折成多个文本框"
           (> (length boxes) 1)
           (format nil "~d boxes" (length boxes)))
    (check "折行后的文本框纵向不倒退"
           (loop for (a b) on boxes
                 while b
                 always (<= (eikonal.editor.base:document-layout-box-y a)
                            (eikonal.editor.base:document-layout-box-y b))))
    (check "折行后的文本框跨了多行"
           (and (> (length boxes) 1)
                (> (eikonal.editor.base:document-layout-box-y (car (last boxes)))
                   (eikonal.editor.base:document-layout-box-y (first boxes)))))
    (check "折行文本框覆盖整个 run 的偏移"
           (and (= (eikonal.editor.base:document-layout-box-start (first boxes)) 0)
                (= (eikonal.editor.base:document-layout-box-end (car (last boxes)))
                   (length text)))
           (format nil "~s"
                   (mapcar (lambda (box)
                             (list (eikonal.editor.base:document-layout-box-start box)
                                   (eikonal.editor.base:document-layout-box-end box)))
                           boxes)))
    (let* ((second-box (second boxes))
           (offset (+ (eikonal.editor.base:document-layout-box-start second-box) 1)))
      (multiple-value-bind (x y ascent)
          (eikonal.editor.base:document-layout-position-pixels layout 0 offset stream)
        (multiple-value-bind (node hit)
            (eikonal.editor.base:document-layout-position-at-pixel
             layout (+ x 0.1) (+ y (/ ascent 2)) stream)
          (check "折行第二行的光标能读回同一个偏移"
                 (and (eql node 0) (eql hit offset))
                 (format nil "want ~a got ~a/~a" offset node hit))))))

  ;; 3. 行内对象：一个原子框，左右半分别落到前后
  (let* ((formula (eikonal.math:make-math-formula '(frac a b) :style :inline))
         (document (doc (eikonal.document:make-text-run "a")
                        (eikonal.document:make-inline-object formula)
                        (eikonal.document:make-text-run "b")))
         (layout (layout-in stream document))
         (object-box (first (boxes-of layout 1 :object))))
    (check "行内对象有一个对象框"
           (not (null object-box))
           (format nil "~s" object-box))
    (let ((x (eikonal.editor.base:document-layout-box-x object-box))
          (y (+ (eikonal.editor.base:document-layout-box-y object-box)
                (/ (eikonal.editor.base:document-layout-box-ascent object-box) 2))))
      (multiple-value-bind (node offset)
          (eikonal.editor.base:document-layout-position-at-pixel
           layout (+ x 2) y stream)
        (check "点对象左半落到对象前"
               (and (eql node 1) (eql offset 0))
               (format nil "~a/~a" node offset)))
      (multiple-value-bind (node offset)
          (eikonal.editor.base:document-layout-position-at-pixel
           layout (+ x (eikonal.editor.base:document-layout-box-width object-box) -2)
           y stream)
        (check "点对象右半落到对象后"
               (and (eql node 2) (eql offset 0))
               (format nil "~a/~a" node offset)))))

  ;; 4. LINE-BREAK 推进行；BLOCK 占一个块框
  (let* ((document (doc (eikonal.document:make-text-run "one")
                        (eikonal.document:make-line-break)
                        (eikonal.document:make-text-run "two")))
         (layout (layout-in stream document))
         (boxes (remove-if-not
                 (lambda (box)
                   (eq (eikonal.editor.base:document-layout-box-kind box) :text))
                 (eikonal.editor.base:document-layout-boxes layout))))
    (check "LINE-BREAK 把文本推到下一行"
           (and (= (length boxes) 2)
                (< (eikonal.editor.base:document-layout-box-y (first boxes))
                   (eikonal.editor.base:document-layout-box-y (second boxes))))
           (format nil "~s" layout)))

  (let* ((block (eikonal.document:make-block
                 :paragraph
                 (list (eikonal.document:make-text-run "inside"))))
         (document (doc block))
         (layout (layout-in stream document))
         (block-box (first (boxes-of layout 0 :block))))
    (check "BLOCK 占一个块框"
           (and block-box
                (plusp (eikonal.editor.base:document-layout-box-width block-box))
                (plusp (eikonal.editor.base:document-layout-box-ascent block-box)))
           (format nil "~s" block-box))
    (when block-box
      (multiple-value-bind (node offset)
          (eikonal.editor.base:document-layout-position-at-pixel
           layout
           (+ (eikonal.editor.base:document-layout-box-x block-box) 2)
           (+ (eikonal.editor.base:document-layout-box-y block-box) 2)
           stream)
        (check "块框点击回到块节点"
               (and (eql node 0) (eql offset 0))
               (format nil "~a/~a" node offset))))))

  ;; 5. 只读 surface 的链接命中：render-context 是结构体，不是 plist。
  (eikonal.clim.raster-image:with-output-to-rgba-pattern
      (stream :width 600 :height 500)
    (flet ((center (box)
           (values (+ (eikonal.editor.base:document-layout-box-x box)
                      (/ (eikonal.editor.base:document-layout-box-width box) 2))
                   (+ (eikonal.editor.base:document-layout-box-y box)
                      (/ (eikonal.editor.base:document-layout-box-ascent box) 2)))))
    (let* ((link "https://example.com/read-only")
           (document (doc (eikonal.document:make-text-run
                           "linked"
                           :attributes (list :link link))))
           (layout (layout-in stream document))
           (box (first (boxes-of layout 0 :text))))
      (multiple-value-bind (x y) (center box)
        (check "只读 surface 文本链接命中不报错"
               (handler-case
                   (string= (eikonal.editor.base::document-layout-link-at
                             layout x y)
                            link)
                 (error (condition)
                   (format t "~&@@@ 链接命中错误：~a~%" condition)
                   nil)))))
    (let* ((document (doc (eikonal.document:make-text-run "plain")))
           (layout (layout-in stream document))
           (box (first (boxes-of layout 0 :text))))
      (multiple-value-bind (x y) (center box)
        (check "无链接文本命中返回 NIL 且不报错"
               (handler-case
                   (null (eikonal.editor.base::document-layout-link-at
                          layout x y))
                 (error (condition)
                   (format t "~&@@@ 无链接命中错误：~a~%" condition)
                   nil)))))))

(report-audit :label "检查")
(finish-output)
