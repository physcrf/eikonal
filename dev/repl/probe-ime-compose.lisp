;;; 输入法「合成中」（preedit）在输入框里画得出来吗 —— 活窗口探针。
;;;
;;; 真输入法的合成串没法用 XTest 合成（XTest 只送按键，不送 IME 的 preedit），所以
;;; 这里直接往 SDL2 事件队列里塞一个 **:TEXTEDITING** 事件，走的正是后端那条真路
;;; （`KEYBOARD.LISP` 的 :textediting handler → EIKONAL.CLIM:NOTE-TEXT-EDITING →
;;; 画在光标处）。跑之前先 (start-eikonal)，再 ./repl-eval.sh eikonal-tools.lisp。
;;;
;;;   ./repl-eval.sh probe-ime-compose.lisp
;;;
;;; 抓出来的 PPM 在 /tmp/ime-*.ppm（这个沙箱的 /tmp 每次调用都新，看的时候记得同一次
;;; 调用里转换/查看）。判据：合成串画在输入框光标处，且推送新合成串后画面变了。

(cl:in-package #:cl-user)

(defun probe-ime-mirror ()
  (eikonal.clim:sheet-mirror (eikonal.clim:frame-top-level-sheet *frame*)))

(defun probe-push-text-editing (text caret)
  "往 SDL2 队列里塞一个 :TEXTEDITING 事件（TEXT 是合成串，CARET 是其中光标位置）。"
  (let* ((mirror (probe-ime-mirror))
         (window-id (eikonal.sdl2.ffi.functions:sdl-get-window-id
                     (eikonal.clim.sdl2::sdl2-mirror-window mirror)))
         (size (max 1 (* 4 (length text)))))
    (plus-c:c-with ((event eikonal.sdl2.ffi:sdl-event))
      (setf (plus-c:c-ref event eikonal.sdl2.ffi:sdl-event :type)
            (eikonal.sdl2::get-event-code :textediting)
            (plus-c:c-ref event eikonal.sdl2.ffi:sdl-event :edit :window-id) window-id
            (plus-c:c-ref event eikonal.sdl2.ffi:sdl-event :edit :start) caret
            (plus-c:c-ref event eikonal.sdl2.ffi:sdl-event :edit :length) 0)
      (cffi:lisp-string-to-foreign
       text (plus-c:c-ref event eikonal.sdl2.ffi:sdl-event :edit :text plus-c:&)
       size)
      (eikonal.sdl2.ffi.functions:sdl-push-event (event plus-c:&)))))

(defun probe-ime-snapshot (path)
  (on-frame-result (lambda () (snapshot-frame path *frame*)) *frame*))

(let ((pane (eikonal.editor.base::frame-chat-input *frame*))
      (port (eikonal.clim:find-port)))
  (format t "~&@@@ chat-input-pane = ~a~%@@@ port = ~a~%" pane port)
  ;; 把字交给输入框（它会整帧重画，光标画一次因而上报它那块 sheet）。
  (on-frame-result (lambda () (eikonal.editor.base::chat-input-focus *frame*)) *frame*)
  (sleep 1)
  (probe-ime-snapshot "/tmp/ime-before.ppm")
  ;; 合成 "nihao"，输入法自己的光标在末尾。
  (probe-push-text-editing "nihao" 5)
  (sleep 1)
  (probe-ime-snapshot "/tmp/ime-nihao.ppm")
  (format t "~&@@@ note-text-editing: ~s~%"
          (multiple-value-list (eikonal.clim:text-editing-state port pane)))
  ;; 再合成一个更长的串：画面必须跟着变。
  (probe-push-text-editing "nihaoshijie" 11)
  (sleep 1)
  (probe-ime-snapshot "/tmp/ime-long.ppm")
  ;; 合成结束（空串）：画的东西必须消失。
  (probe-push-text-editing "" 0)
  (sleep 1)
  (probe-ime-snapshot "/tmp/ime-cleared.ppm")
  (format t "~&@@@ note-text-editing after clear: ~s~%"
          (multiple-value-list (eikonal.clim:text-editing-state port pane)))
  (format t "~&@@@ probe-ime-compose done~%"))
