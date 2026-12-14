;;; APNG 在文档绘制路径里的验证：image-object → typeset 盒 → paint → pattern。
;;;
;;; 不开窗口，用离屏 RGBA pattern 量像素：第 0 帧红、过 120ms 后第二帧蓝，
;;; 同时验证 OBJECT-SINK 收集到动画对象及其矩形。
(cl:in-package #:cl-user)

(require :asdf)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))
(defparameter *bootstrap*
  (merge-pathnames "../../../dev/bootstrap.lisp" *tests-directory*))

(unless (probe-file *bootstrap*)
  (format *error-output* "~&找不到 eikonal 的 dev/bootstrap.lisp：~a~%" *bootstrap*)
  (uiop:quit 2))
(load *bootstrap*)

(let ((fasl (merge-pathnames "_eikonal-fasl/" *root*)))
  (ensure-directories-exist fasl)
  (setf asdf:*user-cache* (merge-pathnames "user-cache/" fasl))
  (asdf:initialize-output-translations
   `(:output-translations
     (,(merge-pathnames "**/*.*" *workspace*) ,(merge-pathnames "**/*.*" fasl))
     :inherit-configuration)))

(asdf:load-asd (merge-pathnames "eikonal.image.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.image")
  (asdf:load-system "eikonal.clim.bitmaps")
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(load (merge-pathnames "test-support.lisp"
                            (uiop:pathname-directory-pathname *load-truename*)))

(defun fixture (name)
  (merge-pathnames (format nil "tests/fixtures/~a" name) *root*))

(defun pattern-array-of (pattern)
  (funcall (find-symbol "PATTERN-ARRAY" "EIKONAL.CLIM.INTERNALS") pattern))

(defun count-colour (pattern predicate)
  (let* ((array (pattern-array-of pattern))
         (height (array-dimension array 0))
         (width (array-dimension array 1))
         (count 0))
    (dotimes (y height count)
      (dotimes (x width)
        (when (funcall predicate (aref array y x))
          (incf count))))))

(defun red-p (pixel)
  (and (> (ldb (byte 8 16) pixel) 200)
       (< (ldb (byte 8 8) pixel) 80)
       (< (ldb (byte 8 0) pixel) 80)))

(defun blue-p (pixel)
  (and (< (ldb (byte 8 16) pixel) 80)
       (< (ldb (byte 8 8) pixel) 80)
       (> (ldb (byte 8 0) pixel) 200)))

(defun make-document (image)
  (let ((document (eikonal.document:make-text-document "APNG ")))
    (eikonal.document:document-insert
     document
     (eikonal.document:make-document-position
      (eikonal.document:document-node-count document) 0)
     (list (eikonal.document:make-inline-object image)))
    document))

(defun paint (document &key sink)
  (eikonal.clim.raster-image:with-output-to-rgba-pattern
      (stream :width 200 :height 80)
    (let ((layout (eikonal.typesetting:typeset-document
                   document
                   (eikonal.editor.api:make-clim-metrics stream)
                   :width 400)))
      (eikonal.editor.api:paint-typeset-layout
       layout stream :x 8 :y 8 :object-sink sink))))

(let* ((image (eikonal.image:make-image (namestring (fixture "big.png"))))
       (document (make-document image)))
  ;; 先同步解码，避免第一屏异步占位（真窗口里解完会自动重画）。
  (check "文档里的 APNG 能解码"
         (not (null (eikonal.image:image-object-pattern image))))
  (check "image-object 报告为动画对象"
         (eikonal.editor.api:animated-inline-object-p image))
  (let ((seen '()))
    (let ((pattern (paint document
                          :sink (lambda (object x1 y1 x2 y2)
                                  (push (list object x1 y1 x2 y2) seen)))))
      (check "OBJECT-SINK 收集到一个动画对象"
             (and (= 1 (length seen))
                  (eq image (first (first seen))))
             (format nil "~a" seen))
      (check "矩形是 8x8"
             (let ((rect (rest (first seen))))
               (and (= 8 (- (third rect) (first rect)))
                    (= 8 (- (fourth rect) (second rect))))))
      (check "第一屏画的是红色第一帧"
             (and (= 64 (count-colour pattern #'red-p))
                  (zerop (count-colour pattern #'blue-p)))
             (format nil "红 ~d 蓝 ~d"
                     (count-colour pattern #'red-p)
                     (count-colour pattern #'blue-p)))))
  (sleep 0.12)
  (let ((pattern (paint document)))
    (check "120ms 后画的是蓝色第二帧"
           (and (= 64 (count-colour pattern #'blue-p))
                (zerop (count-colour pattern #'red-p)))
           (format nil "红 ~d 蓝 ~d"
                   (count-colour pattern #'red-p)
                   (count-colour pattern #'blue-p)))))

(format t "~&@@@ 渲染检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ DONE~%")
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
