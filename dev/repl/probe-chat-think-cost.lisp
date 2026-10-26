;;; 探针：思考时钟开着/关着时，各测 10 次 ↑ 的用时与整页/建视图次数。
;;;
;;;   cd eikonal
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/repl/probe-chat-think-cost.lisp
;;;
;;; 用户 2026-10-26 报「还在思考的时候，光标在聊天面板输出部分上下移动卡顿」。修好后期望：
;;;   时钟关着：10 次 ↑ 用时 ~20-30ms，整页 0 次
;;;   思考中：  10 次 ↑ 用时 ~110-130ms，整页 2 次（第一拍实时行要把行加进布局、
;;;             状态行高度变一次各整页一次；之后每拍只删/画实时那一行）
;;; 「整页 10 次 / 建视图 5 次」就是回归了（每步整页重画 + 每拍整页重排）。
(cl:in-package #:cl-user)
(load (merge-pathnames "dev/bootstrap.lisp" *default-pathname-defaults*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-think-caret-probe3/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.render" :silent t))
(defparameter *displays* 0)
(defparameter *builds* 0)
(defparameter *fast-ok* 0)
(defparameter *fast-no* 0)
(defparameter *live-full* 0)
(defparameter *refresh-pane* 0)
(let ((old-display (symbol-function 'eikonal.editor.base::display-chat-transcript-document))
      (old-build (symbol-function 'eikonal.editor.base::build-chat-transcript-buffer-view)))
  (setf (symbol-function 'eikonal.editor.base::display-chat-transcript-document)
        (lambda (frame pane) (incf *displays*) (funcall old-display frame pane)))
  (setf (symbol-function 'eikonal.editor.base::build-chat-transcript-buffer-view)
        (lambda (frame) (incf *builds*) (funcall old-build frame)))
  (let ((old-live (symbol-function 'eikonal.editor.base::chat-document-repaint-live-line))
        (old-refresh (symbol-function 'eikonal.editor.base::refresh-chat-buffer-pane)))
    (setf (symbol-function 'eikonal.editor.base::chat-document-repaint-live-line)
          (lambda (frame pane)
            (let ((answer (funcall old-live frame pane)))
              (unless answer (incf *live-full*))
              answer)))
    (setf (symbol-function 'eikonal.editor.base::refresh-chat-buffer-pane)
          (lambda (frame &key follow)
            (incf *refresh-pane*)
            (funcall old-refresh frame :follow follow))))
  (let ((old-fast (symbol-function 'eikonal.editor.base::chat-document-fast-caret-move)))
    (setf (symbol-function 'eikonal.editor.base::chat-document-fast-caret-move)
          (lambda (frame pane old-line old-scroll)
            (let ((answer (funcall old-fast frame pane old-line old-scroll)))
              (if answer (incf *fast-ok*) (incf *fast-no*))
              answer)))))
(defparameter *eikonal* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "think caret probe 3")
(loop repeat 120
      until (and *eikonal* (eikonal.editor.base::frame-chat-buffer-pane *eikonal*))
      do (sleep 0.5))
(sleep 2)
(let* ((frame *eikonal*)
       (session (eikonal.chat:make-chat-session))
       (pane (eikonal.editor.base::frame-chat-buffer-pane frame)))
  (loop for i below 800
        do (eikonal.chat:chat-append-message
            session (if (evenp i) :user :assistant)
            (format nil "第 ~d 条。~a" i
                    (if (evenp i) "用户说的话。"
                        "助手的回答，用来把对话拉长到方向键真正有负担的长度。"))
            :kind :text :final-p (oddp i)))
  (eikonal.editor.base::show-chat-session frame session)
  (sleep 2)
  (eikonal.editor.base::chat-transcript-buffer-focus frame)
  (eikonal.editor.base::chat-transcript-buffer-redraw frame pane)
  (sleep 0.5)
  (setf (eikonal.chat:chat-session-state session) :running)
  (labels ((moves (label)
             (let ((before *displays*)
                   (before-builds *builds*)
                   (t0 (get-internal-real-time)))
               (dotimes (i 10)
                 (let ((before *displays*))
                   (eikonal.editor.base::chat-document-move-caret frame :previous)
                   (when (/= before *displays*)
                     (format t "~&@@@ move ~d: 整页重画（fast-ok ~d / fast-no ~d）~%"
                             i *fast-ok* *fast-no*))))
               (let ((elapsed (round (* 1000 (- (get-internal-real-time) t0))
                                     internal-time-units-per-second)))
                 (format t "~&@@@ ~a：10 次 ↑ 用时 ~d ms，整页 ~d 次，建视图 ~d 次（实时整页 ~d，refresh-pane ~d）~%"
                         label elapsed (- *displays* before) (- *builds* before-builds)
                         *live-full* *refresh-pane*)))))
    (moves "时钟关着")
    (let ((stop nil) (tick 0))
      (let ((clock (eikonal.clim.sys:make-process
                    (lambda ()
                      (loop while (not stop)
                            do (sleep 0.25)
                               (incf tick)
                               (eikonal.chat:chat-session-note-live-reasoning
                                session (format nil "接着想第 ~d 拍。" tick))
                               (ignore-errors
                                 (eikonal.clim:execute-frame-command
                                  frame '(eikonal.editor.base::com-chat-refresh-live)))))
                    :name "probe clock")))
        (sleep 1)
        (moves "思考时钟开着")
        (setf stop t)
        (sleep 0.5)
        (ignore-errors (bt:destroy-thread clock))))))
(finish-output)
(uiop:quit 0)
