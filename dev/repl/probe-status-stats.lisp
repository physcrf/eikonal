;;; 回合结束后的统计行：字段齐全、560 像素宽的面板里不折行。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-status-stats-probe/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t))
(defparameter *checks* 0)
(defparameter *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))
(defparameter *climacs* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *climacs* (eikonal.clim:make-application-frame 'eikonal.clim.base::climacs))
   (eikonal.clim:run-frame-top-level *climacs*))
 :name "status stats probe")
(loop repeat 80 until (and *climacs* (eikonal.clim.base::frame-chat-status *climacs*))
      do (sleep 0.5))
(sleep 2)
(let* ((session (eikonal.clim.base::frame-chat-session *climacs*))
       (status (eikonal.clim.base::frame-chat-status *climacs*))
       (usage (list :uncached-input-tokens 1200 :output-tokens 340
                    :total-tokens 1540 :cache-read-tokens 800
                    :cache-write-tokens 100)))
  (setf (eikonal.chat:chat-session-state session) :idle
        (eikonal.chat:chat-session-turn-usage session) usage
        (eikonal.chat:chat-session-turn-duration session) 45.6
        (eikonal.chat:chat-session-turn-steps session) 3
        (eikonal.chat:chat-session-turn-ended-at session)
        (encode-universal-time 0 42 18 18 10 2026)
        (eikonal.chat:chat-session-turn-context session)
        (list :used 12000 :window 64000))
  (let* ((text (eikonal.clim.base::chat-status-text session))
         (line (format nil " ~a" text))
         (width (eikonal.clim:with-text-style
                    (status eikonal.clim.base::+chat-status-stats-text-style+)
                  (eikonal.clim:stream-string-width status line))))
    (check "统计行字段齐全"
           (and (search "3步" text) (search "tok/s" text)
                (search "1.5k tok" text) (search "缓存38%" text)
                (search "上下文19%" text) (search "18:42" text))
           text)
    (check "统计行（含行首空格）在 560 像素里面不折行" (<= width 560)
           (format nil "宽 ~,1f，文本 ~s" width line))))
(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
