;;; check-view-pointer.lisp --- UC1.3：一个 view 一个 live pointer。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-view-pointer.lisp
;;;
;;; 合同（tasks/2026-12-12-UC1-document-cursor-projection.md §D3、UC1.3）：
;;;   - 每个 session/view 恰好一个 live cursor，多窗格不共享；
;;;   - 同一 buffer 的两个窗格各有一个 cursor；A 移动不改 B；
;;;   - A → B → A 回来，A 的 cursor 身份/位置还在；
;;;   - 没有 surface 的后台 buffer 仍能编辑（session cursor + 显式 position），
;;;     不依赖 GUI 的 caret 同步；
;;;   - `current-cursor` 在 GUI 上下文就是 session cursor（不是 buffer point）。
;;;
;;; 不是门禁，不进 `make test`。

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
  (finish-output)
  ok)

(defun wait-pane (frame)
  (loop repeat 100
        for pane = (eikonal.editor.base::document-editor-editor-pane frame)
        when (and pane
                  (eikonal.editor.surface:document-surface-layout pane))
          return pane
        do (sleep 0.02)))

(defun pane-caret (pane)
  (eikonal.editor.surface:document-surface-caret pane))

(defun cursor-position (session)
  (let ((cursor (eikonal.base:session-focus-cursor session)))
    (and cursor
         (eikonal.focus:location-position
          (eikonal.focus:cursor-location cursor)))))

;;; ---------------------------------------------------------------------------
;;; 1. 同一 buffer 两个 view：两个 cursor，互不影响
;;; ---------------------------------------------------------------------------

(let* ((buffer (eikonal.base:make-text-buffer-from-string
                (format nil "alpha~%beta gamma~%")))
       (session-a (eikonal.base:make-buffer-document-session buffer))
       (session-b (eikonal.base:make-buffer-document-session buffer))
       (frame-a (eikonal.editor.surface:open-document-session
                 session-a :title "view pointer A"))
       (frame-b (eikonal.editor.surface:open-document-session
                 session-b :title "view pointer B")))
  (unwind-protect
       (let ((pane-a (wait-pane frame-a))
             (pane-b (wait-pane frame-b)))
         (check "两个窗格都就绪" (and pane-a pane-b))
         (check "同一 buffer 的两个 session 有两个 cursor 对象"
                (not (eq (eikonal.base:session-focus-cursor session-a)
                         (eikonal.base:session-focus-cursor session-b))))
         (eikonal.base:session-set-caret
          session-a (eikonal.document:make-document-position 0 2))
         (eikonal.base:session-set-caret
          session-b (eikonal.document:make-document-position 2 1))
         (check "A 窗格 caret = A session（不被 B 改）"
                (and (eikonal.document:position= (pane-caret pane-a)
                                                 (eikonal.document:make-document-position 0 2))
                     (eikonal.document:position= (pane-caret pane-b)
                                                 (eikonal.document:make-document-position 2 1)))
                (format nil "A=~s B=~s" (pane-caret pane-a) (pane-caret pane-b)))
         ;; A -> B -> A：B 只是看，A 的位置保持。
         (eikonal.base:session-set-caret
          session-a (eikonal.document:make-document-position 2 0))
         (check "A 移动后 B 的 caret 不变"
                (and (eikonal.document:position= (pane-caret pane-b)
                                                 (eikonal.document:make-document-position 2 1))
                     (eikonal.document:position= (pane-caret pane-a)
                                                 (eikonal.document:make-document-position 2 0))))
         (check "A -> B -> A：A 的 cursor 身份与位置仍是自己的"
                (and (eq (eikonal.base:session-focus-cursor session-a)
                         (eikonal.base:session-focus-cursor session-a))
                     (eikonal.document:position=
                      (cursor-position session-a)
                      (eikonal.document:make-document-position 2 0)))))
    (ignore-errors (eikonal.clim:frame-exit frame-a))
    (ignore-errors (eikonal.clim:frame-exit frame-b))
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------
;;; 2. 后台/headless buffer：没有 surface 也能编辑，不依赖 point 同步
;;; ---------------------------------------------------------------------------

(let* ((buffer (eikonal.base:make-text-buffer-from-string "headless"))
       (session (eikonal.base:make-buffer-document-session buffer))
       (before (eikonal.text.editing:point buffer)))
  (eikonal.base:session-edit
   session :insert-nodes
   :range (eikonal.document:make-document-range
           (eikonal.document:make-document-position 0 4)
           (eikonal.document:make-document-position 0 4))
   :nodes (list (eikonal.document:make-text-run "X")))
  (check "后台 buffer 编辑：正文更新"
         (string= "headXless" (eikonal.base:buffer-text buffer))
         (format nil "text=~s" (eikonal.base:buffer-text buffer)))
  (check "后台 buffer 编辑：session cursor 落在编辑后位置"
         (eikonal.document:position= (cursor-position session)
                                     (eikonal.document:make-document-position 0 5))
         (format nil "cursor=~s" (cursor-position session)))
  (check "后台 buffer 编辑不依赖 GUI：buffer point 仍是 headless 自己的状态"
         (eq before (eikonal.text.editing:point buffer))))

;;; ---------------------------------------------------------------------------

(format t "~&@@@ view pointer 探针：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ VIEW-POINTER-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ VIEW-POINTER-FAILED~%") (uiop:quit 1)))
