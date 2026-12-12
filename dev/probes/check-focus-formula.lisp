;;; check-focus-formula.lisp --- FM2 S4c CE3：公式子环境的位置派生 scope。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-focus-formula.lisp
;;;
;;; 真 frame + session + view-state：激活结构编辑器后
;;;   * `SESSION-FOCUS-CURSOR` 的 location navigable 是 formula-navigable；
;;;   * capabilities (:token :subexpression)、identity/node-path、默认落点；
;;;   * :token 前后移动、首尾返回 :exit；
;;;   * :subexpression down/up；
;;;   * focus-state/restore 往返；
;;;   * exit 后 scope 消失、caret 落到公式后。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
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
                  (and pane (eikonal.editor.surface:document-surface-session pane))))))

(defun formula-document ()
  (let ((formula (eikonal.math:make-math-formula
                  (eikonal.math:seq #\x #\= 1) :style :inline)))
    (values (eikonal.document:make-simple-document
             :nodes (list (eikonal.document:make-text-run "x")
                          (eikonal.document:make-inline-object formula)
                          (eikonal.document:make-text-run "y")))
            formula)))

(defun same-position (a b)
  (and a b (eikonal.document:position= a b)))

(defun caret-position (session)
  (eikonal.focus:location-position
   (eikonal.focus:cursor-location (eikonal.base:session-focus-cursor session))))

(defun caret-navigable (session)
  (eikonal.focus:location-navigable
   (eikonal.focus:cursor-location (eikonal.base:session-focus-cursor session))))

(multiple-value-bind (document formula) (formula-document)
  (let* ((session (eikonal.base:make-document-session document :backend :tree))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "focus formula")))
    (unwind-protect
         (progn
           (check "frame/session 就绪" (wait-session frame))
           (let* ((pane (frame-pane frame))
                  (view-state (eikonal.base:session-view-state session))
                  (state (eikonal.math:ensure-formula-edit-state view-state)))
             (check "公式编辑状态就绪" (not (null state)))
             ;; 激活结构编辑器（测试里没有命令循环，直接绑定编辑 document）。
             (let ((eikonal.math::*formula-edit-document* document))
               (eikonal.math:formula-editor-focus state formula nil)
               (eikonal.math:formula-editor-focus-child state 0))
             (let ((navigable (caret-navigable session)))
               (check "公式内部 caret 派生 formula-navigable"
                      (typep navigable 'eikonal.math::formula-navigable)
                      (format nil "navigable=~s" (type-of navigable)))
               (check "capabilities 是 (:token :subexpression)"
                      (equal '(:token :subexpression)
                             (eikonal.focus:navigable-capabilities navigable))
                      (format nil "~s" (eikonal.focus:navigable-capabilities navigable)))
               (check "navigable-document 是根 document"
                      (eq document (eikonal.focus:navigable-document navigable)))
               (check "默认落点在公式节点上"
                      (and (eikonal.focus:navigable-default-position navigable)
                           (equalp (vector 1)
                                   (eikonal.document:document-position-path
                                    (eikonal.focus:navigable-default-position navigable)))))
               (check "formula 的 focus summary 带节点路径与只读标志"
                      (let ((summary (eikonal.focus:navigable-focus-summary
                                      navigable (caret-position session))))
                        (and (eq :formula (getf summary :kind))
                             (equalp (vector 1) (getf summary :path))
                             (null (getf summary :read-only))))
                      (format nil "~s"
                              (eikonal.focus:navigable-focus-summary
                               navigable (caret-position session))))
               (let ((snapshot (eikonal.focus:navigable-focus-state
                                navigable (caret-position session))))
                 (check "focus-state 带身份/节点路径/内部 path"
                        (and (getf snapshot :formula)
                             (equalp (vector 1) (getf snapshot :node-path))
                             (getf snapshot :path)))
                 (let ((restored (eikonal.focus:navigable-restore-focus-state
                                  navigable snapshot)))
                   (check "focus-state/restore 往返同一个位置"
                          (same-position restored (caret-position session))
                          (format nil "restored=~a" restored))))
               ;; :token 前后
               (let* ((caret (caret-position session))
                      (move (eikonal.focus:navigable-focus-move
                             navigable caret :forward :token)))
                 (check ":token forward 落到下一格、无边界"
                        (and (null (eikonal.focus:focus-move-boundary move))
                             (not (same-position
                                   (eikonal.focus:location-position
                                    (eikonal.focus:focus-move-location move))
                                   caret)))
                        (format nil "pos=~a boundary=~s"
                                (eikonal.focus:location-position
                                 (eikonal.focus:focus-move-location move))
                                (eikonal.focus:focus-move-boundary move))))
               (let* ((navigable (caret-navigable session))
                      (caret (caret-position session))
                      (move (eikonal.focus:navigable-focus-move
                             navigable caret :backward :token)))
                 (check ":token backward 回上一格"
                        (and (null (eikonal.focus:focus-move-boundary move))
                             (not (same-position
                                   (eikonal.focus:location-position
                                    (eikonal.focus:focus-move-location move))
                                   caret)))))
               ;; 首格 backward / 根 up → :exit
               (let* ((navigable (caret-navigable session))
                      (move (eikonal.focus:navigable-focus-move
                             navigable (caret-position session) :backward :token)))
                 (check "首格 :token backward 边界 :exit"
                        (eq :exit (eikonal.focus:focus-move-boundary move))
                        (format nil "boundary=~s"
                                (eikonal.focus:focus-move-boundary move))))
               ;; :subexpression：回根后 down 进第一个子式；根上 up 返回 :exit
               (eikonal.math:formula-editor-focus state formula nil)
               (let* ((before (caret-position session))
                      (navigable (caret-navigable session))
                      (move (eikonal.focus:navigable-focus-move
                             navigable before :down :subexpression))
                      (moved (eikonal.focus:location-position
                              (eikonal.focus:focus-move-location move))))
                 (check ":subexpression down 进第一个子式"
                        (and (null (eikonal.focus:focus-move-boundary move))
                             (not (same-position moved before)))
                        (format nil "before=~a moved=~a" before moved)))
               (eikonal.math:formula-editor-focus state formula nil)
               (let* ((navigable (caret-navigable session))
                      (move (eikonal.focus:navigable-focus-move
                             navigable (caret-position session) :up :subexpression)))
                 (check "根上 :subexpression up 边界 :exit"
                        (eq :exit (eikonal.focus:focus-move-boundary move))
                        (format nil "boundary=~s"
                                (eikonal.focus:focus-move-boundary move))))
               ;; exit：父 document + 公式后位置
               (let* ((navigable (caret-navigable session)))
                 (multiple-value-bind (parent exit-position)
                     (eikonal.focus:navigable-exit navigable (caret-position session))
                   (check "公式 exit 返回 document + 公式后位置"
                          (and (eq parent document)
                               (same-position
                                exit-position
                                (eikonal.document:make-document-position 2 0)))
                          (format nil "parent=~s pos=~a" (type-of parent) exit-position))))
               ;; 退出结构编辑后 scope 消失
               (eikonal.math:formula-editor-exit state)
               (check "退出公式后位置不再派生 formula scope"
                      (not (typep (caret-navigable session)
                                  'eikonal.math::formula-navigable))
                      (format nil "navigable=~s" (type-of (caret-navigable session)))))))
      (ignore-errors (eikonal.clim:frame-exit frame))
      (sleep 0.2))))

;;; ---------------------------------------------------------------------------
;;; 只读文档：同一个公式 scope 的 focus-mode 是 :read-only
;;; ---------------------------------------------------------------------------

(multiple-value-bind (document formula) (formula-document)
  (declare (ignore document))
  (let* ((read-only-document
           (eikonal.base:make-tree-document
            :read-only t
            :nodes (list (eikonal.document:make-text-run "x")
                         (eikonal.document:make-inline-object formula)
                         (eikonal.document:make-text-run "y"))))
         (view-state (eikonal.editor.api:make-view-state))
         (state (eikonal.math:ensure-formula-edit-state view-state)))
    (let ((eikonal.math::*formula-edit-document* read-only-document))
      (eikonal.math:formula-editor-focus state formula nil)
      (eikonal.math:formula-editor-focus-child state 0))
    (let* ((position (eikonal.editor.api:view-state-caret view-state))
           (scope (eikonal.base:document-navigable-at
                   read-only-document position :view-state view-state)))
      (check "只读文档里的公式 scope focus-mode 是 :read-only"
             (and (typep scope 'eikonal.math::formula-navigable)
                  (eq :read-only (eikonal.focus:navigable-focus-mode scope)))
             (format nil "scope=~s mode=~s" (type-of scope)
                     (ignore-errors (eikonal.focus:navigable-focus-mode scope)))))))

(format t "~&@@@ FOCUS-FORMULA：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ FOCUS-FORMULA-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FOCUS-FORMULA-FAILED~%") (uiop:quit 1)))
