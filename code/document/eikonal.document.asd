;;;; EIKONAL.DOCUMENT --- the node-sequence protocol behind a buffer.
;;;;
;;;; This system is the first layer of the document model described in
;;;; documentation/document-model.md.  It knows about nodes, positions, ranges,
;;;; annotations and fragments, and nothing else: no CLIM, no window, no
;;;; buffer.  EIKONAL.BASE's TEXT-DOCUMENT is a subclass of SIMPLE-DOCUMENT,
;;;; so the protocol owns the text and every edit goes through its transaction
;;;; API.
;;;;
;;;; The package is deliberately separate from EIKONAL.BASE, which has its own
;;;; BUFFER class and the editing layer; this system never talks about buffers,
;;;; sessions or views.

(defsystem "eikonal.document"
  :version "1.0.0"
  :description "Node, position, annotation and fragment protocol for eikonal documents"
  :license "BSD"
  ;; D7：模型层错误都挂在 EIKONAL.ERROR 下；document 是纯协议，但条件根是
  ;; 零依赖的底层系统，不构成环。
  :depends-on ("eikonal.conditions")
  :serial t
  :in-order-to ((test-op (test-op "eikonal.document/tests")))
  :components ((:file "packages")
               (:file "protocol")
               (:file "protocol-nodes")
               (:file "protocol-inline-object-slice")
               (:file "protocol-position")
               (:file "protocol-document")
               (:file "document-inline-slice")
               ;; UD3：表格/代码基础块的纯操作（GUI 与 eikonal.eikon 共用）。
               (:file "block-operations")
               ;; 列表组件：:list-item 段、自动编号序号（Eikonal 自己的列表语义）。
               (:file "list")
               ;; 标题组件：标题谓词与附录起始标记（`:appendix t`）。
               (:file "heading")
               ;; XR1 X1: 文档对象 identity 协议与对象图查询。
               (:file "identity")
               (:file "objects")
               (:file "objects-compat")
               (:file "objects-resolve")
               (:file "annotation")
               (:file "fragment")
               ;; 事务：document 的每次编辑都是一个事务（见 TRANSACTION.LISP）。
               (:file "transaction")
               (:file "simple-document")
               ;; 编辑方法（run 内位置、注解重映射）：从 simple-document 拆出，
               ;; 让那个文件只留存储与原语（文件大小棘轮）。
               (:file "simple-document-edit")
               ;; 树文档的「源码感知文本插入」钩子（从 simple-document 拆出）。
               (:file "tree-insert-protocol")
               ;; 变更通知（NOTE-DOCUMENT-CHANGE）从 SIMPLE-DOCUMENT 拆出来：
               ;; 读 %LISTENERS / DOCUMENT-REVISION，必须排在它之后、UNDO 之前。
               (:file "notify")
               ;; document 级撤销/重做（见 UNDO.LISP）；排在 SIMPLE-DOCUMENT 之后：
               ;; 它用那里的编辑原语与 undo/redo 槽。
               (:file "undo")
               ;; DI1：结构不变量与 REPL fuzz（不是门禁）。
               (:file "invariants")))

(defsystem "eikonal.document/tests"
  :version "1.0.0"
  :description "document 纯协议：位置/事务/撤销/fragment（Q2-B2 快速套件）"
  :license "BSD"
  :depends-on ("eikonal.document" "fiveam")
  :components ((:module "test"
                :serial t
                :components ((:file "packages")
                             (:file "protocol")
                             (:file "properties")
                             (:file "table")
                             ;; CM3 T1: the gap algebra (valid/canonical/prev/
                             ;; next/atoms) checked over every shape.
                             (:file "gap")
                             ;; CM3 T4: nested same-container replace/insert/delete.
                             (:file "nested-edit")
                             ;; CM3 T5: content text vs rendered text.
                             (:file "text-projection")
                             ;; CM3: annotation endpoints on split/merged runs.
                             (:file "annotation-spans")
                             ;; DI1: path-aware invariant checker regressions.
                             (:file "invariants"))))
  :perform (test-op (operation component)
             (declare (ignore operation component))
             (unless (uiop:symbol-call :eikonal.document.tests :run-document-tests)
               (error "document tests failed"))))
