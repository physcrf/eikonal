;;; check-reflow-caret-anchor.lisp --- 唤起编辑面板（聊天列变窄）后视图锚定在光标处
;;;
;;;   sbcl --non-interactive --load dev/probes/check-reflow-caret-anchor.lisp
;;;
;;; 用户 2026-12-16 报：对话区已有文字时唤起编辑面板，聊天列变窄重排，显示的内容离
;;; 光标很远；应该锚定在光标所在位置。
;;;
;;; 判据（离屏 editor frame，确定性）：
;;;   A. 唤起编辑面板后聊天列真的变窄（前提成立）。
;;;   B. 光标在视口里的高度不变（|Δ| <= 2px）—— 视图锚定在光标上。
;;;   C. 光标仍在视口内。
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

(defun probe-transcript-view (pane caret-point)
  "当前版面里 CARET-POINT 的视口信息：y / scroll / 窗格高 / 宽。"
  (let* ((layout (eikonal.editor.surface::document-surface-layout pane))
         (session (eikonal.editor.surface::document-surface-session pane))
         (state (and session (eikonal.base:session-view-state session)))
         (index (eikonal.document::document-position-index caret-point))
         (offset (eikonal.document::document-position-offset caret-point))
         (y (nth-value 1 (eikonal.editor.surface::document-surface-caret-pixels
                          pane layout index offset nil)))
         (scroll (and state (eikonal.base:view-state-scroll state)))
         (pane-height (or (with-noted-errors ()
                            (round (eikonal.clim:bounding-rectangle-height pane)))
                          0))
         (width (eikonal.editor.surface::document-surface-wrap-width pane)))
    (list :y y :scroll scroll :pane-height pane-height :width width
          :top (and y scroll (- y scroll)))))

(defun probe-reflow-caret-anchor (frame)
  (let* ((chat (eikonal.editor.chat::frame-chat-session frame))
         (caret-point (eikonal.document::make-document-position 20 0)))
    ;; 先藏起编辑面板（聊天列整幅），再走用户报的那一步：唤起编辑面板。
    (eikonal.editor.base::set-editor-visible frame nil)
    (eikonal.editor.chat:enable-chat-transcript-surface frame)
    (dotimes (i 80)
      (eikonal.chat:chat-append-message
       chat :assistant
       (format nil "message ~d with enough body text to wrap onto a second line in the chat column" i)))
    (eikonal.editor.chat:refresh-chat-transcript frame :force-follow t)
    (sleep 0.2)
    (let ((pane (eikonal.editor.chat::frame-chat-transcript-surface-pane frame)))
      ;; 光标放到中间一条消息上（离开末尾 → 关跟底），并让它可见。
      (eikonal.editor.surface::document-surface-set-caret pane caret-point)
      (eikonal.editor.surface::document-surface-caret-moved pane :up)
      (eikonal.editor.surface::document-surface-ensure-caret-visible pane)
      (eikonal.editor.surface::document-surface-refresh pane)
      (sleep 0.2)
      (let ((before (probe-transcript-view pane caret-point)))
        ;; 唤起编辑面板：聊天列变窄、整篇重折行。
        (eikonal.editor.base::set-editor-visible frame t)
        (sleep 0.4)
        (eikonal.editor.surface::document-surface-refresh pane)
        (sleep 0.2)
        (let ((after (probe-transcript-view pane caret-point)))
          (list :before before :after after))))))

(define-internal-command (com-probe-reflow-caret-anchor :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (setf cl-user::*out*
            (probe-reflow-caret-anchor eikonal.clim:*application-frame*))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "reflow caret anchor probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                           '(eikonal.editor.base::com-probe-reflow-caret-anchor))
       (wait-until (lambda () (or *out* *error*)) :seconds 120)
       (check "探针无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (let* ((before (getf *out* :before))
              (after (getf *out* :after))
              (before-top (getf before :top))
              (after-top (getf after :top))
              (delta (and before-top after-top (- after-top before-top)))
              (pane-height (getf after :pane-height)))
         (check "唤起编辑面板后聊天列变窄"
                (and before after (< (getf after :width) (getf before :width)))
                (format nil "width ~a -> ~a"
                        (getf before :width) (getf after :width)))
         (check "重折行后光标在视口里的高度不变（锚定光标）"
                (and delta (<= (abs delta) 2))
                (format nil "caret top ~a -> ~a（Δ=~a）scroll ~a -> ~a"
                        before-top after-top delta
                        (getf before :scroll) (getf after :scroll)))
         (check "光标仍在视口内"
                (and after-top (plusp pane-height)
                     (>= after-top -2) (<= after-top pane-height))
                (format nil "caret top=~a pane-height=~a" after-top pane-height))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 重折行光标锚定探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
