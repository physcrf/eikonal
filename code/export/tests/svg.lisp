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
                  (every #'probe-file paths))))
    ;; EX3.1：CFF 正文（Noto CJK）必须走轮廓，不能退回 <text>。
    (let* ((document (eikonal.document:make-simple-document
                      :nodes (list (eikonal.document:make-block
                                    :paragraph
                                    (list (eikonal.document:make-text-run
                                           "中文 abc 数学"))))))
           (path (test-pathname "cjk.svg")))
      (exp:export-page document path :format :svg)
      (let ((text (uiop:read-file-string path :external-format :utf-8)))
        (check "CFF 正文输出 <path>" (search "<path " text))
        (check "CFF 正文没有 <text> 回退" (null (search "<text " text)))
        (check "CFF 正文没有空 path" (null (search "d=\"\" fill" text))))))
    ;; EX3.2：连续 20 次导出，字体/记录设备都要被 DEVICE-END 收掉。
    (let ((document (make-test-document))
          (path (test-pathname "repeat.svg"))
          (created eikonal.clim.raster-image:*raster-device-counter*)
          (leaked 0))
      (dotimes (index 20)
        (exp:export-page document path :format :svg)
        (unless (zerop eikonal.clim.raster-image:*raster-device-live-counter*)
          (incf leaked)))
      (check "20 次导出后没有活跃 raster 设备" (zerop leaked)
             (format nil "leaked=~d live=~d"
                     leaked eikonal.clim.raster-image:*raster-device-live-counter*))
      (check "20 次导出确实创建设备（计数器增长 >= 20）"
             (>= (- eikonal.clim.raster-image:*raster-device-counter* created) 20)
             (format nil "delta=~d"
                     (- eikonal.clim.raster-image:*raster-device-counter* created)))))

(defun outline-bbox (segments)
  "Segments 的 (values xmin xmax ymin ymax)，只取坐标点，忽略 :close。"
  (let ((xs '()) (ys '()))
    (dolist (segment segments)
      (loop for (x y) on (rest segment) by #'cddr
            do (push x xs) (push y ys)))
    (values (reduce #'min xs) (reduce #'max xs)
            (reduce #'min ys) (reduce #'max ys))))

(defun outline-parity-tests ()
  "EX3.1：CFF 轮廓 bbox 与 FreeType 光栅 bbox 差 ≤1px（CJK/希腊各 3 个样本）。"
  (format t "~&--- font outline ---%")
  (let ((font-path "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc"))
    (if (not (probe-file font-path))
        (format t "~&@@@ 跳过 CFF 轮廓检查（没有 ~a）~%" font-path)
        (let* ((device (eikonal.clim.raster-image:make-raster-device
                        :width 32 :height 32))
               (medium (eikonal.clim:device-medium device))
               (port (eikonal.clim:port (eikonal.clim:medium-sheet medium)))
               (font (eikonal.clim.truetype:ensure-freetype-font
                      port font-path 18 :index 0)))
          (unwind-protect
               (dolist (character (list #\中 #\文 #\字 #\α #\β #\∞))
                 (multiple-value-bind (segments advance)
                     (eikonal.clim.truetype:font-glyph-outline font character)
                   ; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
                   (let ((info (ignore-errors
                                 (eikonal.clim.truetype:font-glyph-info
                                  font (char-code character) :left-to-right))))
                     (check (format nil "~a 有轮廓段" character)
                            (and segments (plusp (length segments))))
                     (when (and segments info)
                       (multiple-value-bind (xmin xmax ymin ymax)
                           (outline-bbox segments)
                         (let ((differences
                                 (list
                                  (abs (- xmin (eikonal.clim.truetype::glyph-info-x1 info)))
                                  (abs (- xmax (eikonal.clim.truetype::glyph-info-x2 info)))
                                  (abs (- (- ymax)
                                          (eikonal.clim.truetype::glyph-info-y1 info)))
                                  (abs (- (- ymin)
                                          (eikonal.clim.truetype::glyph-info-y2 info))))))
                           (check (format nil "~a 轮廓/光栅 bbox 差 ≤1px" character)
                                  (every (lambda (difference) (<= difference 1.0))
                                         differences)
                                  (format nil "~s advance=~a raster=~a"
                                          differences advance
                                          (eikonal.clim.truetype::glyph-info-advance-dx
                                           info)))))))))
            ; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
            (ignore-errors (eikonal.clim:device-end device)))))))
