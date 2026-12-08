;;; B7 探针：授权闸的拆分（H4 可信本地 + 默认打开）。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-permissions.lisp
;;;   make permissions
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&~:[FAIL~;PASS~] ~a~@[  ~a~]~%" ok name detail))

(let ((runtime (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE"))
      (source (uiop:getenv "EIKONAL_AGENT_SOURCE_WRITE")))
  (unwind-protect
       (progn
         ;; 符号闸已删除（H4）。
         (check "platform-write-check-form 已移除"
                (not (fboundp (find-symbol "PLATFORM-WRITE-CHECK-FORM"
                                           "EIKONAL.EDITOR.BASE"))))
         (check "denied-symbols 变量已移除"
                (not (boundp 'eikonal.editor.base::*platform-write-denied-symbols*)))
         ;; runtime 关：两种写都关。
         (setf (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "0"
               (uiop:getenv "EIKONAL_AGENT_SOURCE_WRITE") "")
         (check "runtime=0 时 eval 写关"
                (not (eikonal.editor.platform:platform-lisp-write-enabled-p)))
         (check "runtime=0 时 source 写关"
                (not (eikonal.editor.platform:platform-source-write-enabled-p)))
         ;; runtime 开、source 未设：source 跟随开。
         (setf (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1"
               (uiop:getenv "EIKONAL_AGENT_SOURCE_WRITE") "")
         (check "runtime=1、source 未设时 source 跟随开"
                (eikonal.editor.platform:platform-source-write-enabled-p))
         ;; source 显式 0：即使 runtime 开也关。
         (setf (uiop:getenv "EIKONAL_AGENT_SOURCE_WRITE") "0")
         (check "source=0 可单独关"
                (not (eikonal.editor.platform:platform-source-write-enabled-p)))
         ;; source 显式 1、runtime 关：source 仍开（分开授权）。
         (setf (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "0"
               (uiop:getenv "EIKONAL_AGENT_SOURCE_WRITE") "1")
         (check "source=1 可在 runtime 关时单独开"
                (eikonal.editor.platform:platform-source-write-enabled-p)))
    (if runtime
        (setf (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") runtime)
        (setf (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") ""))
    (if source
        (setf (uiop:getenv "EIKONAL_AGENT_SOURCE_WRITE") source)
        (setf (uiop:getenv "EIKONAL_AGENT_SOURCE_WRITE") ""))))

(format t "~&@@@ B7-PERMISSIONS checks=~d failures=~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
