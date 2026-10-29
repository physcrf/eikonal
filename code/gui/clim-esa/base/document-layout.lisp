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

(defun %layout-space-char-p (character)
  (member character '(#\Space #\Tab) :test #'char=))

(defun %layout-chunks (text)
  "Split TEXT into (chunk . offset) by words plus trailing whitespace."
  (let ((result '())
        (length (length text)))
    (loop with start = 0
          while (< start length)
          do (let* ((word-end (or (position-if #'%layout-space-char-p text
                                                :start start)
                                   length))
                    (chunk-end (if (< word-end length)
                                   (or (position-if-not
                                        #'%layout-space-char-p text
                                        :start word-end)
                                       length)
                                   length)))
               (push (cons (subseq text start chunk-end) start) result)
               (setf start chunk-end)))
    (nreverse result)))

(defstruct (layout-state
             (:constructor make-layout-state
                 (&key stream x width default-height)))
  stream x width default-height
  (boxes '())
  (line-items '())
  (line-width 0)
  (line-top 0)
  (max-width 0))

(defun %layout-flush-line (state)
  "Place the current line of STATE; update its top/width."
  (let ((items (layout-state-line-items state))
        (ascent 0)
        (descent 0)
        (width 0))
    (dolist (item items)
      (destructuring-bind (kind payload context item-width item-ascent
                           item-descent node-index start end)
          item
        (declare (ignore kind payload context node-index start end))
        (setf ascent (max ascent item-ascent)
              descent (max descent item-descent)
              width (+ width item-width))))
    (when (null items)
      (setf ascent (layout-state-default-height state)))
    (let ((baseline (+ (layout-state-line-top state) ascent))
          (cursor-x (layout-state-x state)))
      (dolist (item (reverse items))
        (destructuring-bind (kind payload context item-width item-ascent
                             item-descent node-index start end)
            item
          (push (if (eq kind :text)
                    (make-document-layout-box
                     :kind :text :node-index node-index
                     :start start :end end :text payload :context context
                     :x cursor-x :y (- baseline item-ascent)
                     :width item-width :ascent item-ascent
                     :descent item-descent)
                    (make-document-layout-box
                     :kind :object :node-index node-index :object payload
                     :x cursor-x :y (- baseline item-ascent)
                     :width item-width :ascent item-ascent
                     :descent item-descent))
                (layout-state-boxes state))
          (incf cursor-x item-width))))
    (setf (layout-state-max-width state)
          (max (layout-state-max-width state) width)
          (layout-state-line-top state) (+ (layout-state-line-top state)
                                           ascent descent)
          (layout-state-line-items state) '()
          (layout-state-line-width state) 0)))

(defun %layout-push-item (state kind payload context width ascent descent
                          node-index start end)
  (push (list kind payload context width ascent descent node-index start end)
        (layout-state-line-items state))
  (incf (layout-state-line-width state) width))

(defun %layout-push-chunk (state chunk offset context node-index start)
  "Push one word/space CHUNK, wrapping or splitting by character if needed."
  (let* ((stream (layout-state-stream state))
         (width (layout-state-width state))
         (style (render-context-text-style context))
         (absolute-start (+ start offset))
         (chunk-width (nth-value 0 (text-render-metrics chunk stream style))))
    (cond
      ((or (null width) (<= (+ (layout-state-line-width state) chunk-width) width))
       (multiple-value-bind (item-width item-ascent item-descent)
           (text-render-metrics chunk stream style)
         (%layout-push-item state :text chunk context item-width item-ascent
                            item-descent node-index absolute-start
                            (+ absolute-start (length chunk)))))
      ((and (layout-state-line-items state)
            (plusp (layout-state-line-width state)))
       (%layout-flush-line state)
       (%layout-push-chunk state chunk offset context node-index start))
      (t
       (loop for i from 0 below (length chunk)
             for character = (char chunk i)
             for piece = (string character)
             do (let ((piece-width (nth-value
                                    0 (text-render-metrics piece stream style))))
                  (when (and (layout-state-line-items state)
                             (> (+ (layout-state-line-width state) piece-width)
                                width))
                    (%layout-flush-line state))
                  (multiple-value-bind (item-width item-ascent item-descent)
                      (text-render-metrics piece stream style)
                    (%layout-push-item state :text piece context item-width
                                       item-ascent item-descent node-index
                                       (+ absolute-start i)
                                       (+ absolute-start i 1)))))))))

(defun %layout-push-text (state text context node-index start end)
  "Push a whole annotation segment TEXT, wrapping it by word when needed."
  (let* ((stream (layout-state-stream state))
         (width (layout-state-width state))
         (style (render-context-text-style context))
         (text-width (nth-value 0 (text-render-metrics text stream style))))
    (if (or (null width)
            (<= (+ (layout-state-line-width state) text-width) width))
        (multiple-value-bind (item-width item-ascent item-descent)
            (text-render-metrics text stream style)
          (%layout-push-item state :text text context item-width item-ascent
                             item-descent node-index start end))
        (dolist (chunk (%layout-chunks text))
          (%layout-push-chunk state (car chunk) (cdr chunk) context
                              node-index start)))))

(defun layout-document (document stream &key (x 0) (y 0)
                                          annotations width)
  "Measure DOCUMENT for WIDTH; answer a DOCUMENT-LAYOUT.

The node walk matches DRAW-DOCUMENT: text runs are split at annotation
endpoints, text wraps by word (then by character), inline objects move to the
next line when they do not fit, LINE-BREAK flushes a line, and a block takes one
box and closes the current line.  Nothing is drawn; STREAM is only asked for
font metrics."
  (let* ((annotations (or annotations
                          (eikonal.document:document-annotations document)))
         (default-style (eikonal.clim:medium-text-style stream))
         (state (make-layout-state
                 :stream stream :x x :width width
                 :default-height (eikonal.clim:text-style-height
                                  default-style stream))))
    (setf (layout-state-line-top state) y)
    (loop for node in (eikonal.document:document-nodes document)
          for index from 0
          do (case (eikonal.document:node-kind node)
               (:text
                (let* ((text (eikonal.document:node-text node))
                       (breakpoints (%run-breakpoints node index annotations)))
                  (loop for (start end) on breakpoints
                        while end
                        do (let* ((segment (subseq text start end))
                                  (context (%render-context-at
                                            node index start annotations)))
                             (%layout-push-text state segment context
                                                index start end)))))
               (:line-break
                (%layout-flush-line state))
               (:inline-object
                (let ((object (eikonal.document:node-object node)))
                  (multiple-value-bind (object-width object-ascent object-descent)
                      (inline-object-metrics object stream)
                    (when (and width (layout-state-line-items state)
                               (> (+ (layout-state-line-width state) object-width)
                                  width))
                      (%layout-flush-line state))
                    (%layout-push-item state :object object nil object-width
                                       object-ascent object-descent index 0 0))))
               (:block
                (when (layout-state-line-items state)
                  (%layout-flush-line state))
                (let ((context (%render-context-at node index 0 annotations)))
                  (multiple-value-bind (block-width block-height block-descent)
                      (node-metrics node stream context)
                    (declare (ignore block-descent))
                    (push (make-document-layout-box
                           :kind :block :node-index index :object node
                           :x x :y (layout-state-line-top state)
                           :width block-width :ascent block-height :descent 0)
                          (layout-state-boxes state))
                    (setf (layout-state-max-width state)
                          (max (layout-state-max-width state) block-width))
                    (incf (layout-state-line-top state) block-height))))))
    (%layout-flush-line state)
    (make-document-layout
     :boxes (nreverse (layout-state-boxes state))
     :width (layout-state-max-width state)
     :height (- (layout-state-line-top state) y)
     :node-count (eikonal.document:document-node-count document))))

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
