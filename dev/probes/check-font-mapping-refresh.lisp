;;; check-font-mapping-refresh.lisp --- 2026-12-13: 字体失效后 TEXT-STYLE-MAPPING 必须换新字体。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-font-mapping-refresh.lisp
;;;
;;; 现场：聊天输入后，`chat-presentation-paint` / `document-surface-paint` 报
;;; `DejaVuSans.ttf ... is closed`。根因不是 loader 关得太早，而是 CLIM 的
;;; `PORT-TEXT-STYLE-MAPPINGS`（TEXT-STYLE-MAPPING 的 :AROUND 缓存，键是 interned
;;; 的 text-style 对象）从来不随 INVALIDATE-PORT-FONT-CACHE 一起清。失效后它仍返回
;;; 取消映射前的旧字体；旧 loader 晚一代被关掉，于是之后每次按这个 style 画字都读
;;; closed stream。这个探针：解析小号 :sans-serif → 失效两次（旧字体确实被关）→
;;; 再查同一 style，必须拿到新字体且能量宽。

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

(defun truetype-font-stream (font)
  "FONT 的 zpb-ttf loader stream；不是 zpb 字体时给 NIL。"
  (ignore-errors
    (let* ((face (slot-value font 'eikonal.clim.truetype::face))
           (loader (slot-value face 'eikonal.clim.truetype::font-loader)))
      (zpb-ttf::input-stream loader))))

(defun truetype-font-closed-p (font)
  (let ((stream (truetype-font-stream font)))
    (and stream (not (open-stream-p stream)))))

(defvar *frame* nil)
(defvar *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal font mapping refresh"))

(unwind-protect
     (progn
       (check "离屏 frame 起来了"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes *frame*))))))
       (let* ((port (eikonal.clim:port *frame*))
              (pane (or (ignore-errors (eikonal.clim:frame-standard-output *frame*))
                        (ignore-errors (eikonal.editor.api:frame-main-surface-pane *frame*))))
              ;; 聊天时间标签用的正是这个 style（chat-presentation-paint.lisp）。
              (style (eikonal.clim:make-text-style :sans-serif :roman :small))
              (font1 (eikonal.clim:text-style-mapping port style))
              (stream1 (truetype-font-stream font1)))
         (check "解析到 :sans-serif 字体"
                (and font1 (typep font1 'eikonal.clim.truetype:truetype-font)))
         (check "失效前 loader stream 是开的"
                (and stream1 (open-stream-p stream1)))
         ;; 两次失效把上一代的 loader 真正关掉（INVALIDATE 的晚一代语义）。
         (eikonal.clim.truetype:invalidate-port-font-cache port)
         (eikonal.clim.truetype:invalidate-port-font-cache port)
         (check "两次失效后旧字体的 loader 确实关了"
                (truetype-font-closed-p font1))
         (let ((font2 (eikonal.clim:text-style-mapping port style)))
           (check "失效后同一 text-style 换成新字体（不复用旧字体）"
                  (and font2 (not (eq font1 font2)))
                  (format nil "~s" (and (eq font1 font2) :same)))
           (check "新字体的 loader stream 是开的"
                  (let ((stream2 (truetype-font-stream font2)))
                    (and stream2 (open-stream-p stream2))))
           (check "按该 text-style 能量宽（不撞 closed stream）"
                  (handler-case
                      (let ((width (eikonal.clim:stream-string-width
                                    pane "12:34" :text-style style)))
                        (and (numberp width) (plusp width)))
                    (error (condition)
                      (format t "~&@@@ 量宽报错：~a~%" condition)
                      nil))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 字体映射刷新探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ FONT-MAPPING-REFRESH-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FONT-MAPPING-REFRESH-FAILED~%") (uiop:quit 1)))
