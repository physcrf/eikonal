;;; check-caret-scroll-repaint.lisp --- 滚动一格的光标移动不能整块重录。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-caret-scroll-repaint.lisp
;;;
;;; 用户 2026-12-14「光标移动卡顿」。活窗口 frame 线程实测：
;;;   滚动量不变的 `document-surface-move-caret`  5–11 ms
;;;   滚动量变了的（跟底 / 移出视口，每次一格）  99–125 ms
;;;   （*document-surface-refresh-instrumentation*：window-clear 21–44 + 重录 18–31 + 重放 19–21）
;;; 原因：`DOCUMENT-SURFACE-REPAINT-CARET-MOVE' 的两个安全网（整行窗格 / 滚动变了）
;;; 一律退回整块 `DOCUMENT-SURFACE-REFRESH'，于是跟底时每一键都整块重录。
;;;
;;; 判据：
;;;   A. 对话区里连续下移，必须有几次真的滚动了视口（证明走到了那条路）。
;;;   B. 那些滚动了的移动**不能**再走整块刷新：`*document-surface-refresh-count*`
;;;      不能涨、`*document-surface-last-record-ms*` 必须是 0（父提交：每次都涨 +1）。
;;;   C. 便宜重画之后的窗格像素 = 随后整块重画后的像素（不能留残影/旧光标）。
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
  "把这一帧的 mirror 复制成 (:width :height :pixels)（帧线程上调用）。"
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
       (format nil "probe message ~d: short body for caret scrolling" i)))
    (eikonal.editor.chat:refresh-chat-transcript frame :follow t)
    (eikonal.clim:redisplay-frame-panes frame :force-p t)
    (sleep 0.2)))

(defun probe-line-position (pane &key (from-end 14))
  "文档倒数第 FROM-END 行的行首位置（没有版面就 NIL）。"
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (layout (eikonal.editor.surface:document-surface-layout pane))
         (lines (and layout (eikonal.typesetting:layout-content-lines layout))))
    (when (and session lines (plusp (length lines)))
      (let* ((line (aref lines (max 0 (- (length lines) from-end)))))
        (eikonal.typesetting:line-box-start-position
         (eikonal.typesetting:content-line-line line))))))

