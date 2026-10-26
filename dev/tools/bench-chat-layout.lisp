;;; 基准：长会话布局 / 重画（不是审计，不进 make check）。
;;;
;;;   sbcl --non-interactive --load dev/tools/bench-chat-layout.lisp
;;;
;;; 造 N 条消息，量：首次建视图、折行、第一次度量、第二次重画、追加一条后的重画。
;;; 输出是毫秒；数字随机器/字体变化，只看量级和「第二次是否显著更小」。
(cl:in-package #:cl-user)
(load (merge-pathnames "dev/bootstrap.lisp" *default-pathname-defaults*))
(handler-bind ((warning #'muffle-warning)) (ql:quickload "eikonal.editor" :silent t))
(defun ms (fn)
  (let ((t0 (get-internal-real-time)))
    (funcall fn)
    (round (* 1000 (- (get-internal-real-time) t0))
           internal-time-units-per-second)))
(let* ((frame (make-instance 'eikonal.editor.base::eikonal))
       (session (eikonal.chat:make-chat-session))
       (pane (make-instance 'eikonal.editor.base::chat-transcript-buffer-pane))
       (paragraph (format nil "~{~a ~}" (loop repeat 60 collect "这是一段用于测量长会话布局的中文正文。"))))
  (setf (eikonal.editor.base::frame-chat-session frame) session
        (eikonal.editor.base::frame-chat-buffer-pane frame) pane)
  (eikonal.clim:resize-sheet pane 900 700)
  (loop for i below (or (ignore-errors (parse-integer (uiop:getenv "EIKONAL_BENCH_MESSAGES"))) 800)
        do (eikonal.chat:chat-append-message
            session
            (if (evenp i) :user :assistant)
            (if (evenp i)
                paragraph
                (format nil "**回答 ~d**~%~a" i paragraph))
            :kind :text :final-p (oddp i)))
  (format t "=== messages=~d ===~%" (length (eikonal.chat:chat-session-messages session)))
  (format t "display: ~d ms~%"
          (ms (lambda ()
                (ignore-errors
                  (eikonal.editor.base::display-chat-transcript-document
                   frame pane)))))
  (format t "display2: ~d ms~%"
          (ms (lambda ()
                (ignore-errors
                  (eikonal.editor.base::display-chat-transcript-document
                   frame pane)))))
  (let ((view nil) (entries nil))
    (format t "build: ~d ms~%"
            (ms (lambda () (setf view (eikonal.editor.base::build-chat-transcript-buffer-view frame)))))
    (format t "entries: ~d ms~%"
            (ms (lambda () (setf entries (eikonal.editor.base::chat-transcript-buffer-entries pane view 868)))))
    (format t "entry-count: ~d~%" (length entries))
    (format t "metrics: ~d ms~%"
            (ms (lambda ()
                  (dolist (entry entries)
                    (eikonal.editor.base::chat-transcript-entry-metrics pane entry))))))
  (eikonal.chat:chat-append-message session :assistant "新的一条回答" :kind :text :final-p t)
  (setf (eikonal.editor.base::chat-transcript-buffer-view pane) nil
        (eikonal.editor.base::chat-transcript-buffer-view-stamp pane) nil)
  (format t "after-append: ~d ms~%"
          (ms (lambda ()
                (ignore-errors
                  (eikonal.editor.base::display-chat-transcript-document
                   frame pane))))))
