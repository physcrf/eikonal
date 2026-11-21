;;; 审计：document 能力层与 document session 的骨架（roadmap Phase A）。
;;;
;;; 回答四个问题：
;;;   1. 默认 mode 的能力是纯文本，markdown 能声明行内/块能力，操作→能力是白名单；
;;;   2. mode 的只读与能力是两道独立的门：只读 mode 不能靠留着 :TEXT.EDIT 放行；
;;;   3. SESSION-EDIT 允许的文本操作走 document 事务，undo/redo 能回放；
;;;   4. 不允许的操作在打开事务之前被拒绝，正文不变、没有空撤销条目。
;;;
;;;   sbcl --non-interactive --load check-document-capabilities.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  ;; markdown 是内置包（通过 eikonal.api 拿到 v4 的能力接口），单独加载。
  (ql:quickload "eikonal.markdown" :silent t))

;;; ---------------------------------------------------------------------------
;;; 小工具与测试模式
;;; ---------------------------------------------------------------------------

;; 「链接」在能力层只是一个 kind 为 :LINK 的行内对象；真正的 link 包是可选包，
;; 核心审计不加载它，所以这里给个最小的替身（包可以自己登记 :LINK，见
;; REGISTER-DOCUMENT-OBJECT-KIND）。
(defclass audit-link () ())

(defmethod eikonal.document:document-object-kind ((object audit-link))
  (declare (ignore object))
  :link)

;; :INLINE.LINK 不是 core 硬编码的：链接包登记 kind 时一起登记能力。这里的替身也照办。
(eikonal.document:register-document-object-kind
 :link "audit" :capability :inline.link)

(defun make-buffer (&optional (text ""))
  (let ((buffer (eikonal.base:make-text-buffer-from-string text)))
    ;; 初始化正文不是用户编辑：清掉建缓冲区时产生的撤销条目。
    (eikonal.document:document-clear-undo-history buffer)
    buffer))

(defun text-of (buffer)
  (eikonal.base:buffer-text buffer))

(defun plain-of (document)
  (eikonal.document:document-plain-text document))

(defun node-kinds (document)
  (mapcar #'eikonal.document:node-kind
          (eikonal.document:document-nodes document)))

(defun p (index &optional (offset 0))
  (eikonal.document:make-document-position index offset))

(defun r (start end)
  (eikonal.document:make-document-range start end))

(defun caret-of (session)
  (eikonal.base:view-state-caret (eikonal.base:session-view-state session)))

(defun not-allowed-condition (thunk)
  "跑 THUNK；如果报 DOCUMENT-OPERATION-NOT-ALLOWED 就把条件返回，否则 NIL。"
  (handler-case (progn (funcall thunk) nil)
    (eikonal.base:document-operation-not-allowed (condition) condition)))

(defun immutable-condition (thunk)
  (handler-case (progn (funcall thunk) nil)
    (eikonal.document:document-immutable-error (condition) condition)))

(defun unsupported-condition (thunk)
  (handler-case (progn (funcall thunk) nil)
    (eikonal.base:document-operation-unsupported (condition) condition)))

;; 默认能力（纯文本）。
(eikonal.base:define-mode audit-text-mode
    (:description "Audit text" :lighter "AT")
  nil)

;; 能声明行内标记，但没有块结构。
(eikonal.base:define-mode audit-markup-mode
    (:description "Audit markup" :lighter "AM")
  nil)

