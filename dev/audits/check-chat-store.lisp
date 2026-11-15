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
;;;   4. `CHAT-STORE-LOAD` 幂等：同一进程第二次调用不再重建会话；
;;;   5. **每条消息的发送时间**（`:TIMESTAMP`）round-trip 一字不差，旧记录缺键读回 NIL
;;;      —— 面板 2026-10-15 起拿它给你那条靠右的消息写一行 `HH:MM`（见 GUI 那边）。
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

(load (merge-pathnames "audit-support.lisp" *load-truename*))
(defparameter *state-dir* "/tmp/eikonal-chat-store-audit/")

(defun reset-store ()
  "把落盘相关的全局状态清干净：每个场景都从「空登记表 + 从没读过」开始。"
  (setf eikonal.chat::*chat-sessions* '()
        eikonal.chat::*chat-store-loaded-p* nil
        eikonal.chat::*chat-store-dirty-p* nil
        eikonal.chat::*chat-store-last-save* nil
        eikonal.chat::*chat-store-write-legacy-p* t)
  (clrhash eikonal.chat::*chat-store-dirty-sessions*))

(defun clear-state-dir ()
  "清空临时状态目录，让每个场景的文件计数从零开始。"
  (ignore-errors (uiop:delete-directory-tree
                  (uiop:ensure-directory-pathname *state-dir*) :validate t))
  (ensure-directories-exist (uiop:ensure-directory-pathname *state-dir*)))

(defun read-form-at (path)
  "把 PATH 读成一个 form —— 和读取端一个规矩（`*read-eval*` 绑 NIL）。"
  (let ((*read-eval* nil))
    (with-open-file (in path :external-format :utf-8)
      (read in nil nil))))

(defun read-store-file ()
  "把旧版单文件读成一个 plist。"
  (read-form-at (eikonal.chat:chat-store-pathname)))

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
;; 造消息时记下各自的发送时间，读回来逐条比对（见下面那条 round-trip 断言）：消息是
;; CHAT-APPEND-MESSAGE 造的，时间戳缺省「现在」，五条可能落在同一秒，所以只能整体比。
(defparameter *sent-stamps* nil)
(let ((session (eikonal.chat:make-chat-session
                :anchor *anchor* :backend (eikonal.chat:find-chat-backend "echo"))))
  (eikonal.chat:register-chat-session session)
  (eikonal.chat:chat-append-message session :user *weird-text*)
  (eikonal.chat:chat-append-message session :assistant "想了一想" :kind :reasoning)
  (let ((tool (eikonal.chat:chat-append-message session :assistant "工具跑完了"
                                                :kind :tool-result)))
    (setf (eikonal.chat:chat-message-duration tool) 2.5))
  (eikonal.chat:chat-append-message session :assistant "出错了" :kind :error :error-p t)
  (setf *sent-stamps* (mapcar #'eikonal.chat:chat-message-timestamp
                              (eikonal.chat:chat-session-messages session))
        (eikonal.chat:chat-session-turn-duration session) 12.5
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
                '((:user :text nil) (:assistant :reasoning nil)
                  (:assistant :tool-result nil) (:assistant :error t))))
  (check "每条消息自己的耗时 round-trip（工具那条 2.5 秒；没有的不写、读回 NIL）"
         (let ((messages (eikonal.chat:chat-session-messages restored)))
           (and (eql 2.5 (eikonal.chat:chat-message-duration (third messages)))
                (null (eikonal.chat:chat-message-duration (first messages)))
                (null (eikonal.chat:chat-message-duration (fourth messages)))))
         (format nil "~s"
                 (mapcar #'eikonal.chat:chat-message-duration
                         (eikonal.chat:chat-session-messages restored))))
  (check "每条消息的发送时间 round-trip 一字不差（五条都有、顺序不变）"
         (equal (mapcar #'eikonal.chat:chat-message-timestamp
                        (eikonal.chat:chat-session-messages restored))
                *sent-stamps*)
         (format nil "发送 ~s / 读回 ~s" *sent-stamps*
                 (mapcar #'eikonal.chat:chat-message-timestamp
                         (eikonal.chat:chat-session-messages restored))))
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
;;; 2b. 落盘时每条正文截到 16 KB，带明确标记；内存里的会话一个字不截
;;; ---------------------------------------------------------------------------
;;;
;;; 目的只是别让 chats.lisp 随对话无界增长（实测那条 288 条的会话正文 480728 字符，工具
;;; 结果一家占 346676），**不是**为了加速 —— 写入本来就快。所以这里钉住：盘上截、内存
;;; 不截，标记写清原文字数，截点在字符边界上（不切坏 UTF-8）。

