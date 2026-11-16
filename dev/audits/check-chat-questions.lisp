;;; 审计 15：模型向人提问（dsh 的 ask_user_question）那一圈。
;;;
;;; 这一圈分两半，都是**不开窗**能验的：
;;;
;;;   * 界面那半（GUI 的 QUESTIONS.LISP）：把人在迷你缓冲里敲的一行解析成选项 —— 单选、
;;;     多选、写自己的答案、空输入、越界数字，以及问题卡片/提示那两段文字都在；
;;;   * 后端那半（HARNESS.LISP 的 ANSWER-USER-QUESTION-REQUEST）：有界面就把答案交出去，
;;;     **没有界面就把请求交回 NEXT**（由 dsh 的 waterfall 报 NO_PROVIDER —— 这是这一圈
;;;     最重要的一条：没人接时**不能干等**，第一次真跑 standard 档就是在那儿卡死的），
;;;     界面自己的拒绝原样过，界面别的错误包成 EIKONAL_UI_ERROR。
;;;
;;; 它要加载 eikonal.chat.harness（整棵 dsh），所以慢；真窗口那一圈在
;;; DEV/REPL/CHECK-LIVE-CHAT-DSH-QUESTION.LISP。
;;;
;;;   sbcl --non-interactive --load check-chat-questions.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))


;;; ---------------------------------------------------------------------------
;;; 1. 一行输入 → 选项
;;; ---------------------------------------------------------------------------

(defun parse (line labels &optional multi)
  (multiple-value-list (eikonal.editor.base::parse-question-answer line labels
                                                                 :multi-select-p multi)))