(defmethod eikonal.base:mode-document-capabilities ((mode audit-markup-mode))
  (declare (ignore mode))
  '(:text.edit :text.markup :selection :copy))

;; 只读 mode 故意保留 :TEXT.EDIT：能力集合里有编辑能力，只读门仍然要拒绝。
(eikonal.base:define-mode audit-frozen-mode
    (:description "Audit frozen" :lighter "AF")
  nil)

(defmethod eikonal.base:mode-document-editable-p ((mode audit-frozen-mode))
  (declare (ignore mode))
  nil)

;;; ---------------------------------------------------------------------------
;;; 1. 能力词汇与默认值
;;; ---------------------------------------------------------------------------

(check "默认 mode 的能力是 :TEXT.EDIT / :SELECTION / :COPY"
       (equal (eikonal.base:mode-document-capabilities audit-text-mode)
              '(:text.edit :selection :copy)))
(check "NIL mode（fundamental）也走默认能力"
       (equal (eikonal.base:mode-document-capabilities nil)
              '(:text.edit :selection :copy)))
(check "默认 mode 可编辑"
       (eikonal.base:mode-document-editable-p audit-text-mode))
(check "能力词汇表包含文本 / 块 / 只读关键字"
       (and (member :text.edit eikonal.base:+document-capability-keywords+)
            (member :text.markup eikonal.base:+document-capability-keywords+)
            (member :block.table eikonal.base:+document-capability-keywords+)
            (member :document.read-only
                    eikonal.base:+document-capability-keywords+)))
(check "默认能力等于 +DEFAULT-DOCUMENT-CAPABILITIES+"
       (equal (eikonal.base:mode-document-capabilities audit-text-mode)
              eikonal.base:+default-document-capabilities+))

;;; ---------------------------------------------------------------------------
;;; 2. 操作 → 能力是白名单
;;; ---------------------------------------------------------------------------

(check "操作 :INSERT-TEXT 需要 :TEXT.EDIT"
       (eq (eikonal.base:document-operation-capability :insert-text)
           :text.edit))
(check "操作 :WRAP-INLINE 需要 :TEXT.MARKUP"
       (eq (eikonal.base:document-operation-capability :wrap-inline)
           :text.markup))
(check "操作 :SET-HEADING 需要 :BLOCK.HEADING"
       (eq (eikonal.base:document-operation-capability :set-heading)
           :block.heading))
(check "操作 :EDIT-OBJECT 需要 :OBJECT.EDIT"
       (eq (eikonal.base:document-operation-capability :edit-object)
           :object.edit))
(check "未知操作没有能力映射"
       (null (eikonal.base:document-operation-capability
              :audit-unknown-operation)))
(check "默认 mode 允许 :INSERT-TEXT"
       (eikonal.base:mode-allows-operation-p audit-text-mode :insert-text))
(check "默认 mode 拒绝 :WRAP-INLINE"
       (not (eikonal.base:mode-allows-operation-p audit-text-mode :wrap-inline)))
(check "markup mode 允许 :WRAP-INLINE"
       (eikonal.base:mode-allows-operation-p audit-markup-mode :wrap-inline))
(check "未知操作被 MODE-ALLOWS-OPERATION-P 拒绝"
       (not (eikonal.base:mode-allows-operation-p
             audit-text-mode :audit-unknown-operation)))

(let ((link (eikonal.document:make-inline-object (make-instance 'audit-link)))
      (object (eikonal.document:make-inline-object 42))
      (heading (eikonal.document:make-block
                :heading (list (eikonal.document:make-text-run "h"))))
      (run (eikonal.document:make-text-run "x")))
  (check "文本 run 需要 :TEXT.EDIT"
         (eq (eikonal.base:document-node-capability run) :text.edit))
  (check "链接节点需要 :INLINE.LINK"
         (eq (eikonal.base:document-node-capability link) :inline.link))
  (check "普通行内对象需要 :INLINE.OBJECT"
         (eq (eikonal.base:document-node-capability object) :inline.object))
  (check "标题块需要 :BLOCK.HEADING"
         (eq (eikonal.base:document-node-capability heading) :block.heading))
  (let ((markdown (eikonal.base:find-mode "markdown-mode")))
    (check "markdown mode 允许链接节点"
           (eikonal.base:mode-allows-operation-p
            markdown :insert-link :node link))
    (check "markdown mode 拒绝任意行内对象"
           (not (eikonal.base:mode-allows-operation-p
                 markdown :insert-object :node object)))
    (check "默认 mode 拒绝链接节点"
           (not (eikonal.base:mode-allows-operation-p
                 audit-text-mode :insert-link :node link)))))

;;; ---------------------------------------------------------------------------
;;; 3. markdown 的能力与 codec
;;; ---------------------------------------------------------------------------

(let* ((markdown (eikonal.base:find-mode "markdown-mode"))
       (capabilities (eikonal.base:mode-document-capabilities markdown))
       (source "# Title")
       (document (eikonal.base:mode-parse-document markdown source)))
  (check "markdown 模式登记了" (not (null markdown)))
  (check "markdown 能力含 :TEXT.EDIT / :TEXT.MARKUP"
         (and (member :text.edit capabilities)
              (member :text.markup capabilities)))
  (check "markdown 能力含 :INLINE.LINK / :INLINE.IMAGE"
         (and (member :inline.link capabilities)
              (member :inline.image capabilities)))
  (check "markdown 能力含五种块结构"
         (and (member :block.heading capabilities)
              (member :block.list capabilities)
              (member :block.quote capabilities)
              (member :block.code capabilities)
              (member :block.table capabilities)))
  (check "markdown 能力不含任意 :INLINE.OBJECT"
         (not (member :inline.object capabilities)))
  (check "markdown 允许 :SET-HEADING"
         (eikonal.base:mode-allows-operation-p markdown :set-heading))
  (check "markdown codec 解析成 document"
         (typep document 'eikonal.document:document))
  (check "markdown codec 序列化 round-trip"
         (string= source
                  (eikonal.base:mode-serialize-document markdown document))))

;;; ---------------------------------------------------------------------------
;;; 4. 默认 codec：纯文本 ↔ text-run + line-break
;;; ---------------------------------------------------------------------------

(let* ((source (format nil "ab~%cd"))
       (document (eikonal.base:mode-parse-document audit-text-mode source)))
  (check "默认 codec 解析成 text-run / line-break / text-run"
         (equal (node-kinds document) '(:text :line-break :text)))
  (check "默认 codec 序列化逐字 round-trip"
         (string= source
                  (eikonal.base:mode-serialize-document
                   audit-text-mode document)))
  (check "NIL mode 的默认 codec 同形"
         (equal (node-kinds (eikonal.base:mode-parse-document nil source))
                '(:text :line-break :text))))

;;; ---------------------------------------------------------------------------
;;; 5. Session 构造与 view state
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session buffer)))
  (check "buffer session 的 document 就是缓冲区"
         (eq (eikonal.base:session-document session) buffer))
  (check "buffer session 的 backend 是 :BUFFER"
         (eq (eikonal.base:session-backend session) :buffer))
  (check "buffer session 没有模式时是 fundamental"
         (null (eikonal.base:session-mode session)))
  (check "session 有独立 view state"
         (typep (eikonal.base:session-view-state session)
                'eikonal.base:document-view-state))
  (check "初始光标在文档开头"
         (eikonal.document:position= (caret-of session) (p 0 0))))

(let* ((document (eikonal.document:make-text-document "abc"))
       (session (eikonal.base:make-document-session
                 document :mode audit-text-mode :backend :tree)))
  (check "显式 tree session 的 backend 是 :TREE"
         (eq (eikonal.base:session-backend session) :tree))
  (check "tree session 保留传入的 document"
         (eq (eikonal.base:session-document session) document)))

;;; ---------------------------------------------------------------------------
;;; 6. 允许的文本编辑走 document 事务（buffer backend）
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode audit-text-mode))
       (new (eikonal.base:session-edit
             session :insert-text
             :range (r (p 0 1) (p 0 1))
             :nodes (list (eikonal.document:make-text-run "X")))))
  (check "允许的插入写回缓冲区"
         (string= (text-of buffer) "aXbc"))
  (check "插入后 session 光标在插入内容之后"
         (and (= (eikonal.document:document-position-index new) 0)
              (= (eikonal.document:document-position-offset new) 2)))
  (check "插入记进 document 撤销历史"
         (eikonal.document:document-undoable-p buffer))
  (check "session-undo 还原插入"
         (and (eikonal.base:session-undo session)
              (string= (text-of buffer) "abc")))
  (check "session-redo 重放插入"
         (and (eikonal.base:session-redo session)
              (string= (text-of buffer) "aXbc"))))

;; 只读 session 的编辑必须报错，不能被静默吞掉；失败时正文不变。
(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode audit-text-mode)))
  (setf (eikonal.base:session-read-only-p session) t)
  (let ((signalled
          (handler-case
              (progn
                (eikonal.base:session-edit
                 session :delete-text :range (r (p 0 1) (p 0 2)))
                nil)
            (error () t))))
    (check "只读 session 的编辑会报错（不被静默吞掉）"
           signalled)
    (check "只读 session 编辑失败时正文不变"
           (string= (text-of buffer) "abc"))))

(let* ((buffer (make-buffer "abcde"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode audit-text-mode)))
  (eikonal.base:session-edit session :delete-text
                             :range (r (p 0 1) (p 0 3)))
  (check "允许的删除写回缓冲区"
         (string= (text-of buffer) "ade"))
  (eikonal.base:session-edit session :replace-text
                             :range (r (p 0 1) (p 0 2))
                             :nodes "XY")
  (check "允许的替换写回缓冲区"
         (string= (text-of buffer) "aXYe")))

(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode audit-text-mode)))
  (eikonal.base:session-edit session :insert-text
                             :range (r (p 0 3) (p 0 3))
                             :nodes "Z")
  (check "run 末尾的 offset=length 折成规范位置"
         (string= (text-of buffer) "abcZ")))

(let* ((buffer (make-buffer "ab"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode audit-text-mode)))
  (eikonal.base:session-edit session :insert-text
                             :range (r (p 0 1) (p 0 1))
                             :nodes (list (eikonal.document:make-line-break)))
  (check "插入 line-break 走同一个节点写路径"
         (string= (text-of buffer) (format nil "a~%b"))))

(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode audit-text-mode)))
  (eikonal.base:session-edit session :insert-text
                             :range (r (p 0 0) (p 0 0))
                             :nodes nil)
  (check "空插入不改正文"
         (string= (text-of buffer) "abc"))
  (check "空插入不产生撤销条目"
         (not (eikonal.document:document-undoable-p buffer))))

