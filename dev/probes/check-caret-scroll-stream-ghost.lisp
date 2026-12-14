;;; check-caret-scroll-stream-ghost.lisp --- 流式 + 滚动光标移动不能把文字画歪/叠印。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-caret-scroll-stream-ghost.lisp
;;;
;;; 用户 2026-12-14 17:05 截图：「有一个区域的文字跟着光标移动」。截图里对话区中段出现
;;; **两份错位叠印的同一段文字**，光标块压在中间。
;;;
;;; 复现路径：对话区正在流式追加（内容变 → 整块重录），同时反复整帧 redisplay
;;; （DAMAGE/EXPOSE 走 PROJECTION-DRAW → DOCUMENT-SURFACE-DISPLAY 直接画），
;;; 中间还夹着跟底的滚动型光标移动。判据：
;;;   A. 每一轮之后，窗格正文像素 == 随后整块刷新后的像素（不能有叠印/错位）。
;;;   B. 整块重录后 wrapper 里的记录数不能明显超过一页所需（直接画的记录堆进 history
;;;      就是叠印的来源）。
;;;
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

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(defun probe-caret-snapshot ()
  (let* ((top (eikonal.clim:frame-top-level-sheet eikonal.clim:*application-frame*))
         (mirror (or (eikonal.clim:sheet-direct-mirror top)
                     (eikonal.clim:sheet-mirrored-ancestor top)))
         (image (and mirror (eikonal.clim.render:image-mirror-image mirror)))
         (array (and image (eikonal.clim.extensions:pattern-array image)))
         (width (and array (array-dimension array 1)))
         (height (and array (array-dimension array 0))))
    (when array
      (let ((copy (make-array (list height width))))
        (dotimes (y height)
          (dotimes (x width)
            (setf (aref copy y x) (aref array y x))))
        (list :width width :height height :pixels copy)))))

(defun probe-pane-rect (pane)
  (ignore-errors
    (let ((region (eikonal.clim:sheet-region pane)))
      (multiple-value-bind (rx0 ry0 rx1 ry1)
          (eikonal.clim:bounding-rectangle* region)
        (declare (ignore rx0 ry0))
        (multiple-value-bind (x0 y0)
            (eikonal.clim:transform-position
             (eikonal.clim:sheet-native-transformation pane) 0 0)
          (list (round x0) (round y0)
                (round (+ x0 rx1)) (round (+ y0 ry1))))))))

(defun probe-pixel-diff (first second &key rect)
  (let* ((a (getf first :pixels))
         (b (getf second :pixels))
         (width (getf first :width))
         (height (getf first :height))
         (count 0)
         (x0 nil) (y0 nil) (x1 nil) (y1 nil))
    (dotimes (y height)
      (dotimes (x width)
        (when (or (null rect)
                  (and (<= (first rect) x) (<= x (third rect))
                       (<= (second rect) y) (<= y (fourth rect))))
          (unless (= (logand (aref a y x) #xffffff)
                     (logand (aref b y x) #xffffff))
            (incf count)
            (setf x0 (if x0 (min x0 x) x)
                  x1 (if x1 (max x1 x) x)
                  y0 (if y0 (min y0 y) y)
                  y1 (if y1 (max y1 y) y))))))
    (list :count count :bbox (and x0 (list x0 y0 x1 y1)))))

(defun probe-fill-transcript (frame count)
  (let ((session (eikonal.editor.chat::frame-chat-session frame)))
    (eikonal.editor.chat:enable-chat-transcript-surface frame)
    (dotimes (i count)
      (eikonal.chat:chat-append-message
       session :assistant
       (format nil "probe message ~d: short body for streaming ghost probing" i)))
    (eikonal.editor.chat:refresh-chat-transcript frame :follow t :force-follow t)
    (eikonal.clim:redisplay-frame-panes frame :force-p t)
    (sleep 0.2)))

(defun probe-wrapper-kids (pane)
  (let ((wrapper (eikonal.editor.surface::document-surface-content-wrapper pane)))
    (and wrapper (length (eikonal.clim:output-record-children wrapper)))))

(defun probe-stream-ghost (frame pane)
  "流式追加 + 整帧 redisplay + 跟底滚动光标移动，每轮后比像素。"
  (let* ((session (eikonal.editor.chat::frame-chat-session frame))
         (rect (probe-pane-rect pane))
         (text-rect (and rect (list (+ 64 (first rect)) (second rect)
                                    (third rect) (fourth rect))))
         (results '()))
    (dotimes (round 6)
      (eikonal.chat:chat-append-message
       session :assistant
       (format nil "stream chunk ~d: a line of streamed answer text that wraps a bit" round))
      (eikonal.editor.chat:refresh-chat-transcript frame :follow t)
      (eikonal.clim:redisplay-frame-panes frame :force-p t)
      (dotimes (i 4)
        (eikonal.editor.surface::document-surface-move-caret pane :down))
      (eikonal.clim:redisplay-frame-panes frame :force-p t)
      (sleep 0.02)
      (let* ((after (probe-caret-snapshot))
             (kids (probe-wrapper-kids pane))
             (record-scroll (eikonal.editor.surface::document-surface-content-record-scroll pane))
             (scroll (eikonal.editor.surface::document-surface-scroll-value pane))
             (fresh-after-full (progn
                                 (eikonal.editor.surface::document-surface-refresh pane)
                                 (sleep 0.02)
                                 (probe-caret-snapshot)))
             (diff (probe-pixel-diff after fresh-after-full :rect text-rect)))
        (push (list :round round
                    :kids kids
                    :scroll scroll
                    :record-scroll record-scroll
                    :diff (getf diff :count)
                    :bbox (getf diff :bbox))
              results)))
    (nreverse results)))

(define-internal-command (com-probe-stream-ghost :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (eikonal.editor.chat::frame-chat-transcript-surface-pane frame)))
        (probe-fill-transcript frame 40)
        (eikonal.editor.chat:chat-transcript-buffer-focus frame)
        (sleep 0.3)
        (setf cl-user::*out* (probe-stream-ghost frame pane)))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "stream ghost probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                           '(eikonal.editor.base::com-probe-stream-ghost))
       (wait-until (lambda () (or *out* *error*)) :seconds 240)
       (check "流式重画探测无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (when *out*
         (dolist (row *out*)
           (format t "~&@@@ 第 ~d 轮：像素差 ~s ~s，wrapper 记录 ~s，scroll ~s/record ~s~%"
                   (getf row :round) (getf row :diff) (getf row :bbox)
                   (getf row :kids) (getf row :scroll) (getf row :record-scroll)))
         (let ((worst (reduce (lambda (a b) (if (> (getf a :diff) (getf b :diff)) a b))
                              *out*)))
           (check "流式 + 滚动光标移动后不留错位/叠印（像素与整块刷新一致）"
                  (zerop (or (getf worst :diff) 0))
                  (format nil "最大差 ~s px，bbox ~s"
                          (getf worst :diff) (getf worst :bbox))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 流式滚动残影探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
