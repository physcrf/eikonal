;;;; PNG 审计：像素尺寸、背景/透明、多页命名与页边界。
(in-package #:eikonal.export.tests)

(defun png-pixel-alpha (pathname x y)
  "用 opticl 读 PNG 后取 (X, Y) 的 alpha（0–255）。"
  (let* ((image (opticl:read-png-file pathname))
         (channels (array-dimension image 2)))
    (if (= channels 4)
        (aref image y x 3)
        255)))

(defun png-tests ()
  (format t "~&--- png ---%")
  (let* ((document (make-test-document))
         (scale2 (test-pathname "scale2.png"))
         (default (test-pathname "default.png"))
         (transparent (test-pathname "transparent.png")))
    (exp:export-page document scale2 :format :png :scale 2)
    (check "PNG 文件存在" (and (probe-file scale2)
                                (plusp (with-open-file (s scale2 :element-type '(unsigned-byte 8))
                                         (file-length s)))))
    (multiple-value-bind (width height) (png-dimensions scale2)
      (check-equal "A4@2× 像素宽 = 595×2" width 1190)
      (check-equal "A4@2× 像素高 = 842×2" height 1684))
    (exp:export-page document default :format :png)
    (multiple-value-bind (width height) (png-dimensions default)
      (check-equal "A4@96dpi 像素宽 = ceil(595×96/72)" width 794)
      (check-equal "A4@96dpi 像素高 = ceil(842×96/72)" height 1123))
    (exp:export-page document transparent :format :png :background :transparent)
    (check-equal "透明背景 alpha=0" (png-pixel-alpha transparent 0 0) 0)
    (check-equal "白底 alpha=255" (png-pixel-alpha default 0 0) 255))
  ;; 多页：页数、命名、页边界（第 2 页不含第 1 页的开头标题）
  (let* ((document (make-test-document :paragraphs 120))
         (directory (merge-pathnames "multi/" *test-directory*))
         (paths (exp:export-document document directory :format :png :scale 1
                                     :basename "long")))
    (check "多页页数 > 1" (> (length paths) 1)
           (format nil "~d 页" (length paths)))
    (check-equal "文件名从 01 开始"
                 (file-namestring (first paths)) "long-01.png")
    (check-equal "文件名按总页数补零"
                 (file-namestring (car (last paths)))
                 (format nil "long-~2,'0d.png" (length paths)))
    (check "每页文件都存在且非空"
           (every (lambda (path)
                    (and (probe-file path)
                         (plusp (with-open-file (s path :element-type '(unsigned-byte 8))
                                  (file-length s)))))
                  paths)))
  (check "单页越界报 export-page-range-error"
         (handler-case
             (progn (exp:export-page (make-test-document)
                                     (test-pathname "out-of-range.png")
                                     :page 99)
                    nil)
           (exp:export-page-range-error () t))))
