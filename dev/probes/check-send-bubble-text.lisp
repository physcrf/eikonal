;;; check-send-bubble-text.lisp --- 发消息、收起输入卡片之后，用户气泡的文字还在。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-send-bubble-text.lisp
;;;
;;; 用户 2026-12-14 报「聊天面板输入内容之后，蓝色气泡的字符显示时断时续」。
;;; 隔离活窗记录显示，发送/收起输入卡片时投影 mixin 的 HANDLE-REPAINT 会在版面失效的分支
;;; 直接调 `PROJECTION-DRAW`，而该分支没有像 damage 队列那样先设 medium 裁剪区；聊天的
;;; 背景绘制器于是把整块用户气泡重新填成底色，文字只按 `(0 . 1)` 的 band 画，气泡里的字
;;; 在暴露区外被盖掉，下一次整块刷新才回来。修法是 `PROJECTION-DRAW` 自己把介质裁到
;;; REGION（2026-12-14）。
;;;
;;; 判据：
;;;   A. 收起输入卡片前，用户气泡里有文字；
;;;   B. 收起之后，文字几乎全在（父提交上会被气泡底色盖掉，只剩时间标签）；
;;;   C. 整块刷新之后文字仍在（修复不能把文字挪走）。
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
                      (eikonal.editor.chat:chat-presentation-message-groups document layout))))
    (find-if (lambda (group)
               (and (eq (eikonal.editor.chat:chat-presentation-line-role
                         document (first (cdr group))) :user)
                    (string= (eikonal.editor.chat:chat-presentation-group-text group)
                             target)))
             groups)))

(defun probe-bubble-ink (frame pane target)
  "用户气泡目标文字在 mirror 上的深色像素数；找不到给 NIL。"
  (let* ((array (probe-mirror-array frame))
         (group (probe-user-group pane target))
         (session (eikonal.editor.surface:document-surface-session pane))
         (document (and session (eikonal.base:session-document session))))
    (when (and array group document)
      (let* ((bubble (eikonal.chat:chat-presentation-value :user-bubble))
             (pad-x (or (getf bubble :padding-x) 14))
             (pad-y (or (getf bubble :padding-y) 5))
             (pad-bottom (or (getf bubble :padding-bottom) 18))
             (scroll (eikonal.editor.surface::document-surface-scroll-value pane))
             (draw-y (eikonal.editor.surface:document-surface-content-origin-y scroll))
             (trans (eikonal.clim:sheet-native-transformation pane)))
        (multiple-value-bind (x1 y1 x2 y2)
            (eikonal.editor.chat:chat-presentation-group-rect
             group draw-y pad-x pad-y pad-bottom
             :min-inner-width (eikonal.editor.chat::chat-presentation-group-min-inner-width
                               pane document group))
          (multiple-value-bind (wx1 wy1) (eikonal.clim:transform-position trans x1 y1)
            (multiple-value-bind (wx2 wy2) (eikonal.clim:transform-position trans x2 y2)
              (let ((x1 (max 0 (floor wx1))) (y1 (max 0 (floor wy1)))
                    (x2 (min (array-dimension array 1) (ceiling wx2)))
                    (y2 (min (array-dimension array 0) (ceiling wy2))))
                (loop for y from y1 below y2
                      sum (loop for x from x1 below x2
                                count (let ((p (aref array y x)))
                                        (< (+ (ldb (byte 8 16) p)
                                              (ldb (byte 8 8) p)
                                              (ldb (byte 8 0) p))
                                           300))))))))))))

(define-internal-command (com-probe-send-bubble-text :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (eikonal.editor.chat::frame-chat-transcript-surface-pane frame))
             (chat (eikonal.editor.chat::frame-chat-session frame))
             (target "send-bubble-text-probe"))
        (ignore-errors (eikonal.theme:load-theme :eikonal-light))
        (ignore-errors (eikonal.theme:load-theme :eikonal-chat-dsh))
        (eikonal.editor.chat:enable-chat-transcript-surface frame)
        ;; 输入卡片展开、焦点在对话区；历史撑到让用户气泡落在视口底部。
        (eikonal.editor.chat:chat-composer-set-expanded frame t)
        (sleep 0.1)
        (eikonal.editor.chat:chat-transcript-buffer-focus frame)
        (sleep 0.1)
        (dotimes (i 20)
          (eikonal.chat:chat-append-message
           chat :assistant
           (format nil "probe history ~d: assistant text before the user bubble" i)))
        (eikonal.chat:chat-append-message
         chat :user target :timestamp (get-universal-time))
        (remhash frame eikonal.editor.chat::*chat-transcript-refresh-state*)
        (setf (eikonal.editor.chat::chat-transcript-surface-follow-p pane) t)
        (eikonal.editor.chat:refresh-chat-transcript frame :follow t :force-follow t)
        (sleep 0.1)
        (let* ((before (probe-bubble-ink frame pane target)))
          (eikonal.editor.chat:chat-composer-collapse frame)
          (sleep 0.1)
          (let ((after (probe-bubble-ink frame pane target)))
            (eikonal.editor.surface:document-surface-refresh pane)
            (sleep 0.1)
            (let ((restored (probe-bubble-ink frame pane target)))
              (setf cl-user::*out*
                    (list :before before :after after :restored restored
                          :presentation (and eikonal.chat:*chat-presentation* t)
                          :bubble-enabled (getf (eikonal.chat:chat-presentation-value
                                                 :user-bubble)
                                                :enabled)
                          :bg-painter (and (eikonal.editor.surface:document-surface-background-painter
                                            pane)
                                           t)))))))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "send bubble text probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-send-bubble-text))
       (wait-until (lambda () (or *out* *error*)) :seconds 60)
       (format t "~&@@@ 用户气泡文字墨量 = ~s~%" *out*)
       (check "探针无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (check "聊天用户气泡外观启用"
              (and (getf *out* :presentation)
                   (getf *out* :bubble-enabled)
                   (getf *out* :bg-painter))
              (format nil "presentation=~s bubble=~s bg=~s"
                      (getf *out* :presentation)
                      (getf *out* :bubble-enabled)
                      (getf *out* :bg-painter)))
       (check "收起输入卡片前气泡里有文字"
              (and (getf *out* :before)
                   (plusp (getf *out* :before)))
              (format nil "before=~s" (getf *out* :before)))
       (check "收起输入卡片后气泡文字仍在"
              (let ((before (getf *out* :before))
                    (after (getf *out* :after)))
                (and before after (>= after (floor (* before 0.9)))))
              (format nil "before=~s after=~s" (getf *out* :before)
                      (getf *out* :after)))
       (check "整块刷新后文字仍在"
              (equal (getf *out* :before) (getf *out* :restored))
              (format nil "before=~s restored=~s" (getf *out* :before)
                      (getf *out* :restored))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 发送后用户气泡文字探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
