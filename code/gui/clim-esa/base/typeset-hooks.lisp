;;;; GUI 侧的 typeset 绘制钩子。
;;;;
;;;; EX1.1 之后，绘制遍历与叶子的默认实现在 `eikonal.typesetting.clim`；这里只放
;;;; 「只有 GUI 才需要」的那几件事：
;;;;
;;;;   * CLIM presentation 记录（导出层不记）；
;;;;   * 惰性盒恢复时的样式流环境（样式变量属于 document surface）；
;;;;   * 记录公式子式/算子的子盒 presentation。
;;;;
;;;; 这些钩子都是泛型默认 NIL 的特化，所以没有 GUI 的进程（导出）不会付任何代价，
;;;; 也不需要条件加载。
(cl:in-package #:eikonal.editor.base)

(declaim (special *document-surface-style-stream*
                  *document-surface-style-base-context*))

;;; ---------------------------------------------------------------------------
;;; 一次绘制的 presentation 作用域
;;; ---------------------------------------------------------------------------

(defmethod eikonal.typesetting.clim:call-with-typeset-presentation-scope (thunk)
  "同一节点的多个盒段（文本按换行切）共用一个 handle；只有记录的整帧才建缓存。"
  (if *presentation-document*
      (let ((*presentation-handle-cache* (make-hash-table :test #'equalp)))
        (funcall thunk))
      (funcall thunk)))

;;; ---------------------------------------------------------------------------
;;; 惰性盒恢复：重新绑定样式流
;;; ---------------------------------------------------------------------------

(defmethod eikonal.typesetting:with-metrics-environment
    ((metrics eikonal.typesetting.clim:clim-metrics) thunk)
  "惰性盒恢复在绘制/查询之外发生时，重新绑定样式流和基准上下文。"
  (let ((*document-surface-style-stream* (eikonal.typesetting.clim:clim-metrics-stream metrics))
        (*document-surface-style-base-context* nil))
    (funcall thunk)))

;;; ---------------------------------------------------------------------------
;;; 文本
;;; ---------------------------------------------------------------------------

(defmethod eikonal.typesetting.clim:note-painted-text-presentation
    (stream presentation x1 y1 x2 y2)
  "编辑区的 RENDER-TEXT 带 :PRESENTATION 时记一段（ts typeset 盒走下面那条）。"
  (present-text-span presentation stream x1 y1 x2 y2))

(defmethod eikonal.typesetting.clim:note-typeset-text-presentation
    ((painter eikonal.typesetting.clim:typeset-painter) box x1 y1 x2 y2)
  "一个 text-box 一条 presentation，按 NODE 路径（不是每字符一条）。"
  (let* ((stream (eikonal.typesetting.clim:typeset-painter-stream painter))
         (context (eikonal.typesetting:text-box-context box))
         (path (eikonal.typesetting:text-box-path box)))
    (present-node-segment stream path
                          (if (getf context :link) :link :text-run)
                          x1 y1 x2 y2)))

;;; ---------------------------------------------------------------------------
;;; 行内对象（含公式子式/算子）
;;; ---------------------------------------------------------------------------

(defmethod eikonal.typesetting.clim:draw-typeset-inline-object
    (object stream x baseline ascent)
  "GUI 的绘制路径：先记对象自己的 presentation，再画（与 EX1.1 之前一致）。"
  (present-inline-object object stream x baseline ascent))

(defun present-object-sub-boxes (stream object node-path x baseline box)
  "记录 OBJECT 的子盒 presentation（公式子式/算子）。

CHILD 的几何是相对对象左缘/基线的；NODE-PATH 指向 document 里的 inline-object
节点，子式路径放进 handle 的 :INTERNAL-PATH 参数。没有 kind/type 的子盒跳过。"
  ;; 不在 presentation 记录上下文里时，别为每个公式遍历子盒/算子盒。
  (unless (and *presentation-document*
               (eikonal.clim:output-recording-stream-p stream)
               (eikonal.clim:stream-recording-p stream))
    (return-from present-object-sub-boxes nil))
  (dolist (child (eikonal.typesetting.clim:typeset-object-box-children box))
    (let ((source (eikonal.typesetting:box-source child)))
      (when source
        (let ((kind (eikonal.presentation:inline-object-sub-box-presentation-kind
                     object source)))
          (when kind
            (let ((type (eikonal.presentation:presentation-type-for-kind kind)))
              (when type
                (present-node-segment
                 stream node-path kind
                 (+ x (eikonal.typesetting:box-x child))
                 (- baseline (eikonal.typesetting:box-height child))
                 (+ x (eikonal.typesetting:box-x child)
                    (eikonal.typesetting:box-width child))
                 (+ baseline (eikonal.typesetting:box-depth child))
                 :presentation-type type
                 :parameters (list :internal-path source)))))))))
  ;; 没有 BOX-SOURCE 的额外盒（公式算子）：由对象自己的协议给出。
  (dolist (entry (eikonal.presentation:inline-object-extra-presentation-boxes
                  object :stream stream))
    (let ((kind (getf entry :kind))
          (source (getf entry :source))
          (child (getf entry :box))
          (parameters (getf entry :parameters)))
      (let ((type (eikonal.presentation:presentation-type-for-kind kind)))
        (when (and kind source child type)
          (present-node-segment
           stream node-path kind
           (+ x (eikonal.typesetting:box-x child))
           (- baseline (eikonal.typesetting:box-height child))
           (+ x (eikonal.typesetting:box-x child)
              (eikonal.typesetting:box-width child))
           (+ baseline (eikonal.typesetting:box-depth child))
           :presentation-type type
           :parameters (list* :internal-path source parameters)))))))

(defmethod eikonal.typesetting.clim:note-typeset-object-presentation
    ((painter eikonal.typesetting.clim:typeset-painter) box x1 y1 x2 y2)
  "行内对象根盒 + 对象自己的子盒；对象本身由绘制层在记录之后画。"
  (let* ((stream (eikonal.typesetting.clim:typeset-painter-stream painter))
         (object (eikonal.typesetting.clim:typeset-object-box-object box))
         (path (eikonal.typesetting:box-source box))
         (baseline (eikonal.typesetting.clim:typeset-painter-baseline painter)))
    (when (and (vectorp path) (plusp (length path)))
      (let ((kind (eikonal.presentation:inline-object-presentation-kind object)))
        (present-node-segment stream path kind x1 y1 x2 y2)
        ;; 对象自己的子盒（公式子式）：只记录，不重放绘制；每条 presentation
        ;; 的 object 仍是 handle，具体子式路径在 :INTERNAL-PATH 参数里。
        (present-object-sub-boxes stream object path x1 baseline box)))))

;;; ---------------------------------------------------------------------------
;;; 块
;;; ---------------------------------------------------------------------------

(defmethod eikonal.typesetting.clim:note-typeset-block-presentation
    ((painter eikonal.typesetting.clim:typeset-painter) box x y width height)
  "整块的 presentation（标题/表格单元格命令要指认一整块时的锚点）。"
  (let ((kind (block-presentation-kind
               (eikonal.typesetting:block-box-kind box))))
    (when kind
      (present-node-segment
       (eikonal.typesetting.clim:typeset-painter-stream painter)
       (eikonal.typesetting:block-box-path box)
       kind x y (+ x width) (+ y height)))))
