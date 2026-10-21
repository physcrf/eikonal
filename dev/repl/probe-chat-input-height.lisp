;;; 输入框高度不随窗口拉伸：真开一个离屏窗口，把窗口拉高 / 压矮，量卡片与输入区的高度。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load probe-chat-input-height.lisp
;;;
;;; 用户 2026-10-19 要的「让输入框的高度不随着窗口拉伸而变化」。
;;;
;;; 问题的来路：聊天面板是一条 vrack（对话区 / 状态行 / 输入卡片）。对话区该跟着窗口长，
;;; 可输入卡片也长了 —— SPACING-PANE 把孩子 scroller 的空间要求照抄上来，而 scroller 的
;;; max-height 永远是 +FILL+，于是 vrack 把多出来的高度也分给它。
;;;
;;; 这里钉住三件事：
;;;
;;;   1. 窗口拉高 500：卡片（chat-composer-pane）与输入区（composer 里那个 scroller）
;;;      高度**一个像素都不变**；对话区把多出来的 500 全拿走；
;;;   2. 窗口压矮 400：同样不变，对话区把少掉的 400 全让出来（矮到不能更矮时按最小值夹）；
;;;   3. 卡片高度仍等于 *CHAT-INPUT-HEIGHT*，输入区仍等于它减 18（卡片上下留白）。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-input-height-probe/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defparameter *eikonal* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "input height probe")
(loop repeat 120
      until (and *eikonal* (eikonal.editor.base::frame-chat-transcript *eikonal*))
      do (sleep 0.25))
(sleep 3)

(defun pane-of (frame type)
  (let ((found nil))
    (eikonal.clim:map-over-sheets
     (lambda (sheet)
       (when (typep sheet type) (setf found sheet)))
     (eikonal.clim:frame-top-level-sheet frame))
    found))

(defparameter *transcript* (eikonal.editor.base::frame-chat-transcript *eikonal*))
(defparameter *input* (eikonal.editor.base::frame-chat-input *eikonal*))
(defparameter *composer* (pane-of *eikonal* 'eikonal.editor.base::chat-composer-pane))
(defparameter *input-scroller* (and *input* (eikonal.clim:sheet-parent *input*)))
(defparameter *transcript-scroller* (and *transcript* (eikonal.clim:sheet-parent *transcript*)))
(defparameter *status* (eikonal.editor.base::frame-chat-status *eikonal*))

(defun h (pane)
  (and pane (round (eikonal.clim:bounding-rectangle-height pane))))

(defun heights ()
  (list :composer (h *composer*)
        :input (h *input-scroller*)
        :transcript (h *transcript-scroller*)
        :status (h *status*)))

(defun resize-frame (width height)
  "按新窗口尺寸重排（同一套 LAYOUT-FRAME-WITH-CURRENT-SIZE + PLACE-WINDOWS），
再让各窗格按新可视区重画。"
  (eikonal.clim:resize-sheet (eikonal.clim:frame-top-level-sheet *eikonal*) width height)
  (eikonal.editor.base::layout-frame-with-current-size *eikonal*)
  (eikonal.editor.base::place-windows *eikonal*)
  (eikonal.editor.base::refresh-pane-contents *eikonal*)
  (sleep 0.8))

(let ((base (heights)))
  (check "默认窗口下拿得到卡片、输入区、对话区"
         (and (first base) (second base) (third base)))
  (check "卡片高度就是 *CHAT-INPUT-HEIGHT*"
         (= (getf base :composer) (round eikonal.editor.base::*chat-input-height*))
         (format nil "~s" base))
  (check "输入区高度就是卡片高减掉上下各 9 像素留白"
         (= (getf base :input) (- (getf base :composer) 18))
         (format nil "~s" base))

  ;; 拉高 500 像素。
  (resize-frame 1600 1800)
  (let ((tall (heights)))
    (check "窗口拉高后卡片高度不变"
           (= (getf tall :composer) (getf base :composer))
           (format nil "~s -> ~s" base tall))
    (check "窗口拉高后输入区高度不变"
           (= (getf tall :input) (getf base :input))
           (format nil "~s -> ~s" base tall))
    (check "窗口拉高后状态行高度不变"
           (= (getf tall :status) (getf base :status))
           (format nil "~s -> ~s" base tall))
    (check "多出来的高度全给了对话区（+500）"
           (<= 495 (- (getf tall :transcript) (getf base :transcript)) 505)
           (format nil "对话区 ~a -> ~a" (getf base :transcript) (getf tall :transcript))))

  ;; 压矮 400 像素。
  (resize-frame 1600 900)
  (let ((short (heights)))
    (check "窗口压矮后卡片高度不变"
           (= (getf short :composer) (getf base :composer))
           (format nil "~s -> ~s" base short))
    (check "窗口压矮后输入区高度不变"
           (= (getf short :input) (getf base :input))
           (format nil "~s -> ~s" base short))
    (check "窗口压矮后状态行高度不变"
           (= (getf short :status) (getf base :status))
           (format nil "~s -> ~s" base short))
    (check "少掉的高度全从对话区扣（-400）"
           (<= 395 (- (getf base :transcript) (getf short :transcript)) 405)
           (format nil "对话区 ~a -> ~a" (getf base :transcript) (getf short :transcript)))))

;;; 顺便回到默认尺寸，确认来回拉伸也不漂。
(resize-frame 1600 1300)
(let ((back (heights)))
  (check "拉回默认尺寸后卡片高度仍与最初一致"
         (= (getf back :composer) (round eikonal.editor.base::*chat-input-height*))
         (format nil "~s" back)))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
