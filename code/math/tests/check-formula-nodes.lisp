;;; 公式的 document 节点辅助、内部坐标、提交与结构选区范围。
;;;
;;;   sbcl --non-interactive --load check-formula-nodes.lisp
;;;
;;; K1a 的只读节点树已退役（见 MR1 P1.4）；这里验证仍在用的 K1b/K1c 行为。
(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  ;; K1c-2 的盒提供者测试要一个 CLIM 度量后端（离屏位图流）。
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (asdf:load-system "eikonal.math"))



;;; ---------------------------------------------------------------------------
;;; 结构选区 -> document range：端点带公式内部坐标
;;; ---------------------------------------------------------------------------

(eikonal.editor.api:define-mode internal-range-audit-mode
    (:description "Internal range audit" :lighter "IR")
  nil)

(defmethod eikonal.editor.api:mode-document-capabilities
    ((mode internal-range-audit-mode))
  (declare (ignore mode))
  '(:text.edit :inline.object :object.edit :selection :copy))

(let* ((buffer (eikonal.base:make-empty-text-buffer))
       (formula (eikonal.math:make-math-formula (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b"))))
       (mode (eikonal.editor.api:find-mode "internal-range-audit-mode"))
       (session (eikonal.editor.api:make-document-session
                 buffer :mode mode :backend :buffer))
       (document (eikonal.editor.api:session-document session))
       (state (make-instance 'eikonal.math:formula-edit-state)))
  (eikonal.editor.api:session-edit
   session :insert-object :nodes (list (eikonal.editor.api:make-inline-object formula)))
  (setf (eikonal.math:formula-edit-state-formula state) formula
        (eikonal.math:formula-edit-state-node-index state) 0)
  (let ((eikonal.math::*formula-edit-document* document))
    (eikonal.math:formula-editor-focus state formula '(0))
    (eikonal.math:formula-editor-mark state)
    (eikonal.math:formula-editor-focus state formula '(1))
    (multiple-value-bind (start end) (eikonal.math::formula-document-range state document)
      (check "结构选区转换为 document range"
             (and start end
                  (equalp (eikonal.editor.api:document-position-internal start) #(1 0 0))
                  (equalp (eikonal.editor.api:document-position-internal end)
                          (eikonal.math::formula-internal-coordinate '(1) 0))))
      (check "内部坐标端点按文档顺序可比"
             (and (eikonal.document:position< start end)
                  (not (eikonal.document:position< end start))))
      (check "内部坐标参与相等判断"
             (not (eikonal.document:position= start end))))
    (check "命令 helper 把结构选区设为文档选区"
           (and (eikonal.math::formula-select-document-range-in state session)
                (let ((selection (eikonal.editor.api:view-state-selection
                                  (eikonal.editor.api:session-view-state session))))
                  (and selection
                       (equalp (eikonal.editor.api:document-position-internal
                                (eikonal.editor.api:document-range-start selection))
                               #(1 0 0))))))))

;;; ---------------------------------------------------------------------------
;;; 混合选区：公式侧前缀/后缀选区
;;; ---------------------------------------------------------------------------

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state (make-instance 'eikonal.math:formula-edit-state)))
  (check "prefix 内部端点选中公式前缀"
         (and (eikonal.math::formula-select-internal-in
               state formula (eikonal.math::formula-internal-coordinate '(1) 0) :prefix)
              (equal (eikonal.math:formula-selection-paths state)
                     '((0) (1))))))
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state (make-instance 'eikonal.math:formula-edit-state)))
  (check "suffix 内部端点选中公式后缀"
         (and (eikonal.math::formula-select-internal-in
               state formula #(1 0 0) :suffix)
              (equal (eikonal.math:formula-selection-paths state)
                     '((0) (1))))))

;;; ---------------------------------------------------------------------------
;;; 混合选区：文本 + 公式内部端点
;;; ---------------------------------------------------------------------------

(let* ((buffer (eikonal.base:make-empty-text-buffer))
       (formula (eikonal.math:make-math-formula (eikonal.math:text "abcd")))
       (mode (eikonal.editor.api:find-mode "internal-range-audit-mode"))
       (session (eikonal.editor.api:make-document-session
                 buffer :mode mode :backend :buffer))
       (document (eikonal.editor.api:session-document session)))
  (eikonal.editor.api:session-edit session :insert-text :nodes "hello")
  (eikonal.editor.api:session-edit
   session :insert-object :nodes (list (eikonal.editor.api:make-inline-object formula)))
  (eikonal.editor.api:session-edit session :insert-text :nodes " world")
  (check "公式前缀 copy 直接调用"
         (string= "abc"
                  (eikonal.editor.api:inline-object-copy-object formula nil #(0 3)))
         (format nil "got=~s helper=~s dec=~s"
                 (eikonal.editor.api:inline-object-copy-object formula nil #(0 3))
                 (eikonal.math::formula-copy-value-for-internal formula nil #(0 3))
                 (multiple-value-list
                  (eikonal.math::formula-internal-decode #(0 3)))))
  (let* ((start (eikonal.editor.api:make-document-position 0 3))
         (end (eikonal.editor.api:make-document-position 1 0 #(0 3)))
         (range (eikonal.editor.api:make-document-range start end))
         (fragment (eikonal.editor.surface:document-copy-fragment-for-range
                    document range)))
    (check "文本到公式内部的混合 copy 裁到公式前缀"
           (string= "loabc"
                    (eikonal.document:document-fragment-plain-text fragment))
           (format nil "text=~s nodes=~s"
                   (eikonal.document:document-fragment-plain-text fragment)
                   (mapcar #'eikonal.document:node-kind
                           (eikonal.document:document-nodes document))))
    (check "混合选区高亮只留公式前的文本段"
           (let ((text-range (eikonal.editor.surface:document-selection-text-range
                              document range)))
             (and text-range
                  (= 0 (eikonal.document:document-position-index
                        (eikonal.document:document-range-start text-range)))
                  (= 3 (eikonal.document:document-position-offset
                        (eikonal.document:document-range-start text-range)))
                  (= 1 (eikonal.document:document-position-index
                        (eikonal.document:document-range-end text-range)))))))
  (let* ((start (eikonal.editor.api:make-document-position 1 0 #(0 1)))
         (end (eikonal.editor.api:make-document-position 2 2))
         (range (eikonal.editor.api:make-document-range start end))
         (fragment (eikonal.editor.surface:document-copy-fragment-for-range
                    document range)))
    (check "公式内部到文本的混合 copy 裁到公式后缀"
           (string= "bcd w"
                    (eikonal.document:document-fragment-plain-text fragment))
           (format nil "text=~s" (eikonal.document:document-fragment-plain-text fragment)))
    (check "混合选区高亮只留公式后的文本段"
           (let ((text-range (eikonal.editor.surface:document-selection-text-range
                              document range)))
             (and text-range
                  (= 2 (eikonal.document:document-position-index
                        (eikonal.document:document-range-start text-range)))
                  (= 2 (eikonal.document:document-position-offset
                        (eikonal.document:document-range-end text-range))))))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)

;;; ---------------------------------------------------------------------------
;;; K1b 的第一步：公式作为**节点**替换，撤销走 document undo
;;; ---------------------------------------------------------------------------

;; 一个最小的模式：允许行内对象（surface 之外的 audit buffer 默认模式没有这个能力）。
(eikonal.editor.api:define-mode formula-node-audit-mode
    (:description "Formula node audit" :lighter "FN")
  nil)

(defmethod eikonal.editor.api:mode-document-capabilities
    ((mode formula-node-audit-mode))
  (declare (ignore mode))
  '(:text.edit :inline.object :object.edit :selection :copy))

(let* ((buffer (eikonal.base:make-empty-text-buffer))
       (formula (eikonal.math:make-math-formula (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b"))))
       (mode (eikonal.editor.api:find-mode "formula-node-audit-mode"))
       (session (eikonal.editor.api:make-document-session
                 buffer :mode mode :backend :buffer)))
  (eikonal.editor.api:session-edit
   session :insert-object
   :nodes (list (eikonal.editor.api:make-inline-object formula)))
  (check "公式作为行内对象进了文档"
         (let ((node (eikonal.editor.api:document-node-at
                      (eikonal.editor.api:session-document session) 0)))
           (eq (eikonal.editor.api:node-object node) formula)))
  (let ((replacement
          (eikonal.math:formula-replace-in-document
           formula (eikonal.math:plus #\a #\b #\c) :session session)))
    (check "替换产生的是新对象，旧对象没被改"
           (and (not (eq replacement formula))
                (equal (eikonal.math:formula-expression formula) '(+ a b))))
    (check "文档节点指向新对象"
           (let ((node (eikonal.editor.api:document-node-at
                        (eikonal.editor.api:session-document session) 0)))
             (eq (eikonal.editor.api:node-object node) replacement)))
    (check "document undo 把旧对象放回来"
           (and (eikonal.editor.api:session-undo session)
                (let ((node (eikonal.editor.api:document-node-at
                             (eikonal.editor.api:session-document session) 0)))
                  (and (eq (eikonal.editor.api:node-object node) formula)
                       (equal (eikonal.math:formula-expression
                               (eikonal.editor.api:node-object node))
                              '(+ a b))))))
    (check "document redo 再换回新对象"
           (and (eikonal.editor.api:session-redo session)
                (let ((node (eikonal.editor.api:document-node-at
                             (eikonal.editor.api:session-document session) 0)))
                  (eq (eikonal.editor.api:node-object node) replacement))))))

(check "没有 session 时退回原地重排（旧行为）"
       (let ((formula (eikonal.math:make-math-formula (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")))))
         (eq (eikonal.math:formula-replace-in-document formula (eikonal.math:plus #\a #\b #\c))
             formula)))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)

;;; ---------------------------------------------------------------------------
;;; K1b-2a：一次原地编辑提交成节点事务，焦点跟到新对象
;;; ---------------------------------------------------------------------------

(defun fresh-formula-session ()
  "一个装着 (+ a b) 的 buffer session：返回 (values session formula state)。"
  (let* ((buffer (eikonal.base:make-empty-text-buffer))
         (formula (eikonal.math:make-math-formula (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b"))))
         (mode (eikonal.editor.api:find-mode "formula-node-audit-mode"))
         (session (eikonal.editor.api:make-document-session
                   buffer :mode mode :backend :buffer))
         (state (make-instance 'eikonal.math:formula-edit-state)))
    (eikonal.editor.api:session-edit
     session :insert-object
     :nodes (list (eikonal.editor.api:make-inline-object formula)))
    (setf (eikonal.math:formula-edit-state-formula state) formula
          (eikonal.math:formula-edit-state-path state) '(0))
    (values session formula state)))

(let* ((session nil) (formula nil) (state nil))
  (multiple-value-setq (session formula state) (fresh-formula-session))
  ;; 模拟编辑命令的 BODY：原地把表达式改成 (+ a b c)（K1b-2b 之前都是这么写的）。
  (eikonal.math::retypeset-formula formula (eikonal.math:plus #\a #\b #\c))
  (let ((replacement (eikonal.math:formula-commit-edit
        state (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b"))
        :session session)))
    (check "提交后文档里是新对象"
           (let ((node (eikonal.editor.api:document-node-at
                        (eikonal.editor.api:session-document session) 0)))
             (eq (eikonal.editor.api:node-object node) replacement)))
    (check "编辑状态跟到新对象"
           (eq (eikonal.math:formula-edit-state-formula state) replacement))
    (check "子式路径与键入串没被重置"
           (equal (eikonal.math:formula-edit-state-path state) '(0)))
    (check "旧对象退回编辑前的表达式（撤销才看得出效果）"
           (equal (eikonal.math:formula-expression formula) '(+ a b)))
    (check "撤销后文档里是旧对象、内容也是编辑前的"
           (and (eikonal.editor.api:session-undo session)
                (let ((node (eikonal.editor.api:document-node-at
                             (eikonal.editor.api:session-document session) 0)))
                  (and (eq (eikonal.editor.api:node-object node) formula)
                       (equal (eikonal.math:formula-expression
                               (eikonal.editor.api:node-object node))
                              '(+ a b))))))))

(let* ((session nil) (formula nil) (state nil))
  (multiple-value-setq (session formula state) (fresh-formula-session))
  ;; 没有改动时提交：不产生事务，也不换对象。
  (check "表达式没变就不换节点"
         (null (eikonal.math:formula-commit-edit state (eikonal.math:plus #\a #\b) :session session)))
  (check "没变时编辑状态仍指旧对象"
         (eq (eikonal.math:formula-edit-state-formula state) formula)))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)

;;; ---------------------------------------------------------------------------
;;; 模式没声明 :INLINE.OBJECT 时退回旧路径（不能因为换节点让编辑失败）
;;; ---------------------------------------------------------------------------

(let* ((buffer (eikonal.base:make-empty-text-buffer))
       (formula (eikonal.math:make-math-formula (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b"))))
       (text-mode (eikonal.editor.api:find-mode "text-mode"))
       (session (eikonal.editor.api:make-document-session
                 buffer :mode text-mode :backend :buffer))
       (state (make-instance 'eikonal.math:formula-edit-state)))
  ;; 直接塞进缓冲区（绕过 session 的能力检查），让提交时 range 找得到、而
  ;; session-edit 因为 text-mode 没有 :INLINE.OBJECT 被拒。以前这里的 BEFORE
  ;; 和公式当前值相同，于是走的是“没改动”分支，并没有真的测到能力拒绝。
  (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer)
                                     (list formula))
  (setf (eikonal.math:formula-edit-state-formula state) formula
        (eikonal.math:formula-edit-state-path state) nil)
  (eikonal.math::retypeset-formula formula (eikonal.math:plus #\a #\b #\c))
  (check "能力拒绝分支的前提：公式节点在文档里找得到"
         (not (null (eikonal.math:formula-node-range-in
                     (eikonal.editor.api:session-document session) formula))))
  (check "模式不允许行内对象时提交报错，而不是悄悄改对象"
         (handler-case
             (progn (eikonal.math:formula-commit-edit state (eikonal.math:plus #\a #\b) :session session)
                    nil)
           (error () t)))
  (check "能力拒绝后旧对象回到编辑前，没有半截修改"
         (equal (eikonal.math:formula-expression formula) '(+ a b))))

;;; ---------------------------------------------------------------------------
;;; P2-1：document 拒绝 object-edit 时，提交必须退回 BEFORE
;;; ---------------------------------------------------------------------------

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state (make-instance 'eikonal.math:formula-edit-state))
       (document (eikonal.document:make-simple-document :nodes '()))
       (original (symbol-function 'eikonal.editor.api:note-document-object-edit)))
  (setf (eikonal.math:formula-edit-state-formula state) formula
        (eikonal.math:formula-edit-state-path state) nil)
  (unwind-protect
       (progn
         ;; 注入 document 拒绝 object-edit，验证提交路径的回滚。
         (setf (symbol-function 'eikonal.editor.api:note-document-object-edit)
               (lambda (&rest arguments)
                 (declare (ignore arguments))
                 (error "injected: document refuses object-edit")))
         (let ((eikonal.math::*formula-edit-document* document))
           (check "document 拒绝 object-edit 时提交报错"
                  (handler-case
                      (progn
                        (eikonal.math::formula-commit-object-edit
                         state (eikonal.math:plus #\a #\b) (eikonal.math:plus #\a #\b #\c))
                        nil)
                    (error () t)))
           (check "拒绝后公式退回 BEFORE，没有留下半截 AFTER"
                  (equal (eikonal.math:formula-expression formula) '(+ a b)))))
    (setf (symbol-function 'eikonal.editor.api:note-document-object-edit) original)))

;;; ---------------------------------------------------------------------------
;;; 逻辑 id：前文插入、别的窗格换对象、undo/redo 之后状态仍跟着同一条公式
;;; ---------------------------------------------------------------------------

(let* ((buffer (eikonal.base:make-empty-text-buffer))
       (formula (eikonal.math:make-math-formula (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b"))))
       (mode (eikonal.editor.api:find-mode "formula-node-audit-mode"))
       (session (eikonal.editor.api:make-document-session
                 buffer :mode mode :backend :buffer))
       (state (make-instance 'eikonal.math:formula-edit-state))
       (document (eikonal.editor.api:session-document session)))
  (eikonal.editor.api:session-edit
   session :insert-object :nodes (list (eikonal.editor.api:make-inline-object formula)))
  (setf (eikonal.math:formula-edit-state-formula state) formula
        (eikonal.math:formula-edit-state-path state) nil
        (eikonal.math:formula-edit-state-node-index state) 0)
  (let ((identity (eikonal.math::formula-identity formula)))
    (let ((eikonal.math::*formula-edit-document* document))
      (check "公式有逻辑 id" (integerp identity))
      ;; 前文插一个节点：index 0 现在是文字，公式在 1。
      (eikonal.editor.api:session-edit
       session :insert-text
       :range (eikonal.editor.api:make-document-range
               (eikonal.editor.api:make-document-position 0 0)
               (eikonal.editor.api:make-document-position 0 0))
       :nodes "x")
      (check "前文插入节点后状态仍解析到公式"
             (eq (eikonal.math:formula-edit-state-formula state) formula))
      (check "前文插入节点后下标提示被刷新"
             (= (eikonal.math:formula-edit-state-node-index state) 1))
      ;; 另一个窗格提交换节点：新对象复制同一个 id，状态应当跟过去。
      (let ((replacement (eikonal.math:formula-replace-in-document
                          formula (eikonal.math:plus #\a #\b #\c) :session session)))
        (check "换节点后的对象复制同一个逻辑 id"
               (eql (eikonal.math::formula-identity replacement) identity))
        (check "别的窗格换节点后状态解析到新对象"
               (eq (eikonal.math:formula-edit-state-formula state) replacement)))
      ;; document undo 把旧对象放回来：同一个 id，状态跟回旧对象。
      (check "undo 后状态解析回旧对象"
             (and (eikonal.editor.api:session-undo session)
                  (eq (eikonal.math:formula-edit-state-formula state) formula)))
      ;; 公式被删掉：状态不再拿缓存对象当幽灵。这里直接用文档协议删节点，
      ;; 因为 SESSION-EDIT 的 :DELETE-TEXT 有意只允许文本/换行节点。
      (eikonal.document:with-document-transaction (document)
        (eikonal.document:document-delete
         document (eikonal.editor.api:make-document-range
                   (eikonal.editor.api:make-document-position 1 0)
                   (eikonal.editor.api:make-document-position 2 0))))
      (check "公式删掉后状态收敛到 NIL"
             (null (eikonal.math:formula-edit-state-formula state))))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)

;;; ---------------------------------------------------------------------------
;;; K1b-2b：undo 之后状态自己重新对到文档里的对象（不再指向过期对象）
;;; ---------------------------------------------------------------------------

(let* ((session nil) (formula nil) (state nil))
  (multiple-value-setq (session formula state) (fresh-formula-session))
  (let ((eikonal.math::*formula-edit-document* (eikonal.editor.api:session-document session)))
    (setf (eikonal.math:formula-edit-state-node-index state) 0)
    (eikonal.math::retypeset-formula formula (eikonal.math:plus #\a #\b #\c))
    (let ((replacement (eikonal.math:formula-commit-edit state (eikonal.math:plus #\a #\b) :session session)))
      (check "提交后状态解析到文档里的新对象"
             (eq (eikonal.math:formula-edit-state-formula state) replacement))
      (eikonal.editor.api:session-undo session)
      (check "撤销后状态自己解析回旧对象（槽里仍是新对象）"
             (and (eq (eikonal.math:formula-edit-state-formula state) formula)
                  (eq (eikonal.math::formula-edit-state-formula-slot state)
                      replacement)))
      (check "撤销后路径按新表达式收敛（失效就清掉）"
             (progn
               (setf (eikonal.math:formula-edit-state-path state) '(2))
               (eikonal.math:formula-edit-state-refresh state)
               (null (eikonal.math:formula-edit-state-path state))))
      (eikonal.editor.api:session-redo session)
      (check "重做后状态又解析到新对象"
             (eq (eikonal.math:formula-edit-state-formula state) replacement)))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)

;;; ---------------------------------------------------------------------------
;;; K1c-2：公式自带行内盒（TeX 盒），TYPESET 不再问 CLIM 度量
;;; ---------------------------------------------------------------------------

(eikonal.clim.raster-image:with-output-to-rgba-pattern
    (stream :width 900 :height 400)
  (let* ((formula (eikonal.math:make-math-formula (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b")) :style :inline))
         (metrics (eikonal.editor.api:make-clim-metrics stream))
         (own (eikonal.math:formula-typeset-box formula stream))
         (document (eikonal.document:make-simple-document
                    :nodes (list (eikonal.document:make-text-run "x ")
                                 (eikonal.document:make-inline-object formula)
                                 (eikonal.document:make-text-run " y"))))
         (layout (eikonal.typesetting:typeset-document document metrics :width 800))
         (line (aref (eikonal.typesetting:layout-lines layout) 0))
         (object-box (find-if (lambda (box)
                                (typep box 'eikonal.editor.api:typeset-object-box))
                              (eikonal.typesetting:line-box-boxes line))))
    (check "K1c-2：公式提供了自己的行内盒"
           (not (null own)))
    (check "K1c-2：TYPESET 用的是公式的 TeX 盒（宽高深逐项相同）"
           (and object-box
                (= (eikonal.typesetting:box-width own)
                   (eikonal.typesetting:box-width object-box))
                (= (eikonal.typesetting:box-height own)
                   (eikonal.typesetting:box-height object-box))
                (= (eikonal.typesetting:box-depth own)
                   (eikonal.typesetting:box-depth object-box)))
           (format nil "own=~a/~a/~a box=~a/~a/~a"
                   (eikonal.typesetting:box-width own)
                   (eikonal.typesetting:box-height own)
                   (eikonal.typesetting:box-depth own)
                   (and object-box (eikonal.typesetting:box-width object-box))
                   (and object-box (eikonal.typesetting:box-height object-box))
                   (and object-box (eikonal.typesetting:box-depth object-box))))))

;;; 行内坐标必须与 document 的先序一致：%INTERNAL< 是字典序，旧编码
;;; [depth, path..., offset] 会把兄弟 (1) 排到 (0 0) 前面。
(let ((codes (mapcar (lambda (path)
                       (eikonal.math::formula-internal-coordinate path 0))
                     '(nil (0) (0 0) (0 1) (1) (1 0) (1 1)))))
  (check "公式 internal 编码按先序递增"
         (every (lambda (a b) (eikonal.document::%internal< a b))
                codes (rest codes))
         (format nil "~s" (map 'list (lambda (v) (coerce v 'list)) codes))))

(dolist (path '((0 1) (1 0 2) (2 0 1 3)))
  (multiple-value-bind (decoded offset)
      (eikonal.math::formula-internal-decode
       (eikonal.math::formula-internal-coordinate path 7))
    (check (format nil "internal 往返 ~s" path)
           (and (equal decoded path) (= offset 7))
           (format nil "path=~s offset=~s" decoded offset))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
