;;; profile-editor-caret-long.lisp --- CL2.0: 400 行文本主编辑区滚动采样基线。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/profile-editor-caret-long.lisp
;;;   EIKONAL_PROFILE_PORT=soft|hw|hw-software 选择呈现端口；
;;;   EIKONAL_PROFILE_VIDEODRIVER=x11|wayland 选择真实显示驱动（默认 offscreen）。
;;;
;;; 打开 400 行纯文本，做 300 步光标带动滚动，同时用 sb-sprof（1ms）采样，
;;; 报告写到 .scratch/profile-editor-caret-long.{flat,graph}.txt。
;;; 采样在初始整帧重画之后才开始，样本只覆盖稳定的光标移动循环；否则
;;; 一次启动期的整帧 refresh 会稀释后面每个热路径函数的占比。
;;; p50/p95 与采样占比一起看；profile 的占比是调用栈样本，不是可线性相减的墙钟。
;;;
;;; 手动 profile 脚本，不进 make test。
(let ((driver (uiop:getenv "EIKONAL_PROFILE_VIDEODRIVER")))
  (setf (uiop:getenv "SDL_VIDEODRIVER") (if (and driver (plusp (length driver)))
                                             driver
                                             "offscreen")))
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames
                   ".scratch/state-profile-editor-caret/" (uiop:getcwd))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(let ((port (uiop:getenv "EIKONAL_PROFILE_PORT")))
  (when (and port (plusp (length port)))
    (setf eikonal.clim:*default-server-path*
          (cond ((string= port "soft") '(:sdl3-soft))
                ((string= port "hw") '(:sdl3-hw))
                ((string= port "hw-software")
                 '(:sdl3-hw :renderer "software"))
                (t (error "unknown EIKONAL_PROFILE_PORT: ~a" port))))
    (format t "~&@@@ profile port = ~s~%" eikonal.clim:*default-server-path*)))

(require :sb-sprof)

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
每一行记 (:scrolled :ms :window-clear :refresh)，RD5.1 再记页窗口是否变化、
record/replay/clear 毫秒、GC 时间与 consed 字节。只有滚动真的变了才算一步。"
  (let ((results '())
        (scroll-steps 0)
        (window-clear-on-scroll 0)
        (refresh-on-non-scroll 0)
        (scroll-refresh 0)
        (scroll-page-changes 0)
        (scroll-record-rebuilds 0)
        (scroll-gc-ms 0)
        (non-scroll-refresh 0))
    ;; 光标在文档末尾、视口停在底部：关掉跟底后往上走，顶到视口上沿之后的每一步都带动
    ;; 滚动，正是用户按住 ↑ 看历史/上下挪光标时卡顿的那一路。
    (eikonal.clim:redisplay-frame-panes frame :force-p t)
    (sleep 0.1)
    (sb-sprof:start-profiling :max-samples 60000 :sample-interval 0.001)
    (let ((eikonal.editor.surface::*document-surface-refresh-instrumentation* t))
      (dotimes (i 300)
        (let* ((scroll-before (eikonal.editor.surface::document-surface-scroll-value pane))
               (calls-before cl-user::*window-clear-calls*)
               (refresh-before eikonal.editor.surface::*document-surface-refresh-count*)
               (recorded-start-before
                 (eikonal.editor.surface::document-surface-content-window-start pane))
               (page-start-before
                 (nth-value 0 (eikonal.editor.surface::document-surface-content-window pane)))
               (gc-before sb-ext:*gc-run-time*)
               (consed-before (sb-ext:get-bytes-consed))
               (t0 (get-internal-real-time)))
          (eikonal.editor.surface::document-surface-move-caret pane :up)
          (let* ((ms (round (/ (- (get-internal-real-time) t0) 1000.0)))
                 (scrolled (not (eql scroll-before
                                     (eikonal.editor.surface::document-surface-scroll-value pane))))
                 (window-clear (- cl-user::*window-clear-calls* calls-before))
                 (refresh (- eikonal.editor.surface::*document-surface-refresh-count*
                             refresh-before))
                 (recorded-start-after
                   (eikonal.editor.surface::document-surface-content-window-start pane))
                 (page-start-after
                   (nth-value 0 (eikonal.editor.surface::document-surface-content-window pane)))
                 (page-changed (not (eql page-start-before page-start-after)))
                 (record-ms (and (plusp refresh)
                                 eikonal.editor.surface::*document-surface-last-record-ms*))
                 (replay-ms (and (plusp refresh)
                                 eikonal.editor.surface::*document-surface-last-replay-ms*))
                 (clear-ms (and (plusp refresh)
                                eikonal.editor.surface::*document-surface-last-clear-ms*))
                 (refresh-ms (and (plusp refresh)
                                  eikonal.editor.surface::*document-surface-last-refresh-ms*))
                 (rebuild (and (plusp refresh)
                               (realp record-ms)
                               (plusp record-ms)))
                 (gc-ms (round (/ (- sb-ext:*gc-run-time* gc-before)
                                  1000)))
                 (consed (- (sb-ext:get-bytes-consed) consed-before)))
            (when scrolled
              (incf scroll-steps)
              (incf window-clear-on-scroll window-clear)
              (when (plusp refresh) (incf scroll-refresh))
              (when page-changed (incf scroll-page-changes))
              (when rebuild (incf scroll-record-rebuilds))
              (incf scroll-gc-ms gc-ms))
            (unless scrolled
              (incf refresh-on-non-scroll refresh)
              (when (plusp refresh) (incf non-scroll-refresh)))
            (push (list :scrolled scrolled :ms ms :window-clear window-clear
                        :refresh refresh
                        :page-changed page-changed
                        :page-start page-start-after
                        :recorded-start recorded-start-before
                        :recorded-start-after recorded-start-after
                        :record-ms record-ms :replay-ms replay-ms
                        :clear-ms clear-ms :refresh-ms refresh-ms
                        :rebuild rebuild :gc-ms gc-ms :consed consed)
                  results)))))
    (sb-sprof:stop-profiling)
    (list :steps (nreverse results)
          :scroll-steps scroll-steps
          :window-clear-on-scroll window-clear-on-scroll
          :refresh-on-non-scroll refresh-on-non-scroll
          :scroll-refresh scroll-refresh
          :scroll-page-changes scroll-page-changes
          :scroll-record-rebuilds scroll-record-rebuilds
          :scroll-gc-ms scroll-gc-ms
          :non-scroll-refresh non-scroll-refresh)))

(define-internal-command (com-probe-caret-cost :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*))
        (eikonal.editor.base::open-path (namestring cl-user::*editor-probe-file*))
        (sleep 0.8)
        (let* ((pane (eikonal.editor.api:editor-window frame))
               (session (and pane (eikonal.editor.surface:document-surface-session pane)))
               (document (and session (eikonal.base:session-document session))))
          (when (and session document)
            (eikonal.editor.surface:document-surface-goto-position
             pane (eikonal.document:document-end-position document))
            (sleep 0.2))
          (setf cl-user::*out*
                (progn
                  (let ((result (probe-caret-cost frame pane)))
                    (with-open-file (o (merge-pathnames ".scratch/profile-editor-caret-long.flat.txt"
                                                        (uiop:getcwd))
                                       :direction :output :if-exists :supersede)
                      (sb-sprof:report :stream o :type :flat))
                    (with-open-file (o (merge-pathnames ".scratch/profile-editor-caret-long.graph.txt"
                                                        (uiop:getcwd))
                                       :direction :output :if-exists :supersede)
                      (sb-sprof:report :stream o :type :graph))
                    (with-open-file (o (merge-pathnames ".scratch/profile-editor-caret-long.steps.txt"
                                                        (uiop:getcwd))
                                       :direction :output :if-exists :supersede)
                      (dolist (step (getf result :steps))
                        (format o "~s~%" step)))
                    result)))
          ;; 换完光标后屏上的像素必须 == 再整块刷新一次的像素。
          (sleep 0.05)
          (let* ((before (probe-cost-snapshot))
                 (rect (probe-cost-pane-rect pane)))
            (eikonal.editor.surface::document-surface-refresh pane)
            (sleep 0.05)
            (setf (getf cl-user::*out* :diff)
                  (probe-cost-pixel-diff before (probe-cost-snapshot) :rect rect)))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(defparameter *editor-probe-file*
  (merge-pathnames ".scratch/probe-editor-scroll.txt" (uiop:getcwd)))
(with-open-file (out *editor-probe-file* :direction :output
                                    :if-exists :supersede)
  (dotimes (i 400)
    (format out "line ~3,'0d: probe text with a long body that wraps across the editor width when the pane is narrow (~d)~%"
            i i)))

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
           (format t "~&@@@ pane-width=~a~%"
                   (eikonal.clim:bounding-rectangle-width
                    (eikonal.editor.api:editor-window *frame*)))
           (check "至少一步带动滚动"
                  (plusp (getf *out* :scroll-steps))
                  (format nil "步数 ~d" (getf *out* :scroll-steps)))
           (format t "~&@@@ RD5.1 滚动步：refresh=~d page-changed=~d rebuild=~d gc-ms=~d~%"
                   (getf *out* :scroll-refresh)
                   (getf *out* :scroll-page-changes)
                   (getf *out* :scroll-record-rebuilds)
                   (getf *out* :scroll-gc-ms))
           (check "滚动型光标移动不走 WINDOW-CLEAR"
                  (zerop (getf *out* :window-clear-on-scroll))
                  (format nil "滚动步里 WINDOW-CLEAR 共 ~d 次"
                          (getf *out* :window-clear-on-scroll)))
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
