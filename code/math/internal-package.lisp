;;;; P1.6：实现辅助的显式命名空间。
;;;;
;;;; 这些符号在 EIKONAL.MATH 里由实现使用，但不再作为 173 个公共导出的一部分；
;;;; 外部需要时走 EIKONAL.MATH.INTERNAL。必须在所有实现文件之后加载，才能
;;;; import-from 到已存在的符号。

;;; ---------------------------------------------------------------------------
;;; 实现辅助（P1.6）：不属于 FORMULA 对象/编辑命令的公共契约。
;;;
;;; 这些符号仍在 EIKONAL.MATH 包里由实现使用；外部需要时走这个显式命名空间，
;;; 而不是把 195 个导出都当成 API。新增项必须同时过 CHECK-API-EXPORTS 的审计。
;;; ---------------------------------------------------------------------------

(defpackage #:eikonal.math.internal
  (:use #:cl)
  (:import-from #:eikonal.math
   #:formula-content-argument-indices
   #:formula-edit-state-redo-stack
   #:formula-editor-clear-cell
   #:formula-editor-delete-empty-fence
   #:formula-editor-reset-typing
   #:formula-editor-wrap-at
   #:formula-editor-wrap-selection-binary
   #:formula-editor-wrap-selection-fence
   #:formula-empty-slot
   #:formula-empty-slot-paths
   #:formula-node-index-in
   #:formula-path-less-p
   #:formula-path-string
   #:formula-restore-expression
   #:formula-scale-for-stream
   #:formula-structure-closing-character-p
   #:formula-structure-opening-character-p
   #:formula-structure-operator-kind
   #:formula-typed-identifier
   #:formula-from-sibling
   #:draw-tex-box
   #:formula-editor-focus-next
   )
  (:export
   #:formula-content-argument-indices
   #:formula-edit-state-redo-stack
   #:formula-editor-clear-cell
   #:formula-editor-delete-empty-fence
   #:formula-editor-reset-typing
   #:formula-editor-wrap-at
   #:formula-editor-wrap-selection-binary
   #:formula-editor-wrap-selection-fence
   #:formula-empty-slot
   #:formula-empty-slot-paths
   #:formula-node-index-in
   #:formula-path-less-p
   #:formula-path-string
   #:formula-restore-expression
   #:formula-scale-for-stream
   #:formula-structure-closing-character-p
   #:formula-structure-opening-character-p
   #:formula-structure-operator-kind
   #:formula-typed-identifier
   #:formula-from-sibling
   #:draw-tex-box
   #:formula-editor-focus-next
   ))
