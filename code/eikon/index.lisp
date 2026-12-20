;;;; index.lisp --- 引用索引（XR1 X1）。
;;;;
;;;; 引用索引是文档图的一个派生视图：一次树遍历（含已加载 include 的 children）
;;;; 产出 label -> 目标、object identity -> 目标、顺序条目、重复 label、未加载
;;;; include。编号不落盘：节号/公式号来自 eikonal.typesetting 的单一
;;;; DOCUMENT-NUMBERING；这里只加 kind/路径/题注和 label 句柄。
;;;;
;;;; 运行时真相是 identity（inline object）或带 :label 的块节点；label 只用于
;;;; 保存/加载与跨会话。索引不做文本搜索、不读第二棵树。
(cl:in-package #:eikonal.eikon)

(defstruct (cross-reference-entry (:constructor %make-cross-reference-entry))
  "One cross-referenceable target in document order.

KIND is :section/:equation/:table/:code/:figure/:include/:block.  NUMBER is the
raw derived number string (\"2.1\", \"3\") or NIL for unnumbered targets.  OBJECT
is the inline object for :equation/:figure, the block node otherwise.  LABEL is
the normalized lowercase handle (or NIL).  PATH is the document path vector."
  kind number label object node path caption level)

(defstruct (cross-reference-duplicate (:constructor %make-cross-reference-duplicate))
  "A later target that reuses an already-registered label."
  label kind object node path)

(defstruct (cross-reference-index (:constructor %make-cross-reference-index))
  "The cached, derived view returned by CROSS-REFERENCE-INDEX."
  (entries '() :read-only t)
  (by-identity (make-hash-table :test #'eql) :read-only t)
  (by-label (make-hash-table :test #'equal) :read-only t)
  ;; Node -> entry, so layout can answer the table/code caption lookup without
  ;; scanning every entry for every block.
  (by-node (make-hash-table :test #'eq) :read-only t)
  (duplicates '() :read-only t)
  (unresolved '() :read-only t)
  (unloaded '() :read-only t)
  ;; XR1 X4: citation targets/sites, keyed by citation key.
  (citations (make-hash-table :test #'equal) :read-only t)
  (citation-order '() :read-only t)
  (citation-sites '() :read-only t)
  (cross-reference-sites '() :read-only t))

(defvar *cross-reference-index-cache*
  (make-hash-table :test #'eq :weakness :key)
  
  "DOCUMENT -> (CACHE-KEY . INDEX).  Keyed on revision + edit epoch + style token;
include loading advances the revision, so a loaded chapter invalidates naturally.")

(defun cross-reference-normalize-label (value)
  "Normalize a page label to the lowercase string handle, or NIL.

A keyword/symbol is syntax sugar for its name; an empty/blank string is no
label.  Labels are serialization handles, not runtime truth."
  (typecase value
    (null nil)
    (string (let ((trimmed (string-trim '(#\Space #\Tab #\Newline #\Return)
                                        value)))
              (and (plusp (length trimmed)) (string-downcase trimmed))))
    (symbol (cross-reference-normalize-label (string value)))
    (t nil)))

(defun cross-reference-object-label (object)
  "The label a target OBJECT/block declares, normalized, or NIL."
  (cond
    ((typep object 'eikonal.document:node)
     (cross-reference-normalize-label
      (getf (eikonal.document:node-attributes object) :label)))
    (t
     (cross-reference-normalize-label
      (eikonal.document:document-object-label object)))))

(defun cross-reference-node-caption (node)
  "Best-effort caption/plain text for a block NODE."
  (if (figure-block-p node)
      ;; 图块的孩子里还有图片和题注块；题注条目只能取题注，不能把图片的 alt/渲染文字
      ;; 也拼进 list-of-figures。
      (figure-block-caption-text node)
      (or (eikonal.document::block-caption-text node)
          (getf (eikonal.document:node-attributes node) :caption)
          ; swallow-ok: 交叉引用索引的 caption/style 可选元数据回落；索引数据仍可生成
          (ignore-errors (eikonal.document:node-rendered-text node)))))

(defun %cross-reference-style-token (style)
  (when style
    ;; The style object itself catches a runtime re-registration under the same
    ;; name; equal falls back to EQ for the structure.
    ; swallow-ok: 交叉引用索引的 caption/style 可选元数据回落；索引数据仍可生成
    (list (ignore-errors (eikonal.eikon:eikon-style-system style))
          ; swallow-ok: 交叉引用索引的 caption/style 可选元数据回落；索引数据仍可生成
          (ignore-errors (eikonal.eikon:eikon-style-name style))
          style)))

(defun %cross-reference-cache-key (document style)
  (list (eikonal.document:document-revision document)
        (eikonal.document:document-edit-epoch document)
        (%cross-reference-style-token style)
        ;; Bibliography loading changes citation labels/numbers without
        ;; advancing the revision; key on the database identity as well.
        (and (typep document 'eikon-document)
             (eikon-document-bibliography-database document))))

(defun %register-cross-reference-entry (entry entries by-identity by-label by-node
                                  duplicates)
  "Register ENTRY; the first target with a label wins, later ones become duplicates."
  (push entry entries)
  (when (cross-reference-entry-object entry)
    (setf (gethash (eikonal.document:document-object-identity
                    (cross-reference-entry-object entry))
                   by-identity)
          entry))
  (when (cross-reference-entry-node entry)
    (setf (gethash (cross-reference-entry-node entry) by-node) entry))
  (let ((label (cross-reference-entry-label entry)))
    (when label
      (let ((existing (gethash label by-label)))
        (if existing
            (push (%make-cross-reference-duplicate
                   :label label
                   :kind (cross-reference-entry-kind entry)
                   :object (cross-reference-entry-object entry)
                   :node (cross-reference-entry-node entry)
                   :path (cross-reference-entry-path entry))
                  duplicates)
            (setf (gethash label by-label) entry)))))
  (values entries duplicates))

;;; Derived figure/table/code numbers (XR1 X3).  The style's :CROSS-REFERENCES list
;;; supplies the format and scope; counters live only for one index build.

(defvar *cross-reference-cross-references* nil
  "Style :CROSS-REFERENCES list during an index build, or NIL (no counters).")
(defvar *cross-reference-chapter-level* nil
  "Chapter heading level for :SCOPE :CHAPTER cross-references, or NIL.")
(defvar *cross-reference-chapter* 0)
(defvar *cross-reference-counts* (make-hash-table :test #'eq))

(defun cross-reference-spec (kind)
  "The style cross-reference spec for KIND (:figure/:table/:code/:equation/:section)."
  (and *cross-reference-cross-references*
       (assoc kind *cross-reference-cross-references*)))

(defun cross-reference-spec-scope (kind)
  (let ((spec (cross-reference-spec kind)))
    (values (or (getf (rest spec) :scope) :document)
            (getf (rest spec) :chapter-level))))

(defun cross-reference-spec-format (kind)
  (getf (rest (cross-reference-spec kind)) :format))

(defun cross-reference-counter-key (spec kind)
  (or (getf (rest spec) :counter) kind))

(defun cross-reference-next-number (kind)
  "Increment KIND's counter and format it per the style scope, or NIL.

A spec with :COUNTER increments that shared counter instead of KIND's own key."
  (let ((spec (cross-reference-spec kind)))
    (when spec
      (multiple-value-bind (scope chapter-level) (cross-reference-spec-scope kind)
        (declare (ignore chapter-level))
        (let* ((counter-key (cross-reference-counter-key spec kind))
               (counter (progn
                          (incf (gethash counter-key
                                         *cross-reference-counts* 0))
                          (gethash counter-key *cross-reference-counts*))))
          (apply #'format nil (or (cross-reference-spec-format kind) "~d")
                 (if (eq scope :chapter)
                     (list *cross-reference-chapter* counter)
                     (list counter))))))))

(defun cross-reference-new-chapter ()
  "Start a chapter: reset only the counters declared :SCOPE :CHAPTER.

Document-scoped kinds (book code blocks use this) keep counting across
chapters; a blanket CLRHASH restarted them every chapter."
  (incf *cross-reference-chapter*)
  (dolist (spec *cross-reference-cross-references*)
    (when (eq (getf (rest spec) :scope) :chapter)
      (remhash (cross-reference-counter-key spec (first spec))
               *cross-reference-counts*))))

(defun %cross-reference-block-kind (node)
  "Map a block's kind to the cross-reference entry kind."
  (let ((kind (eikonal.document:node-block-kind node)))
    (case kind
      (:heading :section)
      (:table :table)
      (:code :code)
      (:figure :figure)
      (:include :include)
      (t (if (cross-reference-spec kind) kind :block)))))

(defun %cross-reference-block-number (node numbering kind)
  "The derived number for a block, if it has one.

Sections come from DOCUMENT-NUMBERING; table/code numbers are assigned only when
the block has a :CAPTION (XR1 §3.3) and the style declares :CROSS-REFERENCES."
  (case kind
    (:section (gethash node (eikonal.typesetting:document-numbering-headings numbering)))
    ((:table :code)
     (when (or (eikonal.document::block-caption-node node)
               (getf (eikonal.document:node-attributes node) :caption))
       (cross-reference-next-number kind)))
    (:figure
     ;; 图和旧 figure-object 一样始终占一个图号；没有题注的图也要有号。
     (cross-reference-next-number kind))
    (t (when (cross-reference-spec kind)
         (cross-reference-next-number kind)))))

(defun %cross-reference-entry-for-node (node path numbering)
  "Build the entry for NODE at PATH, or NIL when it is not a target."
  (case (eikonal.document:node-kind node)
    (:block
     (let* ((kind (%cross-reference-block-kind node))
            (number (%cross-reference-block-number node numbering kind))
            (label (cross-reference-object-label node)))
       (when (or label number)
         (%make-cross-reference-entry
          :kind kind
          :number number
          :label label
          :object node
          :node node
          :path path
          :caption (cross-reference-node-caption node)
          :level (and (eq kind :section)
                      (or (getf (eikonal.document:node-attributes node) :level)
                          (getf (eikonal.document:node-attributes node)
                                :heading-level)))))))
    (:inline-object
     (let ((object (eikonal.document:node-object node)))
       (let ((kind (eikonal.document:document-object-reference-kind object)))
         (when kind
           (let* ((label (cross-reference-object-label object))
                  (number (case kind
                            (:equation
                             (gethash node
                                      (eikonal.typesetting:document-numbering-equations
                                       numbering)))
                            (:figure (cross-reference-next-number :figure))
                            (t nil))))
             ;; Equations enter the index only when they have a label or a
             ;; number; figures always have a place (their caption may be the
             ;; only content) and consume the figure counter for the style.
             (when (or label number (not (eq kind :equation)))
               (%make-cross-reference-entry
                :kind kind
                :number number
                :label label
                :object object
                :node node
                :path path
                :caption (eikonal.document:document-object-caption object)
                :level nil)))))))))

(defun %register-citation (key object path citations citation-order
                            citation-sites numeric-p counter database unresolved)
  "Register one citation site; return (values COUNTER UNRESOLVED).

The first occurrence of a key allocates the numeric number and the entry; later
sites only bump the count.  Missing keys go to UNRESOLVED with a reason."
  (let ((record (gethash key citations)))
    (if record
        (progn
          (incf (getf record :count))
          (push (list :key key :path path :object object) citation-sites)
          (values counter unresolved citation-order citation-sites))
        (let* ((label (eikon-citation-label key database))
               ;; Missing keys keep [key?] and do not consume a number (XR1 D12).
               (number (and numeric-p label
                            (princ-to-string (incf counter))))
               (entry (%make-cross-reference-entry
                       :kind :citation
                       :number number
                       :label (format nil "cite/~a" key)
                       :object nil
                       :node nil
                       :path nil
                       :caption label
                       :level nil)))
          (setf (gethash key citations)
                (list :key key :label label :number number :count 1
                      :object object :entry entry))
          (push (list :key key :path path :object object) citation-sites)
          (push key citation-order)
          (unless label
            (push (list :key key :path path :reason
                        (if database :missing-key :no-database))
                  unresolved))
          (values counter unresolved citation-order citation-sites)))))

(defun %build-cross-reference-index (document style)
  "One tree walk: entries, identity/label tables, duplicates and unloaded includes."
  (let* ((numbering (eikonal.typesetting:document-numbering document))
         (*cross-reference-cross-references*
           (eikon-effective-cross-reference-specs style))
         (*cross-reference-chapter-level*
           (loop for spec in *cross-reference-cross-references*
                 when (eq (getf (rest spec) :scope) :chapter)
                   return (or (getf (rest spec) :chapter-level)
                              (getf (rest (cross-reference-spec :figure)) :chapter-level)
                              1)))
         (*cross-reference-chapter* 0)
         (*cross-reference-counts* (make-hash-table :test #'eq))
         (citation-style (and style (eikon-style-citation style)))
         (numeric-p (eq (getf citation-style :style) :numeric))
         (database
           (or (and (typep document 'eikon-document)
                    (eikon-document-bibliography-database document))
               ;; Imported .bib without a page-level header: use ebib's session
               ;; default database (runtime lookup; eikon does not depend on ebib).
               (let* ((package (find-package "EBIB"))
                      (symbol (and package
                                   (find-symbol "*DEFAULT-DATABASE*" package))))
                 (and symbol (boundp symbol) (symbol-value symbol)))))
         (citations (make-hash-table :test #'equal))
         (citation-order '())
         (citation-sites '())
         (cross-reference-sites '())
         (cross-reference-nodes '())
         (unresolved '())
         (citation-counter 0)
         (entries '())
         (by-identity (make-hash-table :test #'eql))
         (by-label (make-hash-table :test #'equal))
         (by-node (make-hash-table :test #'eq))
         (duplicates '())
         (unloaded '()))
    (labels ((walk-body (nodes site-path numbering)
               ;; Citations, cross-reference sources and labeled inline-object
               ;; targets inside a footnote body belong to the main document's
               ;; index; the site path is the footnote reference's
               ;; main-document path (the body has no separate main-tree
               ;; position).  Unlabeled body formulas keep their existing
               ;; unnumbered export, and body block targets (heading/table/code)
               ;; are not indexed yet because label materialization/rename would
               ;; need body paths.
               (loop for node across (coerce nodes 'vector)
                     do (when (eq (eikonal.document:node-kind node) :inline-object)
                          (let ((object (eikonal.document:node-object node)))
                            (when (typep object 'cross-reference)
                              (push (cons object site-path)
                                    cross-reference-nodes))
                            (let ((keys (eikon-citation-keys-of-object object)))
                              (dolist (key keys)
                                (multiple-value-setq
                                    (citation-counter unresolved citation-order
                                                       citation-sites)
                                  (%register-citation
                                   key object site-path citations citation-order
                                   citation-sites numeric-p citation-counter
                                   database unresolved))))
                            (when (cross-reference-object-label object)
                              (let ((entry (%cross-reference-entry-for-node
                                            node site-path numbering)))
                                (when entry
                                  (multiple-value-setq (entries duplicates)
                                    (%register-cross-reference-entry
                                     entry entries by-identity by-label by-node
                                     duplicates)))))))
                        (when (eq (eikonal.document:node-kind node) :block)
                          (when (cross-reference-object-label node)
                            (let ((entry (%cross-reference-entry-for-node
                                          node site-path numbering)))
                              (when entry
                                (multiple-value-setq (entries duplicates)
                                  (%register-cross-reference-entry
                                   entry entries by-identity by-label by-node
                                   duplicates)))))
                          (walk-body
                           (eikonal.document:node-children node)
                           site-path numbering))))
             (walk (nodes path)
               (loop for index from 0
                     for node across (coerce nodes 'vector)
                     for child-path = (concatenate 'vector path (vector index))
                     do (when (eq (eikonal.document:node-kind node) :inline-object)
                          (let ((object (eikonal.document:node-object node)))
                            (when (typep object 'cross-reference)
                              (push (cons object child-path) cross-reference-nodes))
                            (let ((keys (eikon-citation-keys-of-object object)))
                            (dolist (key keys)
                              (multiple-value-setq
                                  (citation-counter unresolved citation-order
                                                     citation-sites)
                                (%register-citation
                                 key (eikonal.document:node-object node)
                                 child-path citations citation-order
                                 citation-sites numeric-p citation-counter
                                 database unresolved))))
                            (when (typep object 'footnote-object)
                              (let ((body (footnote-body object)))
                                (walk-body
                                 (eikonal.document:document-nodes body)
                                 child-path
                                 (eikonal.typesetting:document-numbering body))))))
                        (when (and *cross-reference-chapter-level*
                                   (eq (eikonal.document:node-kind node) :block)
                                   (eq (eikonal.document:node-block-kind node) :heading)
                                   (eql (or (getf (eikonal.document:node-attributes node) :level)
                                            (getf (eikonal.document:node-attributes node)
                                                  :heading-level)
                                            1)
                                        *cross-reference-chapter-level*))
                          (cross-reference-new-chapter))
                        (let ((entry (%cross-reference-entry-for-node
                                      node child-path numbering)))
                          (when entry
                            (multiple-value-setq (entries duplicates)
                              (%register-cross-reference-entry
                               entry entries by-identity by-label by-node
                               duplicates))))
                        (when (eq (eikonal.document:node-kind node) :block)
                          (when (and (eikon-include-block-p node)
                                     (member (eikon-include-status node)
                                             '(:unloaded :missing :cycle :error)))
                            (push (list :path child-path
                                        :status (eikon-include-status node)
                                        :label (cross-reference-object-label node)
                                        :node node)
                                  unloaded))
                          (walk (eikonal.document:node-children node) child-path)))))
      (walk (eikonal.document:document-nodes document) #()))
    ;; Citation entries are registered after the walk so document-order entries
    ;; and the citation table stay independent of duplicate key sites.
    (dolist (key (reverse citation-order))
      (let ((entry (getf (gethash key citations) :entry)))
        (when entry
          (multiple-value-setq (entries duplicates)
            (%register-cross-reference-entry
             entry entries by-identity by-label by-node duplicates)))))
    (dolist (pair (nreverse cross-reference-nodes))
      (let* ((object (car pair))
             (path (cdr pair))
             (entry (or (and (cross-reference-identity object)
                             (gethash (cross-reference-identity object) by-identity))
                        (and (cross-reference-label object)
                             (gethash (cross-reference-label object) by-label)))))
        (push (list :object object :path path :entry entry) cross-reference-sites)))
    (%make-cross-reference-index
     :entries (nreverse entries)
     :by-identity by-identity
     :by-label by-label
     :by-node by-node
     :duplicates (nreverse duplicates)
     :unresolved (nreverse unresolved)
     :unloaded (nreverse unloaded)
     :citations citations
     :citation-order (nreverse citation-order)
     :citation-sites (nreverse citation-sites)
     :cross-reference-sites (nreverse cross-reference-sites))))

(defun cross-reference-index-clear-cache (&optional document)
  "Drop the cached index for DOCUMENT (or all documents)."
  (if document
      (remhash document *cross-reference-index-cache*)
      (clrhash *cross-reference-index-cache*))
  (values))

(defun eikon-cross-reference-index (document)
  "The cross-reference index of DOCUMENT using its current style (the page entry point)."
  (when (fboundp 'eikon-install-citation-provider)
    (eikon-install-citation-provider))
  (let ((host (and (typep document 'eikon-document)
                   (eikon-document-display-host document))))
    (if host
        ;; Footnote body / endnote projection documents resolve cross-references
        ;; and citations against the main document's index.
        (eikon-cross-reference-index host)
        (progn
          ;; Heading/caption text in an index entry uses the display projection; refresh
          ;; footnote markers (and other derived display caches) first.
          (eikonal.document:document-prepare-display document)
          (cross-reference-index
           ; swallow-ok: 交叉引用索引的 caption/style 可选元数据回落；索引数据仍可生成
           document :style (ignore-errors (eikon-document-style document)))))))

(defun cross-reference-index (document &key style)
  "The derived cross-reference index of DOCUMENT, cached per revision/edit/style.

ENTRIES is in document order.  BY-IDENTITY maps a target's session identity
(formula identity for equations) to its entry; BY-LABEL maps a normalized label
to the first target with that label; DUPLICATES lists later targets that reused
it.  UNLOADED lists include blocks whose chapters are not loaded; UNRESOLVED
receives cross-reference sites in X2.

The index never mutates the document and never stores numbers in it."
  (let* ((key (%cross-reference-cache-key document style))
         (cached (gethash document *cross-reference-index-cache*)))
    (if (and cached (equal (car cached) key))
        (cdr cached)
        (let ((index (%build-cross-reference-index document style)))
          (setf (gethash document *cross-reference-index-cache*)
                (cons key index))
          index))))

;;; ---------------------------------------------------------------------------
;;; Convenience queries (used by X2 commands and audits)
;;; ---------------------------------------------------------------------------

(defun cross-reference-entry-by-identity (index identity)
  "The entry of INDEX whose target identity is IDENTITY, or NIL."
  (and index identity
       (gethash identity (cross-reference-index-by-identity index))))

(defun document-citation-record (index key)
  "The citation record for KEY in INDEX, or NIL."
  (and index key (gethash key (cross-reference-index-citations index))))

(defun document-citation-number (index key)
  "KEY's numeric number string in INDEX, or NIL."
  (getf (document-citation-record index key) :number))

(defun document-citation-label (index key)
  "KEY's author-year label in INDEX, or NIL."
  (getf (document-citation-record index key) :label))

(defun cross-reference-entry-by-node (index node)
  "The entry whose target node/object path is NODE, or NIL."
  (and index node
       (gethash node (cross-reference-index-by-node index))))

(defun cross-reference-entry-by-label (index label)
  "The first entry of INDEX with normalized LABEL, or NIL."
  (and index label
       (gethash (cross-reference-normalize-label label)
                (cross-reference-index-by-label index))))
