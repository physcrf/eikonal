;;; 审计：eikonal.math 的导出边界。
;;;
;;;   sbcl --non-interactive --load check-api-exports.lisp
;;;
;;; P1.6 的第一步：给导出面加护栏，并确认 MI1 遗留的五个结构 helper 已从
;;; external 面移除（函数仍在包内，供旧调用/测试按需使用）。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.math"))


(defparameter *required-public*
  '(eikonal.math:formula
    eikonal.math:make-formula
    eikonal.math:make-formula-from-box
    eikonal.math:make-math-formula
    eikonal.math:formula-expression
    eikonal.math:formula-box
    eikonal.math:formula-size
    eikonal.math:formula-edit-state
    eikonal.math:ensure-formula-edit-state
    eikonal.math:current-formula-edit-state
    eikonal.math:formula-editor-focus
    eikonal.math:formula-editor-visible-p
    eikonal.math:formula-edit-state-formula
    eikonal.math:formula-edit-state-path
    eikonal.math:formula-edit-state-offset
    eikonal.math:empty
    eikonal.math:text
    eikonal.math:upright
    eikonal.math:operator
    eikonal.math:fence
    eikonal.math:node->latex
    eikonal.math:formula->latex
    eikonal.math:latex-string->node
    eikonal.math:node->mathml
    eikonal.math:formula->mathml
    eikonal.math:mathml-string->node
    eikonal.math:formula-break-pieces
    eikonal.math:formula-label
    eikonal.math:formula-number
    eikonal.math:ref
    eikonal.math:number-formulas
    eikonal.math:number-document-formulas)
  "Symbols the rest of the workbench and the documented formula API rely on.")

(defparameter *must-be-internal*
  '(eikonal.math::formula-editor-append-factor
    eikonal.math::formula-editor-open-fence
    eikonal.math::formula-editor-close-fence
    eikonal.math::formula-editor-double-bar-fence
    eikonal.math::formula-editor-postfix)
  "MI1 helpers the incremental engine replaced; no external consumer.")

(defparameter *internal-namespace*
  '(eikonal.math::formula-content-argument-indices
    eikonal.math::formula-edit-state-redo-stack
    eikonal.math::formula-editor-clear-cell
    eikonal.math::formula-editor-delete-empty-fence
    eikonal.math::formula-editor-reset-typing
    eikonal.math::formula-editor-wrap-at
    eikonal.math::formula-editor-wrap-selection-binary
    eikonal.math::formula-editor-wrap-selection-fence
    eikonal.math::formula-empty-slot
    eikonal.math::formula-empty-slot-paths
    eikonal.math::formula-node-index-in
    eikonal.math::formula-path-less-p
    eikonal.math::formula-path-string
    eikonal.math::formula-restore-expression
    eikonal.math::formula-scale-for-stream
    eikonal.math::formula-structure-closing-character-p
    eikonal.math::formula-structure-opening-character-p
    eikonal.math::formula-structure-operator-kind
    eikonal.math::formula-typed-identifier
    eikonal.math::formula-from-sibling
    eikonal.math::draw-tex-box
    eikonal.math::formula-editor-focus-next)
  "Implementation helpers reachable through EIKONAL.MATH.INTERNAL.")

(defun external-p (symbol)
  (eq (nth-value 1 (find-symbol (symbol-name symbol)
                                (symbol-package symbol)))
      :external))

(let ((missing (remove-if #'external-p *required-public*)))
  (check "文档化的公共 API 仍在 external 面"
         (null missing)
         (format nil "missing=~s" missing)))

(let ((still-external (remove-if-not #'external-p *must-be-internal*)))
  (check "MI1 遗留 helper 不再是 external"
         (null still-external)
         (format nil "still external=~s" still-external)))

(let ((count (loop for symbol being the external-symbols of :eikonal.math
                   count symbol)))
  ;; 238 里含 2026-11-27 基本命令库（MATH-COMMAND 与 12 个配套导出）、
  ;; EX4.2 的 *LATEX-SYMBOL-STYLE* / *LATEX-ASCII-SYMBOL-WARNINGS*、
  ;; MI3.4 的 *FORMULA-AUTO-FUNCTION-TEMPLATES-P* 开关、P7 的
  ;; NODE->LATEX / FORMULA->LATEX / LATEX-STRING->NODE / NODE->MATHML /
  ;; FORMULA->MATHML / MATHML-STRING->NODE、L5 的 FORMULA-BREAK-PIECES，以及
  ;; 编号/标签的 FORMULA-LABEL / FORMULA-NUMBER、引用的 REF，以及文档级
  ;; NUMBER-FORMULAS / NUMBER-DOCUMENT-FORMULAS，以及 MC2 P1 的
  ;; FORMULA-CELL-BOX / FORMULA-INK-BOX / FORMULA-CELL-INDEX /
  ;; FORMULA-CELL-PATHS；AT1.2 的 ARRAY*；AT1.4 的 GRID-CELL。
  ;; 2026-12-15 字体：MATH-ALPHABET + MATHBB/BB + MATHCAL/CAL +
  ;; MATHFRAK/FRAK + MATHBF/BF + BM + BOLD-SYMBOL 共 +11。
  ;; 同时删掉核心 TR 别名（trace 归 EIKONAL.MATH.QUANTUM），共 -1。
  ;; 2026-12-15 TeXmacs 数学键：FORMULA-NEGATE / FORMULA-ABOVE /
  ;; FORMULA-BELOW 三个用户命令共 +3。
  (check "导出数不超过当前基线（新增导出要显式更新本审计）"
         ;; 2026-12-04 方言：op/lim/app/uprt/spc + 常用算符别名（sin…ker）共 +21。
         (<= count 273)
         (format nil "count=~d" count)))

(let ((missing
        (remove-if (lambda (symbol)
                     (eq (nth-value 1 (find-symbol (symbol-name symbol)
                                                   :eikonal.math.internal))
                         :external))
                   *internal-namespace*)))
  (check "实现辅助经 EIKONAL.MATH.INTERNAL 显式可达"
         (null missing)
         (format nil "missing=~s" missing)))

(format t "~&@@@ 导出边界检查数 = ~a，失败数 = ~a~%@@@ DONE~%"
        (- *checks* *failures*) *failures*)
(finish-output)
