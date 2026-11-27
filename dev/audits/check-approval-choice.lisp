;;; 审计：审批/提问选择框（AQ1）。
;;;
;;;   sbcl --non-interactive --load check-approval-choice.lisp
;;;
;;; 可 headless 的部分：选择框状态机、等待审批的状态文案、命令在面板报错时
;;; 必须按取消交回（不能停在 pending 有、answer/cancelled 都没设）。
;;; 真实窗口的「1 帧内可见」仍需现场验收，见 AQ1 §5。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.chat"))

;;; ---------------------------------------------------------------------------
;;; 1. 选择框状态机
;;; ---------------------------------------------------------------------------

(let ((with-options (list :id "q1" :prompt "Approve?"
                          :options (vector (list :label "允许一次")
                                                       (list :label "拒绝"))))
      (without-options (list :id "q2" :prompt "Name?" :options nil)))
  (check "有选项才摆选择框"
         (eikonal.editor.base::question-choice-needed-p with-options))
  (check "没选项回迷你缓冲"
         (not (eikonal.editor.base::question-choice-needed-p without-options)))
  (let ((choice (eikonal.editor.base::%make-question-choice with-options
                                                           '("允许一次" "拒绝"))))
    (check "初始高亮第一项"
           (= 0 (eikonal.editor.base::question-choice-index choice)))
    (eikonal.editor.base::question-choice-move choice 1)
    (check "下移一项"
           (= 1 (eikonal.editor.base::question-choice-index choice)))
    (eikonal.editor.base::question-choice-move choice 1)
    (check "移过最后一项到「自己写…」"
           (eikonal.editor.base::question-choice-custom-selected-p choice))
    (eikonal.editor.base::question-choice-move choice 1)
    (check "循环回第一项"
           (= 0 (eikonal.editor.base::question-choice-index choice)))
    (check "单选交高亮项"
           (equal '("允许一次")
                  (eikonal.editor.base::question-choice-selected-labels choice))))
  (let ((choice (eikonal.editor.base::%make-question-choice
                 (list :id "q3" :prompt "Pick" :options (vector (list :label "a") (list :label "b")
                                                                    (list :label "c"))
                       :multi-select t)
                 '("a" "b" "c"))))
    (eikonal.editor.base::question-choice-toggle choice)
    (eikonal.editor.base::question-choice-move choice 2)
    (eikonal.editor.base::question-choice-toggle choice)
    (check "多选交打勾项"
           (equal '("a" "c")
                  (eikonal.editor.base::question-choice-selected-labels choice)))))

;;; ---------------------------------------------------------------------------
;;; 2. 等待审批的状态文案（AQ1.4）
;;; ---------------------------------------------------------------------------

(let ((session (eikonal.chat:make-chat-session)))
  (setf (eikonal.chat:chat-session-state session) :running)
  (setf (eikonal.chat::chat-session-turn-started-at session)
        (- (get-universal-time) 15))
  (eikonal.chat:chat-session-note-awaiting-user session t)
  (let ((text (eikonal.editor.base::chat-status-text session)))
    (check "等待审批时状态写「等待你审批/回答」"
           (search "等待你审批/回答" text) (format nil "~s" text))
    (check "等待时不再写「深度求索中」"
           (null (search "深度求索中" text))))
  (eikonal.chat:chat-session-note-awaiting-user session nil)
  (check "答完后恢复「深度求索中」"
         (search "深度求索中" (eikonal.editor.base::chat-status-text session))))

;;; ---------------------------------------------------------------------------
;;; 3. 面板报错也必须按取消交回（AQ1.1）
;;; ---------------------------------------------------------------------------

(defun %make-aq1-frame ()
  (let ((frame (make-instance 'eikonal.editor.base::eikonal)))
    (setf (eikonal.editor.base::frame-user-question frame) nil
          (eikonal.editor.base::frame-user-question-queue frame) nil)
    frame))

(let* ((frame (%make-aq1-frame))
       (request (list :questions (vector (list :id "q" :prompt "Approve?"
                                               :options (vector (list :label "allow")
                                                                 (list :label "deny"))))))
       (pending (eikonal.editor.base::%make-pending-question request nil))
       (eikonal.clim:*application-frame* frame)
       (original (symbol-function 'eikonal.editor.base::answer-request-in-panel)))
  (setf (eikonal.editor.base::frame-user-question frame) pending)
  (unwind-protect
       (progn
         (setf (symbol-function 'eikonal.editor.base::answer-request-in-panel)
               (lambda (&rest arguments)
                 (declare (ignore arguments))
                 (error "simulated panel failure")))
         (eikonal.editor.base::com-answer-user-question)
         (check "面板报错后这一问被标为取消"
                (eikonal.editor.base::pending-question-cancelled-p pending))
         (check "面板报错后 frame 不再挂着这一问"
                (null (eikonal.editor.base::frame-user-question frame))))
    (setf (symbol-function 'eikonal.editor.base::answer-request-in-panel) original)))

(unless (report-audit :label "审批/提问选择框检查")
  (uiop:quit 1))
