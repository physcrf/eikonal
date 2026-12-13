;;; 聊天包里的 `*FONT-SIZE*` 必须是 `EIKONAL.EDITOR.BASE:*FONT-SIZE*` 本身。
;;;
;;; 回归现场（用户 2026-12-13 的终端）：每画一次 CHAT-STATUS-PANE 就报
;;;   重画窗格 CHAT-STATUS-PANE: The variable EIKONAL.EDITOR.CHAT::*FONT-SIZE* is unbound.
;;; 原因是 chat-packages.lisp 的 `:import-from #:eikonal.editor.base` 里没有 `*FONT-SIZE*`，
;;; 于是 chat 包里第一次读到它时就内建了一个同名符号，值是未绑定。base 其实一直是
;;; `:EXTERNAL` 的 —— 少的是这一行导入。
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(ql:quickload "eikonal.editor" :silent t)

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~a ~a~@[  ~a~]~%" (if ok "通过" "失败") name detail)
  (finish-output))

(defun probe ()
  (let ((sym (find-symbol "*FONT-SIZE*" :eikonal.editor.chat)))
    (check "chat 包里的 *FONT-SIZE* 就是 base 那个符号"
           (eq sym 'eikonal.editor.base:*font-size*)
           (format nil "~s" sym))
    ;; IMPORT 进来的符号在 chat 包里是 `:INTERNAL`（present），不是 `:EXTERNAL`；
    ;; 判据是它的 home package，而不是可见状态。
    (check "它的 home package 是 EIKONAL.EDITOR.BASE"
           (eq (symbol-package sym) (find-package :eikonal.editor.base))
           (format nil "~s" (and sym (symbol-package sym))))
    (check "它是已绑定的（重画状态条会读它）"
           (and sym (boundp sym))
           (format nil "值 = ~a" (and sym (boundp sym) (symbol-value sym))))
    ;; 读它等价于读 base 的值：状态条的字号必须跟着缩放走。
    (check "它的值跟 base 的一致"
           (and sym (boundp sym) (eql (symbol-value sym) eikonal.editor.base:*font-size*))
           (format nil "~a vs ~a" (and sym (boundp sym) (symbol-value sym))
                   eikonal.editor.base:*font-size*))
    (check "base 仍然导出它"
           (eq (nth-value 1 (find-symbol "*FONT-SIZE*" :eikonal.editor.base)) :external)
           "EIKONAL.EDITOR.BASE:*FONT-SIZE*")))

(handler-case (probe)
  (error (condition)
    (incf *failures*)
    (format t "~&@@@ 失败 探针自身中断  ~a~%" condition)))

(format t "~&@@@ 聊天包字号变量探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ CHAT-FONT-SIZE-OK~%") (finish-output) (uiop:quit 0))
    (progn (format t "~&@@@ CHAT-FONT-SIZE-FAILED~%") (finish-output) (uiop:quit 1)))
