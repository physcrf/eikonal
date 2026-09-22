;;; 诊断：一个 frame 里放一行公式，看它重画时报不报错。
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "second-climacs-math" :silent t))

;; 在绘制入口挂错误处理（绘制发生在 frame 的事件线程，错误平时看不见）
(defmethod second-climacs-clim-view-fundamental::draw-line :around
    (pane analyzer contents line-number)
  (handler-case (call-next-method)
    (error (c)
      (format t "~&@@@DRAW-ERROR 第 ~a 行: ~a~%" line-number c)
      (finish-output))))

(defparameter *probe-frame* (make-climacs-frame))

(on-frame-result
 (lambda ()
   (let* ((view (clim:stream-default-view (find-text-pane *probe-frame*)))
          (buffer (second-climacs-base:buffer
                   (second-climacs-base:analyzer
                    (second-climacs-clim-base:climacs-view view)))))
     (second-climacs-clim-base:insert-document
      buffer
      (list "only text first"
            '(:line)
            "then a formula: "
            (second-climacs-math:make-math-formula '(+ a b) :scale 2/65536)
            '(:line)
            "after the formula"))))
 *probe-frame*)

(push-key #\l clim:+control-key+ *probe-frame*)
(sleep 3)
(on-frame-result (lambda () (snapshot-frame
                             #p"/home/crf/.quicklisp/local-projects/eikonal/dev/probe-frame.ppm"
                             *probe-frame*))
                 *probe-frame*)
(format t "~&@@@ 快照已抓（probe-frame.ppm）~%")
(finish-output)
