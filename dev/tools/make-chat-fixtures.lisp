;;; 生成聊天回放 fixture（Q1-A5）：从本机真实会话里切 20 段，**只在本地跑**。
;;;
;;;   sbcl --non-interactive --load dev/tools/make-chat-fixtures.lisp
;;;
;;; 输出到 dev/fixtures/chat-replay/*.sexp（.gitignore 里，不入库 —— 真实会话可能含
;;; 隐私；只提交断言数字与审计代码）。每一段 fixture 是：
;;;
;;;   (:source "会话 id" :start N :messages ((:role :user :text "...") ...))
;;;
;;; 审计 dev/audits/check-chat-replay.lisp 在没有 fixtures 时会跳过，所以这个脚本
;;; 是可选的：想跑回放就先跑它。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defparameter *chat-dir*
  (merge-pathnames ".eikonal.d/chats/" (user-homedir-pathname)))
(defparameter *out-dir*
  (merge-pathnames "fixtures/chat-replay/" (merge-pathnames "../" *load-truename*)))
(defparameter *fixtures* 20)
(defparameter *per-fixture* 5)
(defparameter *min-text-length* 20)

(defun read-chat (path)
  (with-open-file (in path :external-format :utf-8)
    (let ((*read-eval* nil) (*package* (find-package :cl-user)))
      (read in))))

(defun chat-messages (path)
  (getf (getf (read-chat path) :session) :messages))

(defun usable-p (message)
  (and (member (getf message :role) '(:user :assistant))
       (let ((text (getf message :text)))
         (and (stringp text) (>= (length text) *min-text-length*)))))

(defun clean (message)
  (list :role (getf message :role)
        :kind (or (getf message :kind) :text)
        :text (getf message :text)))

(defun chat-session-files ()
  "本机已有的会话文件，新的在前。

分层之后会话在 `chats/<工作区>/*.lisp`；也把旧的扁平 `chats/*.lisp` 扫进来，分层之前
留下的文件还没搬时也能取样。"
  (let ((files (and (probe-file *chat-dir*)
                    (directory (merge-pathnames "*.lisp" *chat-dir*)))))
    (when (probe-file *chat-dir*)
      (dolist (dir (uiop:subdirectories *chat-dir*))
        (setf files (append files (directory (merge-pathnames "*.lisp" dir))))))
    (sort files #'string> :key #'namestring)))

(defun main ()
  (let ((path (first (chat-session-files))))
    (unless path
      (format t "~&没有找到会话文件：~a~%" *chat-dir*)
      (uiop:quit 1))
    (let* ((messages (chat-messages path))
           (usable (remove-if-not #'usable-p messages))
           (step (max 1 (floor (length usable) *fixtures*)))
           (picked '()))
      (loop for index from 0 below (length usable) by step
            while (< (length picked) *fixtures*)
            do (push (subseq usable index (min (length usable) (+ index *per-fixture*)))
                     picked))
      (setf picked (nreverse picked))
      (ensure-directories-exist *out-dir*)
      (loop for segment in picked
            for number from 1
            do (with-open-file (out (merge-pathnames (format nil "~3,'0d.sexp" number) *out-dir*)
                                    :direction :output :if-exists :supersede
                                    :if-does-not-exist :create
                                    :external-format :utf-8)
                 (let ((*print-pretty* t) (*print-length* nil) (*print-level* nil))
                   (prin1 (list :source (file-namestring path)
                                :start number
                                :messages (mapcar #'clean segment))
                          out))
                 (terpri out)))
      (format t "~&写了 ~d 段 fixture 到 ~a（源：~d 条消息里可用的 ~d 条）~%"
              (length picked) *out-dir* (length messages) (length usable))
      (finish-output)
      (uiop:quit 0))))

(main)
