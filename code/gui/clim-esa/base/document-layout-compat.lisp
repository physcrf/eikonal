;;; document-layout：按 document 节点量一遍版面，回答每个文字/对象框的绝对位置。
;;;
;;; 这是「编辑区按 document 节点布局」的第一层：现在编辑区仍按 Cluffer 行，但
;;; document 窗口、未来的可编辑 document 视图都需要同一套几何。这里不画东西，
;;; 只量；DRAW-DOCUMENT 仍负责画。命中测试和光标映射都从这些框读。
;;;
;;; 一个文本 run 会被注解端点切开，再按 WIDTH 折行；每个可见片段是一个
;;; DOCUMENT-LAYOUT-BOX。框里记 NODE-INDEX/START/END，所以点击能还原成
;;; (节点下标, run 内偏移)。行内对象是一个原子框，块暂时也按一个原子框处理。
(cl:in-package #:eikonal.editor.base)

(defstruct (document-layout-box
             (:constructor make-document-layout-box
                 (&key kind node-index (start 0) (end 0) text context object
                       (x 0) (y 0) (width 0) (ascent 0) (descent 0))))
  "One placed piece of a document: :TEXT, :OBJECT or :BLOCK.

X/Y are the absolute top-left; ASCENT/DESCENT are relative to the baseline.
For :TEXT, TEXT is the visible substring and START/END are offsets in its
text-run.  For :OBJECT, OBJECT is the inline object.  For :BLOCK, ASCENT is the
block's whole height and OBJECT is the block node."
  (kind :text :read-only t)
  (node-index 0 :type (integer 0 *) :read-only t)
  (start 0 :type (integer 0 *) :read-only t)
  (end 0 :type (integer 0 *) :read-only t)
  (text "" :read-only t)
  (context nil :read-only t)
  (object nil :read-only t)
  (x 0 :read-only t)
  (y 0 :read-only t)
  (width 0 :read-only t)
  (ascent 0 :read-only t)
  (descent 0 :read-only t))

(defstruct (document-layout
             (:constructor make-document-layout
                 (&key boxes (width 0) (height 0) (node-count 0))))
  "The measured boxes of one document, plus its overall extent."
  (boxes '() :read-only t)
  (width 0 :read-only t)
  (height 0 :read-only t)
  (node-count 0 :type (integer 0 *) :read-only t))

(defmethod print-object ((object document-layout) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~d box~:p ~,1fx~,1f"
            (length (document-layout-boxes object))
            (document-layout-width object)
            (document-layout-height object))))

(defun %compat-context (node node-annotations index offset)
  (declare (ignore index))
  (let ((attributes (copy-list (eikonal.document:node-attributes node))))
    (dolist (annotation node-annotations)
      (let ((start (eikonal.document:document-position-offset
                    (eikonal.document:annotation-start annotation)))
            (end (eikonal.document:document-position-offset
                  (eikonal.document:annotation-end annotation))))
        (when (and (<= start offset) (< offset end))
          (setf attributes
                (append (eikonal.document:annotation-attributes annotation)
                        attributes)))))
    (make-render-context
     :text-style (getf attributes :text-style)
     :ink (or (getf attributes :ink)
              (and (getf attributes :link) (link-ink)))
     :background-ink (getf attributes :background-ink)
     :presentation (getf attributes :presentation)
     :link (getf attributes :link)
     :strikethrough (getf attributes :strikethrough))))

(defun %all-text-nodes (nodes)
  (loop for node in nodes
        append (if (eq (eikonal.document:node-kind node) :block)
                   (%all-text-nodes (eikonal.document:node-children node))
                   (list node))))

(defun %fallback-link (document text)
  (let ((node (find-if (lambda (node)
                         (and (eq (eikonal.document:node-kind node) :text)
                              (getf (eikonal.document:node-attributes node) :link)
                              (search text (eikonal.document:node-text node))))
                       (%all-text-nodes (eikonal.document:document-nodes document)))))
    (and node (getf (eikonal.document:node-attributes node) :link))))

(defun %annotation-index (annotations)
  "node-index -> 该节点上的 annotation 列表；避免每个 text-box 扫全表。"
  (let ((table (make-hash-table :test #'eql)))
    (dolist (annotation annotations table)
      (let ((s-index (eikonal.document:document-position-index
                      (eikonal.document:annotation-start annotation)))
            (e-index (eikonal.document:document-position-index
                      (eikonal.document:annotation-end annotation))))
        (push annotation (gethash s-index table))
        (unless (= s-index e-index)
          (push annotation (gethash e-index table)))))))

(defun %annotation-boundaries (annotations index start end)
  (let ((result (list start end)))
    (dolist (annotation annotations (sort (remove-duplicates result) #'<))
      (let* ((s-index (eikonal.document:document-position-index
                       (eikonal.document:annotation-start annotation)))
             (e-index (eikonal.document:document-position-index
                       (eikonal.document:annotation-end annotation)))
             (s-offset (eikonal.document:document-position-offset
                        (eikonal.document:annotation-start annotation)))
             (e-offset (eikonal.document:document-position-offset
                        (eikonal.document:annotation-end annotation))))
        (when (= s-index index)
          (push (max start (min end s-offset)) result))
        (when (= e-index index)
          (push (max start (min end e-offset)) result))))))

(defun %node-at (document index)
  (and (< index (eikonal.document:document-node-count document))
       (eikonal.document:document-node-at document index)))

(defun %layout-document-uncached (document stream &key (x 0) (y 0) annotations width)
  "无缓存的兼容投影。"
  (let* ((annotations (or annotations
                          (eikonal.document:document-annotations document)))
         (metrics (make-clim-metrics stream))
         (typeset (eikonal.typesetting:typeset-document
                   document metrics :width (or width 1000000)))
         (annotation-index (%annotation-index annotations))
         (boxes '()))
    (labels ((convert (box line-y)
               (cond
                 ((eikonal.typesetting:text-box-p box)
                  (let* ((index (eikonal.typesetting:text-box-node-index box))
                         (start (eikonal.typesetting:text-box-start box))
                         (end (eikonal.typesetting:text-box-end box))
                         (offsets (eikonal.typesetting:text-box-offsets box))
                         (style (eikonal.typesetting:text-box-style box))
                         (boundaries
                           (let ((node-annotations (gethash index annotation-index)))
                             (if node-annotations
                                 (%annotation-boundaries node-annotations index start end)
                                 (list start end))))
                         (ranges (loop for (a b) on boundaries
                                       while b
                                       collect (cons a b))))
                    (dolist (range ranges)
                      (let* ((from (car range))
                             (to (cdr range))
                             (node (%node-at document index))
                             (node-annotations (gethash index annotation-index))
                             (context (if node
                                          (%compat-context node node-annotations index from)
                                          (make-render-context)))
                             (text (subseq (eikonal.typesetting:text-box-string box)
                                           (- from start) (- to start)))
                             (x-offset (aref offsets (- from start)))
                             (width (- (aref offsets (- to start)) x-offset)))
                        (unless (render-context-link context)
                          (let ((link (%fallback-link document text)))
                            (when link (setf (render-context-link context) link))))
                        (push (make-document-layout-box
                               :kind :text :node-index index
                               :start from :end to :text text
                               :context context
                               :x (+ x (eikonal.typesetting:box-x box) x-offset)
                               :y line-y
                               :width width
                               :ascent (eikonal.typesetting:box-height box)
                               :descent (eikonal.typesetting:box-depth box))
                              boxes)))))
                 ((typep box 'typeset-object-box)
                  (let ((object (typeset-object-box-object box)))
                    (push (make-document-layout-box
                           :kind :object
                           :node-index (or (position object
                                                     (eikonal.document:document-nodes document)
                                                     :key (lambda (node)
                                                            (and (eq (eikonal.document:node-kind node)
                                                                     :inline-object)
                                                                 (eikonal.document:node-object node)))
                                                     :test #'eq)
                                           0)
                           :object object
                           :x (+ x (eikonal.typesetting:box-x box)) :y line-y
                           :width (eikonal.typesetting:box-width box)
                           :ascent (eikonal.typesetting:box-height box)
                           :descent (eikonal.typesetting:box-depth box))
                          boxes)))
                 ((eikonal.typesetting:vbox-p box)
                  (push (make-document-layout-box
                         :kind :block
                         :x (+ x (eikonal.typesetting:box-x box)) :y line-y
                         :width (eikonal.typesetting:box-width box)
                         :ascent (eikonal.typesetting:box-height box)
                         :descent (eikonal.typesetting:box-depth box))
                        boxes)
                  (dolist (child (eikonal.typesetting:vbox-children box))
                    (dolist (child-box (eikonal.typesetting:line-box-boxes child))
                      (convert child-box
                               (+ line-y (eikonal.typesetting:line-box-y child))))))
                 (t
                  (push (make-document-layout-box
                         :kind :block
                         :x (+ x (eikonal.typesetting:box-x box)) :y line-y
                         :width (eikonal.typesetting:box-width box)
                         :ascent (eikonal.typesetting:box-height box)
                         :descent (eikonal.typesetting:box-depth box))
                        boxes)))))
      (loop for line across (eikonal.typesetting:layout-lines typeset)
            for line-y = (+ y (eikonal.typesetting:line-box-y line))
            do (dolist (box (eikonal.typesetting:line-box-boxes line))
                 (convert box line-y))))
    (make-document-layout
     :boxes (nreverse boxes)
     :width (eikonal.typesetting:layout-width typeset)
     :height (eikonal.typesetting:layout-height typeset)
     :node-count (eikonal.document:document-node-count document))))

(defvar *compat-layout-cache*
  (make-hash-table :test #'eq :weakness :key :synchronized t))

(defun layout-document (document stream &key (x 0) (y 0) annotations width)
  "旧 API 的形状；连续 layout/draw 共用一次 typeset 投影。"
  (let* ((annotations (or annotations
                          (eikonal.document:document-annotations document)))
         (key (list x y width annotations
                    (eikonal.document:document-revision document)))
         (cached (gethash document *compat-layout-cache*)))
    (if (and cached (equal key (car cached)))
        (cdr cached)
        (let ((layout (%layout-document-uncached
                       document stream :x x :y y
                       :annotations annotations :width width)))
          (setf (gethash document *compat-layout-cache*) (cons key layout))
          layout))))

(defun %layout-text-offset (box x stream)
  "Character offset inside BOX's text at pixel X, with BOX's own style."
  (let* ((text (document-layout-box-text box))
         (style (render-context-text-style (document-layout-box-context box)))
         (dx (- x (document-layout-box-x box))))
    (if (<= dx 0)
        0
        (loop for i from 0 below (length text)
              for prefix = (subseq text 0 (1+ i))
              for width = (nth-value 0 (text-render-metrics prefix stream style))
              when (> width dx)
                return i
              finally (return (length text))))))

(defun document-layout-position-at-pixel (layout x y &optional stream)
  "The document position under (X, Y), as (values NODE-INDEX OFFSET).

Only text and inline-object boxes are hit-tested: a click in the gap between
them answers NIL, which lets the caller fall back to line/caret handling.
A block is atomic and answers its own node index with offset 0."
  (let ((box (find-if
              (lambda (box)
                (and (<= (document-layout-box-x box) x)
                     (< x (+ (document-layout-box-x box)
                             (document-layout-box-width box)))
                     (<= (document-layout-box-y box) y)
                     (< y (+ (document-layout-box-y box)
                             (document-layout-box-ascent box)
                             (document-layout-box-descent box)))))
              (document-layout-boxes layout))))
    (unless box
      (return-from document-layout-position-at-pixel (values nil nil)))
    (case (document-layout-box-kind box)
      (:text
       (unless stream
         (return-from document-layout-position-at-pixel (values nil nil)))
       (values (document-layout-box-node-index box)
               (+ (document-layout-box-start box)
                  (%layout-text-offset box x stream))))
      (:object
       (let ((index (document-layout-box-node-index box)))
         (if (< x (+ (document-layout-box-x box)
                     (/ (document-layout-box-width box) 2)))
             (values index 0)
             (values (min (1+ index) (document-layout-node-count layout))
                     0))))
      (:block
       (values (document-layout-box-node-index box) 0)))))

(defun document-layout-link-at (layout x y)
  "LAYOUT 坐标 (X, Y) 下的链接：text box 的 :LINK，或 :LINK 对象的 target。

纯函数；surface/聊天/document 窗口的命中都从这里读，不再各写一套。"
  (let ((box (find-if
              (lambda (box)
                (and (<= (document-layout-box-x box) x)
                     (< x (+ (document-layout-box-x box)
                             (document-layout-box-width box)))
                     (<= (document-layout-box-y box) y)
                     (< y (+ (document-layout-box-y box)
                             (document-layout-box-ascent box)
                             (document-layout-box-descent box)))))
              (document-layout-boxes layout))))
    (when box
      (case (document-layout-box-kind box)
        (:text
         (render-context-link (document-layout-box-context box)))
        (:object
         (let ((object (document-layout-box-object box)))
           (and (eq (eikonal.document:document-object-kind object) :link)
                (eikonal.document:document-object-link-target object))))
        (t nil)))))

(defun document-layout-position-pixels (layout node-index offset &optional stream)
  "Where the caret at (NODE-INDEX, OFFSET) is, as (values X Y ASCENT DESCENT).

Y is the top of the caret's box.  For text it measures the prefix; a caret past
a wrapped box's end uses that box's right edge.  NIL when the node has no box.
"
  (let* ((candidates
           (remove-if-not
            (lambda (box) (= (document-layout-box-node-index box) node-index))
            (document-layout-boxes layout)))
         (box (or (find-if
                   (lambda (box)
                     (and (eq (document-layout-box-kind box) :text)
                          (<= (document-layout-box-start box) offset)
                          (< offset (document-layout-box-end box))))
                   candidates)
                  (find-if
                   (lambda (box)
                     (and (eq (document-layout-box-kind box) :text)
                          (= (document-layout-box-end box) offset)))
                   candidates)
                  (first candidates))))
    (unless box
      (return-from document-layout-position-pixels (values nil nil nil nil)))
    (case (document-layout-box-kind box)
      (:text
       (unless stream
         (return-from document-layout-position-pixels (values nil nil nil nil)))
       (let* ((start (document-layout-box-start box))
              (end (document-layout-box-end box))
              (text (document-layout-box-text box))
              (style (render-context-text-style
                      (document-layout-box-context box)))
              (k (max 0 (min (- offset start) (min (length text) (- end start)))))
              (width (nth-value
                      0 (text-render-metrics (subseq text 0 k) stream style))))
         (values (+ (document-layout-box-x box) width)
                 (document-layout-box-y box)
                 (document-layout-box-ascent box)
                 (document-layout-box-descent box))))
      (t
       (values (if (plusp offset)
                   (+ (document-layout-box-x box)
                      (document-layout-box-width box))
                   (document-layout-box-x box))
               (document-layout-box-y box)
               (document-layout-box-ascent box)
               (document-layout-box-descent box))))))
