;;; 定义 eikonal.chat.qwen 包：把 ~/.qwen 的本地模型（Ollama）接成折叠行的**总结提供方**。
;;;
;;; 它登记进 EIKONAL.CHAT 的提供方表（见 CHAT-REGISTER-SUMMARY-PROVIDER），调度、缓存、
;;; 后台线程都在那边（code/chat/summary.lisp）；这一层只负责「怎么问模型、怎么把回答里的
;;; 那句话抠出来」。
(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.chat.qwen
  (:use
   #:common-lisp)

  (:local-nicknames
   (#:chat #:eikonal.chat))

  (:export
   ;; 生成一条消息的总结（提供方本体）；回答不出 / 连不上就 NIL，绝不抛给调用方。
   #:qwen-summary-generate
   ;; 纯函数那几件（提示词、请求体、解析、清理），审计直接调它们。
   #:qwen-summary-prompt
   #:qwen-summary-request-body
   #:qwen-summary-parse-response
   #:qwen-summary-clean
   ;; 开关（登记 / 撤掉提供方）。
   #:qwen-summary-enable
   #:qwen-summary-disable
   ;; 配置（模型、端点、curl、上限、超时）；初始化文件里可以 SETF 覆盖。
   #:*qwen-summary-model*
   #:*qwen-summary-endpoint*
   #:*qwen-summary-curl*
   #:*qwen-summary-enabled*
   #:*qwen-summary-input-limit*
   #:*qwen-summary-answer-limit*
   #:*qwen-summary-timeout-seconds*))
