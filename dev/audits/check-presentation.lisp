;;; 审计：CP1 的 presentation 脊柱 —— 节点 kind/类型映射、handle 失效、记录数。
;;;
;;; 回答四个问题：
;;;
;;;   1. **类型**：document 节点给出 kind，eikonal.presentation 映射到 CLIM 类型；
;;;      heading/table-cell 仍是 block 的子类型（accept 用这条层级）。
;;;   2. **handle**：`(document path revision kind)` 能解析到节点；编辑/undo 后
;;;      旧 handle 必须失效，路径被新节点占用也不能改错对象。
;;;   3. **记录**：一次记录的整帧为每个可见盒段记一条 :SINGLE-BOX presentation；
;;;      记录数是「可见盒」量级，不是字符数；行内对象/标题/单元格都各自有记录。
;;;   4. **accept 路径**：从版面像素取路径，再按 pending kind 找最近的祖先，
;;;      BLOCK 能接受 HEADING、TABLE-CELL 能接受单元格文字；stale handle 被拒绝。
;;;
;;;   sbcl --non-interactive --load dev/audits/check-presentation.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  ;; 离屏记录流：绘制函数照常记录 record，不 graft 窗口。
  (ql:quickload "eikonal.clim.raster-image" :silent t))

;;; ---------------------------------------------------------------------------
;;; 构造
;;; ---------------------------------------------------------------------------

(defun make-cell (text)
  (eikonal.document:make-block
   :table-cell (list (eikonal.document:make-text-run (or text "")))))

