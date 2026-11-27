;;;; 每原语 golden：文字 / 矩形+线（代码卡/引用/规则）/ 图片。
;;;;
;;;; golden 用固定容差比较（mean ≤ 12，超过 60 的点 ≤ 2%），不要求逐像素相等：
;;;; 字体栅格化会随 FreeType/字体版本变。跨机器只报数。
(in-package #:eikonal.export.tests)

(defparameter *golden-mean-tolerance* 12.0)
(defparameter *golden-outlier-tolerance* 0.02)
(defparameter *golden-outlier-threshold* 60)

(defun read-rgb-array (pathname)
  "PNG → (height width 3) 的 0–255 数组。"
  (let* ((image (opticl:read-png-file pathname))
         (height (array-dimension image 0))
         (width (array-dimension image 1))
         (channels (array-dimension image 2))
         (rgb (make-array (list height width 3) :element-type '(unsigned-byte 8))))
    (dotimes (y height)
      (dotimes (x width)
        (dotimes (channel 3)
          (setf (aref rgb y x channel)
                (aref image y x (if (= channels 4) channel channel))))))
    rgb))

(defun compare-golden (actual golden)
  "返回 (values mean outlier-fraction)；尺寸不同给 NIL。"
  (let ((a (read-rgb-array actual))
        (g (read-rgb-array golden)))
    (unless (equal (array-dimensions a) (array-dimensions g))
      (return-from compare-golden nil))
    (let ((sum 0)
          (outliers 0)
          (count 0))
      (destructuring-bind (height width channels) (array-dimensions a)
        (declare (ignore channels))
        (dotimes (y height)
          (dotimes (x width)
            (let ((pixel-diff 0))
              (dotimes (channel 3)
                (let ((diff (abs (- (aref a y x channel)
                                    (aref g y x channel)))))
                  (incf sum diff)
                  (setf pixel-diff (max pixel-diff diff))))
              (incf count)
              (when (> pixel-diff *golden-outlier-threshold*)
                (incf outliers))))))
      (values (/ sum count)
              (/ outliers count)))))

(defun png-ink-fraction (pathname)
  "非白像素的比例；golden 不能是一张白纸。"
  (let ((rgb (read-rgb-array pathname)))
    (destructuring-bind (height width channels) (array-dimensions rgb)
      (declare (ignore channels))
      (let ((ink 0))
        (dotimes (y height)
          (dotimes (x width)
            (unless (and (= 255 (aref rgb y x 0))
                         (= 255 (aref rgb y x 1))
                         (= 255 (aref rgb y x 2)))
              (incf ink))))
        (/ ink (float (* height width)))))))

(defun golden-tests ()
  (format t "~&--- golden ---%")
  (ensure-directories-exist *golden-directory*)
  (dolist (case (golden-cases))
    (let* ((name (car case))
           (function (cdr case))
           (golden (merge-pathnames (format nil "~a.png" name) *golden-directory*))
           (actual (test-pathname (format nil "golden-~a.png" name))))
      (export-golden function actual)
      (if (probe-file golden)
          (multiple-value-bind (mean outliers) (compare-golden actual golden)
            (if mean
                (progn
                  (check (format nil "golden ~a：平均差 ≤ ~a" name *golden-mean-tolerance*)
                         (<= mean *golden-mean-tolerance*)
                         (format nil "mean=~,2f" mean))
                  (check (format nil "golden ~a：>~a 的点 ≤ ~d%%"
                                 name *golden-outlier-threshold*
                                 (round (* 100 *golden-outlier-tolerance*)))
                         (<= outliers *golden-outlier-tolerance*)
                         (format nil "outliers=~,3f" outliers)))
                (check (format nil "golden ~a：尺寸一致" name) nil
                       "实际尺寸和 golden 不同")))
          (check (format nil "golden ~a：文件存在" name) nil
                 (format nil "缺少 ~a；跑 tests/generate-goldens.lisp" golden)))
      (check (format nil "golden ~a：不是空白页" name)
             (> (png-ink-fraction actual) 0.001)
             (format nil "ink=~,4f" (png-ink-fraction actual))))))
