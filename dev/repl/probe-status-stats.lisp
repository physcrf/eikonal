;;; 回合结束后的统计行：字段齐全、560 像素宽的面板里不折行。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-status-stats-probe/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))
(defparameter *checks* 0)
(defparameter *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))
(defparameter *eikonal* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "status stats probe")
(loop repeat 80 until (and *eikonal* (eikonal.editor.base::frame-chat-status *eikonal*))
      do (sleep 0.5))
(sleep 2)
(let* ((session (eikonal.editor.base::frame-chat-session *eikonal*))
       (status (eikonal.editor.base::frame-chat-status *eikonal*))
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
  (let* ((text (eikonal.editor.base::chat-status-text session))
         (line (format nil " ~a" text))
         ;; 字号由 CHAT-STATUS-STATS-STYLE 按页区宽度挑：560 是编辑区开着时面板那一档。
         (narrow-style (eikonal.editor.base::chat-status-stats-style status line 560))
         (narrow-width (eikonal.clim:with-text-style (status narrow-style)
                         (eikonal.clim:stream-string-width status line)))
         (wide-style (eikonal.editor.base::chat-status-stats-style status line 1592))
         (wide-width (eikonal.clim:with-text-style (status wide-style)
                        (eikonal.clim:stream-string-width status line))))
    (check "统计行字段齐全"
           (and (search "3步" text) (search "tok/s" text)
                (search "1.5k tok" text) (search "缓存命中38%" text)
                (search "上下文19%" text) (search "18:42" text))
           text)
    (check "窄面板（560）：统计行挑一档放得下的字号，不折行"
           (<= narrow-width 560)
           (format nil "~a，宽 ~,1f，文本 ~s"
                   (eikonal.clim:text-style-size narrow-style) narrow-width line))
    (check "宽面板（1592）：统计行用最大那档（22pt 那一档，比原来的 16 大）"
           (and (= (eikonal.clim:text-style-size wide-style)
                   (eikonal.clim:text-style-size
                    eikonal.editor.base::+chat-status-stats-text-style+))
                (<= wide-width 1592))
           (format nil "~a，宽 ~,1f" (eikonal.clim:text-style-size wide-style)
                   wide-width))))
(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
