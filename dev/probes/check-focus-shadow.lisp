;;; check-focus-shadow.lisp --- FM2 S1 影子接入探针。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-focus-shadow.lisp
;;;
;;; 从现有 FOCUS-FRAME 的 binding 栈 + cursor registry 构造 manager（只读），
;;; 断言它与 frame 现有状态同源：
;;;   * active id 对应 current-binding 的 cursor；
;;;   * 每个 binding 在 active path 上有一层 context；
;;;   * modal 层数 == binding 栈里的 modal 项；
;;;   * port focus == active context 的 event-target；
;;;   * 构造/审计不改 binding 栈、generation、cursor 位置（只读）。
;;; GUI 的 question/mx/isearch/ask-pane 宿主就是 FOCUS-FRAME 的子类，这里用同一
;;; 基类跑 push/pop 序列，不依赖 CLIM。

(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp"
                       (uiop:pathname-directory-pathname *load-truename*)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.focus" :silent t))

(defpackage #:focus-shadow-probe
  (:use #:common-lisp)
  (:shadowing-import-from #:eikonal.focus #:space))
(in-package #:focus-shadow-probe)

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output))

(defun make-cursor (position)
  (make-instance 'eikonal.focus:text-cursor
                 :location (eikonal.focus:make-location
                            :navigable (make-instance 'eikonal.focus:list-navigable
                                                      :rows (coerce
                                                             (loop for index below 5
                                                                   collect (eikonal.focus:make-list-row
                                                                            :label (format nil "row-~d" index)
                                                                            :kind :option
                                                                            :source-index index))
                                                             'vector)
                                                      :wrap-p t)
                            :position position :revision 0)))

(defun audit-ok-p (frame manager &key port-focus)
  (let ((audit (eikonal.focus:focus-manager-audit-frame
                frame manager :port-focus port-focus)))
    (and (null (getf audit :problems)) audit)))

(defun frame-snapshot (frame)
  (list (mapcar #'eikonal.focus:binding-kind
                (eikonal.focus:frame-binding-stack frame))
        (eikonal.focus:frame-focus-generation frame)
        (mapcar (lambda (binding)
                  (let ((cursor (eikonal.focus:binding-cursor binding)))
                    (and cursor
                         (eikonal.focus:location-position
                          (eikonal.focus:cursor-location cursor)))))
                (eikonal.focus:frame-binding-stack frame))))

;;; ---------------------------------------------------------------------------
;;; 1. 没有 binding 的 frame：root context 就是 frame 自己
;;; ---------------------------------------------------------------------------

(let* ((frame (eikonal.focus:make-focus-frame))
       (manager (eikonal.focus:focus-manager-from-frame frame)))
  (check "空 frame 影子 manager 只有一个 root"
         (and (= 1 (eikonal.focus:focus-manager-context-count manager))
              (eq frame (eikonal.focus:focus-manager-active-id manager))
              (eq :frame (eikonal.focus:focus-context-kind
                          (eikonal.focus:focus-active-context manager)))))
  (check "空 frame 审计无差异" (audit-ok-p frame manager)))

;;; ---------------------------------------------------------------------------
;;; 2. editor binding -> modal push/pop：每步影子与 frame 同源
;;; ---------------------------------------------------------------------------

(let* ((frame (eikonal.focus:make-focus-frame))
       (editor-cursor (make-cursor 0))
       (question-cursor (make-cursor 1))
       (mx-cursor (make-cursor 2))
       (pane :pane-editor))
  (eikonal.focus:register-cursor frame editor-cursor)
  (eikonal.focus:register-cursor frame question-cursor)
  (eikonal.focus:register-cursor frame mx-cursor)
  (eikonal.focus:activate-binding frame editor-cursor
                                  :kind :editor :pane pane :event-target pane
                                  :reason :command)
  (let ((manager (eikonal.focus:focus-manager-from-frame frame)))
    (multiple-value-bind (ok audit) (audit-ok-p frame manager :port-focus pane)
      (check "editor binding 影子同源" ok (format nil "~s" audit))
      (check "editor binding 只有一层 pane context"
             (equal '(:frame :pane)
                    (mapcar (lambda (id)
                              (eikonal.focus:focus-context-kind
                               (eikonal.focus:focus-manager-context manager id)))
                            (eikonal.focus:focus-manager-active-path manager)))))
  ;; 打开问题框（modal push）：stack = question on editor。
  (eikonal.focus:activate-binding frame question-cursor
                                  :kind :question :pane :chat :event-target :chat
                                  :reason :modal-push)
  (let ((manager (eikonal.focus:focus-manager-from-frame frame)))
    (multiple-value-bind (ok audit) (audit-ok-p frame manager
                                                :port-focus :chat)
      (check "question modal 影子同源" ok (format nil "~s" audit))
      (check "question 在 modal-stack 顶层"
             (= 1 (length (eikonal.focus:focus-manager-modal-stack manager))))
      (check "shadow active 是 question 的 cursor"
             (eq (eikonal.focus:cursor-id question-cursor)
                 (eikonal.focus:focus-context-cursor-id
                  (eikonal.focus:focus-active-context manager))))
      (check "path 深度 = 1 frame + 2 binding"
             (= 3 (length (eikonal.focus:focus-manager-active-path manager))))))
  ;; 再叠 M-x（嵌套 modal）：单层 binding 栈现在有两层 modal。
  (eikonal.focus:activate-binding frame mx-cursor
                                  :kind :mx :pane :minibuffer :event-target :minibuffer
                                  :reason :modal-push)
  (let ((manager (eikonal.focus:focus-manager-from-frame frame)))
    (multiple-value-bind (ok audit) (audit-ok-p frame manager
                                                :port-focus :minibuffer)
      (check "嵌套 M-x 影子同源" ok (format nil "~s" audit))
      (check "两层 modal"
             (= 2 (length (eikonal.focus:focus-manager-modal-stack manager))))
      (check "M-x 在栈顶"
             (eq :mx (eikonal.focus:binding-kind
                      (eikonal.focus:current-binding frame))))))
  ;; Esc 只弹 M-x：问题框留在栈里。
  (eikonal.focus::deactivate-binding frame :reason :modal-pop)
  (let ((manager (eikonal.focus:focus-manager-from-frame frame)))
    (multiple-value-bind (ok audit) (audit-ok-p frame manager :port-focus :chat)
      (check "弹掉 M-x 后影子同源" ok (format nil "~s" audit))
      (check "问题框回到栈顶"
             (eq :question (eikonal.focus:binding-kind
                            (eikonal.focus:current-binding frame))))
      (check "modal 层数回到 1"
             (= 1 (length (eikonal.focus:focus-manager-modal-stack manager))))))
  ;; 关闭问题框：回到 editor binding。
  (eikonal.focus::deactivate-binding frame :reason :modal-pop)
  (let ((manager (eikonal.focus:focus-manager-from-frame frame)))
    (check "全部 modal 关闭后影子同源"
           (audit-ok-p frame manager :port-focus pane))
    (check "回到 editor cursor"
           (eq (eikonal.focus:cursor-id editor-cursor)
               (eikonal.focus:focus-context-cursor-id
                (eikonal.focus:focus-active-context manager))))
    (check "modal-stack 为空"
           (null (eikonal.focus:focus-manager-modal-stack manager))))))

;;; ---------------------------------------------------------------------------
;;; 3. 只读：构造/审计不改 frame 状态
;;; ---------------------------------------------------------------------------

(let* ((frame (eikonal.focus:make-focus-frame))
       (cursor (make-cursor 3)))
  (eikonal.focus:register-cursor frame cursor)
  (eikonal.focus:activate-binding frame cursor :kind :editor :event-target :pane)
  (let ((before (frame-snapshot frame)))
    (eikonal.focus:focus-manager-from-frame frame)
    (eikonal.focus:focus-manager-from-frame frame)
    (check "构造影子 manager 不改 binding 栈/generation/cursor"
           (equal before (frame-snapshot frame)))
    (let ((manager (eikonal.focus:focus-manager-from-frame frame)))
      (eikonal.focus:focus-manager-audit-frame frame manager :port-focus :pane)
      (check "审计不改 binding 栈/generation/cursor"
             (equal before (frame-snapshot frame))))))

;;; ---------------------------------------------------------------------------
;;; 4. 随机 push/pop：每步重建影子并审计
;;; ---------------------------------------------------------------------------

(let* ((frame (eikonal.focus:make-focus-frame))
       (cursors (loop for index below 4 collect (make-cursor index)))
       (kinds (vector :editor :question :mx :isearch))
       (state (sb-ext:seed-random-state 20261212))
       (failures '()))
  (loop for cursor in cursors
        do (eikonal.focus:register-cursor frame cursor))
  (eikonal.focus:activate-binding frame (first cursors)
                                  :kind :editor :event-target :pane
                                  :reason :command)
  (loop repeat 200
        do (let ((depth (length (eikonal.focus:frame-binding-stack frame))))
      (if (or (zerop (random 3 state))
              (<= depth 1))
          (let ((cursor (elt cursors (random (length cursors) state)))
                (kind (elt kinds (random (length kinds) state))))
            (eikonal.focus:activate-binding frame cursor :kind kind
                                            :event-target (intern (format nil "P~d" depth)
                                                                  :keyword)
                                            :reason (if (eq kind :editor)
                                                        :command
                                                        :modal-push)))
          (eikonal.focus::deactivate-binding frame :reason :modal-pop)))
    (let* ((manager (eikonal.focus:focus-manager-from-frame frame))
           (binding (eikonal.focus:current-binding frame))
           (audit (eikonal.focus:focus-manager-audit-frame
                   frame manager
                   :port-focus (and binding
                                    (eikonal.focus:binding-event-target binding)))))
      (unless (null (getf audit :problems))
        (push (list (eikonal.focus:focus-manager-generation manager)
                    (getf audit :problems))
              failures))))
  (check "随机 push/pop 200 步影子始终同源"
         (null failures)
         (format nil "~s" (subseq failures 0 (min 3 (length failures))))))

;;; ---------------------------------------------------------------------------
;;; 5. 汇总
;;; ---------------------------------------------------------------------------

(format t "~&@@@ 焦点影子接入探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ FOCUS-SHADOW-OK~%")
           (uiop:quit 0))
    (progn (format t "~&@@@ FOCUS-SHADOW-FAILED~%")
           (uiop:quit 1)))
