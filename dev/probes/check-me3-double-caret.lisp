;;; check-me3-double-caret.lisp --- ME3: is a second document caret painted
;;; while a focused formula draws its own structural caret?
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-me3-double-caret.lisp
;;;
;;; Ticket 20261228-205526: entering math mode left an extra caret at the line's
;;; right edge.  The formula draws its structural caret in DRAW-INLINE-OBJECT;
;;; the surface must suppress its :caret decoration while the caret is inside
;;; the focused formula.  This probe checks the observable decoration layer.
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(eikonal.base:define-mode probe-me3-double-caret-mode
    (:description "ME3 double caret probe" :lighter "M3D")
  nil)

(defmethod eikonal.base:mode-document-capabilities
    ((mode probe-me3-double-caret-mode))
  (declare (ignore mode))
  '(:text.edit :inline.object :object.edit :selection :copy))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name
          (and (not ok) detail))
  (finish-output))

(defun frame-pane (frame)
  (eikonal.editor.base::document-editor-editor-pane frame))

(defun wait-for-pane (frame)
  (loop repeat 300
        for pane = (frame-pane frame)
        when (and pane (eikonal.editor.surface:document-surface-layout pane))
          return pane
        do (sleep 0.02)))

(defun caret-decorations (pane)
  (remove-if-not (lambda (decoration)
                   (eq (eikonal.clim:decoration-role decoration) :caret))
                 (eikonal.clim:pane-decorations pane)))

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "a") #\=
                                   (eikonal.math:var "b"))))
       (document (eikonal.file-io:make-tree-document
                  :nodes (list (eikonal.document:make-text-run "x")
                               (eikonal.document:make-inline-object formula))))
       (session (eikonal.base:make-document-session
                 document :backend :tree
                 :mode (eikonal.base:find-mode "probe-me3-double-caret-mode")))
       (frame (eikonal.editor.surface:open-document-session
               session :title "ME3 double caret")))
  (unwind-protect
       (let ((pane (wait-for-pane frame)))
         (check "frame/session/pane 就绪" (not (null pane)))
         (when pane
           (let* ((state (eikonal.math:ensure-formula-edit-state
                          (eikonal.base:session-view-state session)))
                  (eikonal.math::*formula-edit-document* document))
             (setf (eikonal.math:formula-edit-state-formula state) formula
                   (eikonal.math:formula-edit-state-node-index state) 1)
             ;; The formula is the last item on the line and the caret is on
             ;; its rightmost leaf: the exact "行末/最右侧" scenario.
             (eikonal.math:formula-editor-focus state formula '(2) 1)
             (eikonal.editor.surface:document-surface-refresh pane)
             (let* ((caret (eikonal.editor.surface:document-surface-caret pane))
                    (decorations (caret-decorations pane)))
               (check "公式获得结构焦点时文档光标在公式内部"
                      (and caret
                           (eikonal.document:document-position-internal caret))
                      (format nil "caret=~s" caret))
               (check "文档层不再额外画一根 :caret 装饰（由公式自绘）"
                      (null decorations)
                      (format nil "decorations=~d" (length decorations)))))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.3)))

(format t "~&@@@ ME3-DOUBLE-CARET：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
