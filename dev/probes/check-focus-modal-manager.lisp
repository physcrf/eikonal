;;; check-focus-modal-manager.lisp --- FM2 S3：modal 层级接进 frame manager。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-focus-modal-manager.lisp
;;;
;;; 离屏 editor frame。检查：
;;;   * 问题框 / I-search / M-x / ASK-PANE 打开 = manager 压一层 modal；
;;;   * 嵌套 modal 的栈顺序正确；
;;;   * 关闭 = leave 回下一层（Esc 只弹一层），history 不被 modal 污染；
;;;   * 全部关闭后 active 回到原 pane，registry 没有悬空 modal；
;;;   * 只有 pane 在 history 里，modal 不在。
;;; 这是探针，不是门禁。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.smex" :silent t))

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

(define-internal-command (com-probe-modal-manager :command-table global-table) ()
  (setf cl-user::*result* nil
        cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (main (frame-main-surface-pane frame))
             (chat-pane (eikonal.editor.chat:chat-surface-pane frame))
             (session (eikonal.editor.surface:document-surface-session main))
             (rows (coerce (loop for label in '("A" "B" "C")
                                 for index from 0
                                 collect (eikonal.focus:make-list-row
                                          :label label :kind :option
                                          :source-index index))
                           'vector))
             (list-nav (eikonal.focus:make-list-navigable :rows rows :wrap-p t))
             (list-cursor (make-instance 'eikonal.focus:list-cursor
                                         :location (eikonal.focus:make-location
                                                    :navigable list-nav
                                                    :position 0 :revision 0)))
             (text-cursor (and session (eikonal.base:session-focus-cursor session))))
        ;; pane 先成为 active context。
        (eikonal.editor.surface:frame-focus-activate-pane frame main)
        (let ((manager (eikonal.editor.surface:frame-focus-manager frame)))
          (setf (getf cl-user::*result* :pane-active)
                (eikonal.focus:focus-manager-active-id manager))
          (setf (getf cl-user::*result* :pane-history)
                (eikonal.focus:focus-manager-history manager)))
        ;; 问题框：一层 modal。
        (eikonal.editor.chat::question-focus-open frame list-cursor :pane chat-pane)
        (let* ((manager (eikonal.editor.surface:frame-focus-manager frame))
               (question-host (eikonal.editor.base::frame-question-focus frame)))
          (setf (getf cl-user::*result* :question-active)
                (eikonal.focus:focus-manager-active-id manager))
          (setf (getf cl-user::*result* :question-host) question-host)
          (setf (getf cl-user::*result* :question-stack)
                (eikonal.focus:focus-manager-modal-stack manager))
          (setf (getf cl-user::*result* :question-kind)
                (eikonal.focus:focus-context-kind
                 (eikonal.focus:focus-active-context manager)))
          (setf (getf cl-user::*result* :history-after-question)
                (eikonal.focus:focus-manager-history manager))
          ;; I-search 叠在问题框上：两层 modal。
          (eikonal.editor.base::isearch-focus-open frame main text-cursor)
          (let ((isearch-host (gethash frame eikonal.editor.base::*isearch-focuses*)))
            (setf (getf cl-user::*result* :nested-stack)
                  (eikonal.focus:focus-manager-modal-stack manager))
            (setf (getf cl-user::*result* :nested-active)
                  (eikonal.focus:focus-manager-active-id manager))
            (setf (getf cl-user::*result* :nested-host) isearch-host)
            ;; Esc 只弹顶层的 I-search。
            (eikonal.editor.base::isearch-focus-close frame)
            (setf (getf cl-user::*result* :after-isearch-active)
                  (eikonal.focus:focus-manager-active-id manager))
            (setf (getf cl-user::*result* :after-isearch-stack)
                  (eikonal.focus:focus-manager-modal-stack manager)))
          ;; 关闭问题框：回 pane。
          (eikonal.editor.chat::question-focus-close frame)
          (setf (getf cl-user::*result* :after-question-active)
                (eikonal.focus:focus-manager-active-id manager))
          (setf (getf cl-user::*result* :after-question-stack)
                (eikonal.focus:focus-manager-modal-stack manager))
          (setf (getf cl-user::*result* :question-gone)
                (null (eikonal.focus:focus-manager-context manager question-host)))
          ;; M-x：一层，关闭后回 pane。
          (eikonal.smex::smex-focus-open frame chat-pane list-cursor)
          (setf (getf cl-user::*result* :mx-stack)
                (eikonal.focus:focus-manager-modal-stack manager))
          (eikonal.smex::smex-focus-close frame)
          (setf (getf cl-user::*result* :after-mx-active)
                (eikonal.focus:focus-manager-active-id manager))
          (setf (getf cl-user::*result* :after-mx-stack)
                (eikonal.focus:focus-manager-modal-stack manager))
          ;; ASK-PANE：自由文本问题框走同一层。
          (let* ((request '(:questions #((:question "Free?"))))
                 (pending (eikonal.editor.chat::%make-pending-question request nil))
                 (question (aref (getf request :questions) 0))
                 (state (eikonal.editor.chat::%open-question-pane
                         frame pending question 1 1)))
            (setf (getf cl-user::*result* :ask-stack)
                  (eikonal.focus:focus-manager-modal-stack manager))
            (eikonal.editor.base::ask-pane-finish state :cancel t)
            (setf (getf cl-user::*result* :after-ask-stack)
                  (eikonal.focus:focus-manager-modal-stack manager))
            (setf (getf cl-user::*result* :after-ask-active)
                  (eikonal.focus:focus-manager-active-id manager)))
          ;; 最终状态：只有 frame + pane context；history 没有 modal。
          (setf (getf cl-user::*result* :final-count)
                (eikonal.focus:focus-manager-context-count manager))
          (setf (getf cl-user::*result* :final-history)
                (eikonal.focus:focus-manager-history manager)))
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
              :name "focus modal manager probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))
                   (wait-until (lambda () (eikonal.editor.chat:chat-surface-pane *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-modal-manager))
       (wait-until (lambda () (or *error* (and *result* (getf *result* :done)))))
       (if *error*
           (check "modal manager 探针没报错" nil (princ-to-string *error*))
           (let ((result *result*))
             (check "开始时 active 是 pane" (getf result :pane-active))
             (check "问题框 enter 后 active 是 modal host"
                    (and (getf result :question-active)
                         (eq (getf result :question-active)
                             (getf result :question-host))))
             (check "问题框 modal-stack 一层"
                    (= 1 (length (getf result :question-stack))))
             (check "问题框 context kind 是 :modal"
                    (eq :modal (getf result :question-kind)))
             (check "modal 不进 history"
                    (equal (getf result :pane-history)
                           (getf result :history-after-question)))
             (check "嵌套 I-search 后栈两层"
                    (= 2 (length (getf result :nested-stack))))
             (check "嵌套 modal 的 active 是 I-search host"
                    (eq (getf result :nested-active)
                        (getf result :nested-host)))
             (check "关闭 I-search 只弹一层（回问题框）"
                    (eq (getf result :after-isearch-active)
                        (getf result :question-host)))
             (check "关闭 I-search 后栈回到一层"
                    (and (= 1 (length (getf result :after-isearch-stack)))
                         (eq (car (getf result :after-isearch-stack))
                             (getf result :question-host))))
             (check "关闭问题框后 active 回到 pane"
                    (eq (getf result :after-question-active)
                        (getf result :pane-active)))
             (check "关闭问题框后 modal-stack 空"
                    (null (getf result :after-question-stack)))
             (check "关闭问题框后 context 从 registry 摘掉"
                    (getf result :question-gone))
             (check "M-x enter 后栈一层"
                    (= 1 (length (getf result :mx-stack))))
             (check "M-x 关闭后回 pane"
                    (eq (getf result :after-mx-active)
                        (getf result :pane-active)))
             (check "M-x 关闭后栈空"
                    (null (getf result :after-mx-stack)))
             (check "ASK-PANE enter 后栈一层"
                    (= 1 (length (getf result :ask-stack))))
             (check "ASK-PANE 取消后栈空"
                    (null (getf result :after-ask-stack)))
             (check "ASK-PANE 取消后回 pane"
                    (eq (getf result :after-ask-active)
                        (getf result :pane-active)))
             (check "最终 registry 只有 frame + pane"
                    (= 2 (getf result :final-count)))
             (check "最终 history 不含 modal（与打开前相同）"
                    (equal (getf result :pane-history)
                           (getf result :final-history)))))
       (check "探针进程仍活着" (not (null *process*))))
  (when *process*
    (ignore-errors (eikonal.clim.sys:destroy-process *process*))))

(format t "~&@@@ 焦点 modal manager 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ FOCUS-MODAL-MANAGER-OK~%")
           (uiop:quit 0))
    (progn (format t "~&@@@ FOCUS-MODAL-MANAGER-FAILED~%")
           (uiop:quit 1)))
