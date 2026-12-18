;;; typeset 的 text box 与布局缓存（GB1：从 ENGINE.LISP 拆出）。
(cl:in-package #:eikonal.typesetting)

(defun layout-cache-clear ()
  (clrhash *layouts*))

(defun %annotation-covers-p (record index offset)
  (destructuring-bind (annotation si so ei eo) record
    (declare (ignore annotation))
    (and (or (> index si) (and (= index si) (<= so offset)))
         (or (< index ei) (and (= index ei) (< offset eo))))))

(defun %context-for (context node index start end)
  "节点片段 [START,END) 的样式 plist：节点属性叠注解属性，再交给 style-context。

STYLE-CONTEXT（可选）是函数 (NODE START END ATTRIBUTES) -> plist，GUI 用它把
face/链接色解析成 :text-style/:ink/...；不给就直接用属性表。"
  (let ((attributes (copy-list (doc:node-attributes node))))
    (dolist (record (and (typeset-context-annotations context)
                         (gethash index (typeset-context-annotations context))))
      (when (%annotation-covers-p record index start)
        (destructuring-bind (annotation si so ei eo) record
          (declare (ignore si so ei eo))
          (setf attributes
                (append (doc:annotation-attributes annotation) attributes)))))
    ;; A heading block may carry only :LEVEL (older .eikon pages and
    ;; make-block-page headings); give its text runs the matching heading level
    ;; so the title still uses the heading style.
    (when (and *typeset-heading-level*
               (null (getf attributes :heading-level)))
      (setf attributes
            (list* :heading-level *typeset-heading-level* attributes)))
    ;; 表格第一行是表头：给文字补 :table-header，样式层会加粗（显示样式，不写进
    ;; 节点，编辑时不会把 `**` 带进源码）。
    (when (and *typeset-table-header-p*
               (null (getf attributes :table-header)))
      (setf attributes (list* :table-header t attributes)))
    (let ((fn (typeset-context-style-context context)))
      (if fn
          (funcall fn node start end attributes)
          attributes))))

(defun %make-text-box (metrics style start end string node-index
                       &optional context)
  (multiple-value-bind (width ascent descent advances)
      (measure-run metrics style string)
    (let* ((rise (let ((value (getf context :script-rise)))
                   (if (numberp value) value 0.0)))
           (length (length string))
           (offsets (make-array (1+ length) :initial-element 0.0))
           (x 0.0))
      (if advances
          (loop for index below length
                for advance across advances
                do (setf (aref offsets index) x)
                   (incf x advance))
          (setf x width))
      (setf (aref offsets length) x)
      (make-text-box
       :string string
       :style style
       :context context
       :width (if advances x width)
       :height (max 0.0 (+ ascent rise))
       :depth (max 0.0 (- descent rise))
       :rise rise
       :ascent ascent
       :descent descent
       :offsets offsets
       :node-index node-index
       :start start
       :end end))))

(defun %make-decoration-text-box (metrics style string source)
  "Measure STRING and return a DECORATION-BOX for SOURCE.

The geometry comes from the same MEASURE-RUN path as content text; the box type
guarantees PATH #() and NODE-INDEX -1."
  (multiple-value-bind (width ascent descent advances)
      (measure-run metrics style string)
    (let* ((length (length string))
           (offsets (make-array (1+ length) :initial-element 0.0))
           (x 0.0))
      (if advances
          (loop for index below length
                for advance across advances
                do (setf (aref offsets index) x)
                   (incf x advance))
          (setf x width))
      (setf (aref offsets length) x)
      (make-decoration-box
       :string string :style style
       :width (if advances x width)
       :height ascent :depth descent
       :ascent ascent :descent descent
       :offsets offsets :start 0 :end length
       :source source))))

(defun %text-boxes-range (node metrics style node-index start end context)
  (let* ((text (doc:node-text node))
         (boxes '())
         (index start)
         (segment-start start))
    (labels ((emit (to)
               (when (< segment-start to)
                 (push (%make-text-box metrics style segment-start to
                                       (subseq text segment-start to)
                                       node-index context)
                       boxes))
               (setf segment-start to))
             (space-char-p (character)
               (member character '(#\Space #\Tab #\Newline))))
      (loop while (< index end)
            do (let ((character (char text index)))
                 (cond
                   ((space-char-p character)
                    (emit index)
                    (let ((next (or (position-if-not #'space-char-p text
                                                     :start index :end end)
                                    end)))
                      (emit next)
                      (setf index next)))
                   ((%cjk-char-p character)
                    (when (> index segment-start) (emit index))
                    (incf index))
                   (t (incf index)))))
      (emit end))
    (nreverse boxes)))

(defun %text-boxes (node metrics context node-index boundaries)
  "把 NODE 按注释边界切成段，每段用 %CONTEXT-FOR 解析样式后再按字符切。"
  (let* ((text (doc:node-text node))
         (length (length text))
         (cuts (sort (remove-duplicates
                      (remove-if (lambda (cut) (or (<= cut 0) (>= cut length)))
                                 boundaries))
                     #'<))
         (boxes '())
         (start 0))
    (dolist (end (append cuts (list length)))
      (when (< start end)
        (let ((style-context (%context-for context node node-index start end)))
          (dolist (box (%text-boxes-range
                        node metrics
                        (getf style-context :text-style)
                        node-index start end style-context))
            (push box boxes))))
      (setf start end))
    (nreverse boxes)))