(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode audit-text-mode)))
  (eikonal.base:session-edit session :insert-text
                             :range (r (p 0 1) (p 0 1))
                             :nodes "")
  (check "空 text-run 也不算一次编辑"
         (string= (text-of buffer) "abc"))
  (check "空 text-run 不产生撤销条目"
         (not (eikonal.document:document-undoable-p buffer))))

;;; ---------------------------------------------------------------------------
;;; 7. tree backend：run 内部偏移也能编辑
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:make-text-document "abc"))
       (session (eikonal.base:make-document-session
                 document :mode audit-text-mode :backend :tree)))
  (eikonal.base:session-edit session :insert-text
                             :range (r (p 0 1) (p 0 1))
                             :nodes "X")
  (check "tree backend 在 run 中间插入"
         (string= (plain-of document) "aXbc"))
  (check "tree backend undo 还原插入"
         (and (eikonal.base:session-undo session)
              (string= (plain-of document) "abc")))
  (check "tree backend redo 重放插入"
         (and (eikonal.base:session-redo session)
              (string= (plain-of document) "aXbc"))))

(let* ((document (eikonal.document:make-text-document "abcde"))
       (session (eikonal.base:make-document-session
                 document :mode audit-text-mode :backend :tree)))
  (eikonal.base:session-edit session :delete-text
                             :range (r (p 0 1) (p 0 3)))
  (check "tree backend 同一 run 内删除"
         (string= (plain-of document) "ade")))

