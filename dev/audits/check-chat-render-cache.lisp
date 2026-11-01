;;; 审计：渲染缓存（Markdown 块与折叠行摘要）——长会话重放不再重复解析同一批消息。
;;;
;;;   sbcl --non-interactive --load check-chat-render-cache.lisp
;;;
;;; 这两份缓存挂在 CHAT-MESSAGE 上、不落盘：第一次画时算，之后同一对象反复重放直接复用。
;;; 正文是只读的，所以缓存不会失效。这里验的是「缓存命中时返回同一个对象、内容与不缓存的
;;; 那次一致、不同消息互不串」。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))
;;; ---------------------------------------------------------------------------
;;; Markdown 块
;;; ---------------------------------------------------------------------------

(defparameter *text* "## Title

Some **bold** and `code`.

- item one
- item two
")
(defparameter *message* (eikonal.chat:make-chat-message :assistant *text*))

(defparameter *first-blocks* (eikonal.chat:chat-message-markdown-blocks *message*))
(defparameter *second-blocks* (eikonal.chat:chat-message-markdown-blocks *message*))

(check "第二次取 Markdown 块是同一个对象（缓存命中）"
       (eq *first-blocks* *second-blocks*))
(check "缓存里的块与直接解析一致"
       (equal *first-blocks*
              (eikonal.chat:chat-markdown-blocks
               (string-right-trim '(#\Newline #\Return) *text*))))
(check "缓存会像绘制那条路一样先去掉尾部换行"
       (equal (eikonal.chat:chat-message-markdown-blocks
               (eikonal.chat:make-chat-message :assistant (format nil "**hi**~%~%~%")))
              (eikonal.chat:chat-markdown-blocks "**hi**")))

;;; ---------------------------------------------------------------------------
;;; 折叠行摘要
;;; ---------------------------------------------------------------------------

(defparameter *sentence*
  (eikonal.chat:make-chat-message :assistant "第一句在这里。第二句不该进预览。"))
(defparameter *summary-first* (eikonal.chat:chat-summary-preview *sentence*))
(defparameter *summary-second* (eikonal.chat:chat-summary-preview *sentence*))

(check "第二次取摘要返回同一个字符串（缓存命中）"
       (eq *summary-first* *summary-second*))
(check "摘要内容与不缓存的计算一致"
       (string= *summary-first*
                (eikonal.chat::%chat-summary-preview-text
                 (eikonal.chat:chat-message-text *sentence*)))
       (format nil "~s" *summary-first*))
(check "没有消息时摘要仍是空串（不进缓存那条路）"
       (string= "" (eikonal.chat:chat-summary-preview nil)))
(check "不同消息的缓存互不串"
       (let ((other (eikonal.chat:make-chat-message :assistant "另一句。后文。")))
         (and (string= "另一句。"
                       (eikonal.chat:chat-summary-preview other))
              (string= *summary-first*
                       (eikonal.chat:chat-summary-preview *sentence*)))))

;;; ---------------------------------------------------------------------------
;;; 消息节点缓存：耗时是回合收尾才填的可变字段，必须让它失效
;;; ---------------------------------------------------------------------------

(let* ((message (eikonal.chat:make-chat-message :assistant "带耗时的回答"))
       (first (eikonal.chat:make-message-node message)))
  (check "耗时未填时缓存命中（同一个节点）"
         (eq first (eikonal.chat:make-message-node message)))
  (setf (eikonal.chat:chat-message-duration message) 2.3)
  (let ((second (eikonal.chat:make-message-node message)))
    (check "填了耗时之后节点缓存失效（重新造）"
           (not (eq first second)))
    (check "角色行里出现耗时"
           (search "2.3s"
                   (eikonal.chat::message-node-header-label message))
           (eikonal.chat::message-node-header-label message))
    (check "重造之后缓存键跟着新耗时（再次命中同一个新节点）"
           (eq second (eikonal.chat:make-message-node message)))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%"
        (- *checks* *failures*) *failures*)
(finish-output)
;; 有失败就非零退出：CHECK-ALL 只看退出码。
(uiop:quit (if (zerop *failures*) 0 1))
