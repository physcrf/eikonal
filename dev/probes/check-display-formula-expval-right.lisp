;;; check-display-formula-expval-right.lisp --- 公式 (3)：光标在 b_2^† 后按右键。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-display-formula-expval-right.lisp
;;;
;;; 用户 2026-12-16：mnd.eikon 公式 (3) 里，光标在 b_2^† 后面按右直接离开数学环境了。
;;;
;;; 取 mnd.eikon 公式 (3) 的表达式：
;;;   G(t_1,t_2) = -i ⟨T b_1 b_2^†⟩
;;; 契约：
;;;   * b_2^† 是公式最后一个内容格，但外面还有 expval* 的右尖括号 ⟩：
;;;     在它后面按右先停在 expval* 组格（光标在 ⟩ 之后，仍在数学环境里）；
;;;   * 再按一次右才退出到公式右缘的边界位（光标在公式外面）；
;;;   * 再按一次右才走到下一段。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t)
  (ql:quickload "eikonal.math.quantum" :silent t))

(eikonal.base:define-mode probe-expval-right-mode
    (:description "Probe expval formula right caret" :lighter "PER"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-expval-right-mode))
  '(:text.edit :inline.object :object.edit :selection :copy))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun brief (caret)
  (format nil "i=~a o=~a int=~s side=~a x=~,2f w=~a"
          (getf caret :index) (getf caret :offset) (getf caret :internal)
          (getf caret :side) (or (getf caret :x) -1) (getf caret :width)))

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

