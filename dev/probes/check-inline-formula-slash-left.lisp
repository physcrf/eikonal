;;; check-inline-formula-slash-left.lisp --- 公式里裸 `/` 叶上按左必须离开该叶。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-inline-formula-slash-left.lisp
;;;
;;; 用户 2026-12-28：「光标停留在公式里 / 处，按左无法移动」（derivations.eikon：
;;; `e^{-βH_bath}/Z_B`，`/` 是一个普通 MATH-SYMBOL 叶）。
;;;
;;; 契约：
;;;   * 一个没有内容参数的 `/` 叶不是分式复合格（formula-frac-expression-p 为 NIL）；
;;;   * 焦点停在 `/` 叶上按左（算符格的两落点走完以后）必须离开这个叶，
;;;     回到它前面的叶；
;;;   * 真正的分式 (frac a b) 仍是复合格，分母末叶按右还停在分式格上。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(eikonal.base:define-mode probe-slash-left-mode
    (:description "Probe inline formula slash left" :lighter "PSL"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-slash-left-mode))
  '(:text.edit :inline.object :object.edit :selection :copy))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun probe-edit-state (formula)
  "打开含 FORMULA 的文档会话，返回公式结构编辑状态。"
  (let* ((document (eikonal.file-io:make-tree-document
                    :nodes (list (eikonal.document:make-text-run "x")
                                 (eikonal.document:make-inline-object formula)
                                 (eikonal.document:make-text-run "y"))))
         (session (eikonal.base:make-document-session
                   document :backend :tree :mode probe-slash-left-mode))
         (eikonal.math::*formula-edit-document* document)
         (view (eikonal.base:session-view-state session)))
    (eikonal.base:session-set-caret
     session (eikonal.document:make-document-position-path '(1) 0))
    (eikonal.math:ensure-formula-edit-state view)))

;;; 1. 裸 `/` 叶：它不是分式格，按左必须离开。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "a")
                                   (make-instance (quote eikonal.math::math-symbol) :arguments (list "/"))
                                   (eikonal.math:var "b"))
                 :style :inline))
       (edit-state (probe-edit-state formula))
       (node (eikonal.math::formula-node formula))
       (paths (eikonal.math::formula-content-leaf-paths node))
       (slash (second paths)))
  (check "公式叶表 = a / b"
         (equal paths '((0) (1) (2)))
         (format nil "paths=~s" paths))
  (check "裸 `/` 叶不是分式复合格"
         (not (eikonal.math::formula-editor-composite-cell-p
               (eikonal.math::formula-path-value node slash)))
         (format nil "value=~a"
                 (eikonal.math::formula-path-value node slash)))
  (eikonal.math::formula-editor-focus edit-state formula slash)
  (check "焦点落在 `/` 叶"
         (equal (eikonal.math::formula-edit-state-path edit-state) slash)
         (format nil "path=~s" (eikonal.math::formula-edit-state-path edit-state)))
  ;; 算符格先把光标在字内从右沿移到左沿（一次按键），下一次按键才跨到前一叶。
  (loop repeat 3
        while (equal (eikonal.math::formula-edit-state-path edit-state) slash)
        do (eikonal.math::formula-editor-move edit-state :left))
  (check "在 `/` 叶上按左离开该叶（焦点回到前一叶 a）"
         (equal (eikonal.math::formula-edit-state-path edit-state) '(0))
         (format nil "path=~s startp=~s"
                 (eikonal.math::formula-edit-state-path edit-state)
                 (eikonal.math::formula-edit-state-atom-caret-start-p edit-state))))

;;; 2. 真分式仍是复合格：分母末叶按右停在分式格上。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:frac (eikonal.math:var "a")
                                                      (eikonal.math:var "b"))
                                   (eikonal.math:var "+")
                                   (eikonal.math:var "c"))
                 :style :inline))
       (edit-state (probe-edit-state formula))
       (node (eikonal.math::formula-node formula))
       (paths (eikonal.math::formula-content-leaf-paths node))
       (frac-path '(0)))
  (check "真分式的根有内容参数（不是裸 `/` 叶）"
         (let ((value (eikonal.math::formula-path-value node frac-path)))
           (and (eikonal.math::formula-tree-p value)
                (rest (eikonal.math::formula-content-argument-indices value))))
         (format nil "frac=~a" (eikonal.math::formula-path-value node frac-path)))
  (eikonal.math::formula-editor-focus edit-state formula (second paths))
  (eikonal.math::formula-editor-move edit-state :right)
  (check "真分式：分母末叶按右停在分式格"
         (equal (eikonal.math::formula-edit-state-path edit-state) frac-path)
         (format nil "path=~s paths=~s"
                 (eikonal.math::formula-edit-state-path edit-state) paths)))

(format t "~&@@@ SLASH-LEFT：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ SLASH-LEFT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ SLASH-LEFT-FAILED~%") (uiop:quit 1)))
