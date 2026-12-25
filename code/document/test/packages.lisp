;;; document 纯协议测试包（Q2-B2 快速套件）。
;;;
;;; 只依赖 eikonal.document + fiveam：不加载 CLIM、不开窗、不碰门禁脚本。
;;; 跑法见 dev/test-fast.lisp / `make test-fast`。
(defpackage #:eikonal.document.tests
  ;; 不 :use eikonal.document：它导出 BLOCK，和 CL:BLOCK 撞名；显式 import 更清楚。
  (:use #:common-lisp #:fiveam)
  (:import-from #:eikonal.document
                #:make-text-document
                #:document-plain-text
                #:document-node-count
                #:document-position-index
                #:document-position-offset
                #:document-end-position
                #:make-document-position
                #:make-document-position-path
                #:make-annotation
                #:annotation-attributes-at
                #:document-add-annotation
                #:position-same-gap-p
                #:position<
                #:position=
                #:range-empty-p
                #:make-document-range
                #:document-range-start
                #:document-replace
                #:document-insert
                #:document-delete
                #:make-text-run
                #:make-line-break
                #:make-block
                #:make-inline-object
                #:make-simple-document
                #:simple-document
                #:document-position-from-path
                #:document-position-valid-p
                #:document-position-valid-in-nodes-p
                #:document-position-canonical
                #:document-position-gap-p
                #:document-gap-prev
                #:document-gap-next
                #:document-gap-atoms
                #:document-gap-container
                #:document-node-at
                #:document-node-at-path
                #:document-shape
                #:document-nodes
                #:node
                #:node-kind
                #:node-text
                #:node-children
                #:node-object
                #:document-boundary-error
                #:document-fragment
                #:document-fragment-plain-text
                #:document-fragment-annotations
                #:document-fragment-nodes
                #:fragment-concatenate
                #:fragment-node-count
                #:document-annotations
                #:document-remap-annotations
                #:document-transaction-depth
                #:call-with-document-transaction-suspended
                #:call-with-document-command-transaction
                #:document-transaction
                #:document-transaction-commit
                #:document-commit-error
                #:document-commit-error-original
                #:document-commit-error-commit-error
                #:thread-ownership-error
                #:*document-context*
                #:*strict-document-transactions*
                #:make-block-edit-annotation-mapper
                #:make-block-span-annotation-mapper
                #:make-paths-drop-annotation-mapper
                #:annotation-attributes
                #:annotation-start
                #:annotation-end
                #:document-position-path
                #:document-revision
                #:document-edit-epoch
                #:document-structure-epoch
                #:with-document-transaction
                #:with-document-edit
                #:call-with-document-command-transaction
                #:document-state-error
                #:document-state-error-operation
                #:document-state-error-document
                #:document-state-error-revision
                #:document-undo-depth
                #:document-redo-depth
                #:document-undo
                #:document-redo
                #:check-document-invariants
                #:run-document-fuzz
                #:table-block-rows
                #:table-row-cells
                #:table-insert-row-after
                #:table-delete-row-at
                #:table-sort-rows-by)
  (:export #:run-document-tests))

(in-package #:eikonal.document.tests)

(def-suite :document
  :description "eikonal.document: 节点/位置/事务/撤销（纯层，无 CLIM）")

(defun run-document-tests ()
  (let ((results (5am:run :document)))
    (5am:explain! results)
    (5am:results-status results)))
