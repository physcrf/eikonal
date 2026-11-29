;;; 2026-11-02 LF1：本文件保留文件头与跨文件 declaim；消息、会话、登记表、
;;; 后端协议、编辑器桥、回合分别在 MESSAGE / SESSION / SESSION-REGISTRY /
;;; BACKEND / EDITOR-BRIDGE / TURN.LISP。
;;; 聊天（CHAT）：一次对话的模型，以及与「谁来回答」无关的后端协议。
;;;
;;; 这一层是**语言中立、界面无关**的：它不认识 CLIM，也不认识 dsh。它只做三件事 ——
;;;
;;;   1. 记住一次对话（CHAT-SESSION 上的消息序列、它属于哪个项目与缓冲区、用的哪个
;;;      后端、现在是空闲还是在等回答）；
;;;   2. 规定后端要回答什么（CHAT-BACKEND 的四个泛函数：开、发、关、报名字）；
;;;   3. 把两者接起来（CHAT-SEND：追加用户那条、调后端、把回来的消息按顺序记下）。
;;;
;;; 后端按名字登记（*CHAT-BACKENDS*）。ECHO-CHAT-BACKEND 是本包自带的假后端，不发
;;; 任何请求 —— 无窗审计用它，dsh 后端还没加载时聊天框也不至于空转。真正的后端在
;;; 别的系统里（EIKONAL.CHAT.HARNESS 把 dsh 的 minimal driver 接进来），加载时自己登记，
;;; 所以这个包不依赖任何模型侧的东西。
;;;
;;; 一次对话是「会话」而不是「窗口」：同一个会话可以被多个窗口显示，窗口关掉也不该
;;; 丢掉对话内容。
(cl:in-package #:eikonal.chat)

;; 落盘（STORE.LISP）与停滞看门狗（WATCHDOG.LISP）在本文件**之后**加载，而 CHAT-APPEND /
;; CHAT-BEGIN-TURN / CHAT-FINISH-TURN / SHUTDOWN-CHAT 运行时要用它们 —— 先说一声，免得
;; 编译本文件时当成没这几个函数（照 GUI 层给 MAKE-CHAT-RACK 写 ftype 的做法）。
(declaim (ftype (function (&optional t) t) chat-store-note-change))
(declaim (ftype (function () t) chat-store-save))
;; *CHAT-STORE-HOLD-SAVES* 的 defvar 在 STORE.LISP（本文件之后加载）。**必须在这儿先说是
;; special**：不然 CHAT-BEGIN-TURN 里那个 LET 会被当词法绑定，而 STORE.LISP 里读的是全局
;; 值 —— 实测「一次回车只写一次盘」直接失效（写了两次）。同 CHAT-STORE-SAVE 那些 ftype
;; 的道理：跨文件、后加载的编译期声明要先立。
(declaim (special *chat-store-hold-saves*))
(declaim (ftype (function (t t t t &key (:turn-open-p t) (:waiting-p t) (:turn-serial t)) t) chat-watchdog-start))
(declaim (ftype (function (t) t) chat-watchdog-stop))

