;;; check-formula-focus-script.lisp --- 公式 scope 的 :script 单位（基 ↔ 上下标）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-formula-focus-script.lisp
;;;
;;; 合同（FM2 D3，CE3 后段）：
;;;   * formula-navigable 的 capabilities 声明 :script（连同 :token/:subexpression）；
;;;   * navigable-focus-move 的 :script 单位 :down/:forward 从基进脚本，
;;;     :up/:backward 从脚本回基，与上下键同一套显式规则；
;;;   * 移动结果把内部坐标写回 document caret；越界返回边界 :exit 且路径不动。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(eikonal.base:define-mode probe-focus-script-mode
    (:description "Probe formula focus :script unit" :lighter "PFS"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-focus-script-mode))
  '(:text.edit :inline.object :object.edit :selection :copy))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun frame-pane (frame)
  (eikonal.editor.base::document-editor-editor-pane frame))

(defun wait-session (frame)
  (wait-until (lambda ()
                (let ((pane (frame-pane frame)))
                  (and pane (eikonal.editor.surface:document-surface-session pane)
                       (eikonal.editor.surface:document-surface-layout pane))))))

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:sup #\x #\a))
                 :style :inline))
       (document (eikonal.file-io:make-tree-document
                  :nodes (list (eikonal.document:make-text-run "x")
                               (eikonal.document:make-inline-object formula)
                               (eikonal.document:make-text-run "y"))))
       (session (eikonal.base:make-document-session
                 document :backend :tree :mode probe-focus-script-mode))
       (frame (eikonal.editor.surface:open-document-session
               session :title "formula focus script")))
  (unwind-protect
       (let* ((ready (wait-session frame))
              (pane (frame-pane frame)))
         (check "formula surface 就绪" (and ready pane))
         (let* ((eikonal.clim:*application-frame* frame)
                (eikonal.math::*formula-edit-document* document)
                (view (eikonal.base:session-view-state session))
                (edit-state (eikonal.math:ensure-formula-edit-state view)))
           (eikonal.base:session-set-caret
            session (eikonal.document:make-document-position-path '(1) 0))
           (eikonal.math:formula-editor-focus edit-state formula '(0 0))
           (let* ((caret (eikonal.base:view-state-caret view))
                  (scope (eikonal.base:document-navigable-at
                          document caret :view-state view)))
             (check "formula：结构编辑活跃时位置派生 formula scope"
                    (typep scope 'eikonal.math::formula-navigable))
             (check "formula：scope 声明 :script（连同 :token/:subexpression）"
                    (let ((caps (eikonal.focus:navigable-capabilities scope)))
                      (and (member :script caps) (member :token caps)
                           (member :subexpression caps)))
                    (format nil "caps=~s"
                            (eikonal.focus:navigable-capabilities scope)))
             (check "formula：基 x 上 :script down 进指数 a（路径 (0 0) → (0 1)）"
                    (and (eikonal.focus:navigable-focus-move
                          scope caret :down :script)
                         (equal '(0 1)
                                (eikonal.math:formula-edit-state-path edit-state)))
                    (format nil "path=~s"
                            (eikonal.math:formula-edit-state-path edit-state)))
             (let ((script-caret (eikonal.base:view-state-caret view)))
               (check "formula：:script 移动把内部坐标写回 document caret"
                      (and script-caret
                           (equal '((0 1) 0)
                                  (multiple-value-list
                                   (eikonal.math::formula-internal-decode
                                    (eikonal.document:document-position-internal
                                     script-caret)))))
                      (format nil "caret=~s" script-caret))
               (check "formula：指数 a 上 :script up 回基 x"
                      (and (eikonal.focus:navigable-focus-move
                            scope script-caret :up :script)
                           (equal '(0 0)
                                  (eikonal.math:formula-edit-state-path edit-state)))
                      (format nil "path=~s"
                              (eikonal.math:formula-edit-state-path edit-state)))
               (let* ((base-caret (eikonal.base:view-state-caret view))
                      (move (eikonal.focus:navigable-focus-move
                             scope base-caret :up :script)))
                 (check "formula：基上 :script up 越界（边界 :exit、路径不动）"
                        (and move
                             (eq :exit (eikonal.focus::focus-move-boundary move))
                             (equal '(0 0)
                                    (eikonal.math:formula-edit-state-path
                                     edit-state)))
                        (format nil "boundary=~s path=~s"
                                (and move
                                     (eikonal.focus::focus-move-boundary move))
                                (eikonal.math:formula-edit-state-path
                                 edit-state))))))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.2)))

(format t "~&@@@ FOCUS-SCRIPT：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ FOCUS-SCRIPT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FOCUS-SCRIPT-FAILED~%") (uiop:quit 1)))
