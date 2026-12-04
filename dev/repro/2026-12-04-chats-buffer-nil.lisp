;;; 2026-12-04：`.eikon` 页面上按 Esc 不能往错误收件箱记一条「没有缓冲区」。
;;;
;;; 复现：tree 页面没有 buffer，`(current-buffer)` 给 NIL；ESCAPE-COMMAND 用
;;; `(chats-buffer-p (current-buffer))` 判断是不是对话清单，谓词照样拿 NIL 去问
;;; BUFFER-MODE，NO-APPLICABLE-METHOD 被 WITH-NOTED-ERRORS 吞进错误收件箱，底部
;;; 状态栏从此画红字「错误 1」。
;;;
;;;   make repro FILE=2026-12-04-chats-buffer-nil
(cl:in-package #:cl-user)

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(let ((before (eikonal.conditions:error-inbox-count)))
  (eikonal.repro:check "NIL 不是 Chats 缓冲区"
                       (null (eikonal.editor.base::chats-buffer-p nil)))
  (eikonal.repro:check "NIL 不往错误收件箱记一条"
                       (= before (eikonal.conditions:error-inbox-count))
                       (format nil "~d -> ~d" before
                               (eikonal.conditions:error-inbox-count)))

  ;; 真缓冲区照旧：模式的判断没有因为加一个 NIL 短路而失效。
  (let ((buffer (eikonal.base:make-text-buffer-from-string "x")))
    (eikonal.repro:check "普通缓冲区不是 Chats"
                         (null (eikonal.editor.base::chats-buffer-p buffer)))))
