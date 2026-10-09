;;; 审计 20：会话落盘（code/chat/store.lisp）—— 状态目录、可读数据的 round-trip、原子写、
;;; 空登记表不覆盖、`:running` 恢复成「被打断」、读取幂等。
;;;
;;; 为什么要有它：落盘是**下次启动的唯一起点**。写坏了（截断、丢消息、半截文件）用户昨天
;;; 的对话就没了，而且恢复路径上的错往往被容错吞掉、只在「消息怎么少了几条」时才看出来。
;;; 所以这一份专盯几件最容易悄悄坏掉的事：
;;;
;;;   1. 消息（换行 / 引号 / 中文 / 制表符 / 反斜杠）、锚点、用量 round-trip 一字不差，
;;;      宿主绑了 `*PRINT-LENGTH*` / `*PRINT-LEVEL*` 也不许截断；
;;;   2. **没有任何已登记会话时绝不写**（不能用一个空文件把用户已有的 chats.lisp 覆盖掉），
;;;      没登记的会话也不许混进文件；
;;;   3. 以 `:running` 落盘的会话，恢复时回 `:idle` 并补一条「被打断」说明；
;;;   4. `CHAT-STORE-LOAD` 幂等：同一进程第二次调用不再重建会话。
;;;
;;; **全程把 EIKONAL_STATE_DIR 指到临时目录**，绝不碰用户真实的 `~/.eikonal.d/`
;;; （本机那是个坚果云同步目录，写进去会被同步到云端）。
;;;
;;;   sbcl --non-interactive --load check-chat-store.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

;; 状态指到临时目录：这一份会真的建会话、真的落盘。
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-chat-store-audit/")

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defparameter *state-dir* "/tmp/eikonal-chat-store-audit/")

(defun reset-store ()
  "把落盘相关的全局状态清干净：每个场景都从「空登记表 + 从没读过」开始。"
  (setf eikonal.chat::*chat-sessions* '()
        eikonal.chat::*chat-store-loaded-p* nil
        eikonal.chat::*chat-store-dirty-p* nil
        eikonal.chat::*chat-store-last-save* nil))

(defun clear-state-dir ()
  "清空临时状态目录，让每个场景的文件计数从零开始。"
  (ignore-errors (uiop:delete-directory-tree
                  (uiop:ensure-directory-pathname *state-dir*) :validate t))
  (ensure-directories-exist (uiop:ensure-directory-pathname *state-dir*)))

(defun read-store-file ()
  "把落盘文件读成一个 plist —— 和读取端一个规矩（`*read-eval*` 绑 NIL）。"
  (let ((*read-eval* nil))
    (with-open-file (in (eikonal.chat:chat-store-pathname) :external-format :utf-8)
      (read in nil nil))))

(defun file-string (path)
  "把整个文件读成一个字符串（用来搜「某段话在不在里面」）。"
  (with-open-file (in path :external-format :utf-8)
    (let ((text (make-string (file-length in))))
      (subseq text 0 (read-sequence text in)))))

;;; ---------------------------------------------------------------------------
;;; 1. 状态目录与文件名
;;; ---------------------------------------------------------------------------

(clear-state-dir)

(check "状态目录用 EIKONAL_STATE_DIR（带尾斜杠的目录 pathname）"
       (string= (namestring (eikonal.chat:chat-state-directory)) *state-dir*)
       (namestring (eikonal.chat:chat-state-directory)))

(check "落盘文件是该目录下的 chats.lisp"
       (string= (namestring (eikonal.chat:chat-store-pathname))
                "/tmp/eikonal-chat-store-audit/chats.lisp")
       (namestring (eikonal.chat:chat-store-pathname)))

;; 环境变量为空（不是没设）时回到 ~/.eikonal.d/。只算路径，不写那个目录。
(let ((saved (uiop:getenv "EIKONAL_STATE_DIR")))
  (unwind-protect
       (progn
         (setf (uiop:getenv "EIKONAL_STATE_DIR") "")
         (check "环境变量为空时回到 ~/.eikonal.d/（用户要求默认落在那儿）"
                (let ((path (namestring (eikonal.chat:chat-state-directory))))
                  (and (search ".eikonal.d" path)
                       (search (namestring (user-homedir-pathname)) path)))))
    (setf (uiop:getenv "EIKONAL_STATE_DIR") saved)))

;;; ---------------------------------------------------------------------------
;;; 2. round-trip：消息 / 锚点 / 用量一字不差，后端按名字接回来
;;; ---------------------------------------------------------------------------