(defparameter *limit* eikonal.chat:+chat-store-message-text-limit+)

(check "落盘上限是 16384 字符（16K）" (= *limit* 16384) (format nil "~a" *limit*))

;; 用汉字造**远超**上限的正文：正好验「按字符算、截在字符边界、标记里的字数是字符数」。
;; 造得比上限多得多，是因为那个截断标记自己也有十几个字符 —— 只超几个字时截完反而更长
;; （标记比省下的还长），那是正常现象，不是这里要测的。
(defparameter *long-text*
  (with-output-to-string (out)
    (dotimes (i 4096)
      (write-string "一二三四五六七八" out))))

(defparameter *short-text* "这一条没超限，读回来要一字不差。")

(reset-store)
(clear-state-dir)
(let ((session (eikonal.chat:make-chat-session
                :anchor #p"/tmp/eikonal-chat-store-audit/limit/")))
  (eikonal.chat:register-chat-session session)
  (eikonal.chat:chat-append-message session :assistant *short-text*)
  (eikonal.chat:chat-append-message session :assistant *long-text* :kind :tool-result)
  (eikonal.chat:chat-store-save)
  (check "保存之后内存里那条长正文还是全文（一个字都不截）"
         (string= *long-text*
                  (eikonal.chat:chat-message-text
                   (second (eikonal.chat:chat-session-messages session))))
         (format nil "内存 ~a 字，原文 ~a 字"
                 (length (eikonal.chat:chat-message-text
                          (second (eikonal.chat:chat-session-messages session))))
                 (length *long-text*))))

;; 盘上那份读回来：超限的截断且带标记，未超限的一字不差。
(reset-store)
(eikonal.chat:chat-store-load)
(let* ((restored (eikonal.chat:find-chat-session #p"/tmp/eikonal-chat-store-audit/limit/"))
       (messages (eikonal.chat:chat-session-messages restored))
       (short (first messages))
       (long-text (eikonal.chat:chat-message-text (second messages))))
  (check "未超限的那条读回来一字不差"
         (string= *short-text* (eikonal.chat:chat-message-text short))
         (eikonal.chat:chat-message-text short))
  (check "超限那条读回来是截断的（比原文短）"
         (< (length long-text) (length *long-text*))
         (format nil "盘上 ~a 字，原文 ~a 字" (length long-text) (length *long-text*)))
  (check "截断处带明确标记（含原文字符数）"
         (and (search "…（已截断，原文 " long-text)
              (search (format nil "原文 ~d 字）" (length *long-text*)) long-text))
         (subseq long-text (max 0 (- (length long-text) 40))))
  (check "截断正文的前 16384 字就是原文前 16384 字（截在字符边界，没切坏）"
         (string= (subseq long-text 0 *limit*) (subseq *long-text* 0 *limit*))))

;;; ---------------------------------------------------------------------------
;;; 2c. 坏记录会被跳过，但会出声（不是静默丢会话）
;;; ---------------------------------------------------------------------------
;;;
;;; 起因：用户量到文件里有过两条 `:ANCHOR`、而 `CHAT-STORE-LOAD` 只恢复出一条。查下来
;;; 「坏记录」这条路上原来是 `IGNORE-ERRORS`：读不动的记录被静默跳过，文件里明明有、
;;; 恢复出来却没有，从外面完全看不出来。现在改成带 warning（说清第几条、哪个锚点），
;;; 照样跳过它、别的照常恢复。

(reset-store)
(clear-state-dir)
(with-open-file (out (eikonal.chat:chat-store-pathname)
                     :direction :output :if-exists :supersede :if-does-not-exist :create
                     :external-format :utf-8)
  (let ((*print-pretty* nil) (*print-circle* nil) (*print-length* nil) (*print-level* nil))
    (prin1 (list :version 1
                 :sessions
                 (list ;; 好的那条
                       (list :anchor "/tmp/eikonal-chat-store-audit/good/"
                             :backend "echo" :state :idle
                             :messages (list (list :role :user :text "好的这一条"
                                                   :kind :text :error-p nil)))
                       ;; 坏的这条：正文是 NIL，MAKE-CHAT-MESSAGE 会在这里报错
                       (list :anchor "/tmp/eikonal-chat-store-audit/broken/"
                             :backend "echo" :state :idle
                             :messages (list (list :role :assistant :text nil
                                                   :kind :text :error-p nil)))))
          out)))

(reset-store)
(let ((warnings '())
      (count nil))
  (handler-bind ((warning (lambda (w)
                            (push (princ-to-string w) warnings)
                            (muffle-warning w))))
    (setf count (eikonal.chat:chat-store-load)))
  (check "坏记录被跳过但好的那条照常恢复（只算真恢复的，返回 1）"
         (and (eql count 1)
              (eikonal.chat:find-chat-session #p"/tmp/eikonal-chat-store-audit/good/")
              (null (eikonal.chat:find-chat-session #p"/tmp/eikonal-chat-store-audit/broken/"))))
  (check "跳过坏记录会出声：warning 说清第几条与哪个锚点"
         (let ((text (format nil "~{~a~^ | ~}" warnings)))
           (and (plusp (length warnings))
                (search "第 1 条" text)
                (search "broken" text)))
         (format nil "~s" warnings)))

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

;;; ---------------------------------------------------------------------------
;;; 6. 开新对话：同一个锚点的多条会话都落盘，读回后当前会话是最新的
;;; ---------------------------------------------------------------------------

(reset-store)
(clear-state-dir)
(let* ((anchor #p"/tmp/eikonal-chat-store-audit/new-chat/")
       (old (eikonal.chat:chat-session-for-anchor anchor)))
  (eikonal.chat:chat-append-message old :user "旧对话")
  (let ((new (eikonal.chat:new-chat-session anchor)))
    (eikonal.chat:chat-append-message new :user "新对话")
    (eikonal.chat:chat-store-save)
    (check "同一个锚点的两条会话都写进了文件（不再按锚点去重）"
           (let ((records (getf (read-store-file) :sessions)))
             (and (= (length records) 2)
                  (every (lambda (record)
                           (string= (getf record :anchor) (namestring anchor)))
                         records)))
           (format nil "~s" (mapcar (lambda (r) (getf r :anchor))
                                    (getf (read-store-file) :sessions))))
    (reset-store)
    (eikonal.chat:chat-store-load)
    (let ((current (eikonal.chat:find-chat-session anchor))
          (all (eikonal.chat:all-chat-sessions)))
      (check "读回后当前会话是新的那条"
             (find "新对话" (eikonal.chat:chat-session-messages current)
                   :key #'eikonal.chat:chat-message-text :test #'string=))
      (check "旧的那条也读回来了（没有被去重覆盖）"
             (let ((mine (remove-if-not
                          (lambda (session)
                            (string= (namestring (eikonal.chat:chat-session-anchor session))
                                     (namestring anchor)))
                          all)))
               (and (= (length mine) 2)
                    (some (lambda (session)
                            (find "旧对话" (eikonal.chat:chat-session-messages session)
                                  :key #'eikonal.chat:chat-message-text :test #'string=))
                          mine)))
             (format nil "~s" (mapcar #'eikonal.chat:chat-session-messages all))))))

;;; ---------------------------------------------------------------------------
;;; final-p（「这是不是正式回答」）也要 round-trip：中间叙述读回来不能变回正式回答
;;; ---------------------------------------------------------------------------
;;;
;;; 2026-10-12 起面板只把正式回答整段铺开，两个正式回答之间的东西全并进折叠块。中间叙述
;;; （助手 :text 但 FINAL-P NIL）若读回来被当成正式回答，重启之后那一段就会整段铺在面板上。
;;; 纯函数那一层直接验，不依赖文件。

(check "final-p 落盘读回：中间叙述仍是中间叙述，正式回答仍是正式回答"
       (let ((narration (eikonal.chat:make-chat-message
                         :assistant "我先看看文件" :final-p nil))
             (answer (eikonal.chat:make-chat-message :assistant "这是正式回答")))
         (and (null (eikonal.chat:chat-message-final-p
                     (eikonal.chat::chat-message-from-plist
                      (eikonal.chat::chat-message-plist narration))))
              (eikonal.chat:chat-message-final-p
               (eikonal.chat::chat-message-from-plist
                (eikonal.chat::chat-message-plist answer)))
              ;; 写出去的形式里那个键在，而且中间叙述写的是 NIL。
              (null (getf (eikonal.chat::chat-message-plist narration) :final-p)))))

(check "旧记录缺 :final-p 时按角色 + 种类回退：助手的 text 仍是正式回答"
       (eikonal.chat:chat-message-final-p
        (eikonal.chat::chat-message-from-plist
         (list :role :assistant :text "旧回答" :kind :text :error-p nil))))

;;; ---------------------------------------------------------------------------
;;; 发送时间（面板靠右那条消息要写的一行）也要 round-trip；旧记录缺键读回 NIL
;;; ---------------------------------------------------------------------------
;;;
;;; 2026-10-15 起你自己那条在面板上靠右显示、并带一行 `HH:MM`。**旧记录缺 `:TIMESTAMP`
;;; 时必须读回 NIL** —— 若让它落到 MAKE-CHAT-MESSAGE 的「缺省现在」，昨天问的那句会被
;;; 标成今天问的。纯函数那一层直接验，不依赖文件。

(check "显式时间戳写成 plist 再读回来一字不差"
       (let ((stamp (encode-universal-time 0 30 8 1 1 2024)))
         (eql stamp (eikonal.chat:chat-message-timestamp
                     (eikonal.chat::chat-message-from-plist
                      (eikonal.chat::chat-message-plist
                       (eikonal.chat:make-chat-message :user "带时间的" :timestamp stamp))))))
       (format nil "~s"
               (eikonal.chat::chat-message-plist
                (eikonal.chat:make-chat-message :user "带时间的"
                                                :timestamp (encode-universal-time 0 30 8 1 1 2024)))))

(check "旧记录缺 :timestamp 时读回 NIL（不能再按「现在」填回去）"
       (null (eikonal.chat:chat-message-timestamp
              (eikonal.chat::chat-message-from-plist
               (list :role :user :text "旧问题" :kind :text :error-p nil)))))

(check "没有时间戳的消息落盘也不写 :timestamp 这个键"
       (null (getf (eikonal.chat::chat-message-plist
                    (eikonal.chat:make-chat-message :user "无时间" :timestamp nil))
                   :timestamp)))

;;; ---------------------------------------------------------------------------
;;; 一次回车只落一次盘：CHAT-BEGIN-TURN 追加用户消息时挡掉那次节流保存
;;; ---------------------------------------------------------------------------
;;;
;;; 2026-10-15 加：4.6MB 的会话落一次盘约 57ms，而 CHAT-BEGIN-TURN 里「追加用户消息」
;;; （CHAT-STORE-NOTE-CHANGE 的节流那次）与「写 :RUNNING」各会存一次，一次回车白等两拍。
;;; 现在前者由 *CHAT-STORE-HOLD-SAVES* 挡掉。这里不数函数调用，直接数**文件被写了几次**：
;;; 临时把 CHAT-STORE-WRITE 包一层。

(clear-state-dir)
(reset-store)
(let* ((anchor (uiop:ensure-directory-pathname "/tmp/eikonal-chat-store-audit/proj/"))
       (session (eikonal.chat:make-chat-session :anchor anchor))
       (writes 0)
       (original (symbol-function 'eikonal.chat::chat-store-write)))
  (eikonal.chat:register-chat-session session)
  (unwind-protect
       (progn
         (setf (symbol-function 'eikonal.chat::chat-store-write)
               (lambda (sessions path)
                 (incf writes)
                 (funcall original sessions path)))
         ;; 把节流清掉：不清的话「该存」那次本来就不会存，验不出「挡掉」这件事。
         (setf eikonal.chat::*chat-store-last-save* nil)
         (eikonal.chat:chat-begin-turn session "回车那一下")
         (check "一次回车只写一次盘（节流的追加那次被挡掉，只留 :RUNNING 那次）"
                (= 1 writes)
                (format nil "写了 ~d 次" writes))
         (check "挡掉之后消息与 :RUNNING 都还在盘上"
                (let* ((data (read-store-file))
                       (record (first (getf data :sessions))))
                  (and (eq :running (getf record :state))
                       (find "回车那一下" (getf record :messages)
                             :key (lambda (message) (getf message :text))
                             :test #'string=))))
         ;; 生产路径：日常不写旧版单文件，只写 chats/<id>.lisp。
         (setf eikonal.chat::*chat-store-write-legacy-p* nil)
         (eikonal.chat:chat-append-message session :user "只进会话文件的那条")
         (eikonal.chat:chat-store-save)
         (check "每会话文件真的写出来了"
                (not (null (probe-file (eikonal.chat::chat-session-pathname session))))
                (namestring (eikonal.chat::chat-session-pathname session)))
         (check "非法会话 id 不会拼出工作区外的路径"
                (handler-case
                    (progn (eikonal.chat::chat-session-pathname
                            (eikonal.chat:make-chat-session :id "../../evil"))
                           nil)
                  (error () t)))
         (check "会话文件权限是 0600"
                (= #o600
                   (logand #o777
                           (sb-posix:stat-mode
                            (sb-posix:stat
                             (namestring (eikonal.chat::chat-session-pathname session)))))))
         ;; 回归（2026-11-15 第二轮）：扁平文件迁进工作区后，工作区扫描会再读到
         ;; 刚 rename 的那份；同一 (id, 锚点) 不能登记成两条会话。
         (let* ((anchor (uiop:ensure-directory-pathname
                         "/tmp/eikonal-chat-store-audit/dedup/"))
                (record (eikonal.chat::chat-session-plist
                         (eikonal.chat:make-chat-session
                          :id "audit-dedup-1" :anchor anchor))))
           (eikonal.chat::chat-store-register-record record 0 "first")
           (check "同一 (id, 锚点) 的重复记录只登记一次"
                  (and (null (eikonal.chat::chat-store-register-record
                              record 1 "second"))
                       (= 1 (count-if
                             (lambda (existing)
                               (string= "audit-dedup-1"
                                        (eikonal.chat:chat-session-id existing)))
                             (eikonal.chat:all-chat-sessions))))))
         (check "关闭旧版镜像时 chats.lisp 不含新消息"
                (not (search "只进会话文件的那条"
                             (file-string (eikonal.chat:chat-store-pathname)))))
         (check "会话文件里含新消息"
                (search "只进会话文件的那条"
                        (file-string (eikonal.chat::chat-session-pathname session))))
         (setf eikonal.chat::*chat-store-write-legacy-p* t))
    (setf (symbol-function 'eikonal.chat::chat-store-write) original)))

;;; ---------------------------------------------------------------------------
;;; 状态目录不可写：开回合不能把会话永久卡在 :RUNNING
;;; ---------------------------------------------------------------------------
;;;
;;; CHAT-BEGIN-TURN 先把会话置成 :RUNNING 再落一次盘。旧实现里
;;; CHAT-STORE-WRITE-VALUE 的 ENSURE-DIRECTORIES-EXIST 在 handler-case 外面，
;;; 权限问题会从这里抛出去：GUI 的 handler-case 只包 MAKE-PROCESS，于是会话留在
;;; :RUNNING、没有回合线程，之后每次发送都被「上一回合还在跑」拒绝，只能重启。

(let* ((root (merge-pathnames "readonly-state/" *state-dir*))
       (sub (merge-pathnames "sub/" root)))
  (ensure-directories-exist (merge-pathnames "dummy" root))
  (sb-posix:chmod (namestring root) #o555)
  (unwind-protect
       (progn
         (setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring sub))
         (reset-store)
         (let* ((session (eikonal.chat:make-chat-session))
                (prompt (eikonal.chat:chat-begin-turn session "落盘失败也要能发")))
           (check "状态目录不可写时开回合仍返回提示词"
                  (string= "落盘失败也要能发" prompt))
           (check "状态目录不可写时状态是 :running（回合能继续）"
                  (eq (eikonal.chat:chat-session-state session) :running))
           (check "落盘失败不留下半截文件"
                  (not (probe-file (merge-pathnames "chats/" sub))))
           (ignore-errors (eikonal.chat:chat-abort-turn session "audit"))))
    (sb-posix:chmod (namestring root) #o755)
    (setf (uiop:getenv "EIKONAL_STATE_DIR") *state-dir*)
    (clear-state-dir)))

;;; ---------------------------------------------------------------------------
;;; 7. 工作区分层：一个锚点目录一层 chats/<工作区>/
;;; ---------------------------------------------------------------------------
;;;
;;; 2026-11-12 起会话不再平铺在 chats/ 下，而是每个**工作区**（锚点目录）一个子目录：
;;;
;;;   chats/<slug-hash>/<会话 id>.lisp    一条对话一个文件
;;;   chats/<slug-hash>/workspace.sexp    挂载记录（锚点 + 当前会话）
;;;
;;; 这一段钉住四件事：目录名的形状（可读 + 哈希去重）、文件真的在那一层、记录里的
;;; `:CURRENT` 跟着「切回旧对话」走、以及旧的扁平 chats/<id>.lisp 读一条就搬进去。

(defun workspace-record (anchor)
  (read-form-at (eikonal.chat::chat-workspace-record-pathname anchor)))

(defun workspace-subdirectories ()
  (uiop:subdirectories (eikonal.chat::chat-store-directory)))

(reset-store)
(clear-state-dir)
(let* ((anchor #p"/tmp/eikonal-chat-store-audit/workspace-proj/")
       (key (eikonal.chat:chat-workspace-key anchor))
       (session (eikonal.chat:chat-session-for-anchor anchor)))
  (eikonal.chat:chat-append-message session :user "分层之后的一条")
  (eikonal.chat:chat-store-save)
  (check "工作区目录名 = 可读 slug + 8 位十六进制哈希"
         (let ((suffix (subseq key (max 0 (- (length key) 8)))))
           (and (search "workspace-proj-" key)
                (= (length suffix) 8)
                (every (lambda (ch) (digit-char-p ch 16)) suffix)))
         key)
  (check "同一个锚点每次算出的工作区目录名一样（哈希稳定）"
         (string= key (eikonal.chat:chat-workspace-key anchor)))
  (check "不同路径即使目录名一样也落在不同工作区"
         (not (string= key (eikonal.chat:chat-workspace-key
                            #p"/tmp/eikonal-chat-store-audit/other/workspace-proj/"))))
  (check "会话文件在 chats/<工作区>/<id>.lisp"
         (let ((path (eikonal.chat:chat-session-pathname session)))
           (and (string= (file-namestring path)
                         (format nil "~a.lisp" (eikonal.chat:chat-session-id session)))
                (search (namestring (eikonal.chat:chat-workspace-directory anchor))
                        (namestring path))
                (not (null (probe-file path)))))
         (namestring (eikonal.chat:chat-session-pathname session)))
  (check "chats/ 根下不再有扁平的会话文件（新的都分层了）"
         (null (directory (merge-pathnames "*.lisp"
                                           (eikonal.chat::chat-store-directory)))))
  (check "工作区记录写了锚点与当前会话"
         (let ((record (workspace-record anchor)))
           (and (eql (getf record :version) 1)
                (string= (getf record :anchor) (namestring anchor))
                (string= (getf record :current) (eikonal.chat:chat-session-id session))))
         (format nil "~s" (workspace-record anchor))))

;; 两个工作区各一层，互不串门。
(reset-store)
(clear-state-dir)
(let* ((a #p"/tmp/eikonal-chat-store-audit/ws-a/")
       (b #p"/tmp/eikonal-chat-store-audit/ws-b/")
       (sa (eikonal.chat:chat-session-for-anchor a))
       (sb (eikonal.chat:chat-session-for-anchor b)))
  (eikonal.chat:chat-append-message sa :user "A 的话")
  (eikonal.chat:chat-append-message sb :user "B 的话")
  (eikonal.chat:chat-store-save)
  (check "两个工作区各有一个目录"
         (= (length (workspace-subdirectories)) 2)
         (format nil "~s" (mapcar #'namestring (workspace-subdirectories))))
  (check "A 的目录里只有 A 的会话文件（外加挂载记录）"
         (let ((lisp (directory (merge-pathnames "*.lisp"
                                                 (eikonal.chat:chat-workspace-directory a)))))
           (and (= (length lisp) 1)
                (string= (file-namestring (first lisp))
                         (format nil "~a.lisp" (eikonal.chat:chat-session-id sa))))))
  (reset-store)
  (check "读回来两边的会话都在（按各自的锚点找回）"
         (and (eql (eikonal.chat:chat-store-load) 2)
              (eikonal.chat:find-chat-session a)
              (eikonal.chat:find-chat-session b))))

;; 切回旧对话：记录里的 :CURRENT 跟着走，重启后当前会话还是切过去的那条。
(reset-store)
(clear-state-dir)
(let* ((anchor #p"/tmp/eikonal-chat-store-audit/switch/")
       (old (eikonal.chat:chat-session-for-anchor anchor)))
  (eikonal.chat:chat-append-message old :user "旧的那条")
  (let ((new (eikonal.chat:new-chat-session anchor)))
    (eikonal.chat:chat-append-message new :user "新的那条")
    (eikonal.chat:chat-store-save)
    (check "开新对话后当前会话是新的那条（记录里 :CURRENT 是它）"
           (string= (getf (workspace-record anchor) :current)
                    (eikonal.chat:chat-session-id new)))
    (check "同一个工作区的两条会话都在清单里（切换/新开都不删旧的）"
           (= (length (eikonal.chat:chat-workspace-sessions anchor)) 2))
    (check "能切回旧的那条（返回它，且它成了当前会话）"
           (and (eq old (eikonal.chat:switch-chat-session old))
                (eq old (eikonal.chat:find-chat-session anchor))))
    (check "切过之后记录里的 :CURRENT 是旧那条（切换只写记录，不重写会话正文）"
           (string= (getf (workspace-record anchor) :current)
                    (eikonal.chat:chat-session-id old)))
    ;; 当前那条还在跑回合时不换（与 NEW-CHAT-SESSION 同一个理由）。
    (eikonal.chat:switch-chat-session new)
    (setf (eikonal.chat:chat-session-state new) :running)
    (check "当前那条还在跑时切不过去（返回 NIL）"
           (null (eikonal.chat:switch-chat-session old)))
    (setf (eikonal.chat:chat-session-state new) :idle)
    (eikonal.chat:switch-chat-session old)
    (reset-store)
    (eikonal.chat:chat-store-load)
    (check "重启后当前会话是切过去的那条（不是最新那条）"
           (let ((current (eikonal.chat:find-chat-session anchor)))
             (find "旧的那条" (eikonal.chat:chat-session-messages current)
                   :key #'eikonal.chat:chat-message-text :test #'string=))
           (format nil "~a" (eikonal.chat:chat-session-messages
                             (eikonal.chat:find-chat-session anchor))))))

;; 旧的扁平 chats/<id>.lisp：读一条就搬进它的工作区目录。
(reset-store)
(clear-state-dir)
(let* ((id "0000000001-0000000002-00000003-000004")
       (anchor #p"/tmp/eikonal-chat-store-audit/legacy-flat/")
       (flat (merge-pathnames (format nil "~a.lisp" id)
                              (eikonal.chat::chat-store-directory))))
  (ensure-directories-exist flat)
  (with-open-file (out flat :direction :output :if-exists :supersede
                            :if-does-not-exist :create :external-format :utf-8)
    (let ((*print-pretty* nil) (*print-length* nil) (*print-level* nil))
      (prin1 (list :version 2
                   :session (list :id id
                                  :anchor (namestring anchor)
                                  :backend "echo" :state :idle
                                  :messages (list (list :role :user :text "扁平迁移"
                                                        :kind :text :error-p nil))))
             out)))
  (check "扁平的旧文件读回来还是那条会话"
         (eql (eikonal.chat:chat-store-load) 1))
  (check "读一条就搬进工作区目录：扁平的旧文件没了，新位置的还在"
         (let ((new-path (eikonal.chat:chat-session-pathname
                          (eikonal.chat:find-chat-session anchor))))
           (and (null (probe-file flat))
                (not (null (probe-file new-path)))
                (search "legacy-flat-" (namestring new-path)))))
  ;; 搬迁本身只动文件；挂载记录由下一次保存补上（这里显式存一次来验它）。
  (eikonal.chat:chat-store-save)
  (check "搬过去之后那个工作区有挂载记录（:CURRENT 是新位置那条）"
         (string= (getf (workspace-record anchor) :current) id)))

;; 没有锚点的会话不属于任何工作区，落在 scratch/。
(reset-store)
(clear-state-dir)
(let ((session (eikonal.chat:make-chat-session)))
  (eikonal.chat:register-chat-session session)
  (eikonal.chat:chat-append-message session :user "没有锚点的一条")
  (eikonal.chat:chat-store-save)
  (check "没有锚点的会话落在 chats/scratch/"
         (let ((path (namestring (eikonal.chat:chat-session-pathname session))))
           (and (search "chats/scratch/" path)
                (not (null (probe-file path)))))
         (namestring (eikonal.chat:chat-session-pathname session))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
