;;; 回合停滞看门狗：一个回合连着好久没有新消息，就把跑回合那个线程的调用栈 dump 到状态
;;; 目录，并往会话里写一条说明。
;;;
;;; 为什么要有它：**工具调用没有上限，模型请求的上限是「空闲」而不是总时长**。
;;;
;;; 2026-10-15 之前不是这样：那时 dsh 只有一条**整次交换 300 秒**的传输上限（上游的
;;; `streamIdleTimeoutMs` 在端口里只解析不使用，HTTP 接缝又是整段读完才返回），于是任何总
;;; 时长超过 300 秒的答复都会被砍掉、分类成可重试的传输失败、再重试一次 —— 面板每到 300 秒
;;; 没有新消息就写一条说明，就是用户看到的「多次 300 秒没有新进展」。那一轮改完之后（dsh 的
;;; `log.md` §4.35）：请求按 `streamIdleTimeoutMs`（默认 300000 毫秒）判**两次数据之间**的
;;; 沉默，长答复只要一直在流就不会被打断，真沉默才报上游那句
;;; `DeepSeek stream idle timeout after Nms`（代码 `TIMEOUT`，可重试）。
;;;
;;; 所以这条看门狗现在盯的是：**工具**（一次构建、一次离屏探针本来就会几百秒不吐消息）、
;;; 以及「两把锁对上」那种整机停滞。一次真正的流沉默仍会同时留下它和 dsh 的 `TIMEOUT`
;;; —— 那时它是**如实**的旁证，不再是误报。
;;;
;;; 两点分寸：
;;;
;;;   * **进度不是时间**：正常的回合也可能长时间不吐字（模型正在跑一次 `./run.sh` 构建、
;;;     或者一次很慢的工具调用）。所以判据是「连着 N 秒**没有新消息**」，默认 N 给 300 秒，
;;;     说明文本里写「可能卡住」而不是断言卡住。
;;;   * **流式分片也算活动**：进度取「后端交出来的消息条数 + 这一回合收到的实时
;;;     reasoning/text 分片数」（见 CHAT 的 CHAT-SESSION-ACTIVITY）。模型连续流式思考/
;;;     回答时，即使还没落成正式消息，也不会被误判。工具执行本身仍没有跨工具的通用
;;;     心跳，长工具仍按消息进度算 —— 这是有意的：工具没有总时长上限，必须留一条能
;;;     抓到真卡死的路径。
;;;   * **别把回合带崩**：dump 栈、写文件、追加消息，任何一步出错都只 `ignore-errors`。
;;;     看门狗是旁观者，它自己出问题不能影响正在跑的回合。
;;;
;;; 打断线程打栈：`bt:interrupt-thread` 把一段函数塞给目标线程去执行，那段函数里打
;;; 的才是**那个线程**的栈。打断是异步的，所以要一个「跑完了」的标志加有限等待：确认
;;; 那段函数写完再关文件，不然文件可能在它写的时候被关掉。SBCL 上用
;;; `%CHAT-WATCHDOG-PRINT-BACKTRACE` 走 sb-debug 的有界打印 ——
;;; `trivial-backtrace` 会把 *PRINT-LENGTH*/*PRINT-LEVEL* 清成 NIL，帧参数是整页版面或
;;; 公式盒树时，dump 自己就会把堆吃光。
;;;
;;; **dump 的是全部线程，不只是跑回合那一个**：卡住有两种 —— 一种是回合线程自己卡在一次
;;; 请求/工具调用上，另一种是**两把锁对上**（回合线程等 B 锁、另条线程拿着 B 等 A）。只看
;;; 回合线程那一个栈，第二种只看到一半，判不出来。所以先打跑回合那个线程，再把其余活着的
;;; 线程逐个打一遍，死锁时能同时看到「谁拿着锁、谁在等锁」。
;;;
;;; 生命周期：看门狗由 CHAT-FINISH-TURN 在回合开始时起、回合收尾时停（标志 + `bt:join-thread`），
;;; 不留线程在进程里。
(cl:in-package #:eikonal.chat)

(defvar *chat-turn-stall-seconds* nil
  "一个回合连着多少秒没有新消息才起这条看门狗；NIL（默认）表示不起。

**默认关掉，照 dsh web**：上游没有这一层。它只靠传输层的 `streamIdleTimeoutMs`
（默认 300 秒，流静默就 abort 并重试）和工具自己声明的 `timeoutMs`；两者都会把卡住
的请求/工具交回来，不需要再往对话里写一条「300 秒没有进展」的说明。

留成可选项是给 eikonal 自己调试用的：CLIM 的锁/重画死锁不在传输层眼里，真遇到时把
它设成正数（比如 300），看门狗才会 dump 所有线程栈。注意这是**旁证**，默认不该开：
它会在正常的长工具上误报，而且 dump 本身要逐个 interrupt 线程。审计会绑到 1~2 秒
来验这条路本身（历史上由 check-chat-stall 验过；该审计已删）。")

(defparameter +chat-watchdog-poll-seconds+ 1
  "看门狗每隔多少秒看一次进度。")

(defparameter +chat-watchdog-dump-wait-seconds+ 5
  "打断**跑回合那个线程**之后最多等多少秒让它把栈写完。超时就放弃这一份栈，回合照常。")

(defparameter +chat-watchdog-other-thread-wait-seconds+ 1
  "打断**其余线程**时每个最多等多少秒。

比回合线程短得多：全部线程（lparallel 工作线程、轮询线程、重画线程……）加起来别把 dump
拖到几十秒。一样是超时就放弃这一份，不影响别的线程。")

(defstruct (chat-watchdog (:constructor %make-chat-watchdog))
  thread                                  ;守护线程本身
  stop-p                                  ;置 T 表示「界面这侧收尾了」
  ;; 一个无参函数：后端那边**是不是还有回合没收尾**（见 CHAT-BACKEND-TURN-OPEN-P）。界面这侧
  ;; 收尾而它仍为真时，看门狗继续盯着 —— 「界面以为结束了、后端其实还开着」正是最需要栈的时刻。
  ;; NIL 表示没有这个判据，当作「已经关了」。
  turn-open-p
  ;; 一个无参函数：回合**是不是正停在面板上等用户回答**（问人工具；见 CHAT.LISP 的
  ;; CHAT-SESSION-AWAITING-USER-P 与 QUESTIONS.LISP 的 ANSWER-USER-QUESTIONS）。为真时看门狗
  ;; 把停滞计时往后推 —— 等人是有界的等待，不是卡在不可打断的调用上，不该 dump。NIL 表示没有
  ;; 这个判据，当作「没在等人」。
  waiting-p
  ;; 起这条看门狗时的回合代际（CHAT-SESSION-TURN-SERIAL）。报告前核对：界面收尾后
  ;; 看门狗可能还在盯后端的孤儿回合，但下一回合一开始，这条就过期了。
  turn-serial
  target)                                 ;跑这个回合的线程：dump 的是它的栈

(defun chat-watchdog-open-p (watchdog)
  "后端那边是不是还留着一个没收尾的回合。没有判据就当「没有」。"
  (let ((predicate (chat-watchdog-turn-open-p watchdog)))
    (and predicate
         ; swallow-ok: 看门狗是旁观者；dump/写文件/通知失败不能影响正在跑的回合
         (not (null (ignore-errors (funcall predicate)))))))

(defun chat-watchdog-awaiting-user-p (watchdog)
  "回合是不是正停在面板上等用户回答。没有判据就当「没在等」。

名字与那个槽的访问器（`CHAT-WATCHDOG-WAITING-P'）刻意不同：同名的三参版会覆盖访问器，
症状是读槽时报「invalid number of arguments」（这个坑本树踩过一次）。"
  (let ((predicate (chat-watchdog-waiting-p watchdog)))
    (and predicate
         ; swallow-ok: 看门狗是旁观者；dump/写文件/通知失败不能影响正在跑的回合
         (not (null (ignore-errors (funcall predicate)))))))

(defun chat-watchdog-nap (watchdog seconds)
  "睡 SECONDS 秒，每 0.1 秒醒一次看停止标志。

**先睡再查**：标志置起来之后看门狗可能还要继续盯（见 TURN-OPEN-P 那个槽），所以不能一置标志
就立刻返回 —— 那样外层循环会空转。粒度 0.1 秒，界面收尾时照样退得很快。"
  (loop repeat (max 1 (round (* seconds 10)))
        do (sleep 0.1)
           (when (chat-watchdog-stop-p watchdog)
             (return))))

(defun chat-watchdog-timestamp ()
  "写进 dump 文件开头的时间，人能读的本地时间。"
  (multiple-value-bind (second minute hour day month year) (get-decoded-time)
    (format nil "~4,'0d-~2,'0d-~2,'0d ~2,'0d:~2,'0d:~2,'0d"
            year month day hour minute second)))

(defun chat-watchdog-dump-pathname ()
  "这一份栈写到哪儿：状态目录下的 `turn-stall-<时间戳>.log`（和会话文件同一个目录）。"
  (merge-pathnames (format nil "turn-stall-~d.log" (get-universal-time))
                   (chat-state-directory)))

(defun %chat-watchdog-print-backtrace (stream)
  "Write the current thread's stack into STREAM, with bounded printer state.

The interrupt callback runs on the thread being dumped, so this prints that
thread's stack.  It must stay bounded: a frame argument may be the whole page
layout or a formula box tree, and TRIVIAL-BACKTRACE deliberately clears
*PRINT-LENGTH*/*PRINT-LEVEL* on SBCL.  Dumping one such frame then allocates
gigabytes in the watchdog itself (2026-12-16 heap exhaustion)."
  #+sbcl
  (let ((sb-ext:*debug-print-variable-alist*
          (list* (cons '*print-length* 12)
                 (cons '*print-level* 6)
                 (cons '*print-circle* t)
                 (cons '*print-pretty* nil)
                 sb-ext:*debug-print-variable-alist*)))
    (sb-debug:print-backtrace :stream stream :count 200 :argument-limit 4096))
  #-sbcl
  (trivial-backtrace:print-backtrace-to-stream stream))

(defun %chat-watchdog-dump-one-thread (thread out wait-seconds)
  "打断 THREAD，让它把自己的调用栈打到 OUT；返回它答没答得上（答了 T）。

`bt:interrupt-thread` 是异步的：打断函数写完会立一个标志，这里等它立起来。目标
已死、或者正卡在不可中断的调用里，都只是拿不到这一份栈，不影响别的线程。"
  (let ((done (list nil)))
    ; swallow-ok: 看门狗是旁观者；dump/写文件/通知失败不能影响正在跑的回合
    (when (and thread (ignore-errors (bt:thread-alive-p thread)))
      ; swallow-ok: 看门狗是旁观者；dump/写文件/通知失败不能影响正在跑的回合
      (ignore-errors
       (bt:interrupt-thread
        thread
        (lambda ()
          ; swallow-ok: 看门狗是旁观者；dump/写文件/通知失败不能影响正在跑的回合
          (ignore-errors (%chat-watchdog-print-backtrace out))
          ; swallow-ok: 看门狗是旁观者；dump/写文件/通知失败不能影响正在跑的回合
          (ignore-errors (finish-output out))
          (setf (car done) t))))
      (loop repeat (max 1 (round (* wait-seconds 10)))
            until (car done)
            do (sleep 0.1)))
    (car done)))

(defun chat-watchdog-dump-stack (session watchdog path)
  "把**所有线程**的调用栈 dump 到 PATH，返回答上来的线程条数。

死锁时看一个线程不够 —— 得同时看到「谁拿着锁、谁在等锁」。所以先 dump 跑回合那个线程
（完整等 `+CHAT-WATCHDOG-DUMP-WAIT-SECONDS+` 秒），再把其余活着的线程逐个打断打栈
（每个最多 `+CHAT-WATCHDOG-OTHER-THREAD-WAIT-SECONDS+` 秒）。文件**无条件**写出来：
哪怕一份栈都没拿到，头部与线程清单也留下来，至少知道当时有几条线程、叫什么。"
  (let* ((target (chat-watchdog-target watchdog))
         ; swallow-ok: 看门狗是旁观者；dump/写文件/通知失败不能影响正在跑的回合
         (self (ignore-errors (bt:current-thread)))
         ; swallow-ok: 看门狗是旁观者；dump/写文件/通知失败不能影响正在跑的回合
         (threads (ignore-errors (bt:all-threads)))
         (answered 0))
    (ensure-directories-exist path)
    (with-open-file (out path :direction :output :if-exists :supersede
                              :if-does-not-exist :create
                              :external-format :utf-8)
      (format out "~&会话锚点：~a~%时间：~a~%说明：下面把**每个线程**逐个 interrupt 打了一次栈~
（不是暂停整机取的完整现场）；能看到各自当时停在哪一层 —— 卡住时重点看谁在 wait-on-mutex、谁拿着锁。~2%"
              (or (chat-session-anchor session) "(没有锚点)")
              (chat-watchdog-timestamp))
      (finish-output out)
      (flet ((section (label thread wait)
               (format out "~2%=== ~a：~a ===~%" label
                       ; swallow-ok: 看门狗是旁观者；dump/写文件/通知失败不能影响正在跑的回合
                       (or (ignore-errors (bt:thread-name thread)) "(无名)"))
               (finish-output out)
               (when (%chat-watchdog-dump-one-thread thread out wait)
                 (incf answered))))
        ;; 跑回合的那个线程先来，给它完整的时间。
        (section "跑这一回合的线程" target +chat-watchdog-dump-wait-seconds+)
        ;; 其余线程：lparallel 工作线程、轮询线程、重画线程、看门狗自己之外的全部。
        (dolist (thread threads)
          (unless (or (eq thread target) (eq thread self))
            (section "线程" thread +chat-watchdog-other-thread-wait-seconds+)))
        (format out "~2%=== 共 ~d 条线程答上了栈；dump 到此为止 ===~%" answered)))
    answered))

(defun chat-watchdog-stall-text (seconds path answered)
  "看门狗那条说明的正文：停滞了多少秒、dump 文件在哪，以及**实际** dump 到几条线程栈。

`answered` 是答上来的线程条数；0 或 NIL 就照实写「一条都没拿到」，不假装知道。抽成函数
是为了把那两处长句子从 REPORT 里拿出来。"
  (format nil "这一回合已经 ~d 秒没有任何新进展，dsh 那边可能卡在某个工具调用或请求上（也可能只是工具跑得久，比如一次构建）。~a"
          seconds
          (if (and answered (plusp answered))
              (format nil "所有线程的调用栈已 dump 到 ~a（~d 条线程答上了栈）" path answered)
              (format nil "想 dump 线程调用栈，但一条都没拿到（~a 里只有头部与线程清单）"
                      path))))

(defun chat-watchdog-report (session watchdog seconds publish)
  "停滞够了：**(A)** dump **所有线程**的栈，**(B)** 往会话里写一条说明（带结果），并往终端
也打一行。

**先 dump、再写说明**：dump 有可能拿不到栈（线程已死、或卡在不可中断的调用里超时）。
那时说明里就不能写「已 dump 到 X」假装知道 —— 按实际拿没拿到分开写。

说明消息走 `PUBLISH`（CHAT-FINISH-TURN 包好的那个 on-message：先记进会话、再交给界面
重画，落盘也随之触发）。同步路径没有 `PUBLISH`，就只记进会话。

**不能走** CHAT-FINISH-TURN 里那层「计数」的包装：那条说明本身不算回合的进度新消息，
算进去会把「已经 dump 过」的标记清掉，同一段停滞就会反复 dump。"
  ;; 代际对不上：这是上一回合留下的看门狗，当前会话已经开了新回合。不要往新回合里
  ;; 写「这一回合卡住」，也不要 dump 已经结束的旧线程。
  (unless (eql (chat-watchdog-turn-serial watchdog)
               (chat-session-turn-serial session))
    (return-from chat-watchdog-report nil))
  (let* ((path (chat-watchdog-dump-pathname))
         ; swallow-ok: 看门狗是旁观者；dump/写文件/通知失败不能影响正在跑的回合
         (answered (ignore-errors (chat-watchdog-dump-stack session watchdog path))))
    ;; 终端也打一行：万一连「辅助说明落盘/画到面板」那条路也走不动，终端里仍能看到卡了、
    ;; 栈 dump 到了哪 —— 这是排查死锁时最要紧的一条线索。
    ; swallow-ok: 看门狗是旁观者；dump/写文件/通知失败不能影响正在跑的回合
    (ignore-errors
     (format *error-output*
             "~&[eikonal 回合停滞看门狗] 这一回合已 ~d 秒无进展；线程栈 dump 到 ~a（~d 条线程答上了栈）~%"
             seconds path (or answered 0))
     (finish-output *error-output*))
    ; swallow-ok: 看门狗是旁观者；dump/写文件/通知失败不能影响正在跑的回合
    (ignore-errors
     (let ((message (make-chat-message :assistant
                                       (chat-watchdog-stall-text seconds path answered)
                                       :kind :error :error-p t)))
       (if publish (funcall publish message) (chat-append session message))))
    answered))

(defun chat-watchdog-loop (watchdog session progress publish stall-seconds)
  "看门狗的主循环：每 `+CHAT-WATCHDOG-POLL-SECONDS+` 秒看一次进度。

进度（`PROGRESS`，读「这一回合已经产出了多少条消息」）涨了就记住新的时间点、清掉「已经
dump 过」的标记；连着 `STALL-SECONDS` 秒不动，就报一次。**同一段停滞只报一次** —— 进度
恢复之后再停滞，可以再报。

**收工条件是两个**：界面这侧收了（`STOP-P`）**并且**后端那边也关了（`TURN-OPEN-P` 不再是真）。
只按前者退会漏掉「界面以为结束、后端其实还开着」那种时刻 —— 那正是最该留栈的情形。已在这种
孤儿状态下报过一次就退出：要的就是那一份栈，没必要一直守着。"
  ; swallow-ok: 看门狗是旁观者；dump/写文件/通知失败不能影响正在跑的回合
  (let ((last-progress (ignore-errors (funcall progress)))
        (last-change (get-internal-real-time))
        (dumped-p nil))
    (loop
      (chat-watchdog-nap watchdog +chat-watchdog-poll-seconds+)
      (when (and (chat-watchdog-stop-p watchdog)
                 (not (chat-watchdog-open-p watchdog)))
        (return))
      ; swallow-ok: 看门狗是旁观者；dump/写文件/通知失败不能影响正在跑的回合
      (let ((now (ignore-errors (funcall progress))))
        (cond
          ;; 正停在面板上等用户回答（问人工具）：**有界的等待，不是停滞** —— 把计时往后推。
          ;; 用户可能想好几分钟；这一问自己有过期时间，到点回合会自己往下走。顺带清掉
          ;; 「这段停滞已经 dump 过」的标记：等人结束之后若真的又不动了，那是新的一段。
          ((chat-watchdog-awaiting-user-p watchdog)
           (setf last-change (get-internal-real-time)
                 dumped-p nil))
          ((and now (> now (or last-progress 0)))
           (setf last-progress now
                 last-change (get-internal-real-time)
                 dumped-p nil))
          ((and (not dumped-p)
                (>= (chat-seconds-since last-change) stall-seconds))
           (setf dumped-p t)
           ; swallow-ok: 看门狗是旁观者；dump/写文件/通知失败不能影响正在跑的回合
           (ignore-errors
            (chat-watchdog-report session watchdog
                                  (round (chat-seconds-since last-change))
                                  publish))
           ;; 界面那侧已经收尾、只是后端还开着：报一次就够，报完退出，别留孤儿线程。
           (when (chat-watchdog-stop-p watchdog)
             (return))))))))

(defun chat-watchdog-start (session progress publish stall-seconds
                            &key turn-open-p waiting-p
                              (turn-serial (chat-session-turn-serial session)))
  "为这一回合起一条看门狗，返回它；起不来给 NIL（回合照常跑）。

`progress` 是一个无参函数，读这一回合已产出的消息条数；`publish` 是收说明消息的那个
函数（可能是 NIL）。`stall-seconds` 在这里就取好值传进去 —— 看门狗线程在别的线程里跑，
把阈值当参数带过去，别指望它继承调用处的动态绑定。`turn-open-p` 见那个槽的注释；
`waiting-p` 是「正停在面板上等用户回答」的判据（见那个槽的注释），为真时停滞计时往后推。

`stall-seconds` 为 NIL 或非正数时**不起线程**，直接给 NIL：默认关（见
`*CHAT-TURN-STALL-SECONDS*`），调用方不必自己判断。"
  (unless (and stall-seconds (plusp stall-seconds))
    (return-from chat-watchdog-start nil))
  (handler-case
      (let ((watchdog (%make-chat-watchdog
                       :stop-p nil
                       :turn-open-p turn-open-p
                       :waiting-p waiting-p
                       :turn-serial turn-serial
                       ;; dump 的是**跑回合的那个线程**：现在就在它上面，先抓住。
                       :target (bt:current-thread))))
        (setf (chat-watchdog-thread watchdog)
              (bt:make-thread
               (lambda ()
                 (chat-watchdog-loop watchdog session progress publish stall-seconds))
               :name "eikonal 回合停滞看门狗"))
        watchdog)
    (error (condition)
      (warn "起不了回合停滞看门狗（回合照常跑）：~a" condition)
      nil)))

(defun chat-watchdog-stop (watchdog)
  "界面这侧收尾了：置上停止标志。WATCHDOG 是 NIL 时什么都没做。

**后端那边还开着就不等它**（见 TURN-OPEN-P）：它要继续盯着、必要时 dump 一次，在这里 JOIN
会把回合收尾卡住。它自己会在后端关掉（或报过一次）之后退出。"
  (when watchdog
    (setf (chat-watchdog-stop-p watchdog) t)
    (unless (chat-watchdog-open-p watchdog)
      ; swallow-ok: 看门狗是旁观者；dump/写文件/通知失败不能影响正在跑的回合
      (ignore-errors (bt:join-thread (chat-watchdog-thread watchdog))))
    t))