(let* ((document (eikonal.document:make-text-document "abc"))
       (session (eikonal.base:make-document-session
                 document :mode audit-text-mode :backend :tree)))
  (eikonal.base:session-edit session :replace-text
                             :range (r (p 0 1) (p 0 2))
                             :nodes "XY")
  (check "tree backend 同一 run 内替换"
         (string= (plain-of document) "aXYc"))
  (check "tree backend 替换后光标在插入内容之后"
         (and (= (eikonal.document:document-position-index (caret-of session)) 2)
              (= (eikonal.document:document-position-offset (caret-of session)) 0))))

(let* ((source (format nil "ab~%cd"))
       (document (eikonal.document:make-text-document source))
       (session (eikonal.base:make-document-session
                 document :mode audit-text-mode :backend :tree)))
  (eikonal.base:session-edit session :delete-text
                             :range (r (p 0 1) (p 2 1)))
  (check "tree backend 跨 run 与 line-break 删除"
         (string= (plain-of document) "ad")))

(let* ((document (eikonal.document:make-text-document "abc"))
       (session (eikonal.base:make-document-session
                 document :mode audit-text-mode :backend :tree)))
  (eikonal.base:session-edit session :delete-text
                             :range (r (p 0 0) (p 1 0)))
  (check "tree backend 删除整篇"
         (string= (plain-of document) ""))
  (check "tree backend 删除整篇后光标在开头"
         (eikonal.document:position= (caret-of session) (p 0 0))))