(defun formula-three ()
  "mnd.eikon 公式 (3)：G(t_1,t_2) = -i ⟨T b_1 b_2^†⟩。"
  (eikonal.math:make-math-formula
   (eikonal.math:seq
    #\G
    (eikonal.math:delim "("
                        (eikonal.math:seq (eikonal.math:sub #\t 1) #\,
                                          (eikonal.math:sub #\t 2))
                        ")")
    #\= #\-
    #\i
    (eikonal.math.quantum:expval*
     (eikonal.math:seq
      #\T
      (eikonal.math:sub (eikonal.math:accent :hat #\b) 1)
      (eikonal.math:sup (eikonal.math:sub (eikonal.math:accent :hat #\b) 2) #\†))))
   :style :display))

(defun expval-formula-document ()
  "文字 + 行间公式 (3) + 文字。"
  (let ((formula (formula-three)))
    (values (eikonal.file-io:make-tree-document
             :nodes (list (eikonal.document:make-text-run "x")
                          (eikonal.document:make-inline-object formula)
                          (eikonal.document:make-text-run "y")))
            formula)))

(defvar *probe-frame* nil)
(defvar *probe-document* nil)

(defun probe-caret (pane)
  (let ((caret (eikonal.editor.surface:document-surface-caret pane)))
    (multiple-value-bind (x y ascent descent w)
        (eikonal.editor.surface::document-surface-caret-metrics pane)
      (declare (ignore y))
      (list :index (and caret (eikonal.document:document-position-index caret))
            :offset (and caret (eikonal.document:document-position-offset caret))
            :internal (and caret (eikonal.document:document-position-internal caret))
            :side (eikonal.editor.surface:document-surface-caret-affinity pane)
            :x x :width w
            :blank (eikonal.editor.surface:document-surface-blank-caret-width
                    pane ascent descent)))))

(defun seed-caret (session pane index offset)
  (setf (eikonal.base:view-state-caret (eikonal.base:session-view-state session))
        (eikonal.document:make-document-position index offset)
        (eikonal.editor.surface:document-surface-caret-affinity pane) nil)
  (ignore-errors (eikonal.editor.surface::document-surface-refresh pane))
  (probe-caret pane))

(defun press (pane direction)
  (let ((eikonal.clim:*application-frame* *probe-frame*)
        (eikonal.math::*formula-edit-document* *probe-document*))
    (eikonal.editor.surface:document-surface-move-caret-with-object pane direction))
  (ignore-errors (eikonal.editor.surface::document-surface-refresh pane))
  (probe-caret pane))

(defun probe-step (session pane direction)
  "按一次方向键，回 (list caret path node-text)。"
  (let ((caret (press pane direction)))
    (let* ((state (eikonal.math:formula-edit-state-of
                   (eikonal.base:session-view-state session)))
           (node (and state
                      (ignore-errors
                        (eikonal.math::formula-editor-current-node state)))))
      (list caret
            (and state (copy-list (eikonal.math::formula-edit-state-path state)))
            (and node (princ-to-string node))))))

(defun outside-p (caret path)
  "文档位置在公式节点 1 的边界上，且不在公式编辑格里（PATH 为 NIL）。"
  (and caret
       (null path)
       (= 1 (getf caret :index))
       (zerop (getf caret :offset))))

(defun dagger-p (path)
  "b_2^† 那一格：expval* 内容 seq 的 sup 的指数。"
  (equal path '(5 1 2 1)))

(defun script-cell-p (path)
  "b_2^† 的脚本格（光标在指数 † 之后、⟩ 之前）。"
  (equal path '(5 1 2)))

(defun expval-cell-p (path)
  "expval* 组格（光标在右尖括号 ⟩ 之后）。"
  (equal path '(5)))

(multiple-value-bind (document formula) (expval-formula-document)
  (declare (ignore formula))
  (let* ((session (eikonal.base:make-document-session
                   document :backend :tree :mode probe-expval-right-mode))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "expval right caret")))
    (unwind-protect
         (progn
           (setf *probe-frame* frame
                 *probe-document* document)
           (check "frame/session 就绪" (wait-session frame))
           (let* ((pane (frame-pane frame))
                  (steps nil)
                  (left (progn (seed-caret session pane 0 0)
                               (probe-step session pane :right)
                               (probe-step session pane :right)))
                  (inside (probe-step session pane :right))
                  (last-step nil)
                  (after-dagger nil)
                  (after-group nil)
                  (exit nil)
                  (next nil))
             (check "从文字按右进入行间公式：第一个编辑格是 G"
                    (and (equal (second left) '(0))
                         (null (getf (first left) :side)))
                    (format nil "~a path=~s" (brief (first left)) (second left)))
             (check "再按一次右键进入下一个格（t_1 的底）"
                    (equal (second inside) '(1 1 0 0))
                    (and (second inside)
                         (format nil "~a path=~s" (brief (first inside))
                                 (second inside))))
             ;; 逐格往右，直到离开公式内部（编辑格 PATH 变回 NIL）。
             (let ((previous (list inside nil nil)))
               (dotimes (i 40)
                 (let ((s (probe-step session pane :right)))
                   (push (cons i s) steps)
                   (cond
                     ((and (null after-dagger) (dagger-p (second previous)))
                      (setf after-dagger s))
                     ((and after-dagger (null after-group))
                      (setf after-group s)))
                   (setf previous s)
                   (unless (second s)
                     (setf exit (first s))
                     (return)))))
             (dolist (s (reverse steps))
               (let ((txt (third (cdr s))))
                 (format t "~&@@@ STEP ~2d ~a path=~s node=~a~%"
                         (car s) (brief (first (cdr s))) (second (cdr s))
                         (if (stringp txt)
                             (subseq txt 0 (min 60 (length txt)))
                             txt))))
             (finish-output)
             (check "在 b_2^† 后按右先停在脚本格 (5 1 2)（仍在数学环境里）"
                    (and after-dagger
                         (script-cell-p (second after-dagger))
                         (null (getf (first after-dagger) :side)))
                    (and after-dagger
                         (format nil "~a path=~s"
                                 (brief (first after-dagger))
                                 (second after-dagger))))
             (check "脚本格再按右停在 expval* 组格 (5)（仍在数学环境里）"
                    (and after-group
                         (expval-cell-p (second after-group))
                         (null (getf (first after-group) :side)))
                    (and after-group
                         (format nil "~a path=~s"
                                 (brief (first after-group))
                                 (second after-group))))
             (check "退出后停在公式右缘边界位（不在任何编辑格里）"
                    (and exit (= 1 (getf exit :index))
                         (zerop (getf exit :offset))
                         (eq :after (getf exit :side)))
                    (and exit (brief exit)))
             (setf next (press pane :right))
             (check "从右缘再按右键才走到下一段"
                    (and next (= 2 (getf next :index))
                         (zerop (getf next :offset))
                         (null (getf next :side)))
                    (brief next))
             (ignore-errors (eikonal.clim:frame-exit frame))))
      (sleep 0.2))))

(format t "~&@@@ EXPVal-RIGHT：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ EXPVAL-RIGHT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ EXPVAL-RIGHT-FAILED~%") (uiop:quit 1)))