(defun make-row (&rest texts)
  (eikonal.document:make-block :table-row (mapcar #'make-cell texts)))

(defun make-table (rows columns)
  (eikonal.document:make-block
   :table
   (loop for row below rows
         collect (eikonal.document:make-block
                  :table-row
                  (loop for column below columns
                        collect (make-cell (format nil "r~dc~d" row column)))))))

(defun make-wide-table-document (&key (rows 40) (columns 12))
  (eikonal.document:make-simple-document :nodes (list (make-table rows columns))))

(defun make-many-sections-document (&key (sections 500))
  "500 节：标题 + 正文 + 一个行内对象盒（P3 的公式走同一条 object-box 记录路径）。"
  (let ((object (eikonal.editor.base:make-box-object
                 :name :formula-proxy :width 22 :height 12)))
    (eikonal.document:make-simple-document
     :nodes
     (loop for index below sections
           append (list
                   (eikonal.document:make-block
                    :heading
                    (list (eikonal.document:make-text-run
                           (format nil "Section ~d" index)))
                    :attributes (list :level 2))
                   (eikonal.document:make-line-break)
                   (eikonal.document:make-text-run
                    (format nil "Body of section ~d with some ordinary text." index))
                   (eikonal.document:make-inline-object object)
                   (eikonal.document:make-line-break))))))

;;; ---------------------------------------------------------------------------
;;; 离屏记录
;;; ---------------------------------------------------------------------------

(defstruct render-result
  layout segments record-count node-record-count paint-ms consed)

(defun count-presentation-records (record &key node-handles-only)
  "递归数 RECORD 树里的 presentation record。

NODE-HANDLES-ONLY 时只数对象是 PRESENTATION-HANDLE 的节点记录；行内对象还留着
一条旧的对象 presentation（画图/打开链接用），它不是节点脊柱的一部分。"
  (let ((count 0))
    (labels ((walk (node)
               (when (and (eikonal.clim:presentationp node)
                          (or (not node-handles-only)
                              (eikonal.presentation:presentation-handle-p
                               (eikonal.clim:presentation-object node))))
                 (incf count))
               (eikonal.clim:map-over-output-records #'walk node)))
      (walk record))
    count))

(defun render-document (document &key (width 900) (height 700) (clip-p t))
  "把 DOCUMENT 记录着画一遍，返回 RENDER-RESULT（含可测的段数与耗时）。"
  (let (layout segments records paint-ms consed)
    (eikonal.clim.extensions:with-output-to-drawing-stream
        (stream :raster :pattern :width width :height height :recording-p t)
      (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
             (eikonal.editor.base::*document-surface-style-stream* stream))
        (setf layout
              (eikonal.typesetting:typeset-document
               document metrics :width (- width 24)
               :style-context #'eikonal.editor.base::document-surface-style-context))
        (let ((eikonal.editor.base::*presentation-segments* nil)
              (eikonal.editor.base::*collect-presentation-segments-p* t)
              (eikonal.editor.base::*presentation-document* document)
              (before (sb-ext:get-bytes-consed)))
          (let ((start (get-internal-real-time)))
            (eikonal.editor.base:paint-typeset-layout
             layout stream
             :x 12 :y 20
             :clip-y0 (and clip-p 0)
             :clip-y1 (and clip-p height))
            (setf paint-ms (* 1000.0 (/ (- (get-internal-real-time) start)
                                        internal-time-units-per-second))))
          (setf consed (- (sb-ext:get-bytes-consed) before)
                segments (nreverse eikonal.editor.base::*presentation-segments*)))
        (setf records (count-presentation-records
                       (eikonal.clim:stream-output-history stream)))
        (let ((node-records
                (count-presentation-records
                 (eikonal.clim:stream-output-history stream)
                 :node-handles-only t)))
          (return-from render-document
            (make-render-result :layout layout :segments segments
                                :record-count records
                                :node-record-count node-records
                                :paint-ms paint-ms :consed consed)))))))

;;; ---------------------------------------------------------------------------
;;; 1. kind 与 CLIM 类型映射
;;; ---------------------------------------------------------------------------

(let* ((heading (eikonal.document:make-block
                 :heading (list (eikonal.document:make-text-run "Title"))
                 :attributes '(:level 1)))
       (cell (make-cell "x"))
       (quote (eikonal.document:make-block
               :quote (list (eikonal.document:make-text-run "q"))))
       (run (eikonal.document:make-text-run "text"))
       (object-node (eikonal.document:make-inline-object
                     (eikonal.editor.base:make-box-object :width 10 :height 10))))
  (check "文本节点是 :TEXT-RUN"
         (eq :text-run (eikonal.presentation:node-presentation-kind run)))
  (check "标题块是 :HEADING（不是泛 BLOCK）"
         (eq :heading (eikonal.presentation:node-presentation-kind heading)))
  (check "表格单元格是 :TABLE-CELL"
         (eq :table-cell (eikonal.presentation:node-presentation-kind cell)))
  (check "引用是 :QUOTE（CP2 细分）"
         (eq :quote (eikonal.presentation:node-presentation-kind quote)))
  (check "行内对象是 :INLINE-OBJECT"
         (eq :inline-object (eikonal.presentation:node-presentation-kind object-node)))
  (check "HEADING 是 BLOCK 的子类型"
         (eikonal.presentation:presentation-kind-subtype-p :heading :block))
  (check "TABLE-CELL 是 BLOCK 的子类型"
         (eikonal.presentation:presentation-kind-subtype-p :table-cell :block))
  (check "TEXT-RUN 不是 BLOCK 的子类型"
         (not (eikonal.presentation:presentation-kind-subtype-p :text-run :block)))
  (check "kind -> CLIM 类型：BLOCK"
         (eq 'eikonal.presentation.types:block
             (eikonal.presentation:presentation-type-for-kind :block)))
  (check "kind -> CLIM 类型：HEADING"
         (eq 'eikonal.presentation.types:heading
             (eikonal.presentation:presentation-type-for-kind :heading)))
  (check "CLIM presentation 类型层级：HEADING <: BLOCK"
         (eikonal.clim:presentation-subtypep
          'eikonal.presentation.types:heading
          'eikonal.presentation.types:block))
  (check "CLIM presentation 类型层级：TABLE-CELL <: BLOCK"
         (eikonal.clim:presentation-subtypep
          'eikonal.presentation.types:table-cell
          'eikonal.presentation.types:block))
  (check "命令参数 BLOCK（CL:BLOCK 符号）映射到 :BLOCK"
         (eq :block (eikonal.editor.base::presentation-argument-kind 'block)))
  (check "命令参数 TABLE-CELL 映射到 :TABLE-CELL"
         (eq :table-cell (eikonal.editor.base::presentation-argument-kind 'table-cell)))
  (check "命令参数 MODE 不是节点类型"
         (null (eikonal.editor.base::presentation-argument-kind 'mode))))

;;; ---------------------------------------------------------------------------
;;; 2. handle 生命周期
;;; ---------------------------------------------------------------------------

(let* ((heading (eikonal.document:make-block
                 :heading (list (eikonal.document:make-text-run "Title"))
                 :attributes '(:level 1)))
       (document (eikonal.document:make-simple-document
                  :nodes (list heading
                               (eikonal.document:make-text-run "body"))))
       (handle (eikonal.presentation:presentation-handle-at-path
                document #(0)))
       (revision (eikonal.presentation:document-presentation-revision document)))
  (check "handle 有 document/path/revision/kind"
         (and (eq document (eikonal.presentation:presentation-handle-document handle))
              (equalp #(0) (eikonal.presentation:presentation-handle-path handle))
              (= revision (eikonal.presentation:presentation-handle-revision handle))
              (eq :heading (eikonal.presentation:presentation-handle-kind handle))))
  (check "handle 解析回节点" (eq heading (eikonal.presentation:presentation-handle-resolve handle)))
  (check "handle valid-p" (eikonal.presentation:presentation-handle-valid-p handle))
  (eikonal.document:with-document-transaction (document)
    (eikonal.document:document-insert document
                                      (eikonal.document:make-document-position 0 0)
                                      (list (eikonal.document:make-text-run "prefix"))))
  (check "编辑后旧 handle 失效"
         (not (eikonal.presentation:presentation-handle-valid-p handle)))
  (check "编辑后旧 handle 不解析（不能改错节点）"
         (null (eikonal.presentation:presentation-handle-resolve handle)))
  (check "编辑后路径 0 是新文本，不是旧标题"
         (let ((node (eikonal.document:document-node-at-path document #(0))))
           (and node (eq :text (eikonal.document:node-kind node)))))
  (let ((fresh (eikonal.presentation:presentation-handle-at-path document #(2))))
    (check "编辑后的新路径能取新 handle"
           (and fresh (eikonal.presentation:presentation-handle-valid-p fresh)))
    (eikonal.document:document-undo document)
    (check "undo 后 fresh handle 也失效"
           (not (eikonal.presentation:presentation-handle-valid-p fresh)))))

;;; ---------------------------------------------------------------------------
;;; 3. 记录：可见盒数，不是字符数
;;; ---------------------------------------------------------------------------

(let* ((document (make-many-sections-document))
       (result (render-document document))
       (segments (render-result-segments result))
       (handles (remove-duplicates (mapcar #'second segments) :test #'eq))
       (kinds (mapcar #'first segments)))
  (format t "~&@@@ 500 节：records=~d node-records=~d segments=~d distinct-handles=~d paint-ms=~,2f consed=~d~%"
          (render-result-record-count result)
          (render-result-node-record-count result)
          (length segments) (length handles)
          (render-result-paint-ms result) (render-result-consed result))
  (check "500 节：有记录" (plusp (length segments)))
  (check "500 节：节点记录数与段数一致"
         (= (length segments) (render-result-node-record-count result)))
  (check "500 节：每段对象都是 handle"
         (every (lambda (segment)
                  (eikonal.presentation:presentation-handle-p (second segment)))
                segments))
  (check "500 节：同一节点的多个盒段共用 handle"
         (< (length handles) (length segments)))
  (check "500 节：有 heading 记录" (member :heading kinds :test #'eq))
  (check "500 节：有 text-run 记录" (member :text-run kinds :test #'eq))
  (check "500 节：有 inline-object 记录" (member :inline-object kinds :test #'eq))
  (check "500 节：记录数低于 1000（可见盒，不是 500 节全文）"
         (< (length segments) 1000))
  (check "500 节：整帧绘制耗时低于 150ms（含 record 创建）"
         (< (render-result-paint-ms result) 150.0))
  ;; 编辑时的局部重绘：只画光标所在的窄带，不记 presentation（REPAINT-PANE-RECTS
  ;; 用 :record nil）。这条数字对应「3–6ms/键」的预算，不是整帧。
  (flet ((paint-band ()
           (let ((milliseconds nil))
             (eikonal.clim.extensions:with-output-to-drawing-stream
                 (stream :raster :pattern :width 900 :height 700 :recording-p t)
               (let ((start (get-internal-real-time)))
                 (eikonal.editor.base:paint-typeset-layout
                  (render-result-layout result) stream
                  :x 12 :y 20 :clip-y0 200 :clip-y1 250)
                 (setf milliseconds
                       (* 1000.0 (/ (- (get-internal-real-time) start)
                                    internal-time-units-per-second)))))
             milliseconds)))
    ;; 两次预热（首次字体度量/纹理缓存），再取 5 次的中位数。
    (paint-band)
    (paint-band)
    (let* ((times (sort (loop repeat 5 collect (paint-band)) #'<))
           (band-ms (nth 2 times)))
      (format t "~&@@@ 500 节：局部重绘（50px 带，不记录）min=~,2f median=~,2f max=~,2f~%"
              (first times) band-ms (car (last times)))
      (check "500 节：局部重绘中位数低于 20ms/帧" (< band-ms 20.0)))))

(let* ((document (make-wide-table-document))
       (result (render-document document))
       (segments (render-result-segments result))
       (kinds (mapcar #'first segments)))
  (format t "~&@@@ 40x12 宽表：records=~d node-records=~d segments=~d paint-ms=~,2f consed=~d~%"
          (render-result-record-count result)
          (render-result-node-record-count result)
          (length segments)
          (render-result-paint-ms result) (render-result-consed result))
  (check "宽表：有记录" (plusp (length segments)))
  (check "宽表：节点记录数与段数一致"
         (= (length segments) (render-result-node-record-count result)))
  (check "宽表：有 table-cell 记录" (member :table-cell kinds :test #'eq))
  (check "宽表：每个单元格一条记录（可见行 * 列）"
         (>= (count :table-cell kinds) 12))
  (check "宽表：记录数低于 1000" (< (length segments) 1000))
  (check "宽表：绘制耗时低于 60ms" (< (render-result-paint-ms result) 60.0)))

;;; ---------------------------------------------------------------------------
;;; 4. accept 路径：像素 -> 路径 -> 最近的 pending kind 祖先
;;; ---------------------------------------------------------------------------

(defun first-layout-path-matching (layout predicate &key (width 420) (height 320))
  "从版面左上扫到右下，返回第一个满足 PREDICATE 的 (values PATH X Y)。"
  (block found
    (loop for y from 1 below height by 5
          do (loop for x from 1 below width by 5
                   do (multiple-value-bind (path offset)
                          (eikonal.typesetting:layout-path-at layout x y)
                        (declare (ignore offset))
                        (when (and path (funcall predicate path))
                          (return-from found (values path x y))))))
    nil))

;;; 点击 Y 的滚动换算：pane-y = line-y + INSET - SCROLL。写错符号时只有在滚动后
;;; 才看得出来，所以先用纯函数钉住。
(let* ((inset eikonal.editor.base::+document-surface-inset+)
       (scroll 40)
       (line-y 123))
  (check "accept 点击的滚动像素换算"
         (= line-y
            (eikonal.editor.base::presentation-accept-content-y
             (+ line-y (- inset scroll)) scroll))))

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-block
                                :heading
                                (list (eikonal.document:make-text-run "Click me"))
                                :attributes '(:level 1))
                               (eikonal.document:make-line-break)
                               (make-table 2 3))))
       (result (render-document document :width 500 :height 360))
       (layout (render-result-layout result)))
  (multiple-value-bind (path x y)
      (first-layout-path-matching
       layout (lambda (path)
                (let ((node (eikonal.document:document-node-at-path document path)))
                  (and node
                       (some (lambda (depth)
                               (let ((ancestor
                                       (eikonal.document:document-node-at-path
                                        document (subseq path 0 depth))))
                                 (and ancestor
                                      (eq :heading
                                          (eikonal.presentation:node-presentation-kind
                                           ancestor)))))
                             (loop for depth from (length path) downto 1
                                   collect depth))))))
    (check "能在版面上找到标题文字（模拟点击）" (not (null path)))
    (when path
      (let ((handle (eikonal.editor.base::presentation-handle-at-layout-path
                     document path :block)))
        (check "点击标题文字、pending BLOCK：取到标题 handle"
               (and handle
                    (eq :heading
                        (eikonal.presentation:presentation-handle-kind handle))))
        (check "标题 handle 解析回标题节点"
               (eq (eikonal.document:document-node-at document 0)
                   (eikonal.presentation:presentation-handle-resolve handle)))
        (check "BLOCK 参数拿到的是块节点"
               (eq (eikonal.document:document-node-at document 0)
                   (eikonal.editor.base::presentation-argument-value handle 'block)))
        (format t "~&@@@ accept 标题：path=~s click=(~d,~d)~%" path x y))))
  (multiple-value-bind (path x y)
      (first-layout-path-matching
       layout (lambda (path)
                (let ((node (eikonal.document:document-node-at-path document path)))
                  (and node (eq :table-cell
                                (eikonal.presentation:node-presentation-kind node))))))
    (check "能在版面上找到表格单元格（模拟点击）" (not (null path)))
    (when path
      (let ((handle (eikonal.editor.base::presentation-handle-at-layout-path
                     document path :table-cell)))
        (check "点击单元格、pending TABLE-CELL：取到单元格 handle"
               (and handle
                    (eq :table-cell
                        (eikonal.presentation:presentation-handle-kind handle))))
        (check "TABLE-CELL 参数拿到的是单元格节点"
               (eq (eikonal.document:document-node-at-path document path)
                   (eikonal.editor.base::presentation-argument-value handle 'table-cell)))
        (format t "~&@@@ accept 单元格：path=~s click=(~d,~d)~%" path x y))))
  ;; stale handle 在参数适配处必须报错，而不是把新节点交给命令。
  (let ((handle (eikonal.presentation:presentation-handle-at-path
                 document #(2 0 0))))
    (eikonal.document:with-document-transaction (document)
      (eikonal.document:document-insert document
                                        (eikonal.document:make-document-position 0 0)
                                        (list (eikonal.document:make-text-run "x"))))
    (check "stale handle 被参数适配拒绝"
           (handler-case
               (progn (eikonal.editor.base::presentation-argument-value handle 'table-cell)
                      nil)
             (error () t)))))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

(report-audit :label "presentation 检查")
(if (zerop *failures*)
    (progn (format t "~&@@@ PRESENTATION-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ PRESENTATION-FAILED~%") (uiop:quit 1)))
