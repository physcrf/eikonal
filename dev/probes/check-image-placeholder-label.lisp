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

;; 用户：缺图占位不要再写 "没有这个 PDF 文件：NIL" 那类解码失败原因，只写文件名。
;; 用一个会抛真实 PDF 缺文件报错的 stub provider，确认缺文件时解码短路。
(eikonal.image:register-image-format-provider
 :pdf :name "probe-pdf" :package "probe"
 :render-screen (lambda (object)
                  (declare (ignore object))
                  (error "没有这个 PDF 文件：NIL")))
(let ((missing (eikonal.image:make-image "figs/spacetime/spacetime.pdf"
                                          :format :pdf :page 1))
      (present (eikonal.image:make-image "dev/bootstrap.lisp"
                                         :format :pdf :page 1)))
  (check "缺文件路径被识别"
         (eikonal.image::image-object-missing-file-p missing)
         (eikonal.image::image-object-missing-file-p missing))
  (eikonal.image:image-object-pattern missing)
  (let ((reason (eikonal.image:image-object-failure-reason missing)))
    (check "缺图解码短路，失败原因不来自 provider（无 PDF/NIL）"
           (and (equal reason "文件不存在")
                (null (search "PDF" reason))
                (null (search "NIL" reason)))
           reason))
  (check "存在的文件不短路，仍走 provider"
         (not (eikonal.image::image-object-missing-file-p present))
         (eikonal.image::image-object-missing-file-p present)))

;; 用户：缺少图片的框里文件名要居中。
(check "占位标签位置函数存在"
       (fboundp 'eikonal.image::image-object-placeholder-label-position))
(when (fboundp 'eikonal.image::image-object-placeholder-label-position)
  (multiple-value-bind (label-x label-y)
      (eikonal.image::image-object-placeholder-label-position
       0 0 200 80 60 9 3)
    (check "标签水平居中（框中点减去半宽）" (= label-x 70) label-x)
    (check "标签垂直居中（文字上下缘中点对齐框中点）" (= label-y 43) label-y))
  (multiple-value-bind (label-x)
      (eikonal.image::image-object-placeholder-label-position
       0 0 40 20 90 9 3)
    (check "标签比框宽时退回左边距 4px" (= label-x 4) label-x)))

(finish "IMAGE-PLACEHOLDER-LABEL")