;;; ---------------------------------------------------------------------------
;;; 8. 拒绝：能力不足 / 节点种类越界 / 只读
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode audit-text-mode))
       (condition
         (not-allowed-condition
          (lambda ()
            (eikonal.base:session-edit session :wrap-inline
                                       :range (r (p 0 0) (p 0 1)))))))
  (check "能力不足报 DOCUMENT-OPERATION-NOT-ALLOWED"
         (not (null condition)))
  (check "条件带 mode 与 operation"
         (and (eq (eikonal.base:document-operation-not-allowed-mode condition)
                  audit-text-mode)
              (eq (eikonal.base:document-operation-not-allowed-operation
                   condition)
                  :wrap-inline)))
  (check "条件带缺少的能力 :TEXT.MARKUP"
         (eq (eikonal.base:document-operation-not-allowed-capability condition)
             :text.markup))
  (check "被拒绝后正文不变" (string= (text-of buffer) "abc"))
  (check "被拒绝后没有打开的 document 事务"
         (null (eikonal.document:current-document-transaction buffer)))
  (check "被拒绝后没有撤销条目"
         (not (eikonal.document:document-undoable-p buffer))))

(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode audit-text-mode))
       (object (eikonal.document:make-inline-object 42))
       (condition
         (not-allowed-condition
          (lambda ()
            (eikonal.base:session-edit session :insert-text
                                       :range (r (p 0 1) (p 0 1))
                                       :nodes (list object))))))
  (check "文本操作拒绝行内对象"
         (not (null condition)))
  (check "拒绝行内对象时能力是 :INLINE.OBJECT"
         (eq (eikonal.base:document-operation-not-allowed-capability condition)
             :inline.object))
  (check "拒绝行内对象后正文不变" (string= (text-of buffer) "abc"))
  (check "拒绝行内对象后没有撤销条目"
         (not (eikonal.document:document-undoable-p buffer))))

(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode audit-text-mode))
       (block (eikonal.document:make-block
               :quote (list (eikonal.document:make-text-run "q"))))
       (condition
         (not-allowed-condition
          (lambda ()
            (eikonal.base:session-edit session :insert-text
                                       :range (r (p 0 0) (p 0 0))
                                       :nodes (list block))))))
  (check "文本操作拒绝块"
         (not (null condition)))
  (check "拒绝块时能力是 :BLOCK.QUOTE"
         (eq (eikonal.base:document-operation-not-allowed-capability condition)
             :block.quote)))

