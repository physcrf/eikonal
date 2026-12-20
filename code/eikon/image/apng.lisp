;;; APNG 解码：解析 PNG chunk、把每一帧重建成独立 PNG、用 opticl 解码、
;;; 再按 fcTL 的 offset / dispose / blend 合成成完整画布。
;;;
;;; 这里**不**自己写 PNG 解码器：帧重建成标准 PNG 字节流后交给 opticl（它已经
;;; 处理位深、调色板、隔行、16 位），本文件只负责 APNG 特有的帧拼装与合成。
;;; eikonal.image 不把 opticl 变成硬依赖：没有后端时调用方退回静态首帧。
(cl:in-package #:eikonal.image)

(defparameter +png-signature+ #(137 80 78 71 13 10 26 10)
  "PNG 文件签名。")

(defparameter +max-image-animation-frames+ 2000
  "单个动画最多缓存多少帧；超过就退回静态首帧。")

(defparameter +max-image-animation-bytes+ (* 64 1024 1024)
  "单个动画预合成帧的字节上限；超过就退回静态首帧。")

(defparameter +image-animation-cache-byte-limit+ (* 128 1024 1024)
  "所有动画缓存的总字节预算。")

(defparameter +image-animation-cache-limit+ 16
  "最多缓存多少个动画。")

;;; ---------------------------------------------------------------------------
;;; 字节工具
;;; ---------------------------------------------------------------------------

(declaim (inline %u16-be %u32-be))
(defun %u16-be (octets offset)
  (logior (ash (aref octets offset) 8)
          (aref octets (+ offset 1))))

(defun %u32-be (octets offset)
  (logior (ash (aref octets offset) 24)
          (ash (aref octets (+ offset 1)) 16)
          (ash (aref octets (+ offset 2)) 8)
          (aref octets (+ offset 3))))

(defparameter +crc32-table+
  (let ((table (make-array 256 :element-type '(unsigned-byte 32))))
    (dotimes (index 256 table)
      (let ((value index))
        (dotimes (bit 8)
          (setf value (if (logbitp 0 value)
                          (logxor (ash value -1) #xEDB88320)
                          (ash value -1))))
        (setf (aref table index) value)))))

(defun %crc32 (octets &optional (start 0) (end (length octets)))
  "标准 PNG CRC32（多项式 0xEDB88320，初值/终值取反）。"
  (let ((crc #xFFFFFFFF))
    (loop for index from start below end
          do (setf crc
                   (logxor (aref +crc32-table+
                                 (logand (logxor crc (aref octets index)) #xFF))
                           (ash crc -8))))
    (logxor crc #xFFFFFFFF)))

(defun %crc32-of-parts (first second)
  "两段字节拼接后的 CRC32，不真正拼接。"
  (let ((crc #xFFFFFFFF))
    (flet ((feed (octets)
             (loop for index from 0 below (length octets)
                   do (setf crc
                            (logxor (aref +crc32-table+
                                          (logand (logxor crc
                                                          (aref octets index))
                                                  #xFF))
                                    (ash crc -8))))))
      (feed first)
      (feed second))
    (logxor crc #xFFFFFFFF)))

(defun %png-signature-p (octets)
  (and (>= (length octets) 8)
       (loop for index below 8
             always (= (aref octets index) (aref +png-signature+ index)))))

(defun %chunk-type (octets offset)
  (coerce (loop for index from offset below (+ offset 4)
                collect (code-char (aref octets index)))
          'string))

(defun %chunk-data (octets offset length)
  (subseq octets (+ offset 8) (+ offset 8 length)))

;;; ---------------------------------------------------------------------------
;;; chunk 读取
;;; ---------------------------------------------------------------------------

(defun %read-all-octets (pathname)
  (with-open-file (in pathname :element-type '(unsigned-byte 8))
    (let ((octets (make-array (file-length in)
                              :element-type '(unsigned-byte 8))))
      (read-sequence octets in)
      octets)))

(defun %parse-chunks (octets)
  "OCTETS → (values 列表 是否截断)。列表元素是 (TYPE . DATA)。"
  (unless (%png-signature-p octets)
    (return-from %parse-chunks (values nil nil)))
  (let ((position 8)
        (chunks '()))
    (loop while (<= (+ position 12) (length octets))
          do (let* ((length (%u32-be octets position))
                    (end (+ position 12 length)))
               (when (> end (length octets))
                 (return-from %parse-chunks (values (nreverse chunks) t)))
               (push (cons (%chunk-type octets (+ position 4))
                           (%chunk-data octets position length))
                     chunks)
               (setf position end)))
    (values (nreverse chunks) nil)))

(defun apng-source-p (source)
  "SOURCE（路径名或 octet 向量）是不是 APNG？只扫到 acTL/IDAT，不解码像素。"
  (handler-case
      (etypecase source
        ((or string pathname)
         (with-open-file (in (pathname source) :element-type '(unsigned-byte 8))
           (let ((head (make-array 8 :element-type '(unsigned-byte 8))))
             (unless (and (= 8 (read-sequence head in))
                          (loop for index below 8
                                always (= (aref head index)
                                          (aref +png-signature+ index))))
               (return-from apng-source-p nil))
             (loop for length-bytes = (make-array 8 :element-type '(unsigned-byte 8))
                   while (= 8 (read-sequence length-bytes in))
                   do (let* ((length (%u32-be length-bytes 0))
                             (type (%chunk-type length-bytes 4)))
                        (cond ((string= type "acTL") (return-from apng-source-p t))
                              ((string= type "IDAT") (return-from apng-source-p nil))
                              ; swallow-ok: APNG 探测与解码器 stream 关闭的回落/清理路径
                              (t (unless (ignore-errors
                                           (file-position in (+ (file-position in)
                                                                length 4)))
                                   (return-from apng-source-p nil))))))
             nil)))
        (vector
         (let ((position 8)
               (length (length source)))
           (unless (%png-signature-p source)
             (return-from apng-source-p nil))
           (loop while (<= (+ position 12) length)
                 do (let* ((size (%u32-be source position))
                           (type (%chunk-type source (+ position 4))))
                      (cond ((string= type "acTL") (return-from apng-source-p t))
                            ((string= type "IDAT") (return-from apng-source-p nil)))
                      (incf position (+ 12 size))))
           nil)))
    (error () nil)))

;;; ---------------------------------------------------------------------------
;;; 帧重建
;;; ---------------------------------------------------------------------------

(defstruct (apng-frame
             (:constructor %make-apng-frame))
  width height x-offset y-offset
  delay dispose-op blend-op
  (data (make-array 0 :element-type '(unsigned-byte 8)
                      :adjustable t :fill-pointer 0)))

(defun %write-u32 (out value)
  (vector-push-extend (ldb (byte 8 24) value) out)
  (vector-push-extend (ldb (byte 8 16) value) out)
  (vector-push-extend (ldb (byte 8 8) value) out)
  (vector-push-extend (ldb (byte 8 0) value) out))

(defun %write-chunk (out type data)
  (let ((type-octets (map 'vector #'char-code type)))
    (%write-u32 out (length data))
    (loop for byte across type-octets do (vector-push-extend byte out))
    (loop for byte across data do (vector-push-extend byte out))
    (%write-u32 out (%crc32-of-parts type-octets data))))

(defun %frame-ihdr (canvas-ihdr frame)
  "用画布 IHDR 的位深/颜色类型/压缩/过滤/隔行，替换成帧自己的宽高。"
  (let ((ihdr (make-array 13 :element-type '(unsigned-byte 8))))
    (replace ihdr canvas-ihdr)
    (let ((width (apng-frame-width frame))
          (height (apng-frame-height frame)))
      (setf (aref ihdr 0) (ldb (byte 8 24) width)
            (aref ihdr 1) (ldb (byte 8 16) width)
            (aref ihdr 2) (ldb (byte 8 8) width)
            (aref ihdr 3) (ldb (byte 8 0) width)
            (aref ihdr 4) (ldb (byte 8 24) height)
            (aref ihdr 5) (ldb (byte 8 16) height)
            (aref ihdr 6) (ldb (byte 8 8) height)
            (aref ihdr 7) (ldb (byte 8 0) height)))
    ihdr))

(defun %reconstruct-frame-png (canvas-ihdr plte trns frame)
  "把一帧的压缩数据重建成一张独立 PNG 字节流。"
  (let ((out (make-array 0 :element-type '(unsigned-byte 8)
                           :adjustable t :fill-pointer 0)))
    (loop for byte across +png-signature+ do (vector-push-extend byte out))
    (%write-chunk out "IHDR" (%frame-ihdr canvas-ihdr frame))
    (when plte (%write-chunk out "PLTE" plte))
    (when trns (%write-chunk out "tRNS" trns))
    (%write-chunk out "IDAT" (apng-frame-data frame))
    (%write-chunk out "IEND" #())
    (coerce out '(simple-array (unsigned-byte 8) (*)))))

;;; ---------------------------------------------------------------------------
;;; opticl 解码与像素转换
;;; ---------------------------------------------------------------------------

(defun %decode-png-octets (octets)
  "用 opticl 在内存里解 PNG；返回 opticl 图像数组。"
  (when (fboundp 'ensure-bitmap-backend)
    (ensure-bitmap-backend))
  (let* ((maker (find-symbol "MAKE-IN-MEMORY-INPUT-STREAM" "FLEXI-STREAMS"))
         (reader (find-symbol "READ-PNG-STREAM" "OPTICL")))
    (unless (and maker (fboundp maker) reader (fboundp reader))
      (error "没有可用的 APNG 解码器（opticl / flexi-streams）。"))
    (let ((stream (funcall maker octets)))
      (unwind-protect (funcall reader stream)
        ; swallow-ok: APNG 探测与解码器 stream 关闭的回落/清理路径
        (ignore-errors (close stream))))))

(defun %channel-8 (value)
  "把 8/16 位或 0.0–1.0 浮点通道归一化到 0–255。"
  (cond ((typep value 'float)
         (max 0 (min 255 (round (* 255.0 value)))))
        ((> value 255)
         (max 0 (min 255 (round (/ value 257)))))
        (t (max 0 (min 255 value)))))

(defun %opticl-image->argb32 (image &optional tint)
  "opticl 图像数组 → (unsigned-byte 32) 的 ARGB 数组（CLIM pattern 的格式）。

TINT 是 (R G B) 0–255 时，保留每帧 alpha，把颜色统一换成 TINT —— dsh 的鲸鱼
APNG 是灰+alpha 蒙版，聊天状态行要按主题墨色染成蓝的。"
  (let* ((rank (array-rank image))
         (height (array-dimension image 0))
         (width (array-dimension image 1))
         (channels (if (>= rank 3) (array-dimension image 2) 1))
         (result (make-array (list height width)
                             :element-type '(unsigned-byte 32))))
    (dotimes (y height result)
      (dotimes (x width)
        (multiple-value-bind (red green blue alpha)
            (case channels
              (1 (let ((value (%channel-8 (aref image y x))))
                   (values value value value 255)))
              (2 (values (%channel-8 (aref image y x 0))
                         (%channel-8 (aref image y x 0))
                         (%channel-8 (aref image y x 0))
                         (%channel-8 (aref image y x 1))))
              (3 (values (%channel-8 (aref image y x 0))
                         (%channel-8 (aref image y x 1))
                         (%channel-8 (aref image y x 2))
                         255))
              (4 (values (%channel-8 (aref image y x 0))
                         (%channel-8 (aref image y x 1))
                         (%channel-8 (aref image y x 2))
                         (%channel-8 (aref image y x 3))))
              (t (error "不认识的 opticl 图像通道数：~d" channels)))
          (when tint
            (setf red (first tint)
                  green (second tint)
                  blue (third tint)))
          (setf (aref result y x)
                (logior (ash alpha 24)
                        (ash red 16)
                        (ash green 8)
                        blue)))))))

;;; ---------------------------------------------------------------------------
;;; 合成
;;; ---------------------------------------------------------------------------

(declaim (inline %argb-alpha %argb-red %argb-green %argb-blue))
(defun %argb-alpha (pixel) (ldb (byte 8 24) pixel))
(defun %argb-red (pixel) (ldb (byte 8 16) pixel))
(defun %argb-green (pixel) (ldb (byte 8 8) pixel))
(defun %argb-blue (pixel) (ldb (byte 8 0) pixel))

(defun %blend-over (source destination)
  "SOURCE OVER DESTINATION；都是 0xAARRGGBB。"
  (let ((source-alpha (%argb-alpha source)))
    (cond
      ((zerop source-alpha) destination)
      ((= source-alpha 255) source)
      (t
       (let* ((destination-alpha (%argb-alpha destination))
              (out-alpha (+ source-alpha
                             (round (* destination-alpha
                                       (- 255 source-alpha))
                                    255)))
              (denominator (* out-alpha 255)))
         (flet ((channel (source-channel destination-channel)
                  (if (zerop denominator)
                      0
                      (round (+ (* source-channel source-alpha 255)
                                (* destination-channel destination-alpha
                                   (- 255 source-alpha)))
                             denominator))))
           (logior (ash out-alpha 24)
                   (ash (channel (%argb-red source) (%argb-red destination)) 16)
                   (ash (channel (%argb-green source)
                                 (%argb-green destination))
                        8)
                   (channel (%argb-blue source) (%argb-blue destination)))))))))

(defun %copy-canvas-rect (canvas width x-offset y-offset frame-width frame-height)
  "复制 CANVAS 上帧矩形，供 disposal=PREVIOUS 恢复。"
  (let ((copy (make-array (list frame-height frame-width)
                          :element-type '(unsigned-byte 32)
                          :initial-element 0)))
    (dotimes (frame-y frame-height)
      (let ((canvas-y (+ y-offset frame-y)))
        (when (<= 0 canvas-y (1- (array-dimension canvas 0)))
          (dotimes (frame-x frame-width)
            (let ((canvas-x (+ x-offset frame-x)))
              (when (<= 0 canvas-x (1- width))
                (setf (aref copy frame-y frame-x)
                      (aref canvas canvas-y canvas-x))))))))
    copy))

(defun %draw-frame (canvas width height frame-array frame blend-op)
  "把 FRAME 按 BLEND-OP 画到 CANVAS 的帧矩形上。"
  (let ((frame-height (array-dimension frame-array 0))
        (frame-width (array-dimension frame-array 1))
        (x-offset (apng-frame-x-offset frame))
        (y-offset (apng-frame-y-offset frame)))
    (dotimes (frame-y frame-height)
      (let ((canvas-y (+ y-offset frame-y)))
        (when (<= 0 canvas-y (1- height))
          (dotimes (frame-x frame-width)
            (let ((canvas-x (+ x-offset frame-x)))
              (when (<= 0 canvas-x (1- width))
                (let ((source (aref frame-array frame-y frame-x)))
                  (setf (aref canvas canvas-y canvas-x)
                        (if (= blend-op 1)
                            (%blend-over source
                                         (aref canvas canvas-y canvas-x))
                            source))))))))))
  canvas)

(defun %clear-canvas-rect (canvas width height frame)
  (let ((x-offset (apng-frame-x-offset frame))
        (y-offset (apng-frame-y-offset frame)))
    (dotimes (frame-y (apng-frame-height frame))
      (let ((canvas-y (+ y-offset frame-y)))
        (when (<= 0 canvas-y (1- height))
          (dotimes (frame-x (apng-frame-width frame))
            (let ((canvas-x (+ x-offset frame-x)))
              (when (<= 0 canvas-x (1- width))
                (setf (aref canvas canvas-y canvas-x) 0))))))))
  canvas)

(defun %restore-canvas-rect (canvas width height frame copy)
  (let ((x-offset (apng-frame-x-offset frame))
        (y-offset (apng-frame-y-offset frame)))
    (dotimes (frame-y (apng-frame-height frame))
      (let ((canvas-y (+ y-offset frame-y)))
        (when (<= 0 canvas-y (1- height))
          (dotimes (frame-x (apng-frame-width frame))
            (let ((canvas-x (+ x-offset frame-x)))
              (when (<= 0 canvas-x (1- width))
                (setf (aref canvas canvas-y canvas-x)
                      (aref copy frame-y frame-x))))))))))

(defun %canvas-pattern (canvas width height)
  "CANVAS 的副本 → CLIM pattern（副本之后 CANVAS 继续变化也不影响它）。"
  (let ((copy (make-array (list height width)
                          :element-type '(unsigned-byte 32))))
    (dotimes (y height)
      (dotimes (x width)
        (setf (aref copy y x) (aref canvas y x))))
    (eikonal.clim:make-pattern copy '())))

;;; ---------------------------------------------------------------------------
;;; APNG 解析
;;; ---------------------------------------------------------------------------

(defun %parse-fctl (data)
  (when (>= (length data) 26)
    (let ((delay-den (%u16-be data 22)))
      (%make-apng-frame
       :width (%u32-be data 4)
       :height (%u32-be data 8)
       :x-offset (%u32-be data 12)
       :y-offset (%u32-be data 16)
       :delay (/ (%u16-be data 20)
                 (if (zerop delay-den) 100 delay-den))
       :dispose-op (aref data 24)
       :blend-op (aref data 25)))))

(defun %collect-apng-frames (chunks)
  "按 chunk 顺序把 fcTL/fdAT/IDAT 拼成帧列表。"
  (let ((frames '())
        (current nil)
        (current-uses-idat nil)
        (idat-seen-p nil))
    (labels ((finish-current ()
               (when current
                 (push current frames)
                 (setf current nil))))
      (dolist (chunk chunks)
        (let ((type (car chunk))
              (data (cdr chunk)))
          (cond
            ((string= type "fcTL")
             (finish-current)
             (setf current (%parse-fctl data)
                   current-uses-idat (not idat-seen-p)))
            ((string= type "IDAT")
             (setf idat-seen-p t)
             (when (and current current-uses-idat)
               (loop for byte across data
                     do (vector-push-extend byte (apng-frame-data current)))))
            ((string= type "fdAT")
             (when (and current (not current-uses-idat) (>= (length data) 4))
               (loop for index from 4 below (length data)
                     do (vector-push-extend (aref data index)
                                            (apng-frame-data current)))))
            ((string= type "IEND")
             (finish-current)))))
      (finish-current))
    (nreverse frames)))

(defun %decode-apng-chunks (chunks &key tint)
  "已解析 chunk 列表 → (values animation reason)。不是 APNG 时 (values nil nil)。"
  (let ((actl (cdr (assoc "acTL" chunks :test #'string=))))
    (unless actl
      (return-from %decode-apng-chunks (values nil nil)))
    (let* ((ihdr (cdr (assoc "IHDR" chunks :test #'string=)))
           (declared-frames (and (>= (length actl) 8) (%u32-be actl 0)))
           (loop-count (and (>= (length actl) 8) (%u32-be actl 4))))
      (unless (and ihdr (>= (length ihdr) 13))
        (return-from %decode-apng-chunks
          (values nil "APNG 没有有效的 IHDR。")))
      (let* ((canvas-width (%u32-be ihdr 0))
             (canvas-height (%u32-be ihdr 4))
             (frame-data (%collect-apng-frames chunks))
             (frame-count (length frame-data)))
        (unless (plusp frame-count)
          (return-from %decode-apng-chunks
            (values nil "APNG 没有可用的帧。")))
        (when (and declared-frames (> declared-frames 0)
                   (/= declared-frames frame-count))
          ;; 头部声明的帧数和实际 fcTL 数不一致：按实际帧走。
          (setf declared-frames frame-count))
        (cond
          ((> frame-count +max-image-animation-frames+)
           (values nil (format nil "动画帧数太多（~d）" frame-count)))
          ((> (* 4 canvas-width canvas-height frame-count)
              +max-image-animation-bytes+)
           (values nil (format nil "动画太大（~dx~d × ~d 帧）"
                               canvas-width canvas-height frame-count)))
          (t
           (let ((plte (cdr (assoc "PLTE" chunks :test #'string=)))
                 (trns (cdr (assoc "tRNS" chunks :test #'string=)))
                 (canvas (make-array (list canvas-height canvas-width)
                                     :element-type '(unsigned-byte 32)
                                     :initial-element 0))
                 (patterns '())
                 (delays '())
                 (bytes 0))
             (dolist (frame frame-data)
               (unless (and (plusp (apng-frame-width frame))
                            (plusp (apng-frame-height frame))
                            (<= (apng-frame-width frame) canvas-width)
                            (<= (apng-frame-height frame) canvas-height))
                 (return-from %decode-apng-chunks
                   (values nil "APNG 帧尺寸超出画布。")))
               (let* ((png (%reconstruct-frame-png ihdr plte trns frame))
                      (pixels
                        (handler-case
                            (%opticl-image->argb32 (%decode-png-octets png)
                                                   tint)
                          (error (condition)
                            (return-from %decode-apng-chunks
                              (values nil
                                      (format nil "APNG 帧解码失败：~a"
                                              condition))))))
                      (previous
                        (and (= (apng-frame-dispose-op frame) 2)
                             (%copy-canvas-rect
                              canvas canvas-width
                              (apng-frame-x-offset frame)
                              (apng-frame-y-offset frame)
                              (apng-frame-width frame)
                              (apng-frame-height frame)))))
                 (%draw-frame canvas canvas-width canvas-height
                              pixels frame (apng-frame-blend-op frame))
                 (push (%canvas-pattern canvas canvas-width canvas-height)
                       patterns)
                 (push (apng-frame-delay frame) delays)
                 (incf bytes (* 4 canvas-width canvas-height))
                 (when (> bytes +max-image-animation-bytes+)
                   (return-from %decode-apng-chunks
                     (values nil "动画解码后超过内存预算。")))
                 (case (apng-frame-dispose-op frame)
                   (1 (%clear-canvas-rect canvas canvas-width
                                          canvas-height frame))
                   (2 (%restore-canvas-rect canvas canvas-width
                                            canvas-height frame previous)))))
             (values
              (make-image-animation (nreverse patterns) (nreverse delays)
                                    :loop-count (or loop-count 0)
                                    :canvas-width canvas-width
                                    :canvas-height canvas-height)
              nil))))))))

(defun %decode-apng-octets (octets &key tint)
  (multiple-value-bind (chunks truncated) (%parse-chunks octets)
    (cond
      ((and truncated (assoc "acTL" chunks :test #'string=))
       (values nil "APNG 数据被截断。"))
      (truncated (values nil nil))
      (t (%decode-apng-chunks chunks :tint tint)))))

(defun decode-apng-file (pathname &key tint)
  "解 PATHNAME 的 APNG；返回 (values animation reason)。
不是 APNG 时 animation 与 reason 都是 NIL。TINT 是 (R G B) 时按蒙版染色。"
  (handler-case
      (%decode-apng-octets (%read-all-octets pathname) :tint tint)
    (error (condition)
      (if (apng-source-p pathname)
          (values nil (princ-to-string condition))
          (values nil nil)))))

(defun decode-apng-bytes (octets &key tint)
  "解 OCTETS 里的 APNG；返回 (values animation reason)。"
  (handler-case
      (%decode-apng-octets octets :tint tint)
    (error (condition)
      (if (apng-source-p octets)
          (values nil (princ-to-string condition))
          (values nil nil)))))