(defparameter *anchor* #p"/tmp/eikonal-chat-store-audit/proj/")
(defparameter *weird-text* (format nil "第一行~%第二行 \"引号\" 与中文 ✅ ~a制表符~a反斜杠 ~a 与 (括号)"
                                   (string #\Tab) #\\ #\\))

(reset-store)
(clear-state-dir)
(let ((session (eikonal.chat:make-chat-session
                :anchor *anchor* :backend (eikonal.chat:find-chat-backend "echo"))))
  (eikonal.chat:register-chat-session session)
  (eikonal.chat:chat-append-message session :user *weird-text*)
  (eikonal.chat:chat-append-message session :assistant "想了一想" :kind :reasoning)
  (eikonal.chat:chat-append-message session :assistant "出错了" :kind :error :error-p t)
  (setf (eikonal.chat:chat-session-turn-duration session) 12.5
        (eikonal.chat:chat-session-turn-usage session)
        (list :uncached-input-tokens 1200 :output-tokens 340 :total-tokens 1540))
  (eikonal.chat:chat-store-save))

(check "写完文件真的在" (not (null (probe-file (eikonal.chat:chat-store-pathname)))))
(check "写成的是 Lisp 可读数据：版本 1、一条会话"
       (let ((data (read-store-file)))
         (and (eql (getf data :version) 1)
              (= (length (getf data :sessions)) 1)))
       (let ((data (read-store-file))) (format nil "~s" data)))
(check "原始记录里状态就是 :idle"
       (eq (getf (first (getf (read-store-file) :sessions)) :state) :idle))

(reset-store)
(check "读取恢复了一条会话" (eql (eikonal.chat:chat-store-load) 1))

(let ((restored (eikonal.chat:find-chat-session *anchor*)))
  (check "锚点 round-trip 一字不差"
         (string= (namestring (eikonal.chat:chat-session-anchor restored)) (namestring *anchor*))
         (namestring (eikonal.chat:chat-session-anchor restored)))
  (check "消息文本 round-trip 一字不差（换行/引号/中文/制表符/反斜杠）"
         (string= (eikonal.chat:chat-message-text (first (eikonal.chat:chat-session-messages restored)))
                  *weird-text*))
  (check "role / kind / error-p round-trip"
         (equal (mapcar (lambda (message)
                          (list (eikonal.chat:chat-message-role message)
                                (eikonal.chat:chat-message-kind message)
                                (eikonal.chat:chat-message-error-p message)))
                        (eikonal.chat:chat-session-messages restored))
                '((:user :text nil) (:assistant :reasoning nil) (:assistant :error t))))
  (check "上一回合的秒数与用量 round-trip"
         (and (= (eikonal.chat:chat-session-turn-duration restored) 12.5)
              (equal (eikonal.chat:chat-session-turn-usage restored)
                     '(:uncached-input-tokens 1200 :output-tokens 340 :total-tokens 1540))))
  (check "后端按记录里的名字接回来"
         (eq (eikonal.chat:chat-session-backend restored)
             (eikonal.chat:find-chat-backend "echo"))))

;; 落盘那一刻宿主若绑了截断设置，prin1 会把列表写成 `...`（读回来是个合法符号），
;; 表现是静默丢消息。写入端必须把它们绑掉。
(reset-store)
(clear-state-dir)
(let ((session (eikonal.chat:make-chat-session
                :anchor #p"/tmp/eikonal-chat-store-audit/truncate/")))
  (eikonal.chat:register-chat-session session)
  (dotimes (index 5)
    (eikonal.chat:chat-append-message session :assistant (format nil "第 ~d 条" index)))
  (let ((*print-length* 3) (*print-level* 3))
    (eikonal.chat:chat-store-save)))
(reset-store)
(eikonal.chat:chat-store-load)
(check "宿主绑了 *PRINT-LENGTH* / *PRINT-LEVEL*，落盘也不截断（五条消息一条不少）"
       (= (length (eikonal.chat:chat-session-messages
                   (eikonal.chat:find-chat-session #p"/tmp/eikonal-chat-store-audit/truncate/")))
          5)
       (format nil "~a 条" (length (eikonal.chat:chat-session-messages
                                    (eikonal.chat:find-chat-session #p"/tmp/eikonal-chat-store-audit/truncate/")))))

;;; ---------------------------------------------------------------------------
;;; 3. 没登记的会话不写；没有已登记会话就不覆盖已有文件
;;; ---------------------------------------------------------------------------

(reset-store)
(clear-state-dir)
(let ((registered (eikonal.chat:make-chat-session
                   :anchor #p"/tmp/eikonal-chat-store-audit/registered/"))
      (orphan (eikonal.chat:make-chat-session
               :anchor #p"/tmp/eikonal-chat-store-audit/orphan/")))
  (eikonal.chat:chat-append-message registered :user "登记过的话")
  (eikonal.chat:register-chat-session registered)
  (eikonal.chat:chat-append-message orphan :user "没登记的话")
  (eikonal.chat:chat-store-save)
  (check "没登记的会话不进文件（文件里搜不到它的话）"
         (not (search "没登记的话" (file-string (eikonal.chat:chat-store-pathname))))))

(reset-store)
(eikonal.chat:chat-store-load)
(check "读回来也没有那条没登记的会话"
       (null (eikonal.chat:find-chat-session #p"/tmp/eikonal-chat-store-audit/orphan/")))

(reset-store)
(clear-state-dir)
(with-open-file (out (eikonal.chat:chat-store-pathname) :direction :output
                                                      :if-exists :supersede
                                                      :if-does-not-exist :create)
  (write-string "(:sentinel \"用户已有的内容\")" out))
(eikonal.chat:chat-store-save)
(check "没有任何已登记会话时什么都不做，不覆盖用户已有的 chats.lisp"
       (search ":sentinel" (file-string (eikonal.chat:chat-store-pathname))))
(check "没有已登记会话时 CHAT-STORE-SAVE 返回 NIL"
       (null (eikonal.chat:chat-store-save)))

;;; ---------------------------------------------------------------------------
;;; 4. 以 :running 落盘的会话：恢复成 :idle，并补一条「被打断」说明
;;; ---------------------------------------------------------------------------

(reset-store)
(clear-state-dir)
(let ((session (eikonal.chat:make-chat-session
                :anchor #p"/tmp/eikonal-chat-store-audit/interrupted/")))
  (eikonal.chat:chat-append-message session :user "问一句")
  (setf (eikonal.chat:chat-session-state session) :running
        (eikonal.chat:chat-session-turn-usage session) '(:total-tokens 42))
  (eikonal.chat:register-chat-session session)
  (eikonal.chat:chat-store-save))

(check "正在跑的回合以 :running 落盘（下次才知道被打断了）"
       (eq (getf (first (getf (read-store-file) :sessions)) :state) :running))

(reset-store)
(eikonal.chat:chat-store-load)
(let* ((restored (eikonal.chat:find-chat-session #p"/tmp/eikonal-chat-store-audit/interrupted/"))
       (last (car (last (eikonal.chat:chat-session-messages restored)))))
  (check "恢复时状态回 :idle" (eq (eikonal.chat:chat-session-state restored) :idle))
  (check "多出一条「被打断」的说明：role/kind/error-p 都对"
         (and (eq (eikonal.chat:chat-message-role last) :assistant)
              (eq (eikonal.chat:chat-message-kind last) :error)
              (eikonal.chat:chat-message-error-p last)))
  (check "说明文本说清「被打断、没跑完」"
         (let ((text (eikonal.chat:chat-message-text last)))
           (and (search "打断" text) (search "没有跑完" text)))
         (eikonal.chat:chat-message-text last))
  (check "被中断那回合的用量也恢复了（面板底下那行还能显示数字）"
         (equal (eikonal.chat:chat-session-turn-usage restored) '(:total-tokens 42))))

;;; ---------------------------------------------------------------------------
;;; 5. 幂等；文件不在时当没有
;;; ---------------------------------------------------------------------------

(let ((before (eikonal.chat:find-chat-session #p"/tmp/eikonal-chat-store-audit/interrupted/")))
  (eikonal.chat:chat-append-message before :user "读回之后又聊的一句")
  (let ((second (eikonal.chat:chat-store-load)))
    (let ((after (eikonal.chat:find-chat-session #p"/tmp/eikonal-chat-store-audit/interrupted/")))
      (check "CHAT-STORE-LOAD 幂等：第二次不再真读（返回 NIL）" (null second))
      (check "幂等：对象还是同一个，读回之后新加的消息也还在"
             (and (eq before after)
                  (find "读回之后又聊的一句" (eikonal.chat:chat-session-messages after)
                        :key #'eikonal.chat:chat-message-text :test #'string=))))))

(reset-store)
(clear-state-dir)
(check "文件不在时 CHAT-STORE-LOAD 当作没有（返回 NIL，不报错）"
       (null (eikonal.chat:chat-store-load)))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
