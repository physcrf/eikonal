;;; check-image-placeholder-label.lisp --- missing image placeholder shows file name.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-image-placeholder-label.lisp
;;;
;;; 用户报告：图片没有时占位提示语要直接写该图片的文件名，不要写 "image unavailable"。
;;; 占位框/无障碍文字 = ALT，否则来源路径的文件名；嵌入字节、SVG/DSL 源码没有
;;; 文件名，退回 "image"。

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.image" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun finish (tag)
  (format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
  (if (zerop *failures*)
      (progn (format t "~&@@@ ~a-OK~%" tag) (uiop:quit 0))
      (progn (format t "~&@@@ ~a-FAILED~%" tag) (uiop:quit 1))))

(defun placeholder-label-of (object)
  (if (fboundp 'eikonal.image::image-object-placeholder-label)
      (eikonal.image::image-object-placeholder-label object)
      "<no image-object-placeholder-label>"))

(let* ((missing (eikonal.image:make-image "figs/spacetime/spacetime.pdf"
                                          :format :pdf :page 1))
       (alt (eikonal.image:make-image "figs/a/b.png" :alt "The caption"))
       (bytes (eikonal.image:make-image
               (make-array 8 :element-type '(unsigned-byte 8)) :format :png))
       (svg (eikonal.image:make-image "<svg width='1' height='1'/>" :format :svg))
       (candidates (eikonal.image:make-image
                    (list "figs/none/first.png" "figs/none/second.png"))))
  (check "缺图占位标签函数存在"
         (fboundp 'eikonal.image::image-object-placeholder-label))
  (let ((label (placeholder-label-of missing)))
    (check "缺图（无 ALT）占位文字是文件名" (equal label "spacetime.pdf") label)
    (check "缺图占位文字不再写 image unavailable"
           (not (equal label "image unavailable")) label))
  (check "有 ALT 时保留 ALT"
         (equal (placeholder-label-of alt) "The caption")
         (placeholder-label-of alt))
  (check "嵌入字节没有文件名，退回 image"
         (equal (placeholder-label-of bytes) "image")
         (placeholder-label-of bytes))
  (check "SVG 源码没有文件名，退回 image"
         (equal (placeholder-label-of svg) "image")
         (placeholder-label-of svg))
  (check "候选路径取第一个候选的文件名"
         (equal (placeholder-label-of candidates) "first.png")
         (placeholder-label-of candidates))
  (check "文档显示文字同源（文件名/ALT）"
         (and (equal (eikonal.document:document-object-display-text missing)
                     "spacetime.pdf")
              (equal (eikonal.document:document-object-display-text alt)
                     "The caption"))
         (format nil "~s"
                 (eikonal.document:document-object-display-text missing))))

(finish "IMAGE-PLACEHOLDER-LABEL")
