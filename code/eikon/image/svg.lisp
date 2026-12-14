;;;; SVG：读固有尺寸，用 rsvg-convert 栅格化成位图。
;;;;
;;;; 不做完整 SVG 解析：只从根元素拿 width/height/viewBox 决定固有尺寸；
;;;; 屏幕只贴栅格化后的 pattern，源文件保留。缺 rsvg-convert 时调用方画占位。
(cl:in-package #:eikonal.image)

(defparameter +svg-default-width+ 300)
(defparameter +svg-default-height+ 150)
(defparameter +svg-max-target-width+ 4096
  "栅格化目标宽度上限（像素）；超宽文档不无限放大。")
(defparameter +svg-timeout-seconds+ 20)
(defparameter +svg-max-source-bytes+ (* 2 1024 1024)
  "只读这么多字节的源找根元素；更大的 SVG 当异常处理。")

(defvar *svg-tool-state* :unknown
  "RSVG-CONVERT 是否可用：:UNKNOWN / :OK / :MISSING。")

(defun svg-tool-available-p ()
  "RSVG-CONVERT 在 PATH 里吗？只探一次。"
  (when (eq *svg-tool-state* :unknown)
    (setf *svg-tool-state*
          (handler-case
              (progn
                (uiop:run-program '("rsvg-convert" "--version")
                                  :output nil :error-output nil
                                  :ignore-error-status t)
                :ok)
            (error () :missing))))
  (eq *svg-tool-state* :ok))

(defun %svg-read (pathname)
  "读 SVG 源（最多 +SVG-MAX-SOURCE-BYTES+ 字符）。"
  (with-open-file (in pathname :element-type 'character
                               :external-format :utf-8)
    (let ((buffer (make-string (min +svg-max-source-bytes+
                                    (or (ignore-errors (file-length in)) 4096)))))
      (let ((count (read-sequence buffer in)))
        (subseq buffer 0 count)))))

(defun %svg-root-tag (text)
  "TEXT 里 <svg ...> 那一段（含标签名，不含结尾 >）；找不到给 NIL。"
  (let ((start (search "<svg" text :test #'char-equal)))
    (when start
      (let ((quote nil))
        (loop for index from (+ start 4) below (length text)
              for character = (char text index)
              do (cond
                   ((and (null quote) (member character '(#\" #\')))
                    (setf quote character))
                   ((and quote (char= character quote))
                    (setf quote nil))
                   ((and (null quote) (char= character #\>))
                    (return (subseq text start index)))))))))

(defun %svg-attribute (tag name)
  "TAG 里 NAME 属性的值；NAME 必须是独立属性名（不是 stroke-width 的尾巴）。"
  (let ((name-length (length name)))
    (loop with start = 0
          for position = (search name tag :start2 start :test #'char-equal)
          while position
          do (setf start (1+ position))
             (when (or (zerop position)
                       (member (char tag (1- position))
                               '(#\Space #\Tab #\Newline #\Return)))
               (let ((index (+ position name-length)))
                 (loop while (and (< index (length tag))
                                  (member (char tag index)
                                          '(#\Space #\Tab #\Newline #\Return)))
                       do (incf index))
                 (when (and (< index (length tag))
                            (char= (char tag index) #\=))
                   (incf index)
                   (loop while (and (< index (length tag))
                                    (member (char tag index)
                                            '(#\Space #\Tab #\Newline #\Return)))
                         do (incf index))
                   (when (< index (length tag))
                     (let ((quote-character (char tag index)))
                       (when (member quote-character '(#\" #\'))
                         (let ((end (position quote-character tag
                                              :start (1+ index))))
                           (when end
                             (return-from %svg-attribute
                               (subseq tag (1+ index) end)))))))))))))

(defun %svg-number (text)
  (when (and text (plusp (length text)))
    (handler-case
        (let ((*read-eval* nil))
          (multiple-value-bind (value position)
              (read-from-string text nil nil)
            (when (numberp value)
              (values value position))))
      (error () nil))))

(defun %svg-length (text)
  "把 SVG 长度解析成像素；百分比/em/ex 之类相对长度给 NIL。"
  (when text
    (let* ((text (string-trim '(#\Space #\Tab #\Newline #\Return) text))
           (unit-start (position-if #'alpha-char-p text))
           (number-text (if unit-start (subseq text 0 unit-start) text))
           (unit (if unit-start (string-downcase (subseq text unit-start)) "")))
      (multiple-value-bind (number)
          (%svg-number number-text)
        (when number
          (cond ((or (string= unit "") (string= unit "px")) number)
                ((string= unit "pt") (* number 96/72))
                ((string= unit "pc") (* number 16))
                ((string= unit "mm") (* number (/ 96 25.4)))
                ((string= unit "cm") (* number (/ 96 2.54)))
                ((string= unit "in") (* number 96))
                (t nil)))))))

(defun %svg-viewbox (text)
  "viewBox 的 (values 宽 高)；不合法给 NIL。"
  (when text
    (let ((numbers '())
          (start 0))
      (loop
        (multiple-value-bind (value position) (%svg-number (subseq text start))
          (unless value (return))
          (push value numbers)
          (setf start (+ start position))
          (let ((next (position-if-not (lambda (character)
                                         (member character
                                                 '(#\Space #\, #\Tab
                                                   #\Newline #\Return)))
                                       text :start start)))
            (if next (setf start next) (return)))))
      (when (>= (length numbers) 4)
        (let ((numbers (nreverse numbers)))
          (values (third numbers) (fourth numbers)))))))

(defun %svg-intrinsic-size-from-text (text)
  "TEXT 里 SVG 根元素的固有尺寸（像素）：width/height 优先，否则 viewBox。"
  (let ((tag (%svg-root-tag text)))
    (if (null tag)
        (values +svg-default-width+ +svg-default-height+)
        (let ((width (%svg-length (%svg-attribute tag "width")))
              (height (%svg-length (%svg-attribute tag "height"))))
          (multiple-value-bind (viewbox-width viewbox-height)
              (%svg-viewbox (%svg-attribute tag "viewBox"))
            (cond
              ((and width height)
               (values (max 1 (round width)) (max 1 (round height))))
              ((and width viewbox-width viewbox-height)
               (values (max 1 (round width))
                       (max 1 (round (* width (/ viewbox-height
                                                 viewbox-width))))))
              ((and height viewbox-width viewbox-height)
               (values (max 1 (round (* height (/ viewbox-width
                                                  viewbox-height))))
                       (max 1 (round height))))
              ((and viewbox-width viewbox-height)
               (values (max 1 (round viewbox-width))
                       (max 1 (round viewbox-height))))
              (t (values +svg-default-width+ +svg-default-height+))))))))

(defun svg-intrinsic-size (pathname)
  "SVG 文件的固有尺寸（像素）；读不了给 300×150。"
  (handler-case
      (%svg-intrinsic-size-from-text (%svg-read pathname))
    (error () (values +svg-default-width+ +svg-default-height+))))

(defun svg-intrinsic-size-from-string (text)
  "SVG 源码字符串的固有尺寸（像素）；不是 SVG 给 300×150。"
  (handler-case
      (%svg-intrinsic-size-from-text (or text ""))
    (error () (values +svg-default-width+ +svg-default-height+))))

(defun %svg-available-p ()
  (unless (svg-tool-available-p)
    (error "没有 rsvg-convert，SVG 只能占位"))
  (unless (ensure-bitmap-backend)
    (error "没有可用的位图后端（eikonal.clim.bitmaps）")))

(defun %svg-rasterize (pathname target-width)
  "把 PATHNAME 栅格化到 TARGET-WIDTH 像素宽，返回 CLIM pattern。"
  (%svg-available-p)
  (let* ((target (max 1 (min +svg-max-target-width+ (round target-width))))
         (temporary (merge-pathnames
                     (format nil "eikonal-svg-~d-~d.png"
                             (get-universal-time) (random 1000000))
                     (uiop:temporary-directory))))
    (unwind-protect
         (progn
           (handler-case
               (uiop:run-program
                (list "rsvg-convert" "-w" (princ-to-string target)
                      "-o" (namestring temporary) (namestring pathname))
                :timeout +svg-timeout-seconds+
                :output nil :error-output :string)
             (error (condition)
               (error "SVG 转换失败：~a" condition)))
           (eikonal.clim:make-pattern-from-bitmap-file temporary :format :png))
      (ignore-errors (delete-file temporary)))))

(defun svg-pattern (pathname target-width)
  "把 PATHNAME 栅格化到 TARGET-WIDTH 像素宽，返回 CLIM pattern。"
  (%svg-rasterize pathname target-width))

(defun svg-pattern-from-string (text target-width)
  "把 SVG 源码字符串栅格化到 TARGET-WIDTH 像素宽，返回 CLIM pattern。"
  (%svg-available-p)
  (let ((temporary (merge-pathnames
                    (format nil "eikonal-svg-src-~d-~d.svg"
                            (get-universal-time) (random 1000000))
                    (uiop:temporary-directory))))
    (unwind-protect
         (progn
           (with-open-file (out temporary :direction :output
                                          :if-exists :supersede
                                          :external-format :utf-8)
             (write-string text out))
           (%svg-rasterize temporary target-width))
      (ignore-errors (delete-file temporary)))))

(defun %svg-write-source (source destination)
  "把 SOURCE（路径或源码字符串）写进 DESTINATION（.svg 文件）。"
  (if (stringp source)
      (with-open-file (out destination :direction :output
                                       :if-exists :supersede
                                       :external-format :utf-8)
        (write-string source out))
      (uiop:copy-file source destination)))

(defun svg-source->pdf (source destination)
  "把 SOURCE（路径或源码字符串）转成矢量 PDF，写到 DESTINATION。

返回 DESTINATION；没有 rsvg-convert 时明确报错（由导出层决定是否退回位图）。"
  (unless (svg-tool-available-p)
    (error "没有 rsvg-convert，不能把 SVG 转成矢量 PDF"))
  (let ((input (if (stringp source)
                   (merge-pathnames
                    (format nil "eikonal-svg-src-~d-~d.svg"
                            (get-universal-time) (random 1000000))
                    (uiop:temporary-directory))
                   source)))
    (unwind-protect
         (progn
           (when (stringp source)
             (with-open-file (out input :direction :output
                                          :if-exists :supersede
                                          :external-format :utf-8)
               (write-string source out)))
           (ensure-directories-exist destination)
           (handler-case
               (uiop:run-program
                (list "rsvg-convert" "-f" "pdf" "-o" (namestring destination)
                      (namestring input))
                :timeout +svg-timeout-seconds+
                :output nil :error-output :string)
             (error (condition)
               (error "SVG → PDF 转换失败：~a" condition)))
           destination)
      (when (stringp source)
        (ignore-errors (delete-file input))))))

(defun svg-source->png (source destination &key (width +svg-default-width+))
  "把 SOURCE（路径或源码字符串）栅格化成 PNG，写到 DESTINATION。

导出层在 `rsvg-convert -f pdf` 不可用时退回这条路径（丢掉矢量，但 .tex 仍可编译）。"
  (unless (svg-tool-available-p)
    (error "没有 rsvg-convert，不能把 SVG 转成 PNG"))
  (let ((input (if (stringp source)
                   (merge-pathnames
                    (format nil "eikonal-svg-src-~d-~d.svg"
                            (get-universal-time) (random 1000000))
                    (uiop:temporary-directory))
                   source)))
    (unwind-protect
         (progn
           (when (stringp source)
             (with-open-file (out input :direction :output
                                          :if-exists :supersede
                                          :external-format :utf-8)
               (write-string source out)))
           (ensure-directories-exist destination)
           (handler-case
               (uiop:run-program
                (list "rsvg-convert" "-w" (princ-to-string (max 1 (round width)))
                      "-o" (namestring destination) (namestring input))
                :timeout +svg-timeout-seconds+
                :output nil :error-output :string)
             (error (condition)
               (error "SVG → PNG 转换失败：~a" condition)))
           destination)
      (when (stringp source)
        (ignore-errors (delete-file input))))))
