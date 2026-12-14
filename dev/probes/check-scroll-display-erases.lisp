;;; check-scroll-display-erases.lisp --- 滚动量变了以后，display 必须先擦底再画。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-scroll-display-erases.lisp
;;;
;;; 用户 2026-12-14 报「鼠标滚动的话，残影严重」（截图里同一段字在多个 y 偏移上叠着）。
;;;
;;; 流式跟底并不走 DOCUMENT-SURFACE-REFRESH：CHAT-SCROLL-TRANSCRIPT-TO-BOTTOM 只改
;;; view-state 的 scroll，然后 REDISPLAY-FRAME-PANE … :FORCE-P T 让 display 重画。
;;; DISPLAY 是按 draw-y（= 原点 - scroll）一行行直接画的，介质里留着的还是上一次位置
;;; 的像素；只画不擦 = 两层字错开几像素叠着，就是残影。
;;;
;;; 判据：把 scroll 从 S1 改到 S2，**只走 display 那条路**画一次，再与「同一 S2 下
;;; 整块刷新一次」的像素比：必须基本一致。父提交上没有擦底，差出成片像素。
;;;
;;; 手动探针，不进 make test。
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

(defun probe-pattern (pane)
  "PANE 所在镜像的像素数组（32 位 ARGB）。"
  (let* ((mirror (or (ignore-errors (eikonal.clim:sheet-direct-mirror pane))
                     (ignore-errors (eikonal.clim:sheet-mirrored-ancestor pane))))
         (image (and mirror
                     (ignore-errors (eikonal.clim.render:image-mirror-image mirror)))))
    (and image (ignore-errors (eikonal.clim.extensions:pattern-array image)))))

(defun probe-signature (pane &key (y0 60) (y1 640) (stride 6))
  "窗格内容的采样签名：整块窗格宽度、纵向一段，隔 STRIDE 像素取一个。"
  (let ((px (probe-pattern pane)))
    (when (and px (array-in-bounds-p px (1- (array-dimension px 0))
                                     (1- (array-dimension px 1))))
      (destructuring-bind (h w) (array-dimensions px)
        (let ((x-from (min 30 (1- w)))
              (x-to (min 1090 (1- w))))
          (loop for y from (min y0 (1- h)) below (min y1 h) by stride
                nconc (loop for x from x-from below x-to by stride
                            collect (aref px y x))))))))

(defun probe-diff (a b)
  (loop for x in a for y in b count (not (eql x y))))

(define-internal-command (com-probe-scroll-display :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (chat (eikonal.editor.chat::frame-chat-session frame))
             (pane (eikonal.editor.chat::frame-chat-transcript-surface-pane frame)))
        (eikonal.editor.chat:enable-chat-transcript-surface frame)
        (dotimes (i 200)
          (eikonal.chat:chat-append-message
           chat :assistant
           (format nil "message ~d with enough body text to wrap onto a second line in the chat column" i)))
        (eikonal.editor.chat:refresh-chat-transcript frame :follow t)
        (sleep 0.2)
        (let* ((session (eikonal.editor.surface:document-surface-session pane))
               (state (and session (session-view-state session))))
          ;; 1) 停在 S1，整块刷新一次，作为对照。
          (setf (eikonal.base:view-state-scroll state) 400)
          (eikonal.editor.surface:document-surface-refresh pane)
          (finish-output)
          (sleep 0.1)
          (let ((sig-s1 (probe-signature pane)))
            ;; 2) 改到 S2，**只走 display 那条路**（流式跟底就是这么画的）。
            (setf (eikonal.base:view-state-scroll state) 1200)
            (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
            (eikonal.clim:flush-damage pane)
            (sleep 0.1)
            (let ((sig-display (probe-signature pane)))
              ;; 3) 同一 S2 下整块刷新一次：这就是「正确的 S2」。
              (setf (eikonal.base:view-state-scroll state) 1200)
              (eikonal.editor.surface:document-surface-refresh pane)
              (sleep 0.1)
              (let ((sig-full (probe-signature pane)))
                (setf cl-user::*out*
                      (list :sig-length (length sig-full)
                            :display-vs-full (probe-diff sig-display sig-full)
                            :s1-vs-full (probe-diff sig-s1 sig-full)
                            :scroll (eikonal.base:view-state-scroll state))))))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "scroll display probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                           '(eikonal.editor.base::com-probe-scroll-display))
       (wait-until (lambda () (or *out* *error*)) :seconds 120)
       (check "描边探针无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (format t "~&@@@ 参考：采样 ~a 个 / S1→S2 只走 display 与整块刷新差 ~a / S1 与 S2 差 ~a~%"
               (getf *out* :sig-length)
               (getf *out* :display-vs-full)
               (getf *out* :s1-vs-full))
       (check "只走 display 的一次重画之后像素已是新滚动位置"
              (and (getf *out* :display-vs-full)
                   (< (getf *out* :display-vs-full) 40))
              (format nil "差 ~a 个采样" (getf *out* :display-vs-full)))
       (check "两个滚动位置本来就不同（对照有效）"
              (and (getf *out* :s1-vs-full)
                   (> (getf *out* :s1-vs-full) 200))
              (format nil "差 ~a 个采样" (getf *out* :s1-vs-full))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 滚动后 display 擦底探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
