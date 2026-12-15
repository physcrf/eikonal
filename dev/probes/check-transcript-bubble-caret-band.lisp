;;; check-transcript-bubble-caret-band.lisp --- 光标局域重画不能擦掉气泡里的字。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-transcript-bubble-caret-band.lisp
;;;
;;; 用户 2026-12-15 报「有时候光标滑动的时候，对话区的蓝色气泡里面的内容就不显示了」。
;;; 对话转录窗格是整行窗格（WHOLE-LINES-P）；光标移动走局域重画，介质裁到光标矩形
;;; 那一条带，背景绘制器按带重填气泡底色；正文的可见行判定
;;; （%DOCUMENT-LINE-VISIBLE-P）在整行窗格上要求「整行都在带里」才有字。带只盖住行的
;;; 一部分时，行被整条跳过 —— 底被重填、字没人画，气泡就成了空白蓝块。
;;;
;;; 判据：
;;;   A. 局部重画之前，气泡文字区有墨；
;;;   B. 只重画气泡文字行的一条横带（光标那条带的形状）之后，带内文字墨量基本不变；
;;;   C. 整块刷新之后墨量仍在（修复不能把文字挪走）。
;;; 手动探针，不进 make test。
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *out* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 60))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(defun probe-mirror-array (frame)
  (let* ((top (eikonal.clim:frame-top-level-sheet frame))
         (mirror (or (eikonal.clim:sheet-direct-mirror top)
                     (eikonal.clim:sheet-mirrored-ancestor top)))
         (image (and mirror (eikonal.clim.render:image-mirror-image mirror))))
    (and image (eikonal.clim.extensions:pattern-array image))))

(defun probe-user-group (pane target)
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (document (and session (eikonal.base:session-document session)))
         (layout (and document (eikonal.editor.surface:document-surface-layout pane)))
         (groups (and document layout
                      (eikonal.editor.chat:chat-presentation-message-groups
                       document layout))))
    (find-if (lambda (group)
               (and (eq (eikonal.editor.chat:chat-presentation-line-role
                         document (first (cdr group))) :user)
                    (string= (eikonal.editor.chat:chat-presentation-group-text
                              group)
                             target)))
             groups)))

(defun probe-ink-in-pane-rect (frame pane rect)
  "mirror 上 PANE 坐标矩形内深色像素数。"
  (let* ((array (probe-mirror-array frame))
         (trans (eikonal.clim:sheet-native-transformation pane)))
    (when (and array rect)
      (multiple-value-bind (x1 y1 x2 y2)
          (eikonal.clim:bounding-rectangle* rect)
        (multiple-value-bind (wx1 wy1)
            (eikonal.clim:transform-position trans x1 y1)
          (multiple-value-bind (wx2 wy2)
              (eikonal.clim:transform-position trans x2 y2)
            (let ((x1 (max 0 (floor wx1))) (y1 (max 0 (floor wy1)))
                  (x2 (min (array-dimension array 1) (ceiling wx2)))
                  (y2 (min (array-dimension array 0) (ceiling wy2))))
              (loop for y from y1 below y2
                    sum (loop for x from x1 below x2
                              count (let ((p (aref array y x)))
                                      (< (+ (ldb (byte 8 16) p)
                                            (ldb (byte 8 8) p)
                                            (ldb (byte 8 0) p))
                                         300)))))))))))

(defun probe-group-rect (pane group)
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (document (and session (eikonal.base:session-document session)))
         (bubble (eikonal.chat:chat-presentation-value :user-bubble))
         (pad-x (or (getf bubble :padding-x) 14))
         (pad-y (or (getf bubble :padding-y) 5))
         (pad-bottom (or (getf bubble :padding-bottom) 18))
         (scroll (eikonal.editor.surface::document-surface-scroll-value pane))
         (draw-y (eikonal.editor.surface:document-surface-content-origin-y scroll)))
    (multiple-value-bind (x1 y1 x2 y2)
        (eikonal.editor.chat:chat-presentation-group-rect
         group draw-y pad-x pad-y pad-bottom
         :min-inner-width
         (eikonal.editor.chat::chat-presentation-group-min-inner-width
          pane document group))
      (eikonal.clim:make-bounding-rectangle x1 y1 x2 y2))))

