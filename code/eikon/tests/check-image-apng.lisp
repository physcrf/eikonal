;;; APNG 解码与动画模型：不打开窗口，直接验 chunk 解析、帧合成、延时/循环、
;;; 播放时钟、缓存与降级。
;;;
;;;   sbcl --non-interactive --load tests/check-image-apng.lisp
;;;
;;; 测试样本由 tests/fixtures/generate.py 生成（Pillow，不在测试时依赖 Python）。
(cl:in-package #:cl-user)

(require :asdf)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))
(defparameter *bootstrap*
  (merge-pathnames "../../../dev/bootstrap.lisp" *tests-directory*))

(unless (probe-file *bootstrap*)
  (format *error-output* "~&找不到 eikonal 的 dev/bootstrap.lisp：~a~%" *bootstrap*)
  (uiop:quit 2))
(load *bootstrap*)

(let ((fasl (merge-pathnames "_eikonal-fasl/" *root*)))
  (ensure-directories-exist fasl)
  (setf asdf:*user-cache* (merge-pathnames "user-cache/" fasl))
  (asdf:initialize-output-translations
   `(:output-translations
     (,(merge-pathnames "**/*.*" *workspace*) ,(merge-pathnames "**/*.*" fasl))
     :inherit-configuration)))

(asdf:load-asd (merge-pathnames "eikonal.image.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.image")
  (asdf:load-system "eikonal.clim.bitmaps"))

(load (merge-pathnames "test-support.lisp"
                            (uiop:pathname-directory-pathname *load-truename*)))

(defun fixture (name)
  (merge-pathnames (format nil "tests/fixtures/~a" name) *root*))

(defun pattern-pixel (pattern x y)
  "pattern 的 ARGB32 像素；测试专用（pattern-array 是 CLIM 内部读取器）。"
  (let ((array (funcall (find-symbol "PATTERN-ARRAY" "EIKONAL.CLIM.INTERNALS")
                        pattern)))
    (aref array y x)))

(defun animation-pixel (animation frame x y)
  (pattern-pixel (aref (eikonal.image:image-animation-frames animation) frame)
                 x y))

(defun argb (a r g b)
  (logior (ash a 24) (ash r 16) (ash g 8) b))

;;; 1. APNG 识别
(check "basic.png 是 APNG"
       (eikonal.image:apng-source-p (fixture "basic.png")))
(check "static.png 不是 APNG"
       (not (eikonal.image:apng-source-p (fixture "static.png"))))
(check "截断文件仍能认出 acTL"
       (eikonal.image:apng-source-p (fixture "truncated.png")))

;;; 2. 基本解码、像素与延时
(multiple-value-bind (animation reason)
    (eikonal.image:decode-apng-file (fixture "basic.png"))
  (check "basic.png 解出动画" (eikonal.image:image-animation-p animation) reason)
  (check "basic.png 两帧"
         (= 2 (eikonal.image:image-animation-frame-count animation)))
  (check "basic.png 画布 2x2"
         (and (= 2 (eikonal.image:image-animation-canvas-width animation))
              (= 2 (eikonal.image:image-animation-canvas-height animation))))
  (check "basic.png 延时 100ms/200ms"
         (equalp #(0.1d0 0.2d0)
                 (eikonal.image:image-animation-delays animation))
         (format nil "~a" (eikonal.image:image-animation-delays animation)))
  (check "basic.png 无限循环"
         (zerop (eikonal.image:image-animation-loop-count animation)))
  (check "第一帧红色"
         (= (argb #xFF #xFF 0 0) (animation-pixel animation 0 0 0)))
  (check "第二帧蓝色"
         (= (argb #xFF 0 0 #xFF) (animation-pixel animation 1 1 1)))
  (check "时间 → 帧：0.05s 第 0 帧"
         (eql 0 (eikonal.image:image-animation-frame-at animation 0.05d0)))
  (check "时间 → 帧：0.15s 第 1 帧"
         (eql 1 (eikonal.image:image-animation-frame-at animation 0.15d0)))
  (check "无限循环回绕：0.35s 第 0 帧"
         (eql 0 (eikonal.image:image-animation-frame-at animation 0.35d0)))
  (check "下一帧延时（0.05s 处）约 50ms"
         (let ((delay (eikonal.image:image-animation-next-frame-delay
                        animation 0.05d0)))
           (and delay (< 0.049 delay) (> 0.051 delay)))))

;;; 2b. 蒙版染色（聊天状态行鲸鱼用）
(multiple-value-bind (animation reason)
    (eikonal.image:decode-apng-file (fixture "basic.png") :tint '(1 2 3))
  (check "tint 覆盖 RGB、保留 alpha"
         (and (eikonal.image:image-animation-p animation)
              (= (argb #xFF 1 2 3) (animation-pixel animation 0 0 0))
              (= (argb #xFF 1 2 3) (animation-pixel animation 1 1 1)))
         reason))

;;; 3. dispose_op / offset
(multiple-value-bind (animation reason)
    (eikonal.image:decode-apng-file (fixture "dispose-background.png"))
  (check "dispose-background.png 解出动画"
         (eikonal.image:image-animation-p animation) reason)
  (check "帧 0 全绿"
         (= (argb #xFF 0 #xFF 0) (animation-pixel animation 0 0 0)))
  (check "帧 1 offset 外围透明"
         (zerop (animation-pixel animation 1 0 0)))
  (check "帧 1 offset 内是红"
         (= (argb #xFF #xFF 0 0) (animation-pixel animation 1 1 1)))
  (check "dispose BACKGROUND 后帧 2 全蓝"
         (= (argb #xFF 0 0 #xFF) (animation-pixel animation 2 0 0))))

(multiple-value-bind (animation reason)
    (eikonal.image:decode-apng-file (fixture "dispose-previous-3.png"))
  (check "dispose-previous-3.png 解出动画"
         (eikonal.image:image-animation-p animation) reason)
  (check "dispose PREVIOUS 恢复帧 1 之前的绿色"
         (= (argb #xFF 0 #xFF 0) (animation-pixel animation 2 1 1))))

;;; 4. 调色板与有限循环
(multiple-value-bind (animation reason)
    (eikonal.image:decode-apng-file (fixture "palette.png"))
  (check "调色板 APNG 解出动画"
         (eikonal.image:image-animation-p animation) reason)
  (check "调色板第一帧红、第二帧蓝"
         (and (= (argb #xFF #xFF 0 0) (animation-pixel animation 0 0 0))
              (= (argb #xFF 0 0 #xFF) (animation-pixel animation 1 0 0)))))

(multiple-value-bind (animation reason)
    (eikonal.image:decode-apng-file (fixture "finite-loop.png"))
  (check "有限循环 APNG 解出动画"
         (eikonal.image:image-animation-p animation) reason)
  (check "有限循环次数 3"
         (= 3 (eikonal.image:image-animation-loop-count animation)))
  (check "播完停在最后一帧"
         (and (eql 1 (eikonal.image:image-animation-frame-at animation 0.35d0))
              (eikonal.image:image-animation-finished-p animation 0.35d0)))
  (check "播完没有下一帧"
         (null (eikonal.image:image-animation-next-frame-delay
                animation 0.35d0))))

;;; 5. 坏文件降级
(multiple-value-bind (animation reason)
    (eikonal.image:decode-apng-file (fixture "truncated.png"))
  (check "截断 APNG 不返回动画" (null animation))
  (check "截断 APNG 给出原因" (and reason (plusp (length reason))) reason))

;;; 6. image-object 集成：时钟、暂停、缓存、刷新
(let ((object (eikonal.image:make-image (namestring (fixture "basic.png")))))
  (check "解码前 animated-p 为 NIL"
         (not (eikonal.image:image-object-animated-p object)))
  (check "APNG 来源被识别"
         (eikonal.image:image-object-apng-source-p object))
  (check "解码得到 pattern"
         (let ((pattern (eikonal.image:image-object-pattern object)))
           (and pattern
                (= 2 (eikonal.clim:pattern-width pattern))
                (= 2 (eikonal.clim:pattern-height pattern)))))
  (check "解码后 animated-p"
         (eikonal.image:image-object-animated-p object))
  (eikonal.image:image-object-current-pattern object)
  (eikonal.image:image-object-animation-pause object)
  (sleep 0.15)
  (check "第 0 帧暂停后不前进"
         (eql 0 (eikonal.image:image-object-animation-frame-index object)))
  (eikonal.image:image-object-animation-resume object)
  (sleep 0.12)
  (check "播放时钟推进到第 1 帧"
         (eql 1 (eikonal.image:image-object-animation-frame-index object))
         (format nil "frame=~a" (eikonal.image:image-object-animation-frame-index object)))
  (eikonal.image:image-object-animation-pause object)
  (let ((frame (eikonal.image:image-object-animation-frame-index object)))
    (sleep 0.1)
    (check "暂停后帧不变"
           (eql frame (eikonal.image:image-object-animation-frame-index object))))
  (check "暂停后没有下一帧"
         (null (eikonal.image:image-object-animation-next-delay object)))
  (eikonal.image:image-object-animation-resume object)
  (check "恢复后有下一帧"
         (not (null (eikonal.image:image-object-animation-next-delay object))))
  (eikonal.image:image-object-animation-reset object)
  (check "重播回到第 0 帧"
         (eql 0 (eikonal.image:image-object-animation-frame-index object)))
  (let ((other (eikonal.image:make-image (namestring (fixture "basic.png")))))
    (eikonal.image:image-object-pattern other)
    (check "同一文件共享动画缓存"
           (eq (eikonal.image:image-object-animation object)
               (eikonal.image:image-object-animation other)))
    (eikonal.image:refresh-image-object object)
    (check "reload 清掉动画"
           (null (eikonal.image::%animation object)))))

;;; 6b. 嵌入字节来源与预算
(defun read-octets (path)
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (let ((octets (make-array (file-length in)
                              :element-type '(unsigned-byte 8))))
      (read-sequence octets in)
      octets)))

(let ((object (eikonal.image:make-image-from-bytes
               (read-octets (fixture "basic.png")) :format :png)))
  (check "嵌入字节 APNG 解码"
         (and (eikonal.image:image-object-pattern object)
              (eikonal.image:image-object-animated-p object)))
  (check "嵌入字节 APNG 两帧"
         (= 2 (eikonal.image:image-animation-frame-count
               (eikonal.image:image-object-animation object)))))

(let ((eikonal.image:+max-image-animation-frames+ 1))
  (multiple-value-bind (animation reason)
      (eikonal.image:decode-apng-file (fixture "basic.png"))
    (check "超过帧数上限不播" (null animation))
    (check "超限给出原因" (and reason (plusp (length reason))) reason)))

;;; 6c. 异步 APNG 与 reload
(let ((object (eikonal.image:make-image (namestring (fixture "basic.png")))))
  (eikonal.image:image-object-start-async-decode object)
  (check "异步 APNG 解码完成"
         (eq :done (eikonal.image:image-object-wait object :timeout 10)))
  (eikonal.image:refresh-image-object object)
  (eikonal.image:image-object-start-async-decode object)
  (check "reload 后可以再次异步解码"
         (eq :done (eikonal.image:image-object-wait object :timeout 10))))

;;; 6d. builder 重建对象时复用播放时钟
(let ((first (eikonal.image:make-image (namestring (fixture "basic.png"))))
      (second (eikonal.image:make-image (namestring (fixture "basic.png")))))
  (eikonal.image:image-object-pattern first)
  (eikonal.image:image-object-current-pattern first)
  (sleep 0.12)
  (eikonal.image:image-object-pattern second)
  (check "重建的 image-object 复用播放时钟"
         (>= (or (eikonal.image:image-object-animation-frame-index second) 0) 1)
         (format nil "frame=~a"
                 (eikonal.image:image-object-animation-frame-index second))))

;;; 7. 全局开关
(let ((object (eikonal.image:make-image (namestring (fixture "basic.png"))))
      (eikonal.image:*image-animation-enabled* nil))
  (eikonal.image:image-object-pattern object)
  (eikonal.image:image-object-current-pattern object)
  (sleep 0.12)
  (check "关闭动画后停在第一帧"
         (eql 0 (eikonal.image:image-object-animation-frame-index object)))
  (check "关闭动画后没有下一帧"
         (null (eikonal.image:image-object-animation-next-delay object))))

(format t "~&@@@ APNG 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ DONE~%")
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