(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode audit-frozen-mode))
       (condition
         (not-allowed-condition
          (lambda ()
            (eikonal.base:session-edit session :insert-text
                                       :range (r (p 0 0) (p 0 0))
                                       :nodes "X")))))
  (check "只读 mode 即使声明了 :TEXT.EDIT 也不能编辑"
         (not (null condition)))
  (check "只读拒绝的能力是 :DOCUMENT.READ-ONLY"
         (eq (eikonal.base:document-operation-not-allowed-capability condition)
             :document.read-only))
  (check "只读拒绝后正文不变" (string= (text-of buffer) "abc"))
  (check "只读拒绝后没有撤销条目"
         (not (eikonal.document:document-undoable-p buffer))))

(let* ((document (eikonal.document:make-text-document "help"))
       (session (eikonal.base:make-document-session
                 document :mode audit-text-mode :backend :builder))
       (condition
         (immutable-condition
          (lambda ()
            (eikonal.base:session-edit session :insert-text
                                       :range (r (p 0 0) (p 0 0))
                                       :nodes "X")))))
  (check "builder backend 的写入口报 DOCUMENT-IMMUTABLE-ERROR"
         (not (null condition)))
  (check "builder backend 被拒绝后正文不变"
         (string= (plain-of document) "help")))

;;; ---------------------------------------------------------------------------
;;; 9. 未知操作：拒绝且不改内容
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode audit-text-mode))
       (condition
         (not-allowed-condition
          (lambda ()
            (eikonal.base:session-edit session :audit-unknown-operation
                                       :range (r (p 0 0) (p 0 1)))))))
  (check "未知操作被 SESSION-EDIT 拒绝"
         (not (null condition)))
  (check "未知操作拒绝后没有撤销条目"
         (not (eikonal.document:document-undoable-p buffer))))

;; mode 可以声明一个能力，但这一阶段的 session 还没实现对应操作；必须报一个
;; EIKONAL.ERROR 子类（命令循环会显示它），而不是 typo 式的 CASE-FAILURE。
(let* ((buffer (make-buffer "# Title"))
       (markdown (eikonal.base:find-mode "markdown-mode"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode markdown))
       (condition
         (unsupported-condition
          (lambda ()
            (eikonal.base:session-edit session :set-heading
                                       :range (r (p 0 0) (p 0 1)))))))
  (check "已声明但 Phase A 未实现的结构操作报 UNSUPPORTED"
         (not (null condition)))
  (check "结构操作未实现时正文不变"
         (string= (text-of buffer) "# Title"))
  (check "结构操作未实现时没有撤销条目"
         (not (eikonal.document:document-undoable-p buffer))))

;;; ---------------------------------------------------------------------------
;;; 10. session 的 codec 入口
;;; ---------------------------------------------------------------------------

(let ((session (eikonal.base:make-buffer-document-session
                (make-buffer "hello") :mode audit-text-mode)))
  (check "session-serialize 用 mode 的 codec"
         (string= (eikonal.base:session-serialize session) "hello"))
  (check "session-parse 用 mode 的 codec"
         (string= (plain-of (eikonal.base:session-parse session "hi")) "hi")))

(let* ((markdown (eikonal.base:find-mode "markdown-mode"))
       (source "# Title")
       (document (eikonal.base:mode-parse-document markdown source))
       (session (eikonal.base:make-document-session
                 document :mode markdown :backend :tree)))
  (check "markdown session 的 serialize 走 :MARKDOWN codec"
         (string= (eikonal.base:session-serialize session) source)))

