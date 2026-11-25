;;; 审计：CP3 公式 presentation（P0/P1：子式记录、handle、describe/copy）。
;;;
;;;   sbcl --non-interactive --load dev/audits/check-formula-presentation.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defun make-formula-document ()
  (let ((*package* (find-package :eikonal.math)))
    (eikonal.document:make-simple-document
     :nodes (list (eikonal.document:make-text-run "before ")
                  (eikonal.document:make-inline-object
                   (eikonal.math:make-math-formula
                    (eikonal.math:frac (eikonal.math:plus 'x 1) 'y)))
                  (eikonal.document:make-line-break)))))

(defun display-layout (document width)
  "Typeset DOCUMENT with the surface's display-formula paragraph style."
  (let (layout)
    (eikonal.clim.extensions:with-output-to-drawing-stream
        (stream :raster :pattern :width 600 :height 300 :recording-p t)
      (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
             (eikonal.editor.base::*document-surface-style-stream* stream))
        (setf layout
              (eikonal.typesetting:typeset-document
               document metrics :width width
               :style-context
               #'eikonal.editor.base::document-surface-style-context
               :paragraph-style
               #'eikonal.editor.base::document-surface-default-paragraph-style))))
    layout))

(defun collect-segments (document)
  (let (layout segments)
    (eikonal.clim.extensions:with-output-to-drawing-stream
        (stream :raster :pattern :width 600 :height 300 :recording-p t)
      (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
             (eikonal.editor.base::*document-surface-style-stream* stream))
        (setf layout (eikonal.typesetting:typeset-document
                      document metrics :width 560
                      :style-context
                      #'eikonal.editor.base::document-surface-style-context))
        (let ((eikonal.editor.base::*presentation-segments* nil)
              (eikonal.editor.base::*collect-presentation-segments-p* t)
              (eikonal.editor.base::*presentation-document* document)
              (eikonal.editor.base::*presentation-handle-cache*
                (make-hash-table :test #'equalp)))
          (eikonal.editor.base:paint-typeset-layout layout stream :x 12 :y 20)
          (setf segments (nreverse eikonal.editor.base::*presentation-segments*)))))
    (values segments layout)))

(let* ((document (make-formula-document))
       (segments nil)
       (layout nil))
  (multiple-value-setq (segments layout) (collect-segments document))
  (let* ((formula-segments (remove-if-not (lambda (s) (eq (first s) :math-formula))
                                          segments))
         (sub-segments (remove-if-not (lambda (s) (eq (first s) :formula-subexpression))
                                      segments))
         (operator-segments (remove-if-not (lambda (s) (eq (first s) :formula-operator))
                                           segments))
         (paths (mapcar (lambda (s)
                          (getf (eikonal.presentation:presentation-handle-parameters
                                 (second s))
                                :internal-path))
                        sub-segments)))
    (check "公式整体只记一条 :math-formula" (= 1 (length formula-segments)))
    (check "公式整体路径是 document 的 #(1)"
           (equalp #(1) (eikonal.presentation:presentation-handle-path
                         (second (first formula-segments)))))
    (check "子式记录 4 条（frac 分子/分子两项/分母）"
           (= 4 (length sub-segments))
           (format nil "paths=~s" paths))
    (check "子式 internal path 与表达式结构一致"
           (equal (sort (copy-list paths) #'< :key #'length)
                  '((0) (1) (0 0) (0 1))))
    (check "每条子式 handle 都能解析到 inline-object"
           (every (lambda (s)
                    (eikonal.presentation:presentation-handle-resolve (second s)))
                  sub-segments))
    (check "子式 handle 的 kind 是 :formula-subexpression"
           (every (lambda (s)
                    (eq :formula-subexpression
                        (eikonal.presentation:presentation-handle-kind (second s))))
                  sub-segments))
    (check "子式 kind 已登记类型并能做 CLIM 子类型判断"
           (and (eq 'eikonal.math::formula-subexpression
                    (eikonal.presentation:presentation-type-for-kind
                     :formula-subexpression))
                (eikonal.presentation:presentation-kind-subtype-p
                 :formula-subexpression :math-formula)
                (eikonal.presentation:presentation-kind-subtype-p
                 :formula-operator :formula-subexpression)))
    (check "对象内部 kind 被标成 object-internal"
           (and (eikonal.presentation:presentation-kind-object-internal-p
                 :formula-subexpression)
                (eikonal.presentation:presentation-kind-object-internal-p
                 :formula-operator)
                (not (eikonal.presentation:presentation-kind-object-internal-p
                      :math-formula))))
    (check "inline-object 节点的 presentation kind 是 :math-formula"
           (eq :math-formula
               (eikonal.presentation:node-presentation-kind
                (eikonal.document:document-node-at document 1))))
    (check "公式子盒几何都在公式盒矩形内"
           (let* ((formula (second (first formula-segments)))
                  (fx1 (third (first formula-segments)))
                  (fy1 (fourth (first formula-segments)))
                  (fx2 (fifth (first formula-segments)))
                  (fy2 (sixth (first formula-segments))))
             (declare (ignore formula))
             (every (lambda (s)
                      (and (<= fx1 (third s)) (<= (fifth s) fx2)
                           (<= fy1 (fourth s)) (<= (sixth s) fy2)))
                    sub-segments)))
    (check "分子里的 + 被识别成 :formula-operator"
           (let ((segment (first operator-segments)))
             (and (= 1 (length operator-segments))
                  segment
                  (equal '(0 :operator) (getf
                                       (eikonal.presentation:presentation-handle-parameters
                                        (second segment))
                                       :internal-path))
                  (string= "+" (getf
                                (eikonal.presentation:presentation-handle-parameters
                                 (second segment))
                                :operator)))))
    (check "算子 handle 解析到 inline-object，类型是 formula-operator"
           (let* ((handle (second (first operator-segments)))
                  (node (eikonal.presentation:presentation-handle-resolve handle)))
             (and node
                  (eq :formula-operator
                      (eikonal.presentation:presentation-handle-kind handle))
                  (eq 'eikonal.math::formula-operator
                      (eikonal.presentation:presentation-type-for-kind
                       :formula-operator)))))
    (check "算子段有正的高度（CHAR 用字体度量，不是 0）"
           (let ((segment (first operator-segments)))
             (> (- (sixth segment) (fourth segment)) 0)))
    (check "子式路径 (0) 的值是 (+ x 1)"
           (let ((handle (second (find-if
                                  (lambda (s)
                                    (equal (getf
                                            (eikonal.presentation:presentation-handle-parameters
                                             (second s))
                                            :internal-path)
                                           '(0)))
                                  sub-segments))))
             (let* ((node (eikonal.presentation:presentation-handle-resolve handle))
                    (formula (eikonal.document:node-object node))
                    (value (eikonal.math::formula-path-value
                            (eikonal.math:formula-expression formula) '(0))))
               (and (consp value) (eq '+ (first value))))))
    (check "formula-copy-subexpression-at 把表达式放进 kill ring"
           (let* ((handle (second (first sub-segments)))
                  (node (eikonal.presentation:presentation-handle-resolve handle))
                  (target (list :node node :handle handle
                                :internal-path
                                (getf (eikonal.presentation:presentation-handle-parameters
                                       handle)
                                      :internal-path))))
             (eikonal.math::formula-copy-subexpression-at target)
             (let ((text (eikonal.editor.api:clipboard-current-text)))
               (and (stringp text) (search "X" text)))))
    (check "公式盒参与版面（不是纯文本）"
           ;; The formula may be wrapped onto its own line by the current
           ;; greedy breaker; the assertion is about the object box existing in
           ;; the layout, not about which line it landed on.
           (let* ((boxes (loop for line across (eikonal.typesetting:layout-lines layout)
                               append (eikonal.typesetting:line-box-boxes line)))
                  (box (find-if (lambda (b)
                                  (typep b 'eikonal.editor.base::typeset-object-box))
                                boxes)))
             (and box (typep (eikonal.editor.base::typeset-object-box-object box)
                             'eikonal.math:formula))))))

;; ---------------------------------------------------------------------------
;; 安全/失效：不存在的子式路径不能被接受
(let* ((*package* (find-package :eikonal.math))
       (document (make-formula-document))
       (node (eikonal.document:document-node-at document 1))
       (formula (eikonal.document:node-object node)))
  (check "不存在的子式路径不投影 kind"
         (null (eikonal.presentation:inline-object-sub-box-presentation-kind
                formula '(99))))
  (multiple-value-bind (handle message)
      (eikonal.editor.base::%accept-object-internal-handle
       document "1:99" :formula-subexpression)
    (check "键盘输入不存在的子式路径被拒绝"
           (and (null handle) (stringp message)))))

;; 安全：replace 的 Lisp 字符串不能执行 #.
(let* ((*package* (find-package :eikonal.math))
       (document (make-formula-document))
       (node (eikonal.document:document-node-at document 1))
       (target (list :node node :internal-path '(0))))
  (check "formula-replace 不执行 #."
         (handler-case
             (progn (eikonal.math::formula-replace target "#.(+ 1 2)")
                    nil)
           (error () t))))

;; CP3c：函数名算子（sin）也来自额外盒协议
(let ((*package* (find-package :eikonal.math)))
  (let* ((formula (eikonal.math:make-math-formula
                   (eikonal.math:application 'sin 'x)))
         (boxes (eikonal.presentation:inline-object-extra-presentation-boxes
                 formula)))
    (check "sin 作为 :formula-operator 被识别，路径是 (:OPERATOR)"
           (let ((entry (first boxes)))
             (and (= 1 (length boxes))
                  (eq :formula-operator (getf entry :kind))
                  (equal '(:operator) (getf entry :source))
                  (string= "sin" (getf (getf entry :parameters) :operator))
                  (> (eikonal.typesetting:box-width (getf entry :box)) 0))))))

;; P2：wrap / replace / undo（headless session）
;; ---------------------------------------------------------------------------

(let* ((document (make-formula-document))
       (session (eikonal.base:make-document-session
                 document :backend :tree
                 :mode (eikonal.base:find-mode "eikon-mode")))
       (node (eikonal.document:document-node-at document 1))
       (formula (eikonal.document:node-object node))
       (path '(0))
       (before (eikonal.math:formula-expression formula))
       (current-formula (lambda ()
                          (eikonal.document:node-object
                           (eikonal.document:document-node-at document 1))))
       (wrapped (eikonal.math::formula-presentation-new-expression
                 formula path :sqrt)))
  (check "wrap 计算出的新表达式在分子处是 (sqrt (+ x 1))"
         (let ((numerator (second wrapped)))
           (and (consp numerator)
                (string= "SQRT" (symbol-name (first numerator))))))
  (eikonal.math::formula-presentation-commit nil formula path wrapped
                                             :session session)
  (let ((after (eikonal.math:formula-expression (funcall current-formula))))
    (check "wrap 已写进公式对象"
           (and (consp after)
                (string= "SQRT" (symbol-name (first (second after))))))
    (check "wrap 一个事务能被 session-undo 撤销"
           (progn
             (eikonal.editor.api:session-undo session)
             (equal before
                    (eikonal.math:formula-expression
                     (funcall current-formula))))))
  (let* ((formula (funcall current-formula))
         (package (eikonal.math::formula-expression-package formula path))
         (value (let ((*package* package)) (read-from-string "(* 2 x)")))
         (replaced (eikonal.math::formula-path-replace
                    (eikonal.math:formula-expression formula) path value)))
    (eikonal.math::formula-presentation-commit nil formula path replaced
                                               :session session)
    (check "replace 已写进公式对象"
           (let ((after (eikonal.math:formula-expression
                         (funcall current-formula))))
             (and (consp after)
                  (string= "*" (symbol-name (first (second after)))))))
    (check "replace 能被 session-undo 撤销"
           (progn
             (eikonal.editor.api:session-undo session)
             (equal before
                    (eikonal.math:formula-expression
                     (funcall current-formula)))))))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac 1 2) :style :display))
       (document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-inline-object formula)
                               (eikonal.document:make-line-break)
                               (eikonal.document:make-line-break))))
       (layout (display-layout document 560))
       (lines (coerce (eikonal.typesetting:layout-lines layout) 'list)))
  (check "display 公式后的空行回到左对齐"
         (and (>= (length lines) 2)
              (zerop (eikonal.typesetting::box-x (second lines))))
         (format nil "x=~s"
                 (and (second lines)
                      (eikonal.typesetting::box-x (second lines))))))

(report-audit :label "formula presentation 检查")
(if (zerop *failures*)
    (progn (format t "~&@@@ FORMULA-PRESENTATION-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FORMULA-PRESENTATION-FAILED~%") (uiop:quit 1)))
