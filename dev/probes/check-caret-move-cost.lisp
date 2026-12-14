;;; check-caret-move-cost.lisp --- 整行窗格里滚动型光标移动不能走 WINDOW-CLEAR。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-caret-move-cost.lisp
;;;
;;; 用户 2026-12-14「光标上下移动卡顿」。整行窗格（对话转录/输入框）里光标移动一旦带动
;;; 滚动，`DOCUMENT-SURFACE-REPAINT-CARET-MOVE' 就退回整块刷新；整块刷新调
;;; `EIKONAL.CLIM:WINDOW-CLEAR'，而它在 stream-pane 上除了清输出历史，还做
;;; `WINDOW-ERASE-VIEWPORT' + `SCROLL-EXTENT 0 0' + `CHANGE-SPACE-REQUIREMENTS' +
;;; `WINDOW-REFRESH'（活窗口实测 44ms，整块刷新一共才 107ms）；紧接着 redraw 自己
;;; 擦底、重录、replay，这几件全是白做。
;;;
;;; 判据（确定性，不靠墙钟）：
;;;   A. 滚动型光标移动的每一步都不能调 `WINDOW-CLEAR'（HEAD：0 次；父提交：每步 1 次）。
;;;   B. 整块刷新依然自己擦底重录：换完光标后窗格像素 == 再整块刷新一次的像素。
;;; 另外打印每步墙钟毫秒，只作证据，不作判据。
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
(defvar cl-user::*window-clear-calls* 0)

(defmethod eikonal.clim:window-clear :around
    ((pane eikonal.editor.surface:document-surface-pane))
  (incf cl-user::*window-clear-calls*)
  (call-next-method))

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(defun probe-cost-snapshot ()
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

(defun probe-cost-pane-rect (pane)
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

(defun probe-cost-pixel-diff (first second &key rect)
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
       (format nil "probe message ~d: a line of answer text long enough to wrap in the transcript pane" i)))
    (eikonal.editor.chat:refresh-chat-transcript frame :follow t :force-follow t)
    (eikonal.clim:redisplay-frame-panes frame :force-p t)
    (sleep 0.2)))

