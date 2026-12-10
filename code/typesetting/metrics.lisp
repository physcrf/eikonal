;;;; 度量协议与固定度量桩。引擎不实现 CLIM 后端；测试/审计用 FIXED-METRICS。
(cl:in-package #:eikonal.typesetting)

(defgeneric measure-run (metrics style string)
  (:documentation "量 STRING：返回 (values width ascent descent advances)。
ADVANCES 可为 NIL（后端不提供逐 item 步进），调用方退化为逐字符测量。"))

(defgeneric style-ascent (metrics style))
(defgeneric style-descent (metrics style))
(defgeneric style-height (metrics style))

(defgeneric with-metrics-environment (metrics thunk)
  (:documentation "在 METRICS 所需的动态环境里调用 THUNK；默认直接调用。

惰性盒恢复时，CLIM 度量要重新绑定样式流（见 GUI 的 CLIM-METRICS 方法）。
"))

(defstruct fixed-metrics
  (char-width 8.0 :type real)
  (cjk-width 16.0 :type real)
  (height 14.0 :type real)
  (ascent 11.0 :type real)
  (descent 3.0 :type real))

(defun %cjk-char-p (character)
  (let ((code (char-code character)))
    (or (<= #x2E80 code #x9FFF)
        (<= #xAC00 code #xD7AF)
        (<= #xF900 code #xFAFF)
        (<= #xFF00 code #xFFEF))))

(defun advances-for-string (metrics string)
  "每个字符的宽度向量；CJK 双宽。"
  (let ((vector (make-array (length string))))
    (loop for character across string
          for index from 0
          do (setf (aref vector index)
                   (if (%cjk-char-p character)
                       (fixed-metrics-cjk-width metrics)
                       (fixed-metrics-char-width metrics))))
    vector))

(defmethod with-metrics-environment (metrics thunk)
  (declare (ignore metrics))
  (funcall thunk))

(defmethod measure-run ((metrics fixed-metrics) style string)
  (declare (ignore style))
  (let* ((advances (advances-for-string metrics string))
         (width (loop for advance across advances sum advance)))
    (values width
            (fixed-metrics-ascent metrics)
            (fixed-metrics-descent metrics)
            advances)))

(defun make-empty-line-box (metrics index &optional (path #()))
  "A zero-box line with the font's line height; used for blank source lines."
  (multiple-value-bind (width ascent descent)
      (measure-run metrics '() "")
    (let ((position (and (plusp (length path))
                         (eikonal.document:make-document-position-path path 0))))
      (make-line-box :boxes '()
                     :path path
                     :width width
                     :height (+ ascent descent)
                     :ascent ascent
                     :descent descent
                     :node-first index
                     :node-last index
                     ;; CM3 T2：空行是「后一个 break 的路径、偏移 0」。
                     :start-position position
                     :end-position position))))

(defmethod style-ascent ((metrics fixed-metrics) style)
  (declare (ignore style))
  (fixed-metrics-ascent metrics))

(defmethod style-descent ((metrics fixed-metrics) style)
  (declare (ignore style))
  (fixed-metrics-descent metrics))

(defmethod style-height ((metrics fixed-metrics) style)
  (declare (ignore style))
  (fixed-metrics-height metrics))
