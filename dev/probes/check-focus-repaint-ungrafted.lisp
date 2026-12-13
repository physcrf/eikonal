;;; check-focus-repaint-ungrafted.lisp --- 2026-12-13: 未 graft 的文档窗格不重画。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-focus-repaint-ungrafted.lisp
;;;
;;; 聊天列收起/切换布局后，焦点切换的 OLD/NEW pane 可能已经离开布局（未 graft）。
;;; DOCUMENT-SURFACE-REPAINT-FOCUS-PANE 不能在它上面调 DOCUMENT-SURFACE-REFRESH：
;;; 那会直接报「Sheet ... is not grafted」，命令在重画里崩掉，聊天面板被关。
;;; 这里用一个没接进布局的 document-surface-pane 钉住契约。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames ".scratch/probe-state/"
                                   (uiop:getcwd))))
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

(let* ((pane (make-instance 'eikonal.editor.surface:document-surface-pane))
       (decision nil)
       (condition nil))
  (check "新建的文档窗格未 graft"
         (not (eikonal.clim:sheet-grafted-p pane))
         (format nil "grafted=~s" (eikonal.clim:sheet-grafted-p pane)))
  (handler-case
      (setf decision
            (eikonal.editor.surface::document-surface-repaint-focus-pane pane))
    (error (c) (setf condition c)))
  (check "未 graft 的文档窗格不报错"
         (null condition)
         (and condition (format nil "~a" condition)))
  (check "未 graft 时答 :PANE（无事可画，交回调用方）"
         (eq decision :pane)
         (format nil "decision=~s" decision)))

(format t "~&@@@ 未 graft 焦点重画探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ FOCUS-REPAINT-UNGRAFTED-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FOCUS-REPAINT-UNGRAFTED-FAILED~%") (uiop:quit 1)))
