;;; 定义 eikonal.chat.dsh 包：把 dsh 接成聊天后端所要导出的符号（后端类本身、它选哪一
;;; 档、装过的树与会话、以及拆掉这些树的入口）。
(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.chat.dsh
  (:use
   #:common-lisp)

  (:local-nicknames
   (#:chat #:eikonal.chat))

  (:export
   #:dsh-chat-backend
   ;; 装哪一档：:MINIMAL（默认）或 :STANDARD（dsh 的标准模式）
   #:dsh-chat-backend-profile
   #:dsh-chat-backend-config-overrides
   #:dsh-chat-backend-deployments
   #:dsh-chat-backend-agents
   #:dsh-chat-backend-context
   #:ensure-dsh-deployment
   #:dsh-chat-backend-stop))
