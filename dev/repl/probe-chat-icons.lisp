;;; 每一档的行首图标真画在面板上——留一张整幅镜像给人看。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-chat-icons.lisp
;;;
;;; 为什么要有它：`dev/audits/check-chat-icons.lisp` 只证明「每一档的几何画出来有墨」，
;;; 证明不了**排进折叠行之后**的样子（方框多宽、跟标题离多远、跟正文基线对不对齐、
;;; 墨色是不是跟着那一档走）。这些只有把面板真画出来才看得见 —— 而 dsh web 那套图标是
;;; 14–16 px 的线稿，「像不像」最终要眼睛判（用户 2026-10-17 的诉求就是这一条）。
;;;
;;; 造法：给面板塞几条工具行（每条的工具名决定它走哪一档，见 EIKONAL.CHAT 的
;;; CHAT-TOOL-DISPLAY-CATEGORY）+ 一条思考，刷新，然后把镜像写成 PPM。图落在工作区的
;;; `_icon-cmp/` 下（不是 /tmp：那里跑完就没了），文件名与档位一一对应。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-chat-icons-probe/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  ;; 图标带那一条走 :RASTER 后端（离屏渲染），与 check-chat-icons.lisp 同一个后端。
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defparameter *out* "/home/crf/.quicklisp/local-projects/_icon-cmp/panel-icons.ppm")

(defun mirror-image (frame)
  "整幅窗口镜像（与 probe-chat-panel.lisp 同一个取法）。"
  (let ((mirror (eikonal.clim:sheet-direct-mirror
                 (eikonal.clim:frame-top-level-sheet frame))))
    (and mirror (eikonal.clim.render:image-mirror-image mirror))))

(defun write-ppm (image path)
  "把镜像写成 P6 PPM，回答 PATH。"
  (let ((array (climi::pattern-array image))
        (w (climi::pattern-width image))
        (h (climi::pattern-height image)))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :element-type '(unsigned-byte 8))
      (flet ((put (string)
               (map nil (lambda (c) (write-byte (char-code c) out)) string)))
        (put (format nil "P6~%~a ~a~%255~%" w h))
        (dotimes (y h)
          (dotimes (x w)
            (let ((pixel (aref array y x)))
              (write-byte (ldb (byte 8 16) pixel) out)
              (write-byte (ldb (byte 8 8) pixel) out)
              (write-byte (ldb (byte 8 0) pixel) out)))))))
  path)

(defparameter *eikonal* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "chat icons probe")

(loop repeat 60 until (and *eikonal* (eikonal.editor.base::frame-chat-transcript *eikonal*))
      do (sleep 0.5))
(sleep 3)

(let* ((session (eikonal.editor.base::frame-chat-session *eikonal*))
       ;; 工具名 → 那一档（见 EIKONAL.CHAT 的 CHAT-TOOL-DISPLAY-CATEGORY）。每行都用**真**工具名，
       ;; 这样档位是函数自己认出来的，不是这里替它选的。
       (rows '(("grep foo" . "Grep")            ; :search 放大镜
               ("web_search 天气" . "网页搜索")   ; :globe 子午线地球
               ("read /tmp/a.lisp" . "读取")      ; :browse 文档框
               ("bash ls" . "Bash")               ; :terminal 方框 >_
               ("edit /tmp/a.lisp" . "编辑")      ; :edit 铅笔
               ("write /tmp/b.lisp" . "写入")     ; :edit 铅笔
               ("run_code print(1)" . "代码")      ; :code 井号
               ("todo_write 3 项" . "更新任务清单") ; :checklist 清单
               ("read /tmp/c" . "读取（认不出的工具给 Sparkle）"))))
  ;; 一条正式回答把前面那串过程行「封」起来，于是它们合成一个折叠块（见 CHAT-TRANSCRIPT-ITEMS），
  ;; 块里每条各自一行、各自带自己的图标。
  (dolist (row rows)
    (eikonal.chat:chat-append-message session :assistant (car row) :kind :tool-call)
    (eikonal.chat:chat-append-message session :assistant "结果" :kind :tool-result))
  (eikonal.chat:chat-append-message session :assistant "（上面这些是图标样张）")
  (eikonal.chat:chat-append-message session :assistant "样张用的思考" :kind :reasoning)
  (eikonal.chat:chat-append-message session :assistant "回答里也带一行思考的样张")
  ;; 那个过程串默认收着（总账行没有图标，与 dsh web 一致），要**展开**才看得见每一条
  ;; 自己的图标 —— 这一张图看的就是它们。
  (eikonal.editor.base::set-all-chat-message-expanded session t)
  (eikonal.editor.base::refresh-chat-transcript *eikonal*)
  (sleep 1.5)
  (let ((image (mirror-image *eikonal*)))
    (if image
        (format t "~&@@@ 抓到图标样张 -> ~a~%" (write-ppm image *out*))
        (format t "~&@@@ 抓不到镜像~%")))
  ;; 再来一条**只有图标**的带子（十档并排、离屏渲染）：对比图要用它，别从面板截图里抠。
  (let* ((categories '(:think :search :globe :browse :terminal :edit :code
                       :checklist :question :generic))
         (box eikonal.editor.base::+chat-icon-box+)
         (gap 8)
         (width (+ (* (length categories) box) (* (1- (length categories)) gap)))
         (strip (eikonal.clim.extensions:with-output-to-drawing-stream
                    (stream :raster :pattern :width width :height box)
                  (loop for category in categories
                        for index from 0
                        do (eikonal.clim:with-translation (stream (* index (+ box gap)) 0)
                             (eikonal.editor.base::chat-draw-category-icon stream category 0 0))))))
    (format t "~&@@@ 图标带 -> ~a~%"
            (write-ppm strip "/home/crf/.quicklisp/local-projects/_icon-cmp/icon-strip.ppm")))
  (finish-output)
  (uiop:quit 0))
