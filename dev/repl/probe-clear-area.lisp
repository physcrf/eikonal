;;; 复跑探针：证明「擦除框的落点」在后端 —— medium-clear-area 必须按 sheet 坐标擦，
;;; 不能把 sheet 坐标当设备坐标直接喂给 clear-image。
;;;
;;; 做法：临时把 render-medium-mixin 的 medium-clear-area 换成一个可切换的实现
;;; （:old = 不做设备变换的旧写法，:new = 现在树里的写法），然后做同一个动作 ——
;;; **光标停在第 15 行不动，只在一行之内右移** —— 量第 14 行掉了多少暗像素。
;;;
;;; 为什么要在**一行之内**移动：这样只有第 15 行是脏的、第 14 行不会被重画，
;;; 于是第 15 行的擦除框落到哪，就在屏幕上留下到哪。窗格在窗口里的原点是 (12, 29)，
;;; 旧写法把 sheet 坐标当设备坐标用，擦除框整个落在文字**上方 29 像素** ——
;;; 正好切掉第 14 行的下半截，而第 14 行不在重画集合里，就永久残缺。
;;; 实测（demo 文档里的 “binomial:” 那一行，暗像素）：
;;;
;;;   旧写法：3438 → 2940（差 −498，等于被切掉的那 30 像素高的一条）
;;;   新写法：3438 → 3429（差 −9，只是抗锯齿边缘的抖动）
;;;
;;;   ./eikonal-repl-up.sh
;;;   ./repl-eval.sh eikonal-tools.lisp
;;;   ./repl-eval.sh demo-objects.lisp        # 需要一份铺好内容的 frame
;;;   ./repl-eval.sh probe-clear-area.lisp
;;;
;;; 每个模式前面都会先整屏重画一次（`dispatch-repaint +everywhere+`）：旧写法会把
;;; 上一行的下半截擦掉，只有整屏重画（所有擦除都排在所有绘制之前）才修得干净，
;;; 所以基线必须在这里取。跑完会把后端文件重新 load 一遍，装回真正的实现。
(cl:in-package #:eikonal.clim.render)

(defparameter *clear-impl* :new)

(defun probe-clear-old (medium x1 y1 x2 y2)
  (when-let* ((mirror (medium-drawable medium))
              (image (image-mirror-image mirror)))
    (clear-image (pattern-array image)
                 (medium-background medium)
                 x1 y1 x2 y2
                 (medium-device-region medium))))

(defun probe-clear-new (medium x1 y1 x2 y2)
  (when-let* ((mirror (medium-drawable medium))
              (image (image-mirror-image mirror)))
    (climi::with-transformed-positions* ((medium-device-transformation medium)
                                         x1 y1 x2 y2)
      (when (< x2 x1) (rotatef x2 x1))
      (when (< y2 y1) (rotatef y2 y1))
      (clear-image (pattern-array image)
                   (medium-background medium)
                   x1 y1 x2 y2
                   (medium-device-region medium)))))

(defmethod medium-clear-area ((medium render-medium-mixin) x1 y1 x2 y2)
  (ecase *clear-impl*
    (:old (probe-clear-old medium x1 y1 x2 y2))
    (:new (probe-clear-new medium x1 y1 x2 y2))))

(cl:in-package #:cl-user)

;; 跑完要重新 load 的后端文件：从 ASDF 系统反查路径，不写死绝对路径
;; （这些 form 是经 REPL 的 reader 送进去的，不是 LOAD 进来的，所以 *LOAD-TRUENAME*
;; 在这里没有值）。
(defparameter *medium-backend-file*
  (asdf:system-relative-pathname "eikonal.clim.render" "backend/medium.lisp"))

(defun probe-goto-line (line column)
  "把光标直接放到 LINE/COLUMN；随后送一个按键才会触发重绘。"
  (on-frame-result
   (lambda ()
     (let* ((pane (find-text-pane))
            (view (eikonal.clim:stream-default-view pane))
            (site (eikonal.base:site (eikonal.editor.base:eikonal.view view)))
            (cursor (eikonal.text.editing:point site)))
       (eikonal.text.editing:move-cursor-to-line cursor line column))))
  (push-key #\l eikonal.clim:+control-key+)
  (sleep 1))

(defun probe-full-repaint ()
  "整屏重画一次：擦除与绘制全部重来，任何被误擦的行都会在这一轮里补回来。"
  (on-frame-result
   (lambda ()
     (eikonal.clim:dispatch-repaint (find-text-pane) eikonal.clim:+everywhere+)))
  (sleep 2))

(defun probe-line-ink (line-number)
  "LINE-NUMBER 一行里的暗像素数（行带按实时几何取，镜像图是整窗的，故 +29）。"
  (let* ((pane (find-text-pane))
         (view (eikonal.clim:stream-default-view pane))
         (analyzer (eikonal.base:analyzer (eikonal.editor.base:eikonal.view view)))
         (image (mirror-image))
         (top (eikonal.editor.fundamental-view::line-top-of analyzer pane line-number))
         (height (eikonal.editor.fundamental-view::line-height-of analyzer pane line-number))
         (y0 (max 0 (round (+ 29 top))))
         (y1 (min (1- (climi::pattern-height image))
                  (round (+ 29 top height))))
         (dark 0))
    (loop for y from y0 to y1 do (incf dark (length (dark-pixels image y))))
    dark))

(defun probe-mode (mode)
  "在 MODE 下返回 (values 基线 一行之内右移 5 次之后)。"
  (setf eikonal.clim.render::*clear-impl* mode)
  ;; 先把光标放到第 15 行，再整屏重画：这样基线是干净的，而接下来只在一行之内移动，
  ;; 第 14 行始终不脏、不会被重画。
  (probe-goto-line 15 12)
  (probe-full-repaint)
  (on-frame-result
   (lambda () (snapshot-frame (pathname (format nil "/tmp/probe-clear-~a-before.ppm" mode)))))
  (let ((before (probe-line-ink 14)))
    (dotimes (i 5)
      (push-key #\f eikonal.clim:+control-key+)
      (sleep 0.3))
    (sleep 1)
    (on-frame-result
     (lambda () (snapshot-frame (pathname (format nil "/tmp/probe-clear-~a-after.ppm" mode)))))
    (values before (probe-line-ink 14))))

(defun probe-clear-area ()
  (let ((frame *frame*))
    (unless (and frame (eikonal.clim:application-frame-p frame))
      (error "先 (start-eikonal) 或跑一遍 demo-objects.lisp"))
    (loop for mode in '(:old :new)
          do (multiple-value-bind (before after) (probe-mode mode)
               (format t "~&@@@ medium-clear-area ~a：第 14 行暗像素 基线=~a  一行内右移 5 次后=~a  差=~a~%"
                       mode before after (- after before))))
    ;; 装回树里的实现
    (handler-bind ((warning #'muffle-warning))
      (load *medium-backend-file*))
    (format t "~&@@@ 后端 medium.lisp 已重新 load（装回真正的 medium-clear-area）~%")
    (finish-output)))

(probe-clear-area)