(defun probe-caret-scroll-from-end (pane)
  "把光标放到文档尾部附近再连续下移；收集每一步的耗时/滚动/刷新计数。"
  (let ((session (eikonal.editor.surface:document-surface-session pane))
        (out '()))
    (when session
      (setf (eikonal.editor.chat::chat-transcript-surface-follow-p pane) nil)
      (let ((start (probe-line-position pane :from-end 14)))
        (when start
          (eikonal.editor.surface:document-surface-goto-position pane start)
          (eikonal.clim:redisplay-frame-panes eikonal.clim:*application-frame* :force-p t)
          ;; 把视口往上挪 400px，光标就落在视口下方：每下移一行都要滚一格视口
          (eikonal.editor.surface::document-surface-scroll-to
           pane (max 0 (- (eikonal.editor.surface::document-surface-scroll-value pane) 400)))
          (eikonal.clim:redisplay-frame-panes eikonal.clim:*application-frame* :force-p t)
          (sleep 0.2)))
      (let ((eikonal.editor.surface::*document-surface-refresh-instrumentation* t)
            (eikonal.editor.surface::*document-surface-refresh-count* 0))
        (dotimes (i 24)
          (let* ((s0 (eikonal.editor.surface::document-surface-scroll-value pane))
                 (c0 eikonal.editor.surface::*document-surface-refresh-count*)
                 (t0 (get-internal-real-time)))
            (eikonal.editor.surface::document-surface-move-caret pane :down)
            (push (list :ms (round (* 1000d0 (/ (- (get-internal-real-time) t0)
                                                 internal-time-units-per-second)))
                        :caret (eikonal.document:document-position-index
                                (eikonal.editor.surface:document-surface-caret pane))
                        :scroll-changed (not (eql s0 (eikonal.editor.surface::document-surface-scroll-value pane)))
                        :refresh-delta (- eikonal.editor.surface::*document-surface-refresh-count* c0)
                        :record-ms (or eikonal.editor.surface::*document-surface-last-record-ms* 0))
                  out)))))
    (nreverse out)))

(defun probe-scroll-ghost (pane)
  "一次滚动型移动之后的窗格像素，必须和整块重画后的像素一模一样。

  只比正文列（左边 48px 是行号/边栏槽，整块重画会按自己的节奏重画它，与滚动无关）。"
  (let ((rect (probe-pane-rect pane))
        (start (probe-line-position pane :from-end 14)))
    (when start
      (setf (eikonal.editor.chat::chat-transcript-surface-follow-p pane) nil)
      (eikonal.editor.surface:document-surface-goto-position pane start)
      (eikonal.clim:redisplay-frame-panes eikonal.clim:*application-frame* :force-p t)
      (eikonal.editor.surface::document-surface-scroll-to
       pane (max 0 (- (eikonal.editor.surface::document-surface-scroll-value pane) 400)))
      (eikonal.clim:redisplay-frame-panes eikonal.clim:*application-frame* :force-p t)
      (sleep 0.2)
      (let ((eikonal.editor.surface::*document-surface-refresh-instrumentation* t))
        (dotimes (i 40)
          (let ((s0 (eikonal.editor.surface::document-surface-scroll-value pane)))
            (eikonal.editor.surface::document-surface-move-caret pane :down)
            (when (not (eql s0 (eikonal.editor.surface::document-surface-scroll-value pane)))
              (return)))))
      (sleep 0.2)
      (let ((after-move (probe-caret-snapshot)))
        (eikonal.editor.surface::document-surface-refresh pane)
        (sleep 0.2)
        (let ((fresh (probe-caret-snapshot)))
          (probe-pixel-diff after-move fresh
                            :rect (list (+ 64 (first rect)) (second rect)
                                        (third rect) (fourth rect))))))))

(define-internal-command (com-probe-caret-scroll :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (eikonal.editor.chat::frame-chat-transcript-surface-pane frame)))
        (probe-fill-transcript frame 60)
        (eikonal.editor.chat:chat-transcript-buffer-focus frame)
        (sleep 0.3)
        (let ((steps (probe-caret-scroll-from-end pane))
              (ghost (probe-scroll-ghost pane)))
          (setf cl-user::*out*
                (list :steps steps
                      :info (list :scroll (eikonal.editor.surface::document-surface-scroll-value pane)
                                  :pane-height (ignore-errors
                                                 (round (eikonal.clim:bounding-rectangle-height pane)))
                                  :lines (length (eikonal.typesetting:layout-content-lines
                                                  (eikonal.editor.surface:document-surface-layout pane)))
                                  :caret-first (reduce #'min (mapcar (lambda (e) (or (getf e :caret) 0)) steps) :initial-value 999999)
                                  :caret-last (getf (car (last steps)) :caret))
                      :scrolled (count-if (lambda (e) (getf e :scroll-changed)) steps)
                      :bad (count-if (lambda (e)
                                       (and (getf e :scroll-changed)
                                            (or (plusp (getf e :refresh-delta))
                                                (plusp (getf e :record-ms)))))
                                     steps)
                      :middle-ms (let ((mid (remove-if-not (lambda (e) (getf e :scroll-changed)) steps)))
                                   (and mid (getf (first mid) :ms)))
                      :ghost ghost))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "caret scroll probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                           '(eikonal.editor.base::com-probe-caret-scroll))
       (wait-until (lambda () (or *out* *error*)) :seconds 180)
       (check "光标滚动探测无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (when *out*
         (format t "~&@@@ 下移 24 步里滚动了 ~d 步，整块重录了 ~d 步，滚动那步 ~s ms，info=~s~%"
                 (getf *out* :scrolled) (getf *out* :bad) (getf *out* :middle-ms)
                 (getf *out* :info))
         (check "有滚动的光标移动（证明走到了那条安全网）"
                (plusp (getf *out* :scrolled))
                (format nil "~d 步" (getf *out* :scrolled)))
         (check "滚动型移动不再整块刷新/重录"
                (zerop (getf *out* :bad))
                (format nil "整块重录 ~d 步" (getf *out* :bad)))
         (let ((ghost (getf *out* :ghost)))
           (format t "~&@@@ 便宜重画后 vs 整块重画后像素差：~s~%"
                   (list (getf ghost :count) (getf ghost :bbox)))
           (check "便宜重画不留残影（像素与整块重画一致）"
                  (zerop (or (getf ghost :count) 0))
                  (format nil "~s" (getf ghost :count))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 光标滚动重画探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
