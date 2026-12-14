;;; check-scroll-repaints-whole-pane.lisp --- 滚动量变了必须整块重画。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-scroll-repaints-whole-pane.lisp
;;;
;;; 用户 2026-12-14「滚轮滚动后残影严重」（重启后仍在，两张截图：同一段字在多个 y
;;; 偏移上叠着画）。SDL2 后端只把**渲染器脏区**推到窗口表面
;;; （backends/sdl2/staging.lisp：CAPTURE-MIRROR-FRAME 取 IMAGE-DIRTY-REGION 后清掉）。
;;; 滚动时每次只画一条行高带 → 窗口表面成了不同滚动位置的拼贴，没被重画的行停在
;;; 旧位置；等整块刷新才对齐（所以残影「很快消失」）。活镜像实测 2 秒流式里 470 次
;;; 脏区通知全是 (0 818 1120 846) 这种行高带。
;;;
;;; 判据：滚动量变了之后触发一次**局域**重画，渲染器收到的脏区必须覆盖整块窗格
;;; （否则屏幕上就是拼贴）。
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

(defvar cl-user::*upd* nil)
(defvar cl-user::*upd-installed* nil)

(defun probe-install-update-log ()
  "把渲染器的脏区通知记到 CL-USER::*UPD*（只记区域，不改行为）。"
  (unless cl-user::*upd-installed*
    (let* ((sym (find-symbol "%NOTIFY-IMAGE-UPDATED" "EIKONAL.CLIM.RENDER"))
           (old (and sym (symbol-function sym))))
      (when old
        (setf (symbol-function sym)
              (lambda (mirror region)
                (push (ignore-errors
                        (multiple-value-list
                         (eikonal.clim:bounding-rectangle* region)))
                      cl-user::*upd*)
                (funcall old mirror region))
              cl-user::*upd-installed* t)))))

(define-internal-command (com-probe-scroll-whole-pane :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (chat (eikonal.editor.chat::frame-chat-session frame))
             (pane (eikonal.editor.chat::frame-chat-transcript-surface-pane frame)))
        (eikonal.editor.chat:enable-chat-transcript-surface frame)
        (dotimes (i 120)
          (eikonal.chat:chat-append-message
           chat :assistant
           (format nil "message ~d with enough body text to wrap onto a second line in the chat column" i)))
        (eikonal.editor.chat:refresh-chat-transcript frame :follow t)
        (sleep 0.3)
        (probe-install-update-log)
        (let* ((session (eikonal.editor.surface:document-surface-session pane))
               (state (and session (session-view-state session)))
               (height (round (eikonal.clim:bounding-rectangle-height pane)))
               (width (round (eikonal.clim:bounding-rectangle-width pane))))
          ;; 让第一次整块落笔把「上次滚动量」记下来。
          (eikonal.editor.surface:document-surface-refresh pane)
          (sleep 0.1)
          ;; 滚动量变 7 像素（跟随/滚动时就是这样一帧一帧挪的）。
          (setf (eikonal.base:view-state-scroll state)
                (max 0 (- (eikonal.base:view-state-scroll state) 7)))
          (setf cl-user::*upd* nil)
          ;; 只排一条 14x30 的局域 damage（光标带那么大）。
          (eikonal.clim:damage-sheet pane
                                     (eikonal.clim:make-bounding-rectangle 8 40 22 70)
                                     :source :probe-scroll-whole-pane)
          (eikonal.clim:flush-damage pane)
          (sleep 0.1)
          (let* ((regions (remove nil cl-user::*upd*))
                 (box (and regions
                           (list (reduce #'min (mapcar #'first regions))
                                 (reduce #'min (mapcar #'second regions))
                                 (reduce #'max (mapcar #'third regions))
                                 (reduce #'max (mapcar #'fourth regions))))))
            (setf cl-user::*out*
                  (list :updates (length regions)
                        :pane (list width height)
                        :union box
                        :union-height (and box (round (- (fourth box) (second box))))
                        :union-width (and box (round (- (third box) (first box)))))))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "scroll whole pane probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                           '(eikonal.editor.base::com-probe-scroll-whole-pane))
       (wait-until (lambda () (or *out* *error*)) :seconds 120)
       (check "整块重画探针无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (format t "~&@@@ 参考：窗格 ~a / 脏区并集 ~a（高 ~a、宽 ~a）/ 通知 ~a 次~%"
               (getf *out* :pane) (getf *out* :union)
               (getf *out* :union-height) (getf *out* :union-width)
               (getf *out* :updates))
       (let* ((pane (getf *out* :pane))
              (h (or (getf *out* :union-height) 0))
              (w (or (getf *out* :union-width) 0)))
         (check "滚动量变了之后脏区覆盖整块窗格高度"
                (and (second pane) (>= h (* 0.8 (second pane))))
                (format nil "脏区高 ~a / 窗格高 ~a" h (second pane)))
         (check "滚动量变了之后脏区覆盖整块窗格宽度"
                (and (first pane) (>= w (* 0.8 (first pane))))
                (format nil "脏区宽 ~a / 窗格宽 ~a" w (first pane)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 滚动整块重画探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
