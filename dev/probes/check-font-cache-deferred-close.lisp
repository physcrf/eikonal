;;; check-font-cache-deferred-close.lisp --- 2026-12-13: 字体 loader 晚一代关闭。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-font-cache-deferred-close.lisp
;;;
;;; 现场：聊天时间标签 TEXT-STYLE-MAPPING 拿到字体后，另一个线程
;;; INVALIDATE-PORT-FONT-CACHE 把 loader 的 stream 关掉，下一次 glyph 读取报
;;; `DejaVuSans.ttf ... is closed`。修法：当前代 loader 留到下一次失效再关。
;;; 这个探针解析一个小号 :sans-serif 字体，失效一次后它仍能读 glyph；再失效
;;; 一次才关闭。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0) (defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 200)) until (funcall predicate) do (sleep 0.005))
  (funcall predicate))

(defvar *frame* nil)
(defvar *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal font deferred close"))

(unwind-protect
     (progn
       (check "离屏 frame 起来了"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes *frame*))))))
       (let* ((port (eikonal.clim:port *frame*))
              (style (eikonal.clim:make-text-style :sans-serif :roman :small))
              (font (eikonal.clim:text-style-mapping port style))
              (face (slot-value font 'eikonal.clim.truetype::face))
              (loader (slot-value face 'eikonal.clim.truetype::font-loader))
              (stream (zpb-ttf::input-stream loader)))
         (check "解析到 :sans-serif 字体"
                (and font (eq (type-of font) 'eikonal.clim.truetype::cached-truetype-font)))
         (check "失效前 loader 的 stream 是开的"
                (and stream (open-stream-p stream)))
         (eikonal.clim.truetype:invalidate-port-font-cache port)
         (check "第一次失效后当前代 loader 仍开着"
                (and stream (open-stream-p stream)))
         (check "仍能读 glyph（不会撞 closed stream）"
                (handler-case (not (null (zpb-ttf:find-glyph #\A loader)))
                  (error (c) (format nil "~a" c))))
         (eikonal.clim.truetype:invalidate-port-font-cache port)
         (check "第二次失效后上一代 loader 关闭"
                (not (open-stream-p stream)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 字体缓存晚关闭探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ FONT-CACHE-DEFERRED-CLOSE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FONT-CACHE-DEFERRED-CLOSE-FAILED~%") (uiop:quit 1)))
