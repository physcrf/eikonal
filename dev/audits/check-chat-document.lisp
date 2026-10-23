;;; 审计：聊天消息的 document 投影（Phase 5 的第一步）。
;;;
;;; 验的是：
;;;
;;;   * 一条消息是一个 message-node（block，:BLOCK-KIND :MESSAGE），保留角色/种类/final；
;;;   * 子节点是「角色行 + 正文按行切开的 text-run + 空行」，节点纯文本仍是消息原文；
;;;   * 会话 -> simple-document：节点数 = 消息数，空会话是零节点；
;;;   * 每次调用都现取消息（builder 重画能看到新消息）；
;;;   * DRAW-DOCUMENT 的块级排版把消息节点画出来（有宽高、有墨迹）。
;;;
;;;   sbcl --non-interactive --load check-chat-document.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defun node-texts (node)
  (loop for child in (eikonal.document:node-children node)
        when (eq (eikonal.document:node-kind child) :text)
          collect (eikonal.document:node-text child)))

(defun dark-p (pixel)
  (and (< (ldb (byte 8 16) pixel) 128)
       (< (ldb (byte 8 8) pixel) 128)
       (< (ldb (byte 8 0) pixel) 128)))

(defun count-dark (pattern)
  (let ((array (climi::pattern-array pattern))
        (width (climi::pattern-width pattern))
        (height (climi::pattern-height pattern))
        (count 0))
    (dotimes (y height)
      (dotimes (x width)
        (when (funcall #'dark-p (aref array y x))
          (incf count))))
    count))

;;; ---------------------------------------------------------------------------
;;; 1. 消息 -> 节点 -> 会话 document
;;; ---------------------------------------------------------------------------

(let* ((session (eikonal.chat:make-chat-session))
       (_ (eikonal.chat:chat-append-message session :user (format nil "hello~%world")))
       (_ (eikonal.chat:chat-append-message
           session :assistant "an answer"
           :kind :text :final-p t))
       (document (eikonal.chat:chat-session-document session)))
  (declare (ignore _))
  (check "会话 document 的节点数 = 消息数"
         (= (eikonal.document:document-node-count document) 2)
         (format nil "~d" (eikonal.document:document-node-count document)))
  (let ((first (eikonal.document:document-node-at document 0)))
    (check "一条消息是一个 message-node（block / :MESSAGE）"
           (and (typep first 'eikonal.chat:message-node)
                (eq (eikonal.document:node-kind first) :block)
                (eq (eikonal.document:node-block-kind first) :message)))
    (check "节点保留角色、种类与 final 记号"
           (let ((attributes (eikonal.document:node-attributes first)))
             (and (eq (getf attributes :role) :user)
                  (eq (getf attributes :kind) :text)
                  (null (getf attributes :final-p)))))
    (check "节点纯文本是消息原文"
           (string= (eikonal.document:node-plain-text first) (format nil "hello~%world")))
    (check "子节点 = 角色行 + 正文行"
           (equal (node-texts first) (list "User" "hello" "world"))
           (format nil "~s" (node-texts first))))
  (let ((second (eikonal.document:document-node-at document 1)))
    (check "助手那条的 final 记号"
           (getf (eikonal.document:node-attributes second) :final-p))
    (check "助手那条的角色行"
           (equal (node-texts second) (list "Assistant" "an answer"))))
  (let* ((markdown-session (eikonal.chat:make-chat-session))
         (_ (eikonal.chat:chat-append-message
             markdown-session :assistant "**bold** and `code` plain"))
         (node (eikonal.document:document-node-at
                (eikonal.chat:chat-session-document markdown-session) 0)))
    (declare (ignore _))
    (let ((bold (find-if (lambda (child)
                           (and (eq (eikonal.document:node-kind child) :text)
                                (equal (eikonal.document:node-text child) "bold")
                                (getf (eikonal.document:node-attributes child)
                                      :bold)))
                         (eikonal.document:node-children node)))
          (code (find-if (lambda (child)
                           (and (eq (eikonal.document:node-kind child) :text)
                                (getf (eikonal.document:node-attributes child)
                                      :code)))
                         (eikonal.document:node-children node))))
      (check "Markdown 的粗体落成 :BOLD 节点属性"
             (and bold (equal (eikonal.document:node-text bold) "bold"))
             (and bold (eikonal.document:node-text bold)))
      (check "Markdown 的行内代码落成 :CODE 节点属性"
             (and code (equal (eikonal.document:node-text code) "code"))
             (and code (eikonal.document:node-text code)))))
  (check "document 纯文本是各条消息原文的拼接"
         (string= (eikonal.document:document-plain-text document)
                  (format nil "hello~%worldan answer"))
         (eikonal.document:document-plain-text document)))

(check "空会话是零节点 document"
       (zerop (eikonal.document:document-node-count
               (eikonal.chat:chat-session-document
                (eikonal.chat:make-chat-session)))))

;;; ---------------------------------------------------------------------------
;;; 2. 每次现取：builder 重画能看到新消息
;;; ---------------------------------------------------------------------------

(let* ((session (eikonal.chat:make-chat-session))
       (before (eikonal.chat:chat-session-document session)))
  (eikonal.chat:chat-append-message session :user "later")
  (let ((after (eikonal.chat:chat-session-document session)))
    (check "新消息会出现在下一次投影里"
           (and (zerop (eikonal.document:document-node-count before))
                (= (eikonal.document:document-node-count after) 1)))))

;;; ---------------------------------------------------------------------------
;;; 3. 块级排版：DRAW-DOCUMENT 能把消息节点画出来
;;; ---------------------------------------------------------------------------

(let* ((session (eikonal.chat:make-chat-session))
       (_ (eikonal.chat:chat-append-message session :user "hi"))
       (document (eikonal.chat:chat-session-document session))
       (pattern nil)
       (width 0)
       (height 0))
  (declare (ignore _))
  (setf pattern
        (eikonal.clim.raster-image:with-output-to-rgba-pattern
            (stream :width 200 :height 160)
          (multiple-value-setq (width height)
            (eikonal.editor.base:draw-document document stream :x 10 :y 10))))
  (check "消息 document 画出正宽高"
         (and (plusp width) (plusp height))
         (format nil "w=~s h=~s" width height))
  (check "消息 document 有墨迹"
         (plusp (count-dark pattern))
         (format nil "~d" (count-dark pattern))))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

(report-audit :label "聊天 document 检查")
(if (zerop *failures*)
    (progn (format t "~&@@@ CHAT-DOCUMENT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CHAT-DOCUMENT-FAILED~%") (uiop:quit 1)))