;; markdown 的真相是缓冲区源码：buffer session 的 serialize 必须取正文，不能要求
;; 传进来的是解析后的 markdown-document；文本编辑也直接写回源码。
(let* ((buffer (make-buffer "# Title"))
       (markdown (eikonal.base:find-mode "markdown-mode"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode markdown)))
  (check "markdown buffer session 的 serialize 取源码"
         (string= (eikonal.base:session-serialize session) "# Title"))
  (eikonal.base:session-edit session :insert-text
                             :range (r (p 0 0) (p 0 0))
                             :nodes "X")
  (check "markdown buffer session 的文本编辑写回源码"
         (string= (text-of buffer) "X# Title")))

;;; ---------------------------------------------------------------------------
;;; 只读的单一答案（2026-11-21）
;;;
;;; 以前 session 建好时把 buffer 只读拍一份快照，之后只查快照；tree 的多个窗格也各
;;; 抄一份。PAGE-READ-ONLY-P 改成 session 标志 + document 标志一起看，下面钉住三条。
;;; ---------------------------------------------------------------------------

;; 1. session 建好之后 buffer 才变只读：不能因为快照是 false 就放行。
(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode audit-text-mode)))
  (setf (eikonal.base:buffer-read-only-p buffer) t)
  (check "session 建好之后 buffer 才只读，编辑仍被拒绝"
         (not (null
               (not-allowed-condition
                (lambda ()
                  (eikonal.base:session-edit
                   session :insert-text
                   :range (r (p 0 0) (p 0 0)) :nodes "X"))))))
  ;; 命令表选可编辑表也走同一个答案：否则只读 buffer 仍进编辑表，按键一路走到
  ;; SESSION-EDIT 才报错（2026-11-21）。
  (check "surface 的 editable 判定也看 document 只读"
         (null (eikonal.editor.base::%document-surface-session-editable-p session)))
  (check "被拒绝后正文不变" (string= (text-of buffer) "abc")))

;; 2. 同一 tree document 的两个 session：只读属于 document，不按窗格分叉。
(let* ((document (eikonal.base:make-tree-document
                                     :nodes (list (eikonal.document:make-text-run "abc"))))
       (s1 (eikonal.base:make-document-session
            document :mode audit-text-mode :backend :tree))
       (s2 (eikonal.base:make-document-session
            document :mode audit-text-mode :backend :tree)))
  (setf (eikonal.base:tree-document-read-only-p document) t)
  (flet ((refused (session)
           (handler-case
               (progn (eikonal.base:session-edit
                       session :insert-text
                       :range (r (p 0 0) (p 0 0)) :nodes "X")
                      nil)
             (error () t))))
    (check "tree 只读：第一个 session 拒绝" (refused s1))
    (check "tree 只读：第二个 session 也拒绝（共享 document 标志）"
           (refused s2))
    (check "两次拒绝后正文不变"
           (string= (eikonal.document:document-plain-text document) "abc"))
    (setf (eikonal.base:tree-document-read-only-p document) nil)
    (check "解除只读后第一个 session 能写"
           (progn (eikonal.base:session-edit
                   s1 :insert-text :range (r (p 0 0) (p 0 0)) :nodes "X")
                  (string= (eikonal.document:document-plain-text document)
                           "Xabc")))))

;; 3. 撤销允许、重做拒绝：回退不是新写，重做会往只读页面里写字。
(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode audit-text-mode)))
  (eikonal.base:session-edit session :insert-text
                             :range (r (p 0 0) (p 0 0)) :nodes "X")
  (setf (eikonal.base:buffer-read-only-p buffer) t)
  (check "只读页面仍可撤销（回退不是新写）"
         (and (eikonal.base:session-undo session)
              (string= (text-of buffer) "abc")))
  (check "只读页面拒绝重做"
         (null (eikonal.base:session-redo session)))
  (check "拒绝重做后正文不变" (string= (text-of buffer) "abc")))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

(report-audit :label "document 能力检查")
(if (zerop *failures*)
    (progn (format t "~&@@@ DOCUMENT-CAPABILITIES-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ DOCUMENT-CAPABILITIES-FAILED~%") (uiop:quit 1)))
