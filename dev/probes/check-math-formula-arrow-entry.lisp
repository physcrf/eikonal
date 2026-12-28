;;; check-math-formula-arrow-entry.lisp --- 公式左缘按右：光标要走到 d 后面。
;;;
;;; 用户 2026-12-27：文档里的行内公式 `(seq (uprt "d") #\t #\= #\δ #\t)`，光标从左边
;;; 进公式后按右，光标没有到 d 后面，只在 d 前面稍微动了一下。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-math-formula-arrow-entry.lisp
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ignore-errors (ql:quickload "eikonal.math" :silent t)))

(eikonal.base:define-mode probe-formula-arrow-entry-mode
    (:description "Probe formula arrow entry" :lighter "PA"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-formula-arrow-entry-mode))
  '(:text.edit :inline.object :object.edit :selection :copy))

(defvar *failures* 0)
(defun check (name ok detail)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[FAIL~;ok~] ~a ~a~%" ok name detail)
  (finish-output))

(defun wait-pane (frame)
  (loop repeat 200
        for pane = (eikonal.editor.base::document-editor-editor-pane frame)
        when (and pane (eikonal.editor.surface:document-surface-layout pane))
          return pane
        do (sleep 0.02)))

(handler-case
    (let* ((formula (eikonal.math:make-math-formula
                     (eikonal.math:seq (eikonal.math:upright "d") #\t #\= #\δ #\t)
                     :style :inline))
           (document (eikonal.file-io:make-tree-document
                      :nodes (list (eikonal.document:make-block
                                    :list-item
                                    (list (eikonal.document:make-text-run
                                           "The oriented element is ")
                                          (eikonal.document:make-inline-object formula)
                                          (eikonal.document:make-text-run
                                           " on the forward branch"))
                                    :attributes (list :ordered t)))))
           (session (eikonal.base:make-document-session
                     document :backend :tree :mode probe-formula-arrow-entry-mode))
           (frame (eikonal.editor.surface:open-document-session
                   session :title "formula arrow entry")))
      (unwind-protect
           (let* ((pane (wait-pane frame))
                  (view-state (eikonal.base:session-view-state session))
                  (state (eikonal.math:ensure-formula-edit-state view-state)))
             (unless pane (error "pane did not appear"))
             (let ((eikonal.clim:*application-frame* frame)
                   (eikonal.math::*formula-edit-document* document))
               ;; 光标停在对象左缘的边界位（文档位置就是对象节点，没有 internal）。
               (setf (eikonal.editor.base::view-state-caret view-state)
                     (eikonal.document:make-document-position-path (vector 0 1) 0))
               ;; 第一次右：进入公式并前进一格 —— 边界位和「d 前」是同一个像素，
               ;; 只落到函数首会看着像没动，所以应当是 d 后面（TEXT/UPRIGHT 的
               ;; 包装格路径是 (0)，offset 1）。
               (eikonal.editor.surface:document-surface-move-caret-with-object pane :right)
               (let* ((path1 (eikonal.math:formula-edit-state-path state))
                      (off1 (eikonal.math:formula-edit-state-offset state))
                      (x1 (eikonal.math::formula-caret-local-box
                           (eikonal.math::formula-edit-state-formula state) path1 off1))
                      (rect1 (eikonal.editor.surface::document-surface-caret-rect pane)))
                 (format t "~&@@@ STEP1 path=~s offset=~s caret-x=~s rect=~s~%" path1 off1 x1 rect1)
                 ;; 再右：下一格 t。
                 (eikonal.editor.surface:document-surface-move-caret-with-object pane :right)
                 (let ((path2 (eikonal.math:formula-edit-state-path state))
                       (off2 (eikonal.math:formula-edit-state-offset state))
                       (rect2 (eikonal.editor.surface::document-surface-caret-rect pane)))
                   (format t "~&@@@ STEP2 path=~s offset=~s rect=~s~%" path2 off2 rect2)
                   (check "按右直接走到 d 后面（d 格 offset 1，光标 x 在 d 之后）"
                          (and (equal path1 '(0)) (= off1 1) (and x1 (> x1 0)))
                          (format nil "path=~s offset=~s x=~s" path1 off1 x1))
                   (check "再右到下一个格 t"
                          (and (equal path2 '(1)) (zerop off2))
                          (format nil "path=~s offset=~s" path2 off2))))))
        (ignore-errors (eikonal.clim:frame-exit frame))
        (sleep 0.2)))
  (error (e)
    (incf *failures*)
    (format t "~&@@@ ERROR: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))))

(format t "~&@@@ FORMULA-ARROW-ENTRY ~a failures=~d~%"
        (if (zerop *failures*) "OK" "FAILED") *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
