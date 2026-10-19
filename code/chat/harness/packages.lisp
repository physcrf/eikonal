;;; 定义 eikonal.chat.harness 包：把 harness 接成聊天后端所要导出的符号（后端类本身、它选哪一
;;; 档、装过的树与会话、以及拆掉这些树的入口）。
(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.chat.harness
  (:use
   #:common-lisp)

  (:local-nicknames
   (#:chat #:eikonal.chat))

  (:export
   #:harness-chat-backend
   ;; 装哪一档：:STANDARD（默认，harness 的标准模式）或 :MINIMAL
   #:harness-chat-backend-profile
   #:harness-chat-backend-config-overrides
   #:harness-chat-backend-deployments
   #:harness-chat-backend-agents
   #:harness-chat-backend-context
   #:ensure-harness-deployment
   ;; 空闲回收：显式拆掉「没有 agent、空闲够久」的树（见 HARNESS.LISP 的回收一节）
   #:harness-chat-backend-reclaim-idle
   #:tree-idle-seconds
   #:harness-chat-backend-stop))