(defun probe-caret-cost (frame pane)
  "从尾端往上看：把光标放高一点、滚远一点，然后按 DOWN，量每一步。
每一行记 (:scrolled :ms :window-clear :refresh :window-changed)。只有滚动真的变了
才算一步；页窗口换了（跨页重录是正当的）单独记下。"
  (let ((results '())
        (scroll-steps 0)
        (window-clear-on-scroll 0)
        (refresh-on-scroll-unexpected 0)
        (refresh-on-non-scroll 0))
    ;; 光标在文档末尾、视口停在底部：关掉跟底后往上走，顶到视口上沿之后的每一步都带动
    ;; 滚动，正是用户按住 ↑ 看历史/上下挪光标时卡顿的那一路。
    (setf (eikonal.editor.chat::chat-transcript-surface-follow-p pane) nil)
    (eikonal.clim:redisplay-frame-panes frame :force-p t)
    (sleep 0.1)
    (let ((eikonal.editor.surface::*document-surface-refresh-instrumentation* t))
      (dotimes (i 60)
        (let* ((scroll-before (eikonal.editor.surface::document-surface-scroll-value pane))
               (window-before (nth-value 0 (eikonal.editor.surface::document-surface-content-window
                                            pane)))
               (calls-before cl-user::*window-clear-calls*)
               (refresh-before eikonal.editor.surface::*document-surface-refresh-count*)
               (t0 (get-internal-real-time)))
          (eikonal.editor.surface::document-surface-move-caret pane :up)
          (let* ((ms (round (/ (- (get-internal-real-time) t0) 1000.0)))
                 (scrolled (not (eql scroll-before
                                     (eikonal.editor.surface::document-surface-scroll-value pane))))
                 (window-clear (- cl-user::*window-clear-calls* calls-before))
                 (refresh (- eikonal.editor.surface::*document-surface-refresh-count*
                             refresh-before))
                 (window-changed
                   (not (eql window-before
                             (nth-value 0 (eikonal.editor.surface::document-surface-content-window
                                           pane))))))
            (when scrolled
              (incf scroll-steps)
              (incf window-clear-on-scroll window-clear)
              (unless window-changed
                (incf refresh-on-scroll-unexpected refresh)))
            (unless scrolled
              (incf refresh-on-non-scroll refresh))
            (push (list :scrolled scrolled :ms ms :window-clear window-clear
                        :refresh refresh :window-changed window-changed)
                  results)))))
    (list :steps (nreverse results)
          :scroll-steps scroll-steps
          :window-clear-on-scroll window-clear-on-scroll
          :refresh-on-scroll-unexpected refresh-on-scroll-unexpected
          :refresh-on-non-scroll refresh-on-non-scroll)))

(define-internal-command (com-probe-caret-cost :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (eikonal.editor.chat::frame-chat-transcript-surface-pane frame)))
        (probe-fill-transcript frame 60)
        (eikonal.editor.chat:chat-transcript-buffer-focus frame)
        (sleep 0.3)
        (setf cl-user::*out* (probe-caret-cost frame pane))
        ;; 换完光标后屏上的像素必须 == 再整块刷新一次的像素。
        (sleep 0.05)
        (let* ((before (probe-cost-snapshot))
               (rect (probe-cost-pane-rect pane))
               (text-rect (and rect (list (+ 64 (first rect)) (second rect)
                                          (third rect) (fourth rect)))))
          (eikonal.editor.surface::document-surface-refresh pane)
          (sleep 0.05)
          (setf (getf cl-user::*out* :diff)
                (probe-cost-pixel-diff before (probe-cost-snapshot) :rect text-rect))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "caret move cost probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                           '(eikonal.editor.base::com-probe-caret-cost))
       (wait-until (lambda () (or *out* *error*)) :seconds 240)
       (check "光标移动成本探测无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (when *out*
         (let* ((steps (getf *out* :steps))
                (scrolled (remove-if-not (lambda (s) (getf s :scrolled)) steps))
                (ms (mapcar (lambda (s) (getf s :ms)) scrolled))
                (non-scroll-ms (mapcar (lambda (s) (getf s :ms))
                                       (remove-if (lambda (s) (getf s :scrolled)) steps))))
           (format t "~&@@@ 滚动型光标移动步数 = ~d，每步毫秒 = ~s~%"
                   (getf *out* :scroll-steps) ms)
           (format t "~&@@@ 非滚动型光标移动每步毫秒 = ~s~%" non-scroll-ms)
           (check "至少一步带动滚动"
                  (plusp (getf *out* :scroll-steps))
                  (format nil "步数 ~d" (getf *out* :scroll-steps)))
           (check "滚动型光标移动不走 WINDOW-CLEAR"
                  (zerop (getf *out* :window-clear-on-scroll))
                  (format nil "滚动步里 WINDOW-CLEAR 共 ~d 次"
                          (getf *out* :window-clear-on-scroll)))
           (check "滚动型光标移动不整块重录"
                  (zerop (getf *out* :refresh-on-scroll-unexpected))
                  (format nil "滚动步里整块刷新共 ~d 次"
                          (getf *out* :refresh-on-scroll-unexpected)))
           (check "非滚动型光标移动不整块重录"
                  (zerop (getf *out* :refresh-on-non-scroll))
                  (format nil "非滚动步里整块刷新共 ~d 次"
                          (getf *out* :refresh-on-non-scroll)))
           (let ((diff (getf *out* :diff)))
             (check "换完光标后的像素 == 整块刷新后的像素"
                    (zerop (or (getf diff :count) 0))
                    (format nil "差 ~s px，bbox ~s"
                            (getf diff :count) (getf diff :bbox)))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 光标移动成本探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
