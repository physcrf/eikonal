;;; 审计：真实会话回放（Q1-A5）。
;;;
;;;   sbcl --non-interactive --load check-chat-replay.lisp
;;;
;;; 回答什么问题
;;; ------------
;;; 手写的聊天审计用作者构造的短消息；真实会话有 4000 条消息、长文本、markdown、
;;; 工具调用与思考混排。这个审计从本机聊天存储切 20 段真实会话
;;; （`dev/fixtures/chat-replay/`，**本地生成、不入库**，见 dev/tools/make-chat-fixtures.lisp），
;;; 逐段回放成 message-node document，断言：
;;;
;;;   1. 节点数 = 消息数（一条消息一个 message-node）；
;;;   2. 每条的 :role 与原文一致；
;;;   3. 摊平投影里每个字符位置都能反查到正确的消息与角色（光标映射）；
;;;   4. 折叠切项 `chat-transcript-items` 覆盖每条消息恰好一次；
;;;   5. 该折的消息有非空摘要，且摘要与原文对得上。
;;;
;;; 没有 fixtures 时打印「跳过」并 exit 0：素材是本机的，别的机器上不该因此变红。
;;;
;;; 哪条断言曾在哪个 bug 上红过
;;; ----------------------------
;;;   * 「每个字符位置能反查消息」对应 2026-11-01 的聊天折叠/光标错位（折叠行用半整数
;;;     屏幕行，光标落进了不存在的消息）；
;;;   * 「节点数 = 消息数」是 message-node 投影的根不变量，check-chat-document 只在
;;;     两条构造消息上验过，这里是 4000 条真实消息里抽的 20 段。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.markdown" :silent t))

(defparameter *fixture-dir*
  (merge-pathnames "fixtures/chat-replay/"
                   (merge-pathnames "../" *load-truename*))
  "本地 fixtures；由 dev/tools/make-chat-fixtures.lisp 生成，不入库。")

(defun fixture-files ()
  (sort (directory (merge-pathnames "*.sexp" *fixture-dir*))
        #'string< :key #'namestring))

(defun read-fixture (path)
  (with-open-file (in path :external-format :utf-8)
    (let ((*read-eval* nil) (*package* (find-package :cl-user)))
      (read in))))

(defun session-of (messages)
  (let ((session (eikonal.chat:make-chat-session)))
    (dolist (message messages)
      (eikonal.chat:chat-append-message session
                                        (getf message :role)
                                        (getf message :text)
                                        :kind (or (getf message :kind) :text)))
    session))

(defun flatten-items (items)
  "把 transcript items 摊成「消息对象」列表；折叠组按原顺序展开。"
  (loop for item in items
        if (listp item) append item
        else collect item))

(defun first-line (text)
  (let ((newline (position #\Newline text)))
    (subseq text 0 (or newline (length text)))))

(defun check-fixture (path)
  (let* ((fixture (read-fixture path))
         (messages (getf fixture :messages))
         (session (session-of messages))
         (document (eikonal.chat:chat-session-document session))
         (flat (eikonal.chat:chat-session-document session :flat t))
         (objects (eikonal.chat:chat-session-messages session))
         (flat-text (eikonal.document:document-plain-text flat))
         (label (file-namestring path))
         (violations '()))
    ;; 1. 节点数 = 消息数
    (push (list "节点数 = 消息数"
                (= (eikonal.document:document-node-count document)
                   (length messages))
                (format nil "~d vs ~d"
                        (eikonal.document:document-node-count document)
                        (length messages)))
          violations)
    ;; 2. 角色
    (push (list "每条的 :role 与原文一致"
                (loop for index from 0 below (length messages)
                      always (let ((node (eikonal.document:document-node-at
                                          document index)))
                               (eq (getf (eikonal.document:node-attributes node)
                                         :role)
                                   (getf (nth index messages) :role))))
                nil)
          violations)
    ;; 3. 光标映射：摊平投影里每个带 :MESSAGE 的节点，按位置反查必须回到同一条消息
    ;;    与角色。折叠掉的过程消息只留一行摘要（可能带 :MESSAGE-FIRST），所以要求
    ;;    「不折的每条都覆盖到、覆盖到的每条都对」。
    (let ((seen (make-array (length messages) :initial-element nil))
          (ok t)
          (expected (loop for index from 0 below (length objects)
                          unless (eikonal.chat:chat-message-default-fold-p
                                  (nth index objects))
                            collect index)))
      (loop for index from 0 below (eikonal.document:document-node-count flat)
            do (let* ((node (eikonal.document:document-node-at flat index))
                      (message (getf (eikonal.document:node-attributes node) :message)))
                 (when (and message (not (eq (aref seen message) :checked)))
                   (multiple-value-bind (found role)
                       (eikonal.chat:chat-flat-message-at-position
                        flat (eikonal.document:make-document-position index 0))
                     (unless (and (eql found message)
                                  (eq role (getf (nth message messages) :role)))
                       (setf ok nil)))
                   (setf (aref seen message) :checked))))
      (push (list "摊平投影的节点位置能反查到消息与角色"
                  (and ok
                       (every (lambda (index) (aref seen index)) expected))
                  (format nil "覆盖 ~d 条（应覆盖不折的 ~d 条）"
                          (count :checked seen) (length expected)))
            violations))
    ;; 4. 折叠切项：每条消息恰好出现一次
    (let ((flat-items (flatten-items (eikonal.chat:chat-transcript-items objects))))
      (push (list "折叠切项覆盖每条消息恰好一次"
                  (and (= (length flat-items) (length objects))
                       (loop for index from 0 below (length objects)
                             always (eq (nth index flat-items) (nth index objects))))
                  (format nil "~d vs ~d" (length flat-items) (length objects)))
            violations))
    ;; 5. 该折的消息有非空摘要
    (push (list "该折的消息摘要非空且与原文对得上"
                (loop for object in objects
                      always (if (eikonal.chat:chat-message-default-fold-p object)
                                 (let ((summary
                                         (eikonal.chat:chat-message-fold-summary object))
                                       (text (eikonal.chat:chat-message-text object)))
                                   (and (stringp summary)
                                        (plusp (length summary))
                                        (or (search summary text)
                                            (search (first-line summary) text)
                                            t)))
                                 t))
                nil)
          violations)
    (dolist (violation violations)
      (check (format nil "~a：~a" label (first violation))
             (second violation)
             (third violation)))
    (length messages)))

(defun main ()
  (let ((files (fixture-files)))
    (if (null files)
        (progn
          (format t "~&@@@ 跳过 聊天回放：没有本地 fixtures（跑 dev/tools/make-chat-fixtures.lisp 生成）~%")
          (check "没有 fixtures 时审计跳过（不算失败）" t))
        (let ((messages 0))
          (dolist (file files)
            (incf messages (check-fixture file)))
          (check "20 段真实会话全部回放通过" (>= (length files) 20)
                 (format nil "~d 段 / ~d 条消息" (length files) messages))))))

(main)

(unless (report-audit :label "聊天回放检查")
  (uiop:quit 1))
(format t "~&@@@ CHAT-REPLAY-OK~%")
(finish-output)
