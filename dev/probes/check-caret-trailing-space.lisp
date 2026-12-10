;;; 行尾空白的停靠几何（手动探针，不进 make test）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-caret-trailing-space.lisp
;;;
;;; 用户 2026-12-10 报「光标在聊天输入框按空格无响应，要再输入才会体现，但多次空格只显示
;;; 一个」：空格进了文档，光标停在行尾不动，再打一个可见字符才整段跳过去。原因在排版层 ——
;;; 成行时行尾空白盒被裁进 `LINE-BOX-TRAILING`，而 CM3 T2 的内容行几何只认
;;; `CONTENT-LINE-BOXES`，被裁掉的空白里的缝隙一律落回「行尾」。
;;;
;;; 这个探针在真实的 document surface 上连打空格（每个空格每次插入都单独记一次），
;;; 断言光标像素一格一格往右走，并且在两种行形态下都成立：
;;;   1. 行尾空白自成一段（"ab" + 三个空格，输入框里打字的形态）；
;;;   2. 整行只有空白（空输入框里只按空格）。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun wait-until (predicate &key (seconds 5))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun caret-x (pane)
  "PANE 光标的窗格 X；量不出来给 NIL。"
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (document (and session (eikonal.base:session-document session)))
         (caret (and document (eikonal.editor.surface:document-surface-caret pane)))
         (layout (and document (eikonal.editor.surface:document-surface-layout pane))))
    (when (and caret layout)
      (eikonal.editor.surface:document-surface-caret-pixels
       pane layout
       (eikonal.document:document-position-index caret)
       (eikonal.document:document-position-offset caret)))))

(defun insert-string (pane text)
  "把 TEXT 逐个字符插到光标处，每插一个都走「编辑之后」的收尾。"
  (let* ((session (eikonal.editor.surface:document-surface-session pane)))
    (loop for character across text
          do (let ((position (eikonal.editor.surface:document-surface-caret pane)))
               (eikonal.base:session-edit
                session :insert-text
                :range (eikonal.document:make-document-range position position)
                :nodes (string character))
               (eikonal.editor.surface:document-surface-invalidate-layout pane)
               (eikonal.editor.surface:document-surface-sync-buffer-point pane)
               (eikonal.editor.surface:document-surface-request-refresh pane)))))

(defun probe (label prefix spaces)
  "打 PREFIX，再打 SPACES 个空格；返回每个空格之后的光标 X 表。"
  (let* ((buffer (eikonal.base:make-text-buffer-from-string ""))
         (session (eikonal.base:make-buffer-document-session buffer))
         (frame (eikonal.editor.surface:open-document-session session :title label)))
    (unwind-protect
         (progn
           (check (format nil "~a：surface 就绪" label)
                  (wait-until (lambda ()
                                (and (eikonal.editor.base::document-editor-editor-pane frame)
                                     (caret-x (eikonal.editor.base::document-editor-editor-pane frame))))))
           (let ((pane (eikonal.editor.base::document-editor-editor-pane frame)))
             (insert-string pane prefix)
             (let* ((start (caret-x pane))
                    (steps (loop repeat spaces
                                 collect (progn (insert-string pane " ") (caret-x pane))))
                    (monotone (loop for a = start then b
                                    for b in steps
                                    always (and a b (> b a)))))
               (format t "~&--- ~a 起点 x=~a 每格 = ~s~%" label start steps)
               (check (format nil "~a：每个空格都把光标推右" label) monotone
                      (format nil "x=~a → ~s" start steps))
               steps)))
      (ignore-errors (eikonal.clim:frame-exit frame))
      (sleep 0.2))))

(probe "行尾空白自成一段" "ab" 3)
(probe "整行只有空白" "" 3)

(format t "~&@@@ 行尾空白光标探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
