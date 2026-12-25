;;; 公式的 presentation：整个公式、子式、算子的 source box 投影。
;;;
;;; 核心（eikonal.presentation / editor.base）只认 document path + handle；公式内部
;;; 子式路径放在 handle 的 :INTERNAL-PATH 参数里。本文件只做 math 侧的类型/kind
;;; 登记、子盒 kind 与两个只读命令（describe/copy）。
(cl:in-package #:eikonal.math)

;;; ---------------------------------------------------------------------------
;;; CLIM 类型与 kind 登记
;;; ---------------------------------------------------------------------------

(eikonal.clim:define-presentation-type formula-subexpression ()
  :inherit-from 'math-formula)

(eikonal.clim:define-presentation-type formula-operator ()
  :inherit-from 'formula-subexpression)

(eikonal.presentation:register-presentation-kind
 :math-formula 'math-formula
 :supertype :inline-object
 :object-internal nil
 :documentation "A whole formula, accepted as an inline object.")

(eikonal.presentation:register-presentation-kind
 :formula-subexpression 'formula-subexpression
 :supertype :math-formula
 :object-internal t
 :documentation "One subexpression inside a formula; :INTERNAL-PATH names it.")

(eikonal.presentation:register-presentation-kind
 :formula-operator 'formula-operator
 :supertype :formula-subexpression
 :object-internal t
 :documentation "An operator inside a formula (annotation lands in CP3b).")

;;; ---------------------------------------------------------------------------
;;; 对象/子盒 kind
;;; ---------------------------------------------------------------------------

(defmethod eikonal.presentation:inline-object-presentation-kind ((object formula))
  (declare (ignore object))
  :math-formula)

(defmethod eikonal.presentation:inline-object-sub-box-presentation-kind
    ((object formula) source)
  "公式子盒的 kind；只接受真的在表达式里的 SOURCE 路径。

键盘 `文档路径:子式路径` 会直接调这个协议，所以这里必须挡住不存在的路径，
否则 accept 会返回一个后续命令才报错的 handle。"
  (when (and (listp source)
             (formula-path-valid-p (formula-node object) source))
    :formula-subexpression))

;;; 公式子式 handle 的 document path 只到 inline-object；具体子式在参数里，
;;; 因此 kind 不能按节点 kind 精确比较。
(defmethod eikonal.presentation:presentation-handle-kind-valid-p
    ((handle eikonal.presentation:presentation-handle)
     (node eikonal.document:inline-object))
  (if (typep (eikonal.document:node-object node) 'formula)
      (let* ((kind (eikonal.presentation:presentation-handle-kind handle))
             (parameters
               (eikonal.presentation:presentation-handle-parameters handle))
             (path (getf parameters :internal-path))
             (formula (eikonal.document:node-object node)))
        (case kind
          (:math-formula t)
          (:formula-subexpression
           (and path
                (formula-path-valid-p (formula-node formula) path)))
          (:formula-operator
           (and path (getf parameters :operator) t))
          (t nil)))
      (call-next-method)))

;;; ---------------------------------------------------------------------------
;;; 只读命令
;;; ---------------------------------------------------------------------------

(defun formula-presentation-target (target)
  "把命令参数/translator 给的 plist 解成 (values FORMULA PATH NODE)。"
  (let* ((node (getf target :node))
         (path (getf target :internal-path))
         (formula (and node (eikonal.document:node-object node))))
    (unless (typep formula 'formula)
      (error "这个 handle 不是公式。"))
    (unless path
      (error "这个 handle 没有子式路径。"))
    (values formula path node)))

(api:define-user-command (formula-describe
                          :name "Describe formula subexpression"
                          :command-table api:global-table
                          :safety :read :approval :never :agent-callable :yes)
    ((target 'formula-subexpression :prompt "单击一个公式子式"))
  "报公式子式/算子的路径与表达式。"
  (if (getf target :operator)
      (api:display-message "算子：~a" (getf target :operator))
      (multiple-value-bind (formula path)
          (formula-presentation-target target)
        (let ((value (formula-path-value (formula-node formula) path)))
          (api:display-message "子式 ~a：~s"
                                (formula-path-string path)
                                (node->expression value))))))

(api:define-user-command (formula-copy-subexpression-at
                          :name "Copy formula subexpression"
                          :command-table api:global-table
                          :safety :read :approval :never :agent-callable :yes)
    ((target 'formula-subexpression :prompt "单击一个公式子式"))
  "把公式子式/算子的表达式放进 kill ring（普通文本）。"
  (if (getf target :operator)
      (progn
        (api:clipboard-push-text (getf target :operator))
        (api:display-message "已复制算子 ~a。" (getf target :operator)))
      (multiple-value-bind (formula path)
          (formula-presentation-target target)
        (let ((value (formula-path-value (formula-node formula) path)))
          (api:clipboard-push-text (format nil "~s" (node->expression value)))
          (api:display-message "已复制子式 ~a。" (formula-path-string path))))))

;;; 右键子式 → describe；与 M-x 同一条命令。
(eikonal.clim:define-presentation-to-command-translator
    formula-subexpression->describe
    (formula-subexpression formula-describe api:global-table
     :gesture :menu :priority 1)
    (handle)
  "右键一个公式子式：报它的路径与表达式。"
  (let ((parameters
          (eikonal.presentation:presentation-handle-parameters handle)))
    (list (list :node (eikonal.presentation:presentation-handle-resolve handle)
                :internal-path (getf parameters :internal-path)
                :operator (getf parameters :operator)
                :handle handle))))

;;; ---------------------------------------------------------------------------
;;; 编辑命令：wrap / replace
;;; ---------------------------------------------------------------------------

(defun formula-presentation-wrap-kind (name)
  (let ((kind (intern (string-upcase (string name)) :keyword)))
    (unless (member kind '(:frac :sup :sub :sqrt) :test #'eq)
      (error "~a 不是可用的包裹类型（frac/sup/sub/sqrt）。" name))
    kind))

(defun formula-presentation-new-expression (formula path kind)
  "PATH 处子式包成 KIND 后的新表达式；不修改 FORMULA。"
  (let* ((expression (formula-node formula))
         (current (formula-path-value expression path))
         (wrapped (case kind
                    (:frac (frac current (empty)))
                    (:sup (sup current (empty)))
                    (:sub (sub current (empty)))
                    (:sqrt (radical current)))))
    (formula-path-replace expression path wrapped)))

(defun formula-presentation-commit (pane formula path new-expression
                                    &key session document-path)
  "把 NEW-EXPRESSION 提交成 FORMULA 的新对象；成功后刷新 PANE。

用稳定面 `SESSION-EDIT :INSERT-OBJECT` 替换顶层 inline-object 节点：它自己开
document 事务并标 owner，undo 能一步回到旧对象；不直接碰
`WITH-DOCUMENT-TRANSACTION`（那是 api 的内部符号，包边界只允许一个包引用）。
"
  (let* ((session (or session
                      ; swallow-ok: 公式 presentation 度量/刷新回落；文档数据不受影响
                      (and pane (ignore-errors (api:view-document-session pane)))
                      (api:current-document-session)))
         (document (and session (api:session-document session)))
         (index (cond
                  ((and document-path (vectorp document-path)
                        (= 1 (length document-path)))
                   (aref document-path 0))
                  (t (and document (formula-node-index-in document formula))))))
    (unless (and session document index)
      (error "公式不在当前文档的顶层，没法提交编辑。"))
    (let* ((range (eikonal.document:make-document-range
                   (eikonal.document:make-document-position index 0)
                   (eikonal.document:make-document-position (1+ index) 0)))
           (new-formula (let ((*math-mnsymbol-p* (formula-mnsymbol-p formula)))
                          (make-math-formula
                           new-expression
                           :scale (formula-scale formula)
                           :ink (formula-ink formula)
                           :style (formula-style formula)
                           :identity (formula-identity formula)
                           :mnsymbol-p (formula-mnsymbol-p formula)
                           :mnsymbol-p-explicit
                           (formula-mnsymbol-p-explicit-p formula)))))
      (api:session-edit
       session :insert-object
       :range range
       :nodes (list (eikonal.document:make-inline-object new-formula)))
      ; swallow-ok: 公式 presentation 度量/刷新回落；文档数据不受影响
      (ignore-errors (formula-refresh-current-surface))
      new-formula)))

(defun formula-presentation-target-parts (target)
  (multiple-value-bind (formula path node)
      (formula-presentation-target target)
    (values formula path node
            (getf target :handle))))

(api:define-user-command (formula-wrap
                          :name "Wrap formula subexpression"
                          :command-table api:global-table
                          :safety :write :approval :never :undo-group t
                          :agent-callable :yes)
    ((target 'formula-subexpression :prompt "单击要包裹的公式子式")
     (kind 'string :prompt "包裹类型（frac/sup/sub/sqrt）"))
  "把公式子式包成 frac/sup/sub/sqrt。"
  (when (getf target :operator)
    (error "算子不能包裹。"))
  (multiple-value-bind (formula path)
      (formula-presentation-target target)
    (let* ((kind (formula-presentation-wrap-kind kind))
           (new (formula-presentation-new-expression formula path kind)))
      (formula-presentation-commit
       nil formula path new
       :document-path (and (getf target :handle)
                           (eikonal.presentation:presentation-handle-path
                            (getf target :handle))))
      (api:display-message "已把子式 ~a 包成 ~a。"
                           (formula-path-string path) kind))))

(api:define-user-command (formula-replace
                          :name "Replace formula subexpression"
                          :command-table api:global-table
                          :safety :write :approval :never :undo-group t
                          :agent-callable :yes)
    ((target 'formula-subexpression :prompt "单击要替换的公式子式")
     (expression 'string :prompt "新表达式（Lisp）"))
  "用输入的 Lisp 表达式替换公式子式。"
  (when (getf target :operator)
    (error "算子不能替换。"))
  (multiple-value-bind (formula path)
      (formula-presentation-target target)
    (let* ((package (formula-expression-package formula path))
           (value (let ((*package* package)
                        (*read-eval* nil))
                    (read-from-string expression)))
           (new (formula-path-replace (formula-node formula) path
                                      (formula-editing-node value))))
      (formula-presentation-commit
       nil formula path new
       :document-path (and (getf target :handle)
                           (eikonal.presentation:presentation-handle-path
                            (getf target :handle))))
      (api:display-message "已替换子式 ~a。" (formula-path-string path)))))

;;; ---------------------------------------------------------------------------
;;; 算子 source box（CP3c）
;;; ---------------------------------------------------------------------------
;;; TeX 盒里算子字形没有 N-SOURCE：函数的 sin/cos 是若干 CHAR 组成的 hlist，
;;; 二元运算符是一个 CHAR，分式/根号是结构（不投影）。这里按表达式的 form 头
;;; 在盒树里找那一段字形，给它一个 :FORMULA-OPERATOR presentation。

(defparameter +formula-operator-structural-heads+
  '("frac" "/" "binom" "sqrt" "sup" "sub" "matrix" "array" "fence"
    "list" "empty" "row" "cell")
  "这些 form 的“算子”是结构（分数线/根号/上下标），不投影成算子字形。")

(defparameter +formula-operator-names+
  '("+" "-" "*" "=" "<" ">" "<=" ">=" "!=" "->" "sin" "cos" "tan"
    "log" "ln" "exp" "max" "min" "lim" "det" "mod")
  "可识别的算子/函数名；名字的大小写不敏感。")

(defun formula-box-text (box)
  "BOX 里连续 CHAR 的文本；其他盒返回空串。"
  (case (tex:n-type box)
    (:char (let ((character (code-char (tex:n-character box))))
             (if character (string character) "")))
    ((:hlist :vlist)
     (with-output-to-string (out)
       (loop for child = (tex:n-list box) then (tex:n-link child)
             while child
             do (write-string (formula-box-text child) out))))
    (t "")))

(defun formula-operator-head-p (head)
  "HEAD 是已知算子/函数名，且不是结构 form。

不把任意字母 form 头当算子：`(x y)` 可能只是相邻排布，投影成算子会误导。
"
  (and (not (member head +formula-operator-structural-heads+ :test #'string=))
       (member head +formula-operator-names+ :test #'string=)))

(defun formula-find-operator-subbox (box head)
  "在 BOX 里找 HEAD 的字形盒，返回 (values BOX X)；X 相对 BOX 左缘。"
  (labels ((walk (node offset)
             (cond
               ((and (> (length head) 1)
                     (member (tex:n-type node) '(:hlist :vlist))
                     (string= head (formula-box-text node)))
                (values node offset))
               ((and (= (length head) 1)
                     (eq (tex:n-type node) :char)
                     (let ((character (code-char (tex:n-character node))))
                       (and character
                            (char= (char head 0) character))))
                (values node offset))
               ((member (tex:n-type node) '(:hlist :vlist))
                ;; Advance CHILD-X only after the child has been walked.  The old
                ;; parallel `for child-x = offset then (+ child-x (width child))'
                ;; updated CHILD first, so it added the *next* child's width and,
                ;; on the final iteration, called FORMULA-BOX-WIDTH on NIL.  Every
                ;; paint of a formula with an operator (`=`, `+`, `sin' ...) then
                ;; died with a TYPE-ERROR after drawing, leaving the last good
                ;; frame on screen and no caret (user 2026-11-24: typed `f(x)=1',
                ;; only `f(x)' visible, cursor gone, could not re-enter math).
                (let ((child (tex:n-list node))
                      (child-x offset))
                  (loop while child
                        do (multiple-value-bind (found found-x)
                               (walk child child-x)
                             (when found (return (values found found-x))))
                           (incf child-x (formula-box-width child))
                           (setf child (tex:n-link child))))))))
    (walk box 0)))

(defmethod eikonal.presentation:inline-object-extra-presentation-boxes
    ((object formula) &key stream)
  (let* ((root (formula-box object))
         (scale (formula-effective-scale object stream))
         (result '()))
    (labels ((walk (expression path)
               (when (or (consp expression) (formula-tree-p expression))
                 (let ((head (string-downcase
                              (or (formula-form-head-name expression) ""))))
                   (when (formula-operator-head-p head)
                     (multiple-value-bind (node node-x)
                         (formula-source-box root path)
                       (when node
                         (multiple-value-bind (operator operator-x)
                             (formula-find-operator-subbox node head)
                           (when operator
                             (let ((source (append path '(:operator))))
                               (push (list :kind :formula-operator
                                           :source source
                                           :box (api:make-box
                                                 :x (* scale (+ node-x operator-x))
                                                 :width (* scale (formula-box-width operator))
                                                 :height (* scale (formula-box-height operator))
                                                 :depth (* scale (formula-box-depth operator))
                                                 :source source)
                                           :parameters (list :operator head))
                                     result))))))))
                 (loop for index below (formula-child-count expression)
                       do (walk (formula-child expression index)
                                (append path (list index)))))))
      (walk (formula-node object) nil))
    (nreverse result)))
