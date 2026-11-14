;;; 审批桥：approval/request → 问答面板 → 允许一次 / 拒绝。
;;;
;;; 不建窗口、不连模型：只验「请求怎么写给人看」与「回答怎么折回 approval 词表」。
;;; 这条断了的表现很隐蔽 —— agent 的 :ask 类调用会静默变成「没有人可问」的拒绝
;;; （lisp-compile / lisp-eval / lisp-load-system 与 revert-buffer 全用不了），
;;; 而模型只看到一个笼统错误。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(defun answered (selected)
  "界面的一份回答：一条 approval 问题，选中 SELECTED。"
  (list :answers (vector (list :id "approval"
                               :selected (coerce selected 'vector)))))

(defparameter *request*
  (list :tool-name "lisp-eval" :reason "会在宿主 image 里执行代码"))

;;; ---------------------------------------------------------------------------
;;; 1. 请求形状（面板按 :header / :question / :detail / :options 画）
;;; ---------------------------------------------------------------------------

(let* ((question (eikonal.chat.harness::approval-question *request*))
       (questions (getf question :questions))
       (first (and questions (aref questions 0))))
  (check "只有一个问题" (= 1 (length questions)))
  (check "问题 id 固定" (string= "approval" (getf first :id)))
  (check "标题与题干"
         (and (string= "审批" (getf first :header))
              (search "lisp-eval" (getf first :question))))
  (check "原因进 :detail（面板读这个字段）"
         (string= "会在宿主 image 里执行代码" (getf first :detail)))
  (check "live 工具三个选项：允许一次 / 本会话内允许 / 拒绝"
         (equal '("允许一次" "本会话内允许" "拒绝")
                (loop for option across (getf first :options)
                      collect (getf option :label))))
  (check "单选（不写 :multi-select）" (null (getf first :multi-select))))

(let* ((question (eikonal.chat.harness::approval-question
                  (list :tool-name "editor-call-command")))
       (options (getf (aref (getf question :questions) 0) :options)))
  (check "非 live 工具仍只有两个选项"
         (equal '("允许一次" "拒绝")
                (loop for option across options
                      collect (getf option :label)))))

(let ((question (eikonal.chat.harness::approval-question (list :tool-name "x"))))
  (check "没有 reason 时不留空的 :detail"
         (null (getf (aref (getf question :questions) 0) :detail))))

;;; ---------------------------------------------------------------------------
;;; 2. 回答 → approval 的封闭词表
;;; ---------------------------------------------------------------------------

(check "选允许一次 → :allowed-once"
       (eq :allowed-once
           (eikonal.chat.harness::approval-answer-outcome (answered '("允许一次")))))
(check "选拒绝 → :rejected"
       (eq :rejected
           (eikonal.chat.harness::approval-answer-outcome (answered '("拒绝")))))
(check "界面取消（NIL）→ :cancelled"
       (eq :cancelled (eikonal.chat.harness::approval-answer-outcome nil)))
(check "空答案 → :rejected"
       (eq :rejected (eikonal.chat.harness::approval-answer-outcome (list :answers #()))))

;;; ---------------------------------------------------------------------------
;;; 2b. 会话授权：grant 只落在被批准的 agent 上，gate 据此放行（LV1 V0）
;;; ---------------------------------------------------------------------------

(let ((agent (list :agent)))
  (check "初始没有 grant"
         (not (eikonal.chat.harness::live-write-granted-p agent)))
  (eikonal.chat.harness::grant-live-write agent)
  (check "grant 后命中"
         (not (null (eikonal.chat.harness::live-write-granted-p agent))))
  (check "grant 不外溢到另一个 agent"
         (not (eikonal.chat.harness::live-write-granted-p (list :other))))
  (check "没有 grant 时日志记 :ask"
         (eq :ask
             (eikonal.chat.harness::live-write-approval-kind
              (list :agent (list :other)))))
  (check "没有 grant 时 gate 返回 :ask"
         (eq :ask
             (getf (eikonal.chat.harness::%editor-command-gate
                    (list :name "lisp-compile" :agent (list :other))
                    (lambda () :next))
                   :kind)))
  (check "有 grant 时日志记 :session"
         (eq :session
             (eikonal.chat.harness::live-write-approval-kind (list :agent agent))))
  (check "有 grant 时 gate 放行"
         (eq :allow
             (getf (eikonal.chat.harness::%editor-command-gate
                    (list :name "lisp-eval" :agent agent)
                    (lambda () :next))
                   :kind)))
  (eikonal.chat.harness::revoke-live-write agent)
  (let ((other (list :other)))
    (eikonal.chat.harness::grant-live-write other)
    (check "revoke-all 清掉所有会话的 grant"
           (progn (eikonal.chat.harness::revoke-all-live-writes)
                  (and (not (eikonal.chat.harness::live-write-granted-p agent))
                       (not (eikonal.chat.harness::live-write-granted-p other))))))
  (check "撤销后不命中、gate 回到 :ask"
         (and (not (eikonal.chat.harness::live-write-granted-p agent))
              (eq :ask
                  (getf (eikonal.chat.harness::%editor-command-gate
                         (list :name "lisp-eval" :agent agent)
                         (lambda () :next))
                        :kind)))))

(let ((agent (list :agent)))
  (let ((eikonal.chat:*user-question-answerer*
          (lambda (request session &key abort-p)
            (declare (ignore request session abort-p))
            (answered '("本会话内允许")))))
    (check "选本会话内允许 → :allowed-once"
           (eq :allowed-once
               (eikonal.chat.harness::answer-approval-request
                nil (list :tool-name "lisp-eval" :agent agent)
                (lambda (request) (declare (ignore request)) :next)))))
  (check "选本会话内允许后记了 grant"
         (not (null (eikonal.chat.harness::live-write-granted-p agent))))
  (eikonal.chat.harness::revoke-live-write agent))

;;; ---------------------------------------------------------------------------
;;; 3. 有界面：真的去问，并把回答折回
;;; ---------------------------------------------------------------------------

(let ((eikonal.chat:*user-question-answerer*
        (lambda (request session &key abort-p)
          (declare (ignore request session abort-p))
          (answered '("允许一次")))))
  (check "有界面时返回 :allowed-once"
         (eq :allowed-once
             (eikonal.chat.harness::answer-approval-request
              nil *request* (lambda (request) (declare (ignore request)) :next)))))

;;; ---------------------------------------------------------------------------
;;; 4. 没有界面：交回 NEXT（fail closed），不干等
;;; ---------------------------------------------------------------------------

(let ((eikonal.chat:*user-question-answerer* nil))
  (check "没有界面时交回 NEXT"
         (eq :unavailable
             (eikonal.chat.harness::answer-approval-request
              nil *request* (lambda (request) (declare (ignore request)) :unavailable)))))

;;; ---------------------------------------------------------------------------
;;; 5. 界面抛错：也交回 NEXT，不让错误打断工具调用链
;;; ---------------------------------------------------------------------------

(let ((eikonal.chat:*user-question-answerer*
        (lambda (request session &key abort-p)
          (declare (ignore request session abort-p))
          (error "ui exploded"))))
  (check "界面出错时交回 NEXT"
         (eq :unavailable
             (eikonal.chat.harness::answer-approval-request
              nil *request* (lambda (request) (declare (ignore request)) :unavailable)))))

;;; ---------------------------------------------------------------------------
;;; 6. 真树上的接法：挂上去的 listener 要能被按 scope 派发的 waterfall 听见
;;; ---------------------------------------------------------------------------
;;;
;;; 这一条防的是「函数对了、接线错了」：approval 服务是按 agent 的 scope 派发的
;;; （`(scope-target ctx agent agent)`），root 上挂的 listener 得被准入才行。只测函数
;;; 测不出这个。

(defparameter *tree-root* (merge-pathnames "approval-bridge/" (uiop:temporary-directory)))

(ignore-errors (uiop:delete-directory-tree *tree-root* :validate t))
(ensure-directories-exist *tree-root*)

(let ((old-home (uiop:getenv "DSH_HOME")))
  (setf (uiop:getenv "DSH_HOME")
        (namestring (merge-pathnames "dsh-home/" *tree-root*)))
  (unwind-protect
       (let ((config (eikonal.harness.boot.standard-driver:resolve-config
                      (list :workspace
                            (string-right-trim "/" (namestring *tree-root*))))))
         (multiple-value-bind (ctx path)
             (eikonal.harness.boot.standard-driver:boot-tree config)
           (unwind-protect
                (let ((asked nil))
                  (let ((eikonal.chat:*user-question-answerer*
                          (lambda (request session &key abort-p)
                            (declare (ignore session abort-p))
                            (setf asked (getf (aref (getf request :questions) 0)
                                              :question))
                            (list :answers
                                  (vector (list :id "approval"
                                                :selected (vector "允许一次")))))))
                    (let ((dispose (eikonal.chat.harness::register-approval-answerer
                                    nil ctx)))
                      (check "真树上挂得上 answerer" (not (null dispose)))
                      (let* ((event (find-symbol
                                     "APPROVAL/REQUEST"
                                     "EIKONAL.HARNESS.INTERACTION.USER-APPROVAL"))
                             (target (eikonal.harness.core.scope:scope-target ctx nil nil))
                             (outcome
                               (and event
                                    (cordis:context-waterfall
                                     target event
                                     (list :tool-name "lisp-eval" :reason "测试"
                                           :agent nil :signal nil)
                                     (lambda (request next)
                                       (declare (ignore request next))
                                       :unavailable)))))
                        (check "注册的 listener 接得住按 scope 派发的请求"
                               (eq :allowed-once outcome)
                               (format nil "~a" outcome))
                        (check "界面收到的问题带工具名"
                               (and asked (search "lisp-eval" asked))
                               asked))
                      (when dispose (funcall dispose)))))
             (eikonal.harness.boot.standard-driver:dispose-tree ctx path))))
    (setf (uiop:getenv "DSH_HOME") (or old-home ""))
    (ignore-errors (uiop:delete-directory-tree *tree-root* :validate t))))

(unless (report-audit :label "审批桥")
  (uiop:quit 1))
(format t "~&@@@ APPROVAL-BRIDGE-OK~%")
(finish-output)
(uiop:quit 0)
