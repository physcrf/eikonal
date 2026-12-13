;;; 结构化文本折叠的纯逻辑：view-state 里的折叠状态、隐藏范围、layout 谓词。
;;;
;;; 折叠不是 document 的一部分：这里只读 document 节点，写 view-state 的包私有状态。
;;; 同一份 document 的两个窗格可以各折各的；保存/undo/序列化都不认识折叠。
(cl:in-package #:eikonal.editor.base)

(defparameter +block-fold-package-state-key+ :block-fold
  "VIEW-STATE-PACKAGE-STATE 里折叠状态的 key。")

(defun block-fold-state (session)
  "SESSION 的折叠状态；第一次访问时建一个（默认全展开）。

用 EQUAL 表：key 是 `(:block-id N)` 或 `(:node <block>)`；后者靠 EQUAL 的 EQ 退化，
块被编辑替换后自然失效，不会把折叠状态挂到新块上。"
  (let* ((view-state (base:session-view-state session))
         (state (base:view-state-package-state
                 view-state +block-fold-package-state-key+)))
    (or state
        (setf (base:view-state-package-state
               view-state +block-fold-package-state-key+)
              (eikonal.fold:make-fold-state :test #'equal :weakness nil)))))

(defun block-fold-key (block)
  "BLOCK 的折叠 key：优先用稳定 :BLOCK-ID，否则用块对象本身。"
  (let ((id (getf (doc:node-attributes block) :block-id)))
    (if id
        (list :block-id id)
        (list :node block))))

(defun block-foldable-p (block)
  "BLOCK 是可折叠的 heading / list-item 吗？"
  (and (eq (doc:node-kind block) :block)
       (member (doc:node-block-kind block)
               '(:heading :list-item)
               :test #'eq)))

(defun block-folded-p (session block)
  "BLOCK 在 SESSION 里现在是折着的吗？"
  (and (block-foldable-p block)
       (eikonal.fold:fold-expanded-p (block-fold-state session)
                                     (block-fold-key block))))

(defun block-fold-toggle (session block)
  "切换 BLOCK 的折叠状态，返回切换后是否折着。"
  (unless (block-foldable-p block)
    (error "只有 heading / list-item 能折叠。"))
  (eikonal.fold:toggle-fold (block-fold-state session)
                            (block-fold-key block))
  (block-folded-p session block))

(defun block-fold-expanded-p (session block)
  "BLOCK 在 SESSION 里现在是展开的吗？（不可折叠块恒真）"
  (not (block-folded-p session block)))

(defun block-fold-level (block)
  (let ((level (getf (doc:node-attributes block) :level)))
    (if (and (integerp level) (<= 1 level 6)) level 1)))

(defun block-fold-indent (block)
  (or (getf (doc:node-attributes block) :indent) 0))

(defun %top-level-nodes (document)
  (coerce (doc:document-nodes document) 'vector))

(defun %heading-fold-end (nodes start level)
  "START 的标题折起来时，隐藏到下一个 level <= LEVEL 的标题之前。"
  (loop for index from (1+ start) below (length nodes)
        for node = (aref nodes index)
        when (and (eq (doc:node-kind node) :block)
                  (eq (doc:node-block-kind node) :heading)
                  (<= (block-fold-level node) level))
          return index
        finally (return (length nodes))))

(defun %list-item-fold-end (nodes start indent)
  "START 的列表项折起来时，隐藏后续嵌套项/续行，直到下一个同级或更外层的块。"
  (loop for index from (1+ start) below (length nodes)
        for node = (aref nodes index)
        when (eq (doc:node-kind node) :block)
          do (if (and (eq (doc:node-block-kind node) :list-item)
                      (> (block-fold-indent node) indent))
                 nil
                 (return index))
        finally (return (length nodes))))

(defun block-fold-ranges (document state)
  "返回折叠隐藏区间列表 `(START END KEY)`；START 含、END 不含。

只对顶层块计算；多个折叠的区间可以重叠，调用方取并集。

**没有折叠时直接返回空**：`%TOP-LEVEL-NODES` 会把整篇节点 coerce 成 vector，
大文档下每个光标移动都会走到这里；2026-12-13 的 20k 节点文档实测无折叠查询
~0.47ms/次，提前返回后为 0。"
  (let ((folded (eikonal.fold:fold-expanded-keys state)))
    (if (null folded)
        '()
        (let ((nodes (%top-level-nodes document))
              (ranges '()))
          (loop for index below (length nodes)
                for node = (aref nodes index)
                when (and (block-foldable-p node)
                          (member (block-fold-key node) folded :test #'equal))
                  do (let* ((end (case (doc:node-block-kind node)
                                   (:heading
                                    (%heading-fold-end nodes index
                                                       (block-fold-level node)))
                                   (:list-item
                                    (%list-item-fold-end nodes index
                                                         (block-fold-indent node)))
                                   (t (1+ index)))))
                       (when (< (1+ index) end)
                         (push (list (1+ index) end (block-fold-key node))
                               ranges))))
          (nreverse ranges)))))

(defun block-fold-hidden-key (state)
  "折叠状态的版面缓存指纹；key 里有对象时按打印表示排序，保证同一状态同一串。"
  (let ((keys (eikonal.fold:fold-expanded-keys state)))
    (format nil "~{~a~^|~}"
            (sort (mapcar #'prin1-to-string keys) #'string<))))

(defun block-fold-hidden-nodes (document state)
  "返回 `(values HIDDEN-NODES RANGES KEY)`。

HIDDEN-NODES 是 EQ 表：顶层节点 -> T（包括空行/正文段落）；RANGES 是折叠区间；
KEY 是给版面缓存用的指纹。"
  (let ((hidden (make-hash-table :test #'eq))
        (ranges (block-fold-ranges document state))
        (nodes (%top-level-nodes document)))
    (dolist (range ranges)
      (destructuring-bind (start end key) range
        (declare (ignore key))
        (loop for index from start below end
              do (setf (gethash (aref nodes index) hidden) t))))
    (values hidden ranges (block-fold-hidden-key state))))

(defun block-fold-hidden-node-p (hidden node)
  "HIDDEN 表里 NODE 是否被折叠隐藏。"
  (and hidden (gethash node hidden)))

(defun block-fold-hidden-index-p (ranges index)
  (some (lambda (range)
          (destructuring-bind (start end key) range
            (declare (ignore key))
            (<= start index (1- end))))
        ranges))

(defun block-fold-unfold-position (session position)
  "光标移到 POSITION 时，展开覆盖它顶层下标的折叠；返回是否改了状态。"
  (let ((state (block-fold-state session)))
    ;; 没有折叠时不要为每次光标移动扫描整篇文档。
    (when (null (eikonal.fold:fold-expanded-keys state))
      (return-from block-fold-unfold-position nil))
    (let* ((document (base:session-document session))
           (path (doc:document-position-path position))
           (index (and path (plusp (length path)) (aref path 0)))
           (changed nil))
      (when (and document index)
        (loop
          (let* ((ranges (block-fold-ranges document state))
                 (covering
                   (find-if (lambda (range)
                              (destructuring-bind (start end key) range
                                (declare (ignore key))
                                (<= start index (1- end))))
                            ranges)))
            (unless covering (return))
            (destructuring-bind (start end key) covering
              (declare (ignore start end))
              (setf (eikonal.fold:fold-expanded-p state key) nil
                    changed t)))))
      changed)))

(defun block-fold-foldable-blocks (document)
  (remove-if-not #'block-foldable-p
                 (doc:document-nodes document)))

(defun block-fold-collapse-all-blocks (session)
  "把文档里所有可折叠块都折起来。"
  (let ((document (base:session-document session))
        (state (block-fold-state session)))
    (eikonal.fold:fold-expand-all
     state
     (mapcar (lambda (block) (block-fold-key block))
             (block-fold-foldable-blocks document)))
    state))

(defun block-fold-expand-all-blocks (session)
  "展开所有折叠。"
  (eikonal.fold:fold-state-clear (block-fold-state session)))
