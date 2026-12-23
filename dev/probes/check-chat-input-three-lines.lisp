;;; check-chat-input-three-lines.lisp --- 输入框三行装得下；光标左右移过折行时视口不滚。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chat-input-three-lines.lisp
;;;
;;; 用户 2026-12-23：「光标左右滑动的时候字符显示会上移，来回滑动都上移之后就稳定了」。
;;; 根因：输入框每行按 *STATUS-PANE-HEIGHT*（1.4×字号）算，比实际行盒矮；3 行文本
;;; 装不下时，光标走到第三行会触发输入框视口滚动。这里换成按 UI-BOTTOM-BAR-HEIGHT
;;; （1.8×字号）留，并让滚动逻辑用输入框自己的内边距。
;;;
;;; 探针用用户当时那条消息（默认环境下折成 3 行），左右各走 40 步，滚动量必须始终为 0。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "DEEPSEEK_API_KEY") "chat-input-three-lines-probe")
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
  (finish-output))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *done* nil)
(defvar *error* nil)
(defvar *result* nil)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-probe-chat-input-three-lines :command-table global-table) ()
  (setf cl-user::*done* nil cl-user::*error* nil cl-user::*result* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (buffer (eikonal.editor.chat::frame-chat-input-buffer frame))
             (text "刚刚在输入框，光标左右滑动的时候字符显示会上移，来回滑动都上移之后就稳定了")
             (scrolls '()))
        (set-editor-visible frame t :refresh-panes nil)
        (eikonal.clim:layout-frame frame 1120 910)
        (relayout-frame frame)
        (eikonal.editor.chat:chat-layout-intent frame :type)
        (sleep 0.2)
        (eikonal.editor.chat:chat-input-set-text buffer text)
        (let* ((pane (eikonal.editor.chat::frame-chat-input frame))
               (style *chat-text-style*)
               (line-height (+ (eikonal.clim:text-style-ascent style pane)
                               (eikonal.clim:text-style-descent style pane)))
               (padding (eikonal.editor.surface::document-surface-body-padding pane))
               (pane-height (eikonal.clim:bounding-rectangle-height pane)))
          (eikonal.editor.surface:document-surface-ensure-caret-visible pane)
          (eikonal.editor.chat:chat-input-refresh-full frame)
          (sleep 0.2)
          (labels ((snap ()
                     (push (eikonal.editor.surface::document-surface-scroll-value pane)
                           scrolls)))
            (snap)
            (dotimes (i 40)
              (eikonal.editor.surface::com-document-editor-left)
              (snap))
            (dotimes (i 40)
              (eikonal.editor.surface::com-document-editor-right)
              (snap)))
          (setf cl-user::*result*
                (list :line-count (length (eikonal.typesetting:layout-lines
                                           (eikonal.editor.surface::document-surface-layout pane)))
                      :pane-height pane-height
                      :needed-height (+ (* 3 line-height) (* 2 padding))
                      :line-height line-height
                      :padding padding
                      :scrolls (nreverse scrolls)))))
    (error (condition) (setf cl-user::*error* condition)))
  (setf cl-user::*done* t))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (eikonal.editor.base::load-configured-theme)
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "chat input three lines probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-chat-input-three-lines))
       (wait-until (lambda () (or *done* *error*)) :seconds 60)
       (check "输入框三行探针无错误" (null *error*)
              (and *error* (format nil "~a" *error*)))
       (let* ((line-count (getf *result* :line-count))
              (pane-height (getf *result* :pane-height))
              (needed (getf *result* :needed-height))
              (scrolls (getf *result* :scrolls)))
         (check "测试消息在输入框里折成三行" (= 3 line-count)
                (format nil "line-count=~s" line-count))
         (check "输入框高度装得下三行 + 内边距"
                (and pane-height needed (>= pane-height (- needed 2)))
                (format nil "pane=~,2f needed=~,2f" pane-height needed))
         (check "光标来回移过三行时视口滚动量保持 0"
                (and scrolls (every #'zerop scrolls))
                (format nil "scrolls=~s" scrolls))
         (format t "~&@@@ result=~s~%" *result*)))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ CHAT-INPUT-THREE-LINES：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
