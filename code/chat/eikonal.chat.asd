(defsystem "eikonal.chat"
  :version "1.0.0"
  :license "BSD"
  ;; 语言中立的聊天模型与后端协议：不认识 CLIM，也不认识 dsh。真正的模型后端在别的
  ;; 系统里（EIKONAL.CHAT.HARNESS），加载时自己登记进后端的登记表。
  :depends-on ("eikonal.base"
               ;; 折叠的通用机制（状态 + 相邻分组，纯 CL）：本层只把「哪些消息要折」
               ;; 的谓词交给 FOLD-GROUP-ADJACENT，折叠策略仍留在这里。
               "eikonal.fold"
               ;; 消息的 document 投影（MESSAGE-NODE.LISP）：document 协议本身不依赖 CLIM。
               "eikonal.document"
               ;; CHAT.LISP 直接用 uiop 的路径名工具；与 EIKONAL.CHAT.HARNESS.ASD 的声明一致。
               "uiop"
               ;; 落盘用 bt 的锁把并发写串起来，停滞看门狗用 bt 的线程与 join；
               ;; 看门狗要打当前线程的栈，用 trivial-backtrace 而不是 sb-debug。
               "bordeaux-threads"
               "trivial-backtrace")
  :serial t
  ;; 先会话模型，再落盘与看门狗：后两者都直接用 CHAT.LISP 里的会话、消息与计时。
  :components ((:file "packages")
               (:file "chat")
               (:file "message")
               ;; 身份（persona）闭集与按页面推默认：纯数据，不依赖会话/后端。
               (:file "persona")
               ;; 追加事件日志（Cut 4）：SESSION 的 %EVENT-LOG 与投影都靠它。
               (:file "event-log")
               (:file "session")
               ;; 对话管理用的元数据（标题 / 最后活动）从 session 拆出。
               (:file "session-meta")
               (:file "session-registry")
               (:file "backend")
               (:file "editor-bridge")
               (:file "turn")
               ;; 转录外观数据（主题设置、界面读取）：不依赖消息，排在投影之前。
               (:file "presentation")
               ;; 输入框历史（按上下键翻）建立在会话消息之上，所以排在 CHAT 之后。
               (:file "history")
               ;; 长消息的默认略缩判断与摘要文本：只依赖消息访问器（见 FOLD.LISP 文件头）。
               (:file "fold")
               ;; C-, 引用在消息里的折叠投影：定位行末的 toggle + 引用正文的结束哨兵。
               (:file "reference")
               ;; 折叠行上那句总结语句：提供方登记、按消息缓存、一条后台线程串行生成。
               ;; 接在 FOLD 之后，它用消息访问器与 BT 的线程/锁/条件变量。
               (:file "summary")
               ;; 助手回答的 Markdown → 富文本块（纯字符串，不依赖消息/CLIM；界面拿去画）。
               ;; 消息的 document 投影（message-node）；排在 MARKDOWN 之后，用它的行切分。
               (:file "message-node")
               (:file "message-node-session")
               ;; 落盘的磁盘布局（状态目录、工作区目录名、会话文件路径、按目录扫）。
               (:file "workspace")
               (:file "store")
               (:file "store-load")
               ;; 脏表快照/目录权限：从 STORE 拆出（文件大小 ratchet）。
               (:file "store-dirty")
               (:file "watchdog")
               ;; 自开发闭环的工单（BL1）：一个症状一张票，跨回合活着；纯层，排在最后。
               (:file "bug-ticket")))

;;;; PS1.0: pure-layer chat store checks (fiveam).  A secondary system in the same
;;;; file so ASDF's `eikonal.chat/tests` lookup finds it; the suite never loads
;;;; CLIM, so `make test` can run it before the editor.
(defsystem "eikonal.chat/tests"
  :version "1.0.0"
  :license "BSD"
  :description "PS1.0 pure-layer checks for the chat store (no CLIM)"
  :depends-on ("eikonal.chat" "fiveam")
  :serial t
  :components ((:module "tests"
                :components ((:file "packages")
                             (:file "store-test"))))
  :perform (test-op (operation component)
             (declare (ignore operation component))
             (unless (uiop:symbol-call :eikonal.chat.tests :run-chat-store-tests)
               (error "chat store tests failed"))))
