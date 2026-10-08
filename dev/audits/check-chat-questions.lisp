;;; 审计 15：模型向人提问（dsh 的 ask_user_question）那一圈。
;;;
;;; 这一圈分两半，都是**不开窗**能验的：
;;;
;;;   * 界面那半（GUI 的 QUESTIONS.LISP）：把人在迷你缓冲里敲的一行解析成选项 —— 单选、
;;;     多选、写自己的答案、空输入、越界数字，以及问题卡片/提示那两段文字都在；
;;;   * 后端那半（DSH.LISP 的 ANSWER-USER-QUESTION-REQUEST）：有界面就把答案交出去，
;;;     **没有界面就把请求交回 NEXT**（由 dsh 的 waterfall 报 NO_PROVIDER —— 这是这一圈
;;;     最重要的一条：没人接时**不能干等**，第一次真跑 standard 档就是在那儿卡死的），
;;;     界面自己的拒绝原样过，界面别的错误包成 EIKONAL_UI_ERROR。
;;;
;;; 它要加载 eikonal.chat.dsh（整棵 dsh），所以慢；真窗口那一圈在
;;; DEV/REPL/CHECK-LIVE-CHAT-DSH-QUESTION.LISP。
;;;
;;;   sbcl --non-interactive --load check-chat-questions.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t)
  (ql:quickload "eikonal.chat.dsh" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (label ok &optional detail)
  (incf *checks*)
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok label detail)
  (unless ok (incf *failures*)))

;;; ---------------------------------------------------------------------------
;;; 1. 一行输入 → 选项
;;; ---------------------------------------------------------------------------

(defun parse (line labels &optional multi)
  (multiple-value-list (eikonal.clim.base::parse-question-answer line labels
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

(let ((card (eikonal.clim.base::question-card-text *request*))
      (prompt (eikonal.clim.base::question-prompt 1 2 (aref (getf *request* :questions) 0))))
  (check "卡片：两个问题都在" (and (search "午饭吃什么？" card) (search "喝什么？" card))
         (format nil "~s" card))
  (check "卡片：选项带编号" (and (search "1. 面" card) (search "2. 饭" card))
         (format nil "~s" card))
  (check "卡片：细节也在（迷你缓冲放不下的那段）" (search "可以不选" card)
         (format nil "~s" card))
  (check "卡片：多选有提示" (search "可多选" card) (format nil "~s" card))
  (check "提示行：问题与编号都在" (and (search "午饭吃什么？" prompt) (search "1.面" prompt))
         (format nil "~s" prompt)))

(check "选项标签取出来的就是标签"
       (equal (eikonal.clim.base::option-labels (aref (getf *request* :questions) 0))
              '("面" "饭")))

;;; ---------------------------------------------------------------------------
;;; 3. 后端：有界面 / 没界面 / 界面出错
;;; ---------------------------------------------------------------------------

(defparameter *backend* (make-instance 'eikonal.chat.dsh:dsh-chat-backend :profile :standard))
(defparameter *session* (eikonal.chat:make-chat-session :backend *backend*))
(defparameter *agent* (list :fake-agent))

(setf (gethash *session* (eikonal.chat.dsh:dsh-chat-backend-agents *backend*)) *agent*)

(check "反查：agent → 会话"
       (eq (eikonal.chat.dsh::session-of-agent *backend* *agent*) *session*))
(check "反查：不是它的 agent 给 NIL"
       (null (eikonal.chat.dsh::session-of-agent *backend* (list :别的))))

(defun call-request (answerer request)
  "把 REQUEST 走一遍 ANSWER-USER-QUESTION-REQUEST：绑定界面函数，收集 NEXT 被调没有。"
  (let ((eikonal.chat:*user-question-answerer* answerer)
        (next-called-p nil))
    (let ((result (handler-case
                      (eikonal.chat.dsh::answer-user-question-request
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
                            'dsh.interaction.user-questions:user-question-error
                            :code "ASK_ABORTED" :message "用户取消了")))
                  (list :questions #() :agent *agent*))
  (check "界面自己的拒绝原样过（ASK_ABORTED 没被改掉）"
         (and (typep result 'dsh.interaction.user-questions:user-question-error)
              (string= (dsh.interaction.user-questions:user-question-error-code result)
                       "ASK_ABORTED"))
         (format nil "~s" (and (typep result 'dsh.interaction.user-questions:user-question-error)
                               (dsh.interaction.user-questions:user-question-error-code result))))
  (check "界面自己的拒绝也不调 NEXT" (null next-called-p)))

(multiple-value-bind (result next-called-p)
    (call-request (lambda (request session &key abort-p)
                    (declare (ignore request session abort-p))
                    (error "界面炸了"))
                  (list :questions #() :agent *agent*))
  (check "界面别的错误包成 EIKONAL_UI_ERROR"
         (and (typep result 'dsh.interaction.user-questions:user-question-error)
              (string= (dsh.interaction.user-questions:user-question-error-code result)
                       "EIKONAL_UI_ERROR"))
         (format nil "~s" (and (typep result 'dsh.interaction.user-questions:user-question-error)
                               (dsh.interaction.user-questions:user-question-error-code result))))
  (check "包过之后也不调 NEXT" (null next-called-p)))

;;; 中止谓词：请求里带一个已经中止的 signal 时，界面拿到的 ABORT-P 应当为真。
(let* ((signal (dsh.util.timeout:make-abort-signal))
       (seen nil))
  (dsh.util.timeout:abort-signal-abort signal "测试中止")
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
                (list :questions #() :agent *agent* :signal (dsh.util.timeout:make-abort-signal)))
  (check "中止谓词：signal 没中止时为 NIL" (null seen) (format nil "~s" seen)))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%"
        (- *checks* *failures*) *failures*)
(finish-output)