(defun probe-bubble-band (frame pane target)
  (let* ((group (probe-user-group pane target))
         (line (and group (first (cdr group))))
         (bubble-rect (and group (probe-group-rect pane group)))
         (line-y (and line (eikonal.typesetting:line-box-y line)))
         (line-bottom (and line (+ (eikonal.typesetting:line-box-y line)
                                   (eikonal.typesetting:line-box-ascent line)
                                   (eikonal.typesetting:line-box-descent line))))
         (scroll (eikonal.editor.surface::document-surface-scroll-value pane))
         (draw-y (eikonal.editor.surface:document-surface-content-origin-y scroll))
         (line-top-pane (and line-y (+ draw-y line-y)))
         (line-bottom-pane (and line-bottom (+ draw-y line-bottom)))
         ;; 光标那条带的样子：行的整条横带（用来量「这一行还有多少字」）。
         (band (and line-top-pane line-bottom-pane
                    (eikonal.clim:make-bounding-rectangle
                     0 (round line-top-pane)
                     (round (eikonal.clim:bounding-rectangle-width pane))
                     (round line-bottom-pane))))
         (caret-band nil))
    (when line
      (eikonal.editor.surface:document-surface-apply-caret
       pane (eikonal.typesetting:line-box-start-position line) :refresh :none))
    (setf caret-band (eikonal.editor.surface:document-surface-caret-rect pane))
    (format t "~&@@@ diag whole-lines=~s line-top=~s line-bottom=~s band=~s~%"
            (eikonal.editor.surface:document-surface-whole-lines-p pane)
            line-top-pane line-bottom-pane band)
    (eikonal.editor.surface:document-surface-refresh pane)
    (sleep 0.1)
    (let* ((before (probe-ink-in-pane-rect frame pane bubble-rect))
           (before-band (probe-ink-in-pane-rect frame pane band)))
      (eikonal.editor.surface:document-surface-repaint-rect pane caret-band)
      (sleep 0.1)
      (let* ((after (probe-ink-in-pane-rect frame pane bubble-rect))
             (after-band (probe-ink-in-pane-rect frame pane band)))
        (eikonal.editor.surface:document-surface-refresh pane)
        (sleep 0.1)
        (let ((restored (probe-ink-in-pane-rect frame pane bubble-rect)))
          (list :before before :after after :restored restored
                :before-band before-band :after-band after-band
                :whole-lines
                (and (eikonal.editor.surface::document-surface-whole-lines-p pane)
                     t)
                :line-top line-top-pane :line-bottom line-bottom-pane
                :band-y (and band
                             (multiple-value-bind (a b c d)
                                 (eikonal.clim:bounding-rectangle* band)
                               (declare (ignore a c))
                               (list b d)))))))))

(define-internal-command (com-probe-bubble-caret-band :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (eikonal.editor.chat::frame-chat-transcript-surface-pane
                    frame))
             (chat (eikonal.editor.chat::frame-chat-session frame))
             (target "bubble-caret-band-probe"))
        (ignore-errors (eikonal.theme:load-theme :eikonal-light))
        (ignore-errors (eikonal.theme:load-theme :eikonal-chat-dsh))
        (eikonal.editor.chat:chat-composer-set-expanded frame t)
        (sleep 0.1)
        (eikonal.editor.chat:chat-transcript-buffer-focus frame)
        (sleep 0.1)
        (dotimes (i 20)
          (eikonal.chat:chat-append-message
           chat :assistant
           (format nil "probe history ~d: assistant text before the user bubble"
                   i)))
        (eikonal.chat:chat-append-message
         chat :user target :timestamp (get-universal-time))
        (remhash frame eikonal.editor.chat::*chat-transcript-refresh-state*)
        (setf (eikonal.editor.chat::chat-transcript-surface-follow-p pane) t)
        (eikonal.editor.chat:refresh-chat-transcript
         frame :follow t :force-follow t)
        (sleep 0.15)
        (setf cl-user::*out* (list* :pane-type (type-of pane) (probe-bubble-band frame pane target))))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "bubble caret band probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window
                                                *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-bubble-caret-band))
       (wait-until (lambda () (or *out* *error*)) :seconds 60)
       (format t "~&@@@ 气泡光标带探针 = ~s~%" *out*)
       (check "探针无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (check "对话转录是整行窗格" (getf *out* :whole-lines))
       (check "局部重画前气泡里有文字"
              (and (getf *out* :before) (plusp (getf *out* :before)))
              (format nil "before=~s" (getf *out* :before)))
       (check "只重画一条横带后气泡文字仍在"
              (let ((before (getf *out* :before-band))
                    (after (getf *out* :after-band)))
                (and before after (>= after (floor (* before 0.9)))))
              (format nil "band before=~s after=~s (bubble before=~s after=~s)"
                      (getf *out* :before-band) (getf *out* :after-band)
                      (getf *out* :before) (getf *out* :after)))
       (check "整块刷新后文字仍在"
              (equal (getf *out* :before) (getf *out* :restored))
              (format nil "before=~s restored=~s"
                      (getf *out* :before) (getf *out* :restored))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 气泡光标带探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
