;;;; 按行缓存的 Cluffer 文档视图。
;;;
;;;; 设计见 documentation/document-first-plan.md §3.9.1：
;;;;   * 每行保存 contents 快照、节点对象、节点/列索引；
;;;;   * 只消费 CLUFFER:UPDATE 的 create/modify/sync/skip，未改行复用节点对象；
;;;;   * 节点下标前缀和、行号二分、位置换算都在这里；
;;;;   * 注解缓存槽由 eikonal.base 填写（避免 base -> view -> base 的环）。
(cl:in-package #:eikonal.cluffer.document)

(defstruct (line-entry
             (:constructor %make-line-entry
                 (&key source contents nodes item-columns item-count break)))
  "一行在视图里的缓存。SOURCE 是 Cluffer 行对象；未改行复用整个 entry。"
  (source nil :read-only t)
  (contents "" :read-only t :type string)
  (nodes '() :read-only t)
  (item-columns #() :read-only t)
  (item-count 0 :read-only t :type (integer 0 *))
  (break nil :read-only t))

(defclass document-view ()
  ((buffer :initarg :buffer :reader document-view-buffer)
   (revision :initform nil)
   (time :initform nil)
   (lines :initform #() :accessor %lines)
   (starts :initform #(0) :accessor %starts)
   (nodes :initform nil :accessor %nodes)
   (version :initform 0 :reader document-view-version)
   (annotations :initform nil :accessor document-view-annotations)
   (annotation-serial :initform nil :accessor document-view-annotation-serial)
   (lock :initform (bt:make-lock "eikonal.cluffer.document")
         :reader %lock)))

(defvar *views* (make-hash-table :test #'eq :weakness :key :synchronized t)
  "Cluffer buffer -> document-view。弱键：buffer 回收后视图跟着回收。")

(defun document-view (buffer)
  "BUFFER（eikonal.cluffer:buffer）的文档视图；没有就建一个。"
  (or (gethash buffer *views*)
      (let ((view (make-instance 'document-view :buffer buffer)))
        ;; 先同步一次，保证返回的视图可用；初始 revision 由调用方下次给。
        (document-view-sync view nil)
        (setf (gethash buffer *views*) view)
        view)))

(defun document-view-line-count (view)
  (document-view-sync view nil)
  (length (%lines view)))

(defun document-view-line-start (view line)
  (document-view-sync view nil)
  (aref (%starts view) line))

(defun document-view-line-nodes (view line)
  (document-view-sync view nil)
  (line-entry-nodes (aref (%lines view) line)))

(defun document-view-line-item-count (view line)
  (document-view-sync view nil)
  (line-entry-item-count (aref (%lines view) line)))

;;; ---------------------------------------------------------------------------
;;; 行缓存
;;; ---------------------------------------------------------------------------

(defun %line-contents (items)
  "一行的 contents 快照；行内对象占一个空格（与它占一列一致）。"
  (with-output-to-string (out)
    (loop for item across items
          do (write-char (if (characterp item) item #\Space) out))))

(defun %make-entry (line)
  (let* ((items (cluffer:items line))
         (node-specs '())
         (run '())
         (run-start 0)
         (column 0))
    (labels ((flush ()
               (when run
                 (push (list :text (coerce (nreverse run) 'string) run-start)
                       node-specs)
                 (setf run '()))))
      (loop for item across items
            do (if (characterp item)
                   (progn
                     (unless run (setf run-start column))
                     (push item run))
                   (progn
                     (flush)
                     (push (list :object item column) node-specs)))
               (incf column))
      (flush))
    (let* ((specs (nreverse node-specs))
           (nodes (mapcar (lambda (spec)
                            (ecase (first spec)
                              (:text (doc:make-text-run (second spec)))
                              (:object (doc:make-inline-object (second spec)))))
                          specs))
           (columns (coerce (mapcar (lambda (spec) (third spec)) specs)
                            'vector)))
      (%make-line-entry
       :source line
       :contents (%line-contents items)
       :nodes nodes
       :item-columns columns
       :item-count (length items)
       :break (doc:make-line-break)))))

;;; ---------------------------------------------------------------------------
;;; 消费 CLUFFER:UPDATE
;;; ---------------------------------------------------------------------------

(defun %rebuild-indexes (view)
  (let* ((lines (%lines view))
         (count (length lines))
         (starts (make-array (1+ count)))
         (node-index 0)
         (all '()))
    (loop for line-number below count
          for entry = (aref lines line-number)
          do (setf (aref starts line-number) node-index)
             (dolist (node (line-entry-nodes entry))
               (push node all))
             (incf node-index (length (line-entry-nodes entry)))
             (when (< line-number (1- count))
               (push (line-entry-break entry) all)
               (incf node-index)))
    (setf (aref starts count) node-index
          (%starts view) starts
          (%nodes view) (nreverse all)
          (slot-value view 'version) (1+ (slot-value view 'version)))))

(defun document-view-sync (view revision)
  "把 VIEW 同步到 BUFFER 当前内容。REVISION 与上次相同就跳过；NIL 强制同步。"
  (when view
    (bt:with-lock-held ((%lock view))
      (unless (and revision (eql revision (slot-value view 'revision)))
        (let* ((old (if (plusp (length (%lines view))) (%lines view) #()))
               (old-length (length old))
               (cursor 0)
               (new '()))
          (labels ((copy-entry ()
                     (when (< cursor old-length)
                       (push (aref old cursor) new)
                       (incf cursor)))
                   (create (line)
                     (push (%make-entry line) new))
                   (modify (line)
                     (push (%make-entry line) new)
                     (incf cursor))
                   (sync (line)
                     ;; 丢掉被删掉的旧行，直到遇见回调给的未改行。
                     (loop while (and (< cursor old-length)
                                      (not (eq (line-entry-source
                                                (aref old cursor))
                                               line)))
                           do (incf cursor))
                     (if (< cursor old-length)
                         (copy-entry)
                         ;; 防御：旧视图没有这一行（例如首次同步时的边界），
                         ;; 直接建一条，下一次 UPDATE 会把它对齐。
                         (push (%make-entry line) new)))
                   (skip (count)
                     (dotimes (i count)
                       (declare (ignore i))
                       (copy-entry))))
            (let ((time (cluffer:update (document-view-buffer view)
                                        (slot-value view 'time)
                                        #'sync #'skip #'modify #'create)))
              (setf (slot-value view 'time) time)))
          (setf (%lines view) (coerce (nreverse new) 'vector))
          (%rebuild-indexes view)
          (setf (slot-value view 'revision) revision))))))

;;; ---------------------------------------------------------------------------
;;; 查询
;;; ---------------------------------------------------------------------------

(defun %ensure (view revision)
  (document-view-sync view revision)
  view)

(defun document-view-node-count (view &optional revision)
  (%ensure view revision)
  (aref (%starts view) (1- (length (%starts view)))))

(defun document-view-nodes (view &key (start 0) end (revision nil))
  (%ensure view revision)
  (let ((nodes (%nodes view)))
    (if (or (plusp start) end)
        (subseq nodes start (or end (length nodes)))
        nodes)))

(defun document-view-node-at (view index &optional revision)
  "INDEX 处的节点；LINE-BREAK 也返回缓存对象，因而连续读 EQ。"
  (%ensure view revision)
  (let* ((starts (%starts view))
         (count (1- (length starts)))
         (total (aref starts count)))
    (unless (<= 0 index (1- total))
      (error 'doc:document-boundary-error
             :document view
             :position (doc:make-document-position index 0)))
    ;; 二分最后一个 starts <= index 的行
    (let ((low 0) (high (1- count)))
      (loop while (< low high)
            do (let ((mid (floor (+ low high 1) 2)))
                 (if (<= (aref starts mid) index)
                     (setf low mid)
                     (setf high (1- mid)))))
      (let* ((line low)
             (start (aref starts line))
             (relative (- index start))
             (entry (aref (%lines view) line))
             (nodes (line-entry-nodes entry)))
        (cond ((< relative (length nodes))
               (nth relative nodes))
              ((= relative (length nodes))
               ;; 行末的 line-break；最后一行没有 break，但 total 已排除。
               (line-entry-break entry))
              (t
               (error 'doc:document-boundary-error
                      :document view
                      :position (doc:make-document-position index 0))))))))

(defun document-view-line-column->position (view line column &optional revision)
  (%ensure view revision)
  (let* ((lines (%lines view))
         (line (max 0 (min line (1- (length lines)))))
         (entry (aref lines line))
         (start (aref (%starts view) line))
         (nodes (line-entry-nodes entry))
         (columns (line-entry-item-columns entry))
         (item-count (line-entry-item-count entry))
         (column (max 0 (min column item-count))))
    (if (= column item-count)
        (doc:make-document-position (+ start (length nodes)) 0)
        (or (loop for node in nodes
                  for node-column across columns
                  for relative from 0
                  for offset = (- column node-column)
                  do (cond ((and (typep node 'doc:text-run)
                                 (<= 0 offset)
                                 (< offset (length (doc:node-text node))))
                            (return (doc:make-document-position
                                     (+ start relative) offset)))
                           ((and (typep node 'doc:inline-object)
                                 (zerop offset))
                            (return (doc:make-document-position
                                     (+ start relative) 0)))))
            (doc:make-document-position (+ start (length nodes)) 0)))))

(defun document-view-position->line-column (view position &optional revision)
  (%ensure view revision)
  (let* ((starts (%starts view))
         (line-count (1- (length starts)))
         (target (doc:document-position-index position))
         (offset (doc:document-position-offset position)))
    (unless (<= 0 target (aref starts line-count))
      (error 'doc:document-boundary-error :document view :position position))
    (let ((line (loop for n below line-count
                      when (< target (aref starts (1+ n)))
                        return n
                      finally (return (1- line-count)))))
      (let* ((entry (aref (%lines view) line))
             (start (aref starts line))
             (relative (- target start))
             (nodes (line-entry-nodes entry))
             (columns (line-entry-item-columns entry))
             (count (length nodes)))
        (if (< relative count)
            (let ((node (nth relative nodes)))
              (unless (or (and (typep node 'doc:text-run)
                               (< offset (length (doc:node-text node))))
                          (and (not (typep node 'doc:text-run))
                               (zerop offset)))
                (error 'doc:document-boundary-error
                       :document view :position position))
              (values line
                      (+ (aref columns relative)
                         (if (typep node 'doc:text-run) offset 0))))
            (progn
              (unless (and (= relative count) (zerop offset))
                (error 'doc:document-boundary-error
                       :document view :position position))
              (values line (line-entry-item-count entry))))))))