(let ((labels '("面" "饭" "随便")))
  (check "单选：写 2 → 选第二个"
         (equal (parse "2" labels) '(("饭") nil))
         (format nil "~s" (parse "2" labels)))
  (check "多选：写 1 3 → 两个都选"
         (equal (parse "1 3" labels t) '(("面" "随便") nil))
         (format nil "~s" (parse "1 3" labels t)))
  (check "多选：逗号也一样"
         (equal (parse "1,3" labels t) '(("面" "随便") nil))
         (format nil "~s" (parse "1,3" labels t)))
  (check "多选：重复的只留一次"
         (equal (parse "2 2" labels t) '(("饭") nil))
         (format nil "~s" (parse "2 2" labels t)))
  (check "单选：写多个人也只取第一个"
         (equal (parse "1 3" labels) '(("面") nil))
         (format nil "~s" (parse "1 3" labels)))
  (check "两边留白与逗号都吃得下"
         (equal (parse "  1 , 2  " labels t) '(("面" "饭") nil))
         (format nil "~s" (parse "  1 , 2  " labels t)))
  (check "空输入：什么都不选、也不是自定义答案"
         (equal (parse "" labels) '(nil nil))
         (format nil "~s" (parse "" labels)))
  (check "越界数字当自定义答案（9 只有三个选项）"
         (equal (parse "9" labels) '(nil "9"))
         (format nil "~s" (parse "9" labels)))
  (check "非数字当自定义答案"
         (equal (parse "饺子" labels) '(nil "饺子"))
         (format nil "~s" (parse "饺子" labels)))
  (check "混合（1 与一段话）也当自定义答案"
         (equal (parse "1 饺子" labels) '(nil "1 饺子"))
         (format nil "~s" (parse "1 饺子" labels)))
  (check "没有选项时，数字也是自定义答案"
         (equal (parse "1" '()) '(nil "1"))
         (format nil "~s" (parse "1" '()))))

;;; ---------------------------------------------------------------------------
;;; 2. 给人看的那两段文字
;;; ---------------------------------------------------------------------------

(defparameter *request*
  (list :questions
        (vector (list :id "lunch" :header "午饭" :question "午饭吃什么？"
                      :options (vector (list :label "面" :description "汤面")
                                       (list :label "饭"))
                      :multi-select nil)
                (list :id "drink" :question "喝什么？"
                      :detail "可以不选，直接写你要的"
                      :options (vector (list :label "茶") (list :label "咖啡"))
                      :multi-select t))))

(let ((card (eikonal.editor.base::question-card-text *request*))
      (prompt (eikonal.editor.base::question-prompt 1 2 (aref (getf *request* :questions) 0))))
  (check "卡片：两个问题都在" (and (search "午饭吃什么？" card) (search "喝什么？" card))
         (format nil "~s" card))
  ;; 用户 2026-11-16：卡片只写问题与细节，选项交给选择框（不在回复正文里再列一遍）。
  (check "卡片：不列选项（选项交给选择框）"
         (not (search "1. 面" card))
         (format nil "~s" card))
  (check "卡片：细节也在（迷你缓冲放不下的那段）" (search "可以不选" card)
         (format nil "~s" card))
  (check "卡片：不写多选提示（框里会写）"
         (not (search "可多选" card))
         (format nil "~s" card))
  (check "提示行：问题与编号都在" (and (search "午饭吃什么？" prompt) (search "1.面" prompt))
         (format nil "~s" prompt)))

;;; 用户 2026-11-16（对齐 dsh web）：**选一下就是用户说了一句** —— 回答写成一条用户消息，
;;; 不在助手的回复正文里重复提问。QUESTION-ANSWER-TEXT 就是那条消息的正文。
(check "回答写成用户消息：单选就是那个标签"
       (eikonal.editor.base::question-answer-text
        *request* '((:id "lunch" :selected #("面"))))
       "面")
(check "回答写成用户消息：多选用、连，自定义接在后面"
       (eikonal.editor.base::question-answer-text
        *request* '((:id "drink" :selected #("茶" "咖啡") :custom "再来块糖")))
       "茶、咖啡；再来块糖")
(check "回答写成用户消息：多问按 1) 2) 分行"
       (eikonal.editor.base::question-answer-text
        *request* '((:id "lunch" :selected #("面"))
                    (:id "drink" :selected #() :custom "白水")))
       (format nil "1) 面~%2) 白水"))

;;; 用户 2026-11-16：选择框出现时按 C-c C-c「响应很慢」—— 命令循环被读键循环占着，
;;; 打断命令排不上队。现在这两下由框自己认（QUESTION-INTERRUPT-GESTURE-P）。
(defun probe-key (key-name &optional (control t))
  (make-instance 'eikonal.clim:key-press-event
                 :sheet nil :x 0 :y 0
                 :key-name key-name
                 :modifier-state (if control eikonal.clim.internals::+control-key+ 0)))

(check "C-c C-c 认成打断"
       (eikonal.editor.base::question-interrupt-gesture-p
        (probe-key :c) (probe-key :c))
       nil)
(check "C-c 之后按别的键不算打断"
       (not (eikonal.editor.base::question-interrupt-gesture-p
             (probe-key :c) (probe-key :x)))
       nil)
(check "光敲两个 c 不算打断"
       (not (eikonal.editor.base::question-interrupt-gesture-p
             (probe-key :c nil) (probe-key :c nil)))
       nil)

(check "选项标签取出来的就是标签"
       (equal (eikonal.editor.base::option-labels (aref (getf *request* :questions) 0))
              '("面" "饭")))

;;; ---------------------------------------------------------------------------
;;; 2b. 面板上的选择框：↑/↓ / 空格 / 回车（纯逻辑，见 QUESTIONS.LISP）
;;; ---------------------------------------------------------------------------
;;;
;;; 界面那半现在不读迷你缓冲里那一行数字了 —— 选项在面板上摆成一个框，↑/↓ 挪高亮、
;;; 回车交答案。这里验的就是那个框的状态机：往下挪一行高亮跟着走、到底绕回另一头、
;;; 多选空格打勾 / 取消、单选交高亮那一项、高亮在「自己写…」上时什么都不选，
;;; 以及框里每一行写成什么（顶上第一行是问题本身、行首 ▸、多选的 [×]/[ ]、高亮那一项的
;;; 说明）；用法提示那一句现在单拎成 QUESTION-CHOICE-HINT，只画在最下面的迷你缓冲。

(defparameter *choice-question*
  (list :id "lunch" :header "午饭" :question "午饭吃什么？"
        :options (vector (list :label "面" :description "汤面")
                         (list :label "饭"))
        :multi-select nil))

(defparameter *choice-multi*
  (list :id "side" :question "配什么？"
        :options (vector (list :label "茶") (list :label "咖啡"))
        :multi-select t))

(defun make-choice (question)
  (eikonal.editor.base::%make-question-choice
   question (eikonal.editor.base::option-labels question)))

(defun choice-row-texts (choice)
  (mapcar #'first (eikonal.editor.base::question-choice-rows choice)))

(defun choice-row-highlights (choice)
  (mapcar #'third (eikonal.editor.base::question-choice-rows choice)))

(let ((choice (make-choice *choice-question*)))
  (check "框：顶上是问题（带 header）、两个选项、说明、自己写…都在"
         (equal (choice-row-texts choice)
                '("【午饭】午饭吃什么？"
                  "▸ 1. 面"
                  "     汤面"          ; 说明**跟在 1 下面**，不是整串选项之后
                  "  2. 饭"
                  "  自己写…"
                  "  请选择：↑/↓ 移动，回车确认，Esc 取消"))
         (format nil "~s" (choice-row-texts choice)))
  (check "框：只有高亮那一行带 ▸（默认第一项）"
         (equal (choice-row-highlights choice) '(nil t nil nil nil nil))
         (format nil "~s" (choice-row-highlights choice)))
  (check "单选：默认交高亮那一项（面）"
         (equal (eikonal.editor.base::question-choice-selected-labels choice) '("面")))
  (eikonal.editor.base::question-choice-move choice 1)
  (check "↓：高亮挪到第二项，交的就是饭"
         (and (equal (eikonal.editor.base::question-choice-selected-labels choice) '("饭"))
              (equal (choice-row-texts choice)
                     '("【午饭】午饭吃什么？"
                       "  1. 面"
                       "▸ 2. 饭"
                       "  自己写…"
                       "  请选择：↑/↓ 移动，回车确认，Esc 取消")))
         (format nil "~s" (choice-row-texts choice)))
  (eikonal.editor.base::question-choice-move choice 1)
  (check "↓ 到底：高亮落到「自己写…」，单选这时什么都不选"
         (and (eikonal.editor.base::question-choice-custom-selected-p choice)
              (null (eikonal.editor.base::question-choice-selected-labels choice)))
         (format nil "~s" (choice-row-texts choice)))
  (eikonal.editor.base::question-choice-move choice 1)
  (check "↓ 再一下：绕回第一项"
         (equal (choice-row-highlights choice) '(nil t nil nil nil nil))
         (format nil "~s" (choice-row-highlights choice)))
  (eikonal.editor.base::question-choice-move choice -1)
  (check "↑ 从第一项：绕到最后一行的「自己写…」"
         (eikonal.editor.base::question-choice-custom-selected-p choice)))

(let ((choice (make-choice *choice-multi*)))
  (check "多选：顶上还是问题本身（这一问没有 header）"
         (equal (first (choice-row-texts choice)) "配什么？")
         (format nil "~s" (first (choice-row-texts choice))))
  (check "用法提示（框里最后一行）：多选带空格打勾、单选不带"
         (and (search "空格打勾" (eikonal.editor.base::question-choice-hint t))
              (not (search "空格打勾" (eikonal.editor.base::question-choice-hint nil))))
         (format nil "~s" (eikonal.editor.base::question-choice-hint t)))
  (check "多选：默认一个都没勾、交空表"
         (and (equal (choice-row-texts choice)
                     '("配什么？"
                       "▸ [ ] 1. 茶"
                       "  [ ] 2. 咖啡"
                       "      自己写…"
                       "  请选择：↑/↓ 移动，回车确认，空格打勾，Esc 取消"))
              (null (eikonal.editor.base::question-choice-selected-labels choice)))
         (format nil "~s" (choice-row-texts choice)))
  (eikonal.editor.base::question-choice-toggle choice)
  (eikonal.editor.base::question-choice-move choice 1)
  (eikonal.editor.base::question-choice-toggle choice)
  (check "多选：空格打勾、↓ 再空格，两个都勾上且按选项顺序交回"
         (and (equal (choice-row-texts choice)
                     '("配什么？"
                       "  [×] 1. 茶"
                       "▸ [×] 2. 咖啡"
                       "      自己写…"
                       "  请选择：↑/↓ 移动，回车确认，空格打勾，Esc 取消"))
              (equal (eikonal.editor.base::question-choice-selected-labels choice)
                     '("茶" "咖啡")))
         (format nil "~s" (choice-row-texts choice)))
  (eikonal.editor.base::question-choice-toggle choice)
  (check "多选：再空格就是取消打勾"
         (equal (eikonal.editor.base::question-choice-selected-labels choice) '("茶"))
         (format nil "~s" (choice-row-texts choice)))
  (eikonal.editor.base::question-choice-move choice 1)   ; 落到「自己写…」
  (eikonal.editor.base::question-choice-toggle choice)
  (check "多选：「自己写…」那一行空格不动已选的勾"
         (equal (eikonal.editor.base::question-choice-selected-labels choice) '("茶"))
         (format nil "~s" (choice-row-texts choice))))

(check "没有选项的问：不摆框（有选项才摆，没选项直接走迷你缓冲）"
       (and (not (eikonal.editor.base::question-choice-needed-p
                  (list :question "自由回答？")))
            (eikonal.editor.base::question-choice-needed-p *choice-question*)))

(defparameter *choice-request*
  (list :questions (vector *choice-question*)))
(let ((pending (eikonal.editor.base::%make-pending-question *choice-request*)))
  (check "pending 建出来时没有框（画框那一侧按这个槽决定画不画）"
         (null (eikonal.editor.base::pending-question-choice pending)))
  (setf (eikonal.editor.base::pending-question-choice pending)
        (make-choice *choice-question*))
  (check "选择框状态挂得进 pending"
         (not (null (eikonal.editor.base::pending-question-choice pending)))))

;;; ---------------------------------------------------------------------------
;;; 3. 后端：有界面 / 没界面 / 界面出错
;;; ---------------------------------------------------------------------------

(defparameter *backend* (make-instance 'eikonal.chat.harness:harness.chat.backend :profile :standard))
(defparameter *session* (eikonal.chat:make-chat-session :backend *backend*))
(defparameter *agent* (list :fake-agent))

(setf (gethash *session* (eikonal.chat.harness:harness.chat.backend.agents *backend*)) *agent*)

(check "反查：agent → 会话"
       (eq (eikonal.chat.harness::session-of-agent *backend* *agent*) *session*))
(check "反查：不是它的 agent 给 NIL"
       (null (eikonal.chat.harness::session-of-agent *backend* (list :别的))))

(defun call-request (answerer request)
  "把 REQUEST 走一遍 ANSWER-USER-QUESTION-REQUEST：绑定界面函数，收集 NEXT 被调没有。"
  (let ((eikonal.chat:*user-question-answerer* answerer)
        (next-called-p nil))
    (let ((result (handler-case
                      (eikonal.chat.harness::answer-user-question-request
                       *backend* request
                       (lambda (req) (setf next-called-p t) (list :delegated req)))
                    (error (condition) condition))))
      (values result next-called-p))))

(defparameter *answer* '(:answers #((:id "lunch" :selected #("面")))))

(multiple-value-bind (result next-called-p)
    (call-request (lambda (request session &key abort-p)
                    (declare (ignore request session abort-p))
                    *answer*)
                  (list :questions #() :agent *agent*))
  (check "有界面：答案原样交回" (eq result *answer*) (format nil "~s" result))
  (check "有界面：不调 NEXT" (null next-called-p)))

(let ((request (list :questions #() :agent *agent*)))
  (multiple-value-bind (result next-called-p)
      (call-request nil request)
    (check "没界面：把请求交回 NEXT（fail closed，不干等）"
           (and next-called-p (eq (getf result :delegated) request))
           (format nil "next=~s result=~s" next-called-p result))))

(multiple-value-bind (result next-called-p)
    (call-request (lambda (request session &key abort-p)
                    (declare (ignore request session abort-p))
                    (error (make-condition
                            'eikonal.harness.interaction.user-questions:user-question-error
                            :code "ASK_ABORTED" :message "用户取消了")))
                  (list :questions #() :agent *agent*))
  (check "界面自己的拒绝原样过（ASK_ABORTED 没被改掉）"
         (and (typep result 'eikonal.harness.interaction.user-questions:user-question-error)
              (string= (eikonal.harness.interaction.user-questions:user-question-error-code result)
                       "ASK_ABORTED"))
         (format nil "~s" (and (typep result 'eikonal.harness.interaction.user-questions:user-question-error)
                               (eikonal.harness.interaction.user-questions:user-question-error-code result))))
  (check "界面自己的拒绝也不调 NEXT" (null next-called-p)))

(multiple-value-bind (result next-called-p)
    (call-request (lambda (request session &key abort-p)
                    (declare (ignore request session abort-p))
                    (error "界面炸了"))
                  (list :questions #() :agent *agent*))
  (check "界面别的错误包成 EIKONAL_UI_ERROR"
         (and (typep result 'eikonal.harness.interaction.user-questions:user-question-error)
              (string= (eikonal.harness.interaction.user-questions:user-question-error-code result)
                       "EIKONAL_UI_ERROR"))
         (format nil "~s" (and (typep result 'eikonal.harness.interaction.user-questions:user-question-error)
                               (eikonal.harness.interaction.user-questions:user-question-error-code result))))
  (check "包过之后也不调 NEXT" (null next-called-p)))

;;; 中止谓词：请求里带一个已经中止的 signal 时，界面拿到的 ABORT-P 应当为真。
(let* ((signal (eikonal.harness.util.timeout:make-abort-signal))
       (seen nil))
  (eikonal.harness.util.timeout:abort-signal-abort signal "测试中止")
  (call-request (lambda (request session &key abort-p)
                  (declare (ignore request session))
                  (setf seen (and abort-p (funcall abort-p)))
                  *answer*)
                (list :questions #() :agent *agent* :signal signal))
  (check "中止谓词：signal 已中止时 ABORT-P 为真" (and seen t) (format nil "~s" seen)))

(let ((seen :没调过))
  (call-request (lambda (request session &key abort-p)
                  (declare (ignore request session))
                  (setf seen (and abort-p (funcall abort-p)))
                  *answer*)
                (list :questions #() :agent *agent* :signal (eikonal.harness.util.timeout:make-abort-signal)))
  (check "中止谓词：signal 没中止时为 NIL" (null seen) (format nil "~s" seen)))

;;; ---------------------------------------------------------------------------
;;; 等人记号：问人那一层立起来 / 放下去的那面旗（停滞看门狗读它，见 WATCHDOG.LISP）
;;; ---------------------------------------------------------------------------

(let ((session (eikonal.chat:make-chat-session)))
  (check "等人记号默认没立起来"
         (null (eikonal.chat:chat-session-awaiting-user-p session)))
  (check "立起来再放下去会往返"
         (and (eikonal.chat:chat-session-note-awaiting-user session t)
              (eikonal.chat:chat-session-awaiting-user-p session)
              (null (eikonal.chat:chat-session-note-awaiting-user session nil))
              (null (eikonal.chat:chat-session-awaiting-user-p session))))
  (check "没会话时既不报错也答 NIL"
         (null (eikonal.chat:chat-session-note-awaiting-user nil t))))

;; 2026-11-16：问题卡片要写回**提问的会话**，pending 必须记住它。
(let* ((session (eikonal.chat:make-chat-session))
       (pending (eikonal.editor.base::%make-pending-question *choice-request* session)))
  (check "pending 记住提问的会话"
         (eq (eikonal.editor.base::pending-question-session pending) session)))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%"
        (- *checks* *failures*) *failures*)
(finish-output)
;; 有失败就非零退出：CHECK-ALL 只看退出码。
(uiop:quit (if (zerop *failures*) 0 1))
