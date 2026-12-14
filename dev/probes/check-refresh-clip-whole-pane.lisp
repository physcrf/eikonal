;;; check-refresh-clip-whole-pane.lisp --- 整块刷新不能被 damage 的裁剪带限制。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-refresh-clip-whole-pane.lisp
;;;
;;; 用户 2026-12-14 报「鼠标滚动的话，残影严重」（两张截图：同一段字在多个 y 偏移上
;;; 叠着画）。REPAINT-SHEET-REGION 把介质裁到待重画的 REGION，而 :REFRESH 角色的
;;; 重画是整块刷新（平移内容 + 擦整块 + 重放整篇）：裁在 REGION 里就只把那条带画到
;;; 新滚动位置，其余像素留在旧滚动位置，每帧叠一层。
;;;
;;; 判据：队列一条小矩形（14x30，光标带那么大）的 :REFRESH damage 并 flush 之后，
;;; 整块窗格的像素必须已经与新滚动位置一致（= 再整块重画一次的结果）。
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

(defun probe-signature (pane &key (y0 120) (y1 640) (stride 6))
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

(define-internal-command (com-probe-refresh-clip :command-table global-table) ()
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
          ;; 1) 停在 S1 上，整块重画一次，取参考签名。
          (setf (eikonal.base:view-state-scroll state) 400)
          (eikonal.editor.surface:document-surface-refresh pane)
          (finish-output)
          (sleep 0.1)
          (let ((sig-s1 (probe-signature pane)))
            ;; 2) 滚到 S2，然后只排一条 14x30 的 :REFRESH damage（光标带那么大）。
            (setf (eikonal.base:view-state-scroll state) 1200)
            (eikonal.clim:damage-sheet pane
                                       (eikonal.clim:make-bounding-rectangle 8 8 22 38)
                                       :role :refresh
                                       :source :probe-refresh-clip)
            (eikonal.clim:flush-damage pane)
            (sleep 0.1)
            (let ((sig-narrow (probe-signature pane)))
              ;; 3) 再整块重画一次：这就是「正确的 S2」。
              (eikonal.editor.surface:document-surface-refresh pane)
              (sleep 0.1)
              (let ((sig-full (probe-signature pane)))
                (setf cl-user::*out*
                      (list :sig-length (length sig-full)
                            :narrow-vs-full (probe-diff sig-narrow sig-full)
                            :s1-vs-full (probe-diff sig-s1 sig-full))))))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "refresh clip probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                           '(eikonal.editor.base::com-probe-refresh-clip))
       (wait-until (lambda () (or *out* *error*)) :seconds 120)
       (check "裁剪探针无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (format t "~&@@@ 参考：采样 ~a 个 / 窄条后与整块差 ~a / S1 与整块差 ~a~%"
               (getf *out* :sig-length)
               (getf *out* :narrow-vs-full)
               (getf *out* :s1-vs-full))
       (check "小矩形 :REFRESH 之后整块窗格已是新内容"
              (and (getf *out* :narrow-vs-full)
                   (< (getf *out* :narrow-vs-full) 40))
              (format nil "差 ~a 个采样" (getf *out* :narrow-vs-full)))
       (check "采样确实覆盖了有内容的窗格"
              (and (getf *out* :sig-length)
                   (> (getf *out* :sig-length) 100))
              (format nil "~a 个" (getf *out* :sig-length))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 整块刷新裁剪探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
