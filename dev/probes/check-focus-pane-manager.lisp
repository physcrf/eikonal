;;; check-focus-pane-manager.lisp --- FM2 S2：GUI pane 级焦点管理器探针。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-focus-pane-manager.lisp
;;;
;;; 离屏 editor frame：
;;;   * frame manager 有 frame root + 每个 surface pane 的 context；
;;;   * 点/C-x o 切换 pane 走 FOCUS-ACTIVATE，history 记 pane；
;;;   * A -> B -> A 恢复 A 上次的 caret（session caret 真的写回）；
;;;   * 关闭 active pane 后 registry 无悬空、active 落到剩下的 pane；
;;;   * 只剩一个 active pane（manager active id == frame-main-surface-pane）。
;;; 这是探针，不是门禁。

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
(defvar *result* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(defun %probe-pane-caret (pane)
  (let ((session (eikonal.editor.surface:document-surface-session pane)))
    (and session
         (eikonal.base:view-state-caret
          (eikonal.base:session-view-state session)))))

(define-internal-command (com-probe-pane-manager :command-table global-table) ()
  (setf cl-user::*result* nil
        cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (main (frame-main-surface-pane frame))
             (main-session (eikonal.editor.surface:document-surface-session main))
             (document (eikonal.base:session-document main-session))
             (start (eikonal.document:make-document-position 0 0))
             (first-gap (or (ignore-errors
                              (eikonal.document:document-gap-next document start))
                            start))
             (second-gap (or (ignore-errors
                               (eikonal.document:document-gap-next document first-gap))
                             first-gap)))
        ;; 主 pane 成为第一个 active context。
        (eikonal.base:session-set-caret main-session first-gap)
        (eikonal.editor.surface:frame-focus-activate-pane frame main)
        (let ((manager (eikonal.editor.surface:frame-focus-manager frame)))
          (setf (getf cl-user::*result* :initial-pane) main)
          (setf (getf cl-user::*result* :initial-active)
                (eikonal.focus:focus-manager-active-id manager))
          (setf (getf cl-user::*result* :initial-count)
                (eikonal.focus:focus-manager-context-count manager))
          (setf (getf cl-user::*result* :frame-root-p)
                (not (null (eikonal.focus:focus-manager-context manager frame)))))
        ;; 分窗：新 pane 进 registry，但 active 仍是主窗格。
        (let* ((new (split-window-in-frame frame :horizontal main))
               (manager (eikonal.editor.surface:frame-focus-manager frame)))
          (setf (getf cl-user::*result* :new-pane) new)
          (setf (getf cl-user::*result* :count-after-split)
                (eikonal.focus:focus-manager-context-count manager))
          (setf (getf cl-user::*result* :new-registered-p)
                (not (null (eikonal.focus:focus-manager-context manager new))))
          (setf (getf cl-user::*result* :active-after-split)
                (eikonal.focus:focus-manager-active-id manager))
          ;; 切到新 pane（等同点击/C-x o 的原语），设置它的 caret。
          (eikonal.editor.surface::focus-editor-pane frame new)
          (let ((new-session (eikonal.editor.surface:document-surface-session new)))
            (eikonal.base:session-set-caret new-session second-gap))
          (setf (getf cl-user::*result* :active-after-switch)
                (eikonal.focus:focus-manager-active-id manager))
          (setf (getf cl-user::*result* :main-surface-is-new)
                (eq new (frame-main-surface-pane frame)))
          (setf (getf cl-user::*result* :history-after-switch)
                (eikonal.focus:focus-manager-history manager))
          ;; 切回主 pane：恢复主 pane 保存的 first-gap。
          (eikonal.editor.surface::focus-editor-pane frame main)
          (setf (getf cl-user::*result* :main-caret-after-back)
                (eikonal.document:position-same-gap-p
                 document first-gap (%probe-pane-caret main)))
          ;; 再切到新 pane：恢复它的 second-gap。
          (eikonal.editor.surface::focus-editor-pane frame new)
          (setf (getf cl-user::*result* :new-caret-after-back)
                (eikonal.document:position-same-gap-p
                 document second-gap (%probe-pane-caret new)))
          ;; 再切回主 pane（供关闭测试：主 pane 是 active）。
          (eikonal.editor.surface::focus-editor-pane frame main)
          (setf (getf cl-user::*result* :active-before-close)
                (eikonal.focus:focus-manager-active-id manager))
          (setf (getf cl-user::*result* :history-before-close)
                (eikonal.focus:focus-manager-history manager))
          ;; 关闭 active 的主 pane：新 pane 提升，manager 同步后无悬空。
          (delete-window-in-frame frame main)
          (setf (getf cl-user::*result* :main-after-close)
                (frame-main-surface-pane frame))
          (setf (getf cl-user::*result* :active-after-close)
                (eikonal.focus:focus-manager-active-id manager))
          (setf (getf cl-user::*result* :count-after-close)
                (eikonal.focus:focus-manager-context-count manager))
          (setf (getf cl-user::*result* :closed-context-gone)
                (null (eikonal.focus:focus-manager-context manager main)))
          (setf (getf cl-user::*result* :caret-after-close)
                (eikonal.document:position-same-gap-p
                 document second-gap (%probe-pane-caret new))))
        (setf (getf cl-user::*result* :done) t))
    (error (condition)
      (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "focus pane manager probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-pane-manager))
       (wait-until (lambda () (or *error* (and *result* (getf *result* :done)))))
       (if *error*
           (check "pane manager 探针没报错" nil (princ-to-string *error*))
           (let ((result *result*))
             (check "初始 active 是主 pane"
                    (eq (getf result :initial-active)
                        (getf result :initial-pane)))
             (check "frame root context 已注册" (getf result :frame-root-p))
             (check "分窗后新 pane 进 registry" (getf result :new-registered-p))
             (check "分窗不改 active" (eq (getf result :active-after-split)
                                          (getf result :initial-active)))
             (check "切到新 pane 后 active 是新 pane"
                    (eq (getf result :active-after-switch)
                        (getf result :new-pane)))
             (check "切换后 frame-main-surface-pane 跟着新 pane"
                    (getf result :main-surface-is-new))
             (check "history 记下两次 pane"
                    (>= (length (getf result :history-after-switch)) 2))
             (check "A -> B -> A：主 pane caret 恢复"
                    (getf result :main-caret-after-back))
             (check "再切回 B：新 pane caret 恢复"
                    (getf result :new-caret-after-back))
             (check "关闭前 active 是主 pane"
                    (eq (getf result :active-before-close)
                        (getf result :initial-active)))
             (check "关闭 active pane 后 active 落到剩下的 pane"
                    (eq (getf result :active-after-close)
                        (getf result :main-after-close)))
             (check "关闭后 registry 无悬空"
                    (and (getf result :closed-context-gone)
                         (= 2 (getf result :count-after-close))))
             (check "关闭后剩下 pane 的 caret 恢复"
                    (getf result :caret-after-close))))
       (check "探针进程仍活着" (not (null *process*))))
  (when *process*
    (ignore-errors (eikonal.clim.sys:destroy-process *process*))))

(format t "~&@@@ 焦点 pane manager 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ FOCUS-PANE-MANAGER-OK~%")
           (uiop:quit 0))
    (progn (format t "~&@@@ FOCUS-PANE-MANAGER-FAILED~%")
           (uiop:quit 1)))
