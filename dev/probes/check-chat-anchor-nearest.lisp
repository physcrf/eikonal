;;; check-chat-anchor-nearest.lisp --- 文件该继承最近的祖先工作区，不是最靠根那个。
;;;
;;;   sbcl --non-interactive --disable-debugger --load dev/probes/check-chat-anchor-nearest.lisp
;;;
;;; 2026-12-28 现场：把 derivations.eikon 复制到 ~/.quicklisp/local-projects 再打开，聊天框
;;; 里看到的还是 gtempo 那份文档的对话。原因在 INHERIT-CHAT-ANCHOR：它沿
;;; DIRECTORY-ANCESTORS 走完一圈、留下最后一个命中，也就是**最靠根**那个有会话的祖先；
;;; `~` 有过会话，于是 `~` 下面所有文件（哪怕所在目录自己就是工作区）都落进家目录那个
;;; 工作区，两份同名文档看到同一条对话。
;;;
;;; 这里用一棵假目录树：家目录与它下面的项目各有会话，项目里的文件必须挂项目；
;;; 中间没有会话的那一层仍落到最近有会话的祖先；谁都没有会话才挂文件自己的目录。
;;;
;;; 退出码 0 = 通过，1 = 失败。
(cl:in-package #:cl-user)

(defparameter *root*
  (merge-pathnames "../../" (uiop:pathname-directory-pathname *load-truename*)))
(defparameter *state*
  (merge-pathnames "eikonal-chat-anchor-probe/" (uiop:temporary-directory)))
(defparameter *home* (merge-pathnames "home/" *state*))
(defparameter *project* (merge-pathnames "work/proj/" *home*))
(defparameter *sibling* (merge-pathnames "other/" *home*))
(defparameter *loose* (merge-pathnames "loose/" *state*))

(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(dolist (d (list *home* *project* *sibling* *loose*))
  (ensure-directories-exist d))

(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_RUN") "0"
      (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*))

(load (merge-pathnames "dev/bootstrap.lisp" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun anchor-of (path)
  (namestring (eikonal.chat:chat-anchor-for-path path :file)))

;; 家目录与它下面的项目各有会话（用户机器上 ~ 和 checks/、local-projects/ 都各有一条）。
(eikonal.chat:chat-session-for-anchor *home*)
(eikonal.chat:chat-session-for-anchor *project*)

(let ((file (merge-pathnames "sub/notes.txt" *project*)))
  (check "项目里的文件继承最近的工作区（不是家目录）"
         (equal (anchor-of file) (namestring *project*))
         (anchor-of file)))

(let ((file (merge-pathnames "x.txt" *sibling*)))
  (check "中间那层没有会话时仍继承最近有会话的祖先"
         (equal (anchor-of file) (namestring *home*))
         (anchor-of file)))

(let ((file (merge-pathnames "a.txt" *loose*)))
  (check "祖先都没有会话时挂文件自己的目录"
         (equal (anchor-of file) (namestring *loose*))
         (anchor-of file)))

;; 用户看到的症状：两份同名文档（一份在项目里、一份在家目录顶层）必须落在不同工作区。
(let ((in-project (anchor-of (merge-pathnames "derivations.eikon" *project*)))
      (at-home (anchor-of (merge-pathnames "derivations.eikon" *home*))))
  (check "两份同名文档不共用同一个工作区"
         (not (equal in-project at-home))
         (format nil "~a vs ~a" in-project at-home)))

(format t "~&@@@ 检查数 ~d，失败数 ~d~%" *checks* *failures*)
(format t "~&@@@ EXIT:~d~%" (if (zerop *failures*) 0 1))
(uiop:quit (if (zerop *failures*) 0 1))
