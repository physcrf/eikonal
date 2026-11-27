;;;; SVG 后端：矢量 painter（EX1.3）。
;;;;
;;;; 与 PNG 共用 `PAINT-TYPESET-LAYOUT` 的遍历与盒几何；SVG-PAINTER 只特化叶子
;;;; （文字、行内对象、块框），所以不会出现「导出另写一套外观」。坐标沿用排版
;;;; 的 y-down 页面坐标，SVG 的 y 也是向下 —— 不需要再翻转。
(cl:in-package #:eikonal.export)

;;; ---------------------------------------------------------------------------
;;; Canvas
;;; ---------------------------------------------------------------------------

(defstruct (svg-canvas (:constructor make-svg-canvas))
  (width 595 :type real)
  (height 842 :type real)
  (out nil)
  (background :white))

(defun svg-escape (string)
  (with-output-to-string (out)
    (loop for character across (string string)
          do (case character
               (#\< (write-string "&lt;" out))
               (#\> (write-string "&gt;" out))
               (#\& (write-string "&amp;" out))
               (#\" (write-string "&quot;" out))
               (#\' (write-string "&apos;" out))
               (t (write-char character out))))))

(defun svg-number (number)
  (let ((number (coerce number 'double-float)))
    (if (= number (fround number))
        (format nil "~d" (round number))
        (format nil "~,3f" number))))

(defun css-color (ink)
  "CLIM ink → CSS rgba()；拿不到颜色（pattern/compositum）时给 none。"
  (handler-case
      (multiple-value-bind (red green blue alpha)
          (clime:color-rgba ink)
        (format nil "rgba(~d,~d,~d,~,3f)"
                (round (* 255 red)) (round (* 255 green))
                (round (* 255 blue)) (coerce (or alpha 1) 'double-float)))
    (error () "none")))

(defun css-font-family (style)
  (case (clim:text-style-family style)
    (:fix "DejaVu Sans Mono, Menlo, monospace")
    (:serif "DejaVu Serif, Noto Serif, serif")
    (t "Noto Sans, DejaVu Sans, sans-serif")))

(defun css-font-style (style)
  (if (member (clim:text-style-face style) '(:italic :bold-italic) :test #'eq)
      "italic" "normal"))

(defun css-font-weight (style)
  (if (member (clim:text-style-face style) '(:bold :bold-italic) :test #'eq)
      "bold" "normal"))

(defun css-font-size (style)
  (let ((size (and style (clim:text-style-size style))))
    (if (and (numberp size) (plusp size)) size 12)))

;;; ---------------------------------------------------------------------------
;;; Primitive writers
;;; ---------------------------------------------------------------------------

(defun svg-write (canvas control &rest args)
  (apply #'format (svg-canvas-out canvas) control args))

(defun svg-rect (canvas x1 y1 x2 y2 &key (fill "none") (stroke "none")
                                       (stroke-width 1) rx)
  (svg-write canvas "<rect x=\"~a\" y=\"~a\" width=\"~a\" height=\"~a\"~@[ rx=\"~a\"~] fill=\"~a\""
             (svg-number x1) (svg-number y1)
             (svg-number (- x2 x1)) (svg-number (- y2 y1))
             (and rx (plusp rx) (svg-number rx))
             fill)
  (unless (string= stroke "none")
    (svg-write canvas " stroke=\"~a\" stroke-width=\"~a\""
               stroke (svg-number stroke-width)))
  (svg-write canvas "/>"))

(defun svg-line (canvas x1 y1 x2 y2 &key (stroke "#000") (stroke-width 1) dash)
  (svg-write canvas "<line x1=\"~a\" y1=\"~a\" x2=\"~a\" y2=\"~a\" stroke=\"~a\" stroke-width=\"~a\""
             (svg-number x1) (svg-number y1)
             (svg-number x2) (svg-number y2)
             stroke (svg-number stroke-width))
  (when dash
    (svg-write canvas " stroke-dasharray=\"~a\"" dash))
  (svg-write canvas "/>"))

(defun svg-text (canvas string x baseline style ink)
  (svg-write canvas "<text x=\"~a\" y=\"~a\" font-family=\"~a\" font-size=\"~a\" font-style=\"~a\" font-weight=\"~a\" fill=\"~a\">~a</text>"
             (svg-number x) (svg-number baseline)
             (css-font-family style) (svg-number (css-font-size style))
             (css-font-style style) (css-font-weight style)
             (css-color ink) (svg-escape string)))

;;; ---------------------------------------------------------------------------
;;; Base64 + embedded images
;;; ---------------------------------------------------------------------------

(defparameter +base64-alphabet+
  "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/")

(defun base64-encode (bytes)
  (with-output-to-string (out)
    (loop for index from 0 below (length bytes) by 3
          for b0 = (aref bytes index)
          for b1 = (if (< (1+ index) (length bytes)) (aref bytes (1+ index)) 0)
          for b2 = (if (< (+ index 2) (length bytes)) (aref bytes (+ index 2)) 0)
          for word = (logior (ash b0 16) (ash b1 8) b2)
          do (write-char (char +base64-alphabet+ (ldb (byte 6 18) word)) out)
             (write-char (char +base64-alphabet+ (ldb (byte 6 12) word)) out)
             (write-char (if (< (1+ index) (length bytes))
                             (char +base64-alphabet+ (ldb (byte 6 6) word))
                             #\=)
                         out)
             (write-char (if (< (+ index 2) (length bytes))
                             (char +base64-alphabet+ (ldb (byte 6 0) word))
                             #\=)
                         out))))

(defun read-file-bytes (pathname)
  (with-open-file (stream pathname :direction :input
                                   :element-type '(unsigned-byte 8))
    (let ((bytes (make-array (file-length stream)
                             :element-type '(unsigned-byte 8))))
      (read-sequence bytes stream)
      bytes)))

(defun pattern-png-bytes (pattern)
  "把 CLIM pattern 编码成 PNG 字节（第一版：整图重编码，不嵌入原始文件字节）。"
  (let* ((array (clime:pattern-array pattern))
         (image (make-instance 'clime:image-pattern :array array)))
    (uiop:with-temporary-file (:pathname pathname :type "png" :keep nil)
      (climi::write-bitmap-file image pathname :format :png)
      (read-file-bytes pathname))))

(defun svg-write-image (canvas pattern x y width height)
  (let ((bytes (pattern-png-bytes pattern)))
    (svg-write canvas "<image x=\"~a\" y=\"~a\" width=\"~a\" height=\"~a\" xlink:href=\"data:image/png;base64,~a\"/>"
               (svg-number x) (svg-number y)
               (svg-number width) (svg-number height)
               (base64-encode bytes))))

;;; ---------------------------------------------------------------------------
;;; SVG painter
;;; ---------------------------------------------------------------------------

(defclass svg-painter (tsclim:typeset-painter)
  ((canvas :initarg :canvas :reader svg-painter-canvas))
  (:documentation "把排版盒画成 SVG 元素；遍历与几何来自 EIKONAL.TYPESETTING.CLIM。"))

(defmethod tsclim:typeset-painter-subpainter
    ((painter svg-painter) &key (x (tsclim:typeset-painter-x painter))
                             (y (tsclim:typeset-painter-y painter))
                             (baseline (tsclim:typeset-painter-baseline painter)))
  (make-instance 'svg-painter
                 :canvas (svg-painter-canvas painter)
                 :x x :y y :baseline baseline))

(defmethod tsclim:paint-typeset-text
    ((painter svg-painter) (box ts:text-box) x baseline)
  (let* ((canvas (svg-painter-canvas painter))
         (context (ts:text-box-context box))
         (string (ts:text-box-string box))
         (style (ts:text-box-style box))
         (ink (or (ts:text-box-ink box) (getf context :ink) clim:+black+))
         (width (ts:box-width box))
         (ascent (ts:box-height box))
         (descent (ts:box-depth box))
         (inline-code (and (getf context :code)
                           (not (getf context :code-block)))))
    ;; 行内代码 chip：与 GUI 的 render-text 同几何（略矮、圆角）。
    (when (and inline-code (getf context :background-ink))
      (let* ((inset (max 3 (round (max 1 (+ ascent descent)) 14))))
        (svg-rect canvas x (+ (- baseline ascent) inset)
                  (+ x width) (- (+ baseline descent) inset)
                  :fill (css-color (getf context :background-ink))
                  :rx (max 3 (round (+ ascent descent) 6)))))
    (svg-text canvas string x baseline style ink)
    (when (getf context :underline)
      (let ((line-y (+ baseline (max 1 (round (max 1 descent) 4)))))
        (svg-line canvas x line-y (+ x width) line-y
                  :stroke (css-color ink))))
    (when (getf context :strikethrough)
      (let ((line-y (- baseline (round ascent 2))))
        (svg-line canvas x line-y (+ x width) line-y
                  :stroke (css-color ink))))
    box))

(defmethod tsclim:paint-typeset-object
    ((painter svg-painter) (box tsclim:typeset-object-box) x baseline)
  (let ((object (tsclim:typeset-object-box-object box)))
    (cond
      ((typep object 'clime:pattern)
       (svg-write-image (svg-painter-canvas painter) object
                        x (- baseline (ts:box-height box))
                        (ts:box-width box)
                        (+ (ts:box-height box) (ts:box-depth box))))
      (t
       ;; 公式/其它对象的第一版：留一个可诊断的注释，不静默缩成空白。
       (let ((canvas (svg-painter-canvas painter)))
         (svg-write canvas "<!-- unsupported inline object: ~a -->"
                    (svg-escape (princ-to-string (type-of object)))))))
    box))

(defmethod tsclim:paint-typeset-piece
    ((painter svg-painter) (box tsclim:typeset-object-piece-box) x baseline)
  (let ((object (tsclim:typeset-object-piece-box-object box)))
    (if (typep object 'clime:pattern)
        (tsclim:paint-typeset-object painter box x baseline)
        (svg-write (svg-painter-canvas painter)
                   "<!-- unsupported inline object piece: ~a -->"
                   (svg-escape (princ-to-string (type-of object)))))
    box))

;;; ---------------------------------------------------------------------------
;;; Block frames (same appearance as the CLIM implementation)
;;; ---------------------------------------------------------------------------

(defun svg-table-row-header-p (box)
  (let ((path (ts:block-box-path box)))
    (and (>= (length path) 2)
         (zerop (aref path (1- (length path)))))))

(defmethod ts:paint-block-frame
    ((painter svg-painter) (box ts:block-box))
  (let* ((canvas (svg-painter-canvas painter))
         (x1 (tsclim:typeset-painter-x painter))
         (y1 (tsclim:typeset-painter-y painter))
         (width (ts:box-width box))
         (height (+ (ts:box-height box) (ts:box-depth box)))
         (x2 (+ x1 width))
         (y2 (+ y1 height))
         (kind (ts:block-box-kind box))
         (radius 6)
         (ink (lambda (face attribute fallback)
                (tsclim:block-frame-ink face attribute fallback))))
    (when (and (plusp width) (plusp height))
      (case kind
        (:code
         (svg-rect canvas x1 y1 x2 y2
                   :fill (css-color (funcall ink :chat-code :background
                                             (clim:make-gray-color 0.955)))
                   :rx radius)
         (let ((language (ts:block-box-language box)))
           (when language
             (let ((header-height (min height 18)))
               (svg-rect canvas x1 y1 x2 (+ y1 header-height)
                         :fill (css-color (funcall ink :chat-code-header :background
                                                   (clim:make-gray-color 0.92))))
               (svg-text canvas (string-downcase (string language))
                         (+ x1 8) (+ y1 (- header-height 5))
                         (clim:make-text-style :fix :roman 11)
                         (funcall ink :shadow :foreground
                                  (clim:make-gray-color 0.45))))))
         (svg-rect canvas x1 y1 x2 y2
                   :fill "none"
                   :stroke (css-color (funcall ink :chat-code-border :foreground
                                               (clim:make-gray-color 0.88)))
                   :stroke-width 1 :rx radius))
        (:quote
         (svg-rect canvas x1 y1 (+ x1 2) y2
                   :fill (css-color (funcall ink :chat-table-accent :foreground
                                             (clim:make-rgb-color 0.72 0.79 0.91)))))
        (:rule
         (let ((y (+ y1 (/ height 2))))
           (svg-line canvas x1 y x2 y
                     :stroke (css-color (funcall ink :chat-table-border :foreground
                                                 (clim:make-gray-color 0.78))))))
        (:table-row
         (when (svg-table-row-header-p box)
           (svg-rect canvas x1 y1 x2 y2
                     :fill (css-color (funcall ink :chat-table-header :background
                                               (clim:make-gray-color 0.95))))))
        (:table
         (when (> (- y2 y1) (* 2 radius))
           (svg-rect canvas (+ x1 1) (+ y1 radius) (+ x1 3) (- y2 radius)
                     :fill (css-color (funcall ink :chat-table-accent :foreground
                                               (clim:make-rgb-color 0.72 0.79 0.91)))))
         (svg-rect canvas x1 y1 x2 y2
                   :fill "none"
                   :stroke (css-color (funcall ink :chat-table-border :foreground
                                               (clim:make-gray-color 0.78)))
                   :stroke-width 1 :rx radius))
        (t nil)))
    box))

;;; ---------------------------------------------------------------------------
;;; Page → file
;;; ---------------------------------------------------------------------------

(defun svg-for-page (page &key (background :white))
  "把 PAGE 渲染成 SVG 字符串。"
  (let* ((canvas (make-svg-canvas :width (page-width page)
                                  :height (page-height page)
                                  :out (make-string-output-stream)
                                  :background background))
         (painter (make-instance 'svg-painter :canvas canvas))
         (x (page-content-x page))
         (y (- (page-content-y page) (page-y0 page))))
    (svg-write canvas "<?xml version=\"1.0\" encoding=\"UTF-8\"?>~%")
    (svg-write canvas "<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:xlink=\"http://www.w3.org/1999/xlink\" width=\"~apt\" height=\"~apt\" viewBox=\"0 0 ~a ~a\">~%"
               (svg-number (page-width page)) (svg-number (page-height page))
               (svg-number (page-width page)) (svg-number (page-height page)))
    (unless (eq background :transparent)
      (svg-rect canvas 0 0 (page-width page) (page-height page)
                :fill (css-color (background-ink background))))
    (tsclim:paint-typeset-layout (page-layout page) nil
                                 :painter painter
                                 :x x :y y
                                 :clip-y0 (page-y0 page)
                                 :clip-y1 (page-y1 page))
    (svg-write canvas "</svg>~%")
    (get-output-stream-string (svg-canvas-out canvas))))

(defun render-page-svg (page pathname &key (background :white))
  (let ((pathname (pathname pathname)))
    (ensure-directories-exist pathname)
    (with-open-file (stream pathname :direction :output :if-exists :supersede
                                       :if-does-not-exist :create
                                       :external-format :utf-8)
      (write-string (svg-for-page page :background background) stream))
    pathname))

(defclass svg-backend (export-backend)
  ()
  (:default-initargs :name :svg)
  (:documentation "SVG：每页一个矢量文件（文字是可选的 <text>）。"))

(defmethod backend-page ((backend svg-backend) page pathname
                         &key (background :white) &allow-other-keys)
  (declare (ignore backend))
  (render-page-svg page pathname :background background))

;;; ---------------------------------------------------------------------------
;;; Registration
;;; ---------------------------------------------------------------------------

(register-export-backend (make-instance 'png-backend :name :png))
(register-export-backend (make-instance 'svg-backend :name :svg))
