;;;; SVG 审计：XML 结构、文字可选、rsvg-convert 回栅格。
(in-package #:eikonal.export.tests)

(defun run-program-available-p (program)
  (handler-case
      (progn (uiop:run-program (list program "--version")
                               :output nil :error-output nil
                               :ignore-error-status t)
             t)
    (error () nil)))

(defun svg-tests ()
  (format t "~&--- svg ---%")
  (let* ((document (make-test-document))
         (path (test-pathname "page.svg"))
         (result (exp:export-page document path :format :svg))
         (text (uiop:read-file-string path :external-format :utf-8)))
    (check "SVG 返回同一路径" (equal (namestring result) (namestring path)))
    (check "SVG 有 XML 声明" (search "<?xml" text))
    (check "SVG 有根元素与 viewBox"
           (and (search "<svg xmlns=" text)
                (search "viewBox=\"0 0 595 842\"" text)
                (search "</svg>" text)))
    (check "文字被绘制成字形轮廓或 <text>"
           (or (and (search "<path " text) (search "fill=" text))
               (and (search "<text " text) (search ">EX1</text>" text))))
    (check "SVG 结构检查" (svg-well-formed-p text))
    (check "没有未转义的 &"
           (null (search "& " text)))
    ;; 回栅格：有 rsvg-convert 才算（没有就跳过，不当失败）
    (if (run-program-available-p "rsvg-convert")
        (let ((png (test-pathname "page-svg.png")))
          (uiop:run-program (list "rsvg-convert" "-w" "1190" "-h" "1684"
                                  "-o" (namestring png) (namestring path))
                            :output nil :error-output nil :ignore-error-status nil)
          (check "rsvg-convert 回栅格成功" (probe-file png))
          (when (probe-file png)
            (multiple-value-bind (width height) (png-dimensions png)
              (check-equal "回栅格像素宽 = 595×2" width 1190)
              (check-equal "回栅格像素高 = 842×2" height 1684))))
        (format t "~&@@@ 跳过 rsvg-convert（未安装）~%"))
    (check "多页 SVG 命名"
           (let* ((document (make-test-document :paragraphs 120))
                  (directory (merge-pathnames "multi-svg/" *test-directory*))
                  (paths (exp:export-document document directory :format :svg
                                              :basename "long")))
             (and (> (length paths) 1)
                  (string= (file-namestring (first paths)) "long-01.svg")
                  (every #'probe-file paths))))))
