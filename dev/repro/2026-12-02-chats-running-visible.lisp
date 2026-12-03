;;; 2026-12-02：正在跑的对话不能因为切了工作区就从 *Chats* 清单里消失。
;;;
;;; 复现：在 A 工作区开一条会话并置为 :running，切到 B 工作区后打开对话清单；
;;; 清单范围是「本工作区」，但 A 的跑着的会话必须仍然列出来（状态列 ⟳），
;;; 而其他工作区里**没在跑**的会话仍按原设计不出现。
;;;
;;;   make repro FILE=2026-12-02-chats-running-visible
(cl:in-package #:cl-user)

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(let* ((anchor-a (uiop:ensure-directory-pathname
                  (format nil "/tmp/eikonal-chats-a-~a/" (random 1000000))))
       (anchor-b (uiop:ensure-directory-pathname
                  (format nil "/tmp/eikonal-chats-b-~a/" (random 1000000))))
       (buffer (eikonal.base:make-text-buffer-from-string ""))
       (session-a (eikonal.chat:make-chat-session
                   :id "session-a" :anchor anchor-a :last-active-at 2))
       (session-b (eikonal.chat:make-chat-session
                   :id "session-b" :anchor anchor-b :last-active-at 1)))
  (ensure-directories-exist anchor-a)
  (ensure-directories-exist anchor-b)
  (eikonal.chat:register-chat-session session-a)
  (eikonal.chat:register-chat-session session-b)

  ;; 清单盯 B 工作区，范围是「本工作区」。
  (setf (eikonal.editor.base::chats-list-scope buffer) :workspace)
  (setf (eikonal.editor.base::chats-list-anchor buffer) anchor-b)

  ;; 1. A 在跑：即使属于别的工作区，也必须出现。
  (setf (eikonal.chat:chat-session-state session-a) :running)
  (let ((visible (eikonal.editor.base::chats-visible-sessions buffer)))
    (eikonal.repro:check
     "别的工作区正在跑的会话列在本工作区清单里"
     (member session-a visible :test #'eq)
     (format nil "visible=~s" (mapcar #'eikonal.chat:chat-session-id visible)))
    (eikonal.repro:check
     "本工作区的会话照常在清单里"
     (member session-b visible :test #'eq)))

  ;; 2. A 不跑了：回到原设计，不把别的工作区塞进本工作区清单。
  (setf (eikonal.chat:chat-session-state session-a) :idle)
  (let ((visible (eikonal.editor.base::chats-visible-sessions buffer)))
    (eikonal.repro:check
     "别的工作区的空闲会话不混进本工作区清单"
     (not (member session-a visible :test #'eq))
     (format nil "visible=~s" (mapcar #'eikonal.chat:chat-session-id visible)))
    (eikonal.repro:check
     "本工作区的空闲会话仍可见"
     (member session-b visible :test #'eq)))

  (ignore-errors (uiop:delete-directory-tree anchor-a :validate t))
  (ignore-errors (uiop:delete-directory-tree anchor-b :validate t)))
