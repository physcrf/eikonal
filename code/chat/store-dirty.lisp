;;;; store-dirty.lisp --- 会话落盘的脏表、目录权限与快照。
;;;;
;;;; 从 STORE.LISP 拆出（文件大小 ratchet）：SAVE 取脏快照、失败重标脏、目录 0700
;;;; 都在这里；写入本身仍在 STORE.LISP。加载顺序在 STORE 之后（用它的变量/函数）。
(cl:in-package #:eikonal.chat)

(defun %chat-store-ensure-private-directories (path)
  "建 PATH 的父目录，并尽量把状态目录/工作区目录收成 0700。

文件本身已经是 0600；目录权限防的是工作区名、会话文件名被同组或其他用户列出来。
失败只忽略：某些文件系统（FAT/网络盘）不支持 chmod，不能因此让聊天存不了盘。
"
  (ensure-directories-exist path)
  (handler-case (sb-posix:chmod (namestring (chat-store-directory)) #o700) (error () nil))
  (handler-case (sb-posix:chmod
                  (namestring (uiop:pathname-directory-pathname path))
                  #o700) (error () nil)))

(defun %chat-store-mark-dirty-locked (session)
  "调用方已持有 `*CHAT-STORE-DIRTY-LOCK*` 时标脏。"
  (setf *chat-store-dirty-p* t)
  (when session
    (setf (gethash session *chat-store-dirty-sessions*) t))
  t)

(defun %chat-store-take-dirty-sessions ()
  "在脏锁内取走当前脏会话表，返回会话列表。

取走（而不是写完后 REMHASH）是关键：写盘期间新来的 CHAT-APPEND 会重新把会话标脏，
写完后不会被这次保存误清掉。失败重写时调用方再标回去。
"
  (bt:with-lock-held (*chat-store-dirty-lock*)
    (let ((sessions '()))
      (maphash (lambda (session dirty)
                 (declare (ignore dirty))
                 (push session sessions))
               *chat-store-dirty-sessions*)
      (clrhash *chat-store-dirty-sessions*)
      (setf *chat-store-dirty-p* nil)
      sessions)))
