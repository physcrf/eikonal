;;; focus-modal-manager.lisp --- FM2 S3：modal 层级接进 GUI frame 的 manager。
;;;
;;; 各 modal 宿主（问题框 / M-x / I-search / ASK-PANE）仍是自己的 FOCUS-FRAME：
;;; binding-stack 负责按键与 port focus。这里只把“进入/退出层级”记进 frame 的
;;; FOCUS-MANAGER：enter 压一层 modal/command，leave 弹回 pane；history 不记 modal。
;;;
;;; 不删除各宿主的 restore-target：port focus 的恢复仍由宿主的
;;; %FRAME-PORT-FOCUS-APPLY 做（它只知道自己的 port）；manager 管 context 层级与
;;; pane 的保存位置。两者的一致性由 check-focus-modal-manager 断言。

(cl:in-package #:eikonal.editor.base)

(defun %frame-focus-ensure-manager (frame)
  "FRAME 的 FOCUS-MANAGER；懒建并注册 frame root context。"
  (or (frame-focus-manager frame)
      (let ((manager (eikonal.focus:make-focus-manager)))
        (eikonal.focus:focus-register-context
         manager (eikonal.focus:make-focus-context :id frame :kind :frame))
        (setf (frame-focus-manager frame) manager)
        manager)))

(defun frame-focus-modal-enter (frame host &key (kind :modal) owner cursor
                                               event-target anchor)
  "把 modal/command 宿主 HOST 压进 FRAME manager 的当前 active context 之上。
返回 context。重复 enter（同 host 已在栈里）幂等。"
  (when (and frame host)
    (let* ((manager (%frame-focus-ensure-manager frame))
           (parent (or (eikonal.focus:focus-active-context manager)
                       (eikonal.focus:focus-manager-context manager frame)))
           (context (or (eikonal.focus:focus-manager-context manager host)
                        (eikonal.focus:make-focus-context
                         :id host
                         :kind (or kind :modal)
                         :parent-id (and parent
                                         (eikonal.focus:focus-context-id parent))
                         :cursor-id (and cursor
                                         (eikonal.focus:cursor-id cursor))
                         :location (and cursor
                                        (eikonal.focus:cursor-location cursor))
                         :event-target (or event-target
                                           (and parent
                                                (eikonal.focus:focus-context-event-target
                                                 parent)))
                         :modal-anchor anchor
                         :owner (or owner kind)))))
      (when anchor
        (setf (eikonal.focus:focus-context-modal-anchor context) anchor))
      (eikonal.focus:focus-enter manager context)
      context)))

(defun frame-focus-modal-leave (frame host &key (reason :modal-pop))
  "从 FRAME manager 弹掉 HOST 这一层；回到底下的 pane context。
HOST 不在 manager 里时幂等返回 NIL。"
  (when (and frame host)
    (let* ((manager (%frame-focus-ensure-manager frame))
           (context (eikonal.focus:focus-manager-context manager host)))
      (when context
        (unless (eq host (eikonal.focus:focus-manager-active-id manager))
          ;; 不是栈顶时先激活它；focus-leave 只弹当前层。
          (eikonal.focus:focus-activate manager host
                                        :record-history nil
                                        :reason :modal-pop))
        (eikonal.focus:focus-leave manager :reason reason)))))
