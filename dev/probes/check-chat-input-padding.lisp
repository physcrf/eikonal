;;; check-chat-input-padding.lisp --- 输入框文字离卡片边框的距离（2026-12-15）。
;;;
;;; 用户 2026-12-15：「输入框输入位置离边框距离稍微大了一点」。
;;;
;;; 输入框是卡片里的一块 document surface：卡片边框到内容窗格 5px（1px 边框 +
;;; 4px 圆角垫），内容窗格自己又套了正文留白 UI-BODY-PADDING（15px）→ 边框到字
;;; 20px。现在 CHAT-INPUT-PANE 覆盖 `DOCUMENT-SURFACE-BODY-PADDING` 成 10 个设计
;;; 像素（7px），边框到字 12px；左/上/右/下同一份留白。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(let* ((pane (make-instance 'eikonal.editor.chat:chat-input-pane))
       (body-pad (eikonal.editor.base:ui-body-padding))
       (scale eikonal.editor.base::*ui-scale*)
       (expected (round (* 10 scale)))
       (origin-x (eikonal.editor.base:document-surface-content-origin-x pane))
       (origin-y (eikonal.editor.surface::document-surface-content-origin-y 0 pane))
       (border-to-text (+ 1 eikonal.editor.chat::+chat-composer-corner-pad+ origin-x)))
  (format t "~&@@@ 参考：body-pad=~s scale=~s 期望内边距=~s 左=~s 上=~s 边框到字=~s~%"
          body-pad scale expected origin-x origin-y border-to-text)
  (check "输入框有自己的内边距（不再沿用 15px 正文留白）"
         (< origin-x body-pad)
         (format nil "origin-x=~s body-pad=~s" origin-x body-pad))
  (check "左内边距 = 10 设计像素"
         (= origin-x expected)
         (format nil "origin-x=~s expected=~s" origin-x expected))
  (check "上内边距 = 10 设计像素"
         (= origin-y expected)
         (format nil "origin-y=~s expected=~s" origin-y expected))
  (check "卡片边框到字 12px 左右（原来 20px）"
         (and (<= 8 border-to-text) (<= border-to-text 14))
         (format nil "border-to-text=~s" border-to-text))
  (check "正文面（无 pane/普通字号）留白不受影响"
         (= (eikonal.editor.base:document-surface-content-origin-x nil) body-pad)
         (format nil "~s" (eikonal.editor.base:document-surface-content-origin-x nil))))

(format t "~&@@@ CHAT-INPUT-PADDING：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ CHAT-INPUT-PADDING-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CHAT-INPUT-PADDING-FAILED~%") (uiop:quit 1)))
