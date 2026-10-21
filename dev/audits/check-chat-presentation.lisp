;;; 审计：聊天折叠行的 CLIM presentation（code/gui/clim-esa/chat-render.lisp）
;;; —— 无窗：用 raster 输出记录，只验 presentation 被记在消息对象上。
;;;
;;;   sbcl --non-interactive --load check-chat-presentation.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defparameter *presented* nil)

(let ((message (eikonal.chat:make-chat-message
                :assistant "hello"
                :kind :tool-result
                :tool-name "read")))
  (check "消息的 presentation 类型已登记"
         (not (null (eikonal.editor.base:inline-object-presentation-type message))))
  (check "类型名是 chat-message-presentation"
         (eq 'eikonal.editor.base::chat-message-presentation
             (eikonal.editor.base:inline-object-presentation-type message)))

  (eikonal.clim.raster-image:with-output-to-rgba-pattern (stream :width 400 :height 100)
    (let ((record
            (eikonal.clim:with-output-to-output-record (stream)
              (eikonal.editor.base:present-text-span message stream 10 10 200 30))))
      (eikonal.clim:map-over-output-records
       (lambda (child)
         (when (typep child 'eikonal.clim:presentation)
           (setf *presented* (eikonal.clim:presentation-object child))))
       record)))

  (check "折叠行的矩形在消息对象上留下了一条 presentation"
         (eq message *presented*)
         (format nil "~s" *presented*)))

(check "Shift+左键的 translator 已登记"
       (not (null (eikonal.clim:find-presentation-translator
                   'eikonal.editor.base::chat-message->com-describe-chat-message
                   'eikonal.editor.base::global-table))))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
