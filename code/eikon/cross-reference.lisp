;;;; cross-reference.lisp --- 引用对象（XR1 X2）。
;;;;
;;;; 引用的运行时真相是目标 identity（公式/块节点）或外部条目 key；label 只是
;;;; 保存/加载时物化的句柄。对象里存 identity + 最近 label（+ 可选子对象 path），
;;;; 页面写法是 (xref "fig/bands")，脚本可以用 MAKE-CROSS-REFERENCE 直接给对象。
;;;;
;;;; 渲染文字由索引派生：编号不落盘，删除目标后显示悬空占位，undo/relink 后复活。
(in-package #:eikonal.eikon)

(defclass cross-reference ()
  ((%identity :initarg :identity :initform nil :accessor cross-reference-identity
              :documentation "目标对象的会话 identity；加载前/悬空时 NIL。")
   (%label :initarg :label :initform nil :accessor cross-reference-label
           :documentation "最近一次已知 label（保存句柄 + 悬空显示）；小写字符串。")
   (%path :initarg :path :initform nil :accessor cross-reference-path
          :documentation "可选子对象路径（公式子式/单元格），v1 未用。")
   (%superscript :initarg :superscript :initform nil :accessor cross-reference-superscript
                 :documentation "标记按上标渲染（作者单位角标这类文字角标）。")
   (%suffix :initarg :suffix :initform nil :accessor cross-reference-suffix
            :documentation "紧跟标记文字的分隔符（多单位角标之间的逗号），属于标记文字本身。")
   (%display-text :initform nil :accessor cross-reference-cached-display-text
                  :documentation "最近一次排版解析出的文字；绘制时用，避免每帧查索引。")
   (%display-runs :initform nil :accessor cross-reference-cached-display-runs
                  :documentation "最近一次排版解析出的 (text attributes width) runs。"))
  (:documentation "A cross-reference to a document object identity or a citation target."))

(defun make-cross-reference (target &key label path superscript suffix)
  "A cross-reference to TARGET: an object (identity) or a label string.

With an object, the session identity is stored and the current label (if any)
is remembered for serialization.  With a string/keyword, IDENTITY stays NIL
until RELINK-CROSS-REFERENCES resolves the label after page load.

SUPERSCRIPT raises the marker and shrinks it (author affiliation marks);
SUFFIX is a literal separator drawn as part of the marker (the comma
between two affiliations of one author)."
  (flet ((build (initargs)
           (apply #'make-instance 'cross-reference
                  :superscript superscript :suffix suffix initargs)))
    (etypecase target
      (string (build (list :label (cross-reference-normalize-label (or label target))
                           :path path)))
      (symbol (build (list :label (cross-reference-normalize-label (or label target))
                           :path path)))
      (t
       (let ((resolved-label (or label (cross-reference-object-label target))))
         (build (list :identity (eikonal.document:document-object-identity target)
                      :label (cross-reference-normalize-label resolved-label)
                      :path path)))))))

(defun cross-reference (target &key label path superscript suffix)
  "Lisp/script constructor for a cross-reference (see MAKE-CROSS-REFERENCE)."
  (make-cross-reference target :label label :path path
                        :superscript superscript :suffix suffix))

(defun xref (target &key label path superscript suffix)
  "页面写法 `(xref TARGET :SUPERSCRIPT T :SUFFIX \",\")` 的构造器。"
  (cross-reference target :label label :path path
                   :superscript superscript :suffix suffix))

;;; ---------------------------------------------------------------------------
;;; 文献条目标签约定：`cite/<key>`，<key> 是 BibTeX 键。
;;; ---------------------------------------------------------------------------

(defparameter *citation-label-prefix* "cite/"
  "文献条目标签的前缀：条目标签是 `cite/<key>`。")

(defun citation-entry-label (key)
  "文献键 KEY 对应的条目标签（`cite/<key>`）。"
  (format nil "~a~a" *citation-label-prefix* key))

(defun citation-key-from-label (label)
  "标签 LABEL 是 `cite/<key>` 时给 <key>，否则 NIL。"
  (and (stringp label)
       (uiop:string-prefix-p *citation-label-prefix* label)
       (subseq label (length *citation-label-prefix*))))

(defun cross-reference-entry-citation-key (entry)
  "文献条目 ENTRY 的引用键（BibTeX 键）；非文献条目或标签不是 `cite/<key>` 给 NIL。"
  (and entry
       (eq (cross-reference-entry-kind entry) :citation)
       (citation-key-from-label (cross-reference-entry-label entry))))

(defmethod print-object ((object cross-reference) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~a~@[ → ~a~]~@[ (dangling)~]"
            (or (cross-reference-label object) "?")
            (cross-reference-cached-display-text object)
            (and (null (cross-reference-identity object))
                 (cross-reference-label object)))))

(defmethod make-load-form ((object cross-reference) &optional environment)
  (declare (ignore environment))
  (unless (cross-reference-label object)
    (error "引用没有 label；保存前先跑 ENSURE-CROSS-REFERENCE-LABELS。"))
  `(eikonal.eikon:xref ,(cross-reference-label object)
                       ,@(when (cross-reference-superscript object)
                           '(:superscript t))
                       ,@(when (cross-reference-suffix object)
                           `(:suffix ,(cross-reference-suffix object)))))

;;; ---------------------------------------------------------------------------
;;; Resolution against the document index
;;; ---------------------------------------------------------------------------

(defun cross-reference-index-entry (object &key document index)
  "The index entry OBJECT points to, or NIL.

Identity wins; a label is only consulted before relink / after a dangling save."
  (let ((index (or index (and document (eikon-cross-reference-index document)))))
    (when index
      (or (and (cross-reference-identity object)
               (cross-reference-entry-by-identity index (cross-reference-identity object)))
          (and (cross-reference-label object)
               (cross-reference-entry-by-label index (cross-reference-label object)))))))

(defun cross-reference-unloaded-p (entry index)
  "True when ENTRY's target is in an unloaded include chapter."
  (and entry index
       (some (lambda (unloaded)
               (equalp (getf unloaded :path) (cross-reference-entry-path entry)))
             (cross-reference-index-unloaded index))))

(defun cross-reference-display-label (entry &optional style document)
  "Human-readable type + number/label for a resolved ENTRY, without identity codes.

STYLE, when given, decorates section numbers with its level :LABEL and display
equations with the :CROSS-REFERENCES format; both are style data, not hard-coded text.
DOCUMENT, when given, resolves the section label through the display
:heading-label slot so page overrides and default inheritance share one source."
  (let ((kind (cross-reference-entry-kind entry))
        (number (cross-reference-entry-number entry))
        (label (cross-reference-entry-label entry)))
    (case kind
      (:section
       (let* ((level (cross-reference-entry-level entry))
              (node (cross-reference-entry-node entry))
              (resolved (and document node
                             (eikon-heading-reference-label document node))))
         (or (and resolved (plusp (length resolved)) resolved)
             (and style number level
                  (let ((formatted
                          (eikon-style-heading-label
                           style (eikon-toc-counters number) level)))
                    (and formatted (plusp (length formatted)) formatted)))
             number label "")))
      (:equation
       (let ((format (getf (rest (eikon-effective-cross-reference-spec
                                  style :equation))
                            :format)))
         (cond
           ((and format number)
            (format nil format (parse-integer number :junk-allowed t)))
           (number number)
           (label label)
           (t ""))))
      ;; Figure/table/code numbers are already decorated by the style format
      ;; (:CROSS-REFERENCES "图 ~d"); do not add the type word twice.
      (:table (or number (if label (format nil "表 ~a" label) "表")))
      (:code (or number (if label (format nil "代码 ~a" label) "代码")))
      (:figure (or number (if label (format nil "图 ~a" label) "图")))
      (:citation
       (cond
         (number (format nil "文献 [~a]" number))
         ((cross-reference-entry-caption entry))
         ((citation-key-from-label label)
          (format nil "[~a?]" (citation-key-from-label label)))
         (label)
         (t "文献")))
      (:include (or label "章"))
      (t (or number label "引用")))))

(defun cross-reference-caption-label (entry &optional style)
  "题注前缀：style 该项有 :CAPTION-FORMAT 时按它格式化编号（numeric 的
\"FIG. ~a.\" / \"TABLE ~a.\"），否则退回 CROSS-REFERENCE-DISPLAY-LABEL。
编号本身保持裸值，正文 xref 才能写成 \"Fig. 1\" / \"Table I\"。"
  (let* ((kind (cross-reference-entry-kind entry))
         (spec (eikon-effective-cross-reference-spec style kind))
         (caption-format (getf (rest spec) :caption-format))
         (number (cross-reference-entry-number entry)))
    (if (and caption-format number)
        (format nil caption-format number)
        (cross-reference-display-label entry style))))

(defun cross-reference-display-text (object &key document index)
  "Text to show for OBJECT: resolved number, dangling placeholder, or unloaded note.

Never prints a session identity code; an unresolved label is shown literally so a
report can find it."
  (let* ((index (or index (and document (eikon-cross-reference-index document))))
         ; swallow-ok: 交叉引用显示样式/度量回落；引用条目数据不受影响
         (style (and document (ignore-errors (eikon-document-style document))))
         (entry (cross-reference-index-entry object :index index)))
    (cond
      ((and entry (cross-reference-unloaded-p entry index))
       (format nil "⟦章未加载: ~a⟧" (or (cross-reference-label object) "")))
      (entry
       (if (and document
                (typep document 'eikon-document)
                (fboundp 'eikon-reference-label-value))
           (let ((value (eikon-reference-label-value
                         document object :entry entry :index index)))
             (if value
                 (if (fboundp 'eikon-heading-label-string)
                     (eikon-heading-label-string value)
                     value)
                 (cross-reference-display-label entry style document)))
           (cross-reference-display-label entry style document)))
      ;; A label that is not in the loaded tree may live in an unloaded
      ;; include.  We cannot read that page here, so name both possibilities
      ;; instead of pretending it is definitely undefined.
      ((and index
            (cross-reference-label object)
            (cross-reference-index-unloaded index))
       (format nil "⟦章未加载或未定义: ~a⟧" (cross-reference-label object)))
      ((citation-key-from-label (cross-reference-label object))
       (format nil "⟦未引用: ~a⟧" (cross-reference-label object)))
      ((cross-reference-label object)
       (format nil "⟦未定义: ~a⟧" (cross-reference-label object)))
      (t "⟦引用⟧"))))

(defun relink-cross-references (document)
  "Resolve every cross-reference in DOCUMENT by label and return the resolved count.

Run after page load, include load, import and autosave recovery; undo/redo keeps
the identity and does not need it.  The whole tree is rebuilt first, so forward
cross-references resolve in one pass."
  (let* ((index (eikon-cross-reference-index document))
         (resolved 0))
    (dolist (object (eikon-all-document-objects
                     document :type 'cross-reference))
      (let ((entry (cross-reference-index-entry object :index index)))
        (when entry
          (setf (cross-reference-identity object)
                (eikonal.document:document-object-identity
                 (cross-reference-entry-object entry)))
          (unless (cross-reference-label object)
            (setf (cross-reference-label object) (cross-reference-entry-label entry)))
          (incf resolved))))
    resolved))

(defun cross-reference-auto-label (entry used)
  "A fresh AUTO/<kind>-<n> label for ENTRY that does not collide with USED."
  (let* ((kind (string-downcase (symbol-name (cross-reference-entry-kind entry))))
         (base (format nil "auto/~a-" kind))
         (index 1))
    (loop for candidate = (format nil "~a~d" base index)
          unless (gethash candidate used)
            return candidate
          do (incf index))))

(defun %block-with-label (node label)
  (eikonal.document:node-with-attributes
   node (list* :label label (eikonal.document:node-attributes node))))

(defun %replace-node-at-path (document path new-node)
  "Replace the block at PATH with NEW-NODE, rebuilding ancestor blocks.

DOCUMENT-SWAP-NODE only accepts a top-level index; labels on headings/tables
inside a loaded include still need to be materialized, so walk the path."
  (let ((top (aref path 0)))
    (if (= (length path) 1)
        (eikonal.document:document-swap-node document top new-node)
        (labels ((rebuild (node depth)
                   (if (= depth (1- (length path)))
                       new-node
                       (let* ((children (coerce (eikonal.document:node-children node)
                                                'list))
                              (index (aref path (1+ depth)))
                              (child (nth index children)))
                         (setf (nth index children)
                               (rebuild child (1+ depth)))
                         (eikonal.document:make-block
                          (eikonal.document:node-block-kind node)
                          children
                          :attributes (eikonal.document:node-attributes node))))))
          (eikonal.document:document-swap-node
           document top
           (rebuild (eikonal.document:document-node-at-path document (vector top)) 0))))))

(defun cross-reference-entry-body-target-p (entry document)
  "True when ENTRY's node is not at its main-document path.

Footnote-body targets reuse the footnote reference's main-document path; their
node lives in the body document.  Callers that replace/rename by main path must
not do so for these entries."
  (let ((path (cross-reference-entry-path entry))
        (node (cross-reference-entry-node entry)))
    (and document path node
         (not (eq (eikonal.document:document-node-at-path document path)
                  node)))))

(defun cross-reference-materialize-target-label (document entry)
  "Return (values LABEL TARGET MATERIALIZED-P) for a cross-reference target.

LABEL is ENTRY's existing label or a fresh AUTO/<kind>-N.  Formula/figure
labels are set in place; a block is swapped with a :LABEL attribute (also for
blocks nested in loaded includes).  Unsupported target kinds answer NIL so the
caller does not write a handle that cannot resolve."
  (let ((existing (cross-reference-entry-label entry)))
    (if existing
        (values existing (cross-reference-entry-object entry) nil)
        (let* ((used (make-hash-table :test #'equal))
               (target (cross-reference-entry-object entry))
               (node (cross-reference-entry-node entry))
               (materialized nil)
               (new-target target))
          (loop for label being the hash-keys of
                  (cross-reference-index-by-label
                   (eikon-cross-reference-index document))
                do (setf (gethash label used) t))
          (let ((auto (cross-reference-auto-label entry used)))
            (cond
            ((and target
                  (eikonal.document:document-object-reference-kind target))
             (setf (eikonal.document:document-object-label target) auto
                   materialized t))
            ((and node (typep node 'eikonal.document:block)
                  (cross-reference-entry-path entry))
             (if (cross-reference-entry-body-target-p entry document)
                 (error "正文内块目标的 label 物化暂不支持：~a"
                        (or (cross-reference-entry-label entry) "?"))
                 (progn
                   (setf new-target (%block-with-label node auto))
                   (%replace-node-at-path document
                                          (cross-reference-entry-path entry)
                                          new-target)
                   (setf materialized t)))))
            (when materialized
              (cross-reference-index-clear-cache document))
            (if materialized
                (values auto new-target t)
                (values nil nil nil)))))))

(defun ensure-cross-reference-labels (document)
  "Materialize labels for targets that are cross-referenced but have no label.

Returns the number of target labels assigned.  Every cross-reference's remembered
label is filled in as well, so saving cannot fail on a missing handle.
"
  (let* ((index (eikon-cross-reference-index document))
         (assigned 0))
    (dolist (object (eikon-all-document-objects
                     document :type 'cross-reference))
      (when (and (cross-reference-identity object)
                 (null (cross-reference-label object)))
        (let* ((old-identity (cross-reference-identity object))
               (entry (cross-reference-index-entry object :index index)))
          (when entry
            (multiple-value-bind (label target materialized)
                (cross-reference-materialize-target-label document entry)
              (when label
                ;; A block swap gives the target a new identity; every
                ;; cross-reference to the old node must follow it, and every
                ;; cross-reference to the same target shares the same label.
                (let ((new-identity (and materialized target
                                         (eikonal.document:document-object-identity
                                          target))))
                  (dolist (other (eikon-all-document-objects
                                  document :type 'cross-reference))
                    (when (eql (cross-reference-identity other) old-identity)
                      (when new-identity
                        (setf (cross-reference-identity other) new-identity))
                      (when (null (cross-reference-label other))
                        (setf (cross-reference-label other) label)))))
                (when materialized
                  (incf assigned))))))))
    (when (plusp assigned)
      (cross-reference-index-clear-cache document))
    assigned))
;;; ---------------------------------------------------------------------------
;;; Typeset + draw
;;; ---------------------------------------------------------------------------

(defmethod api:inline-object-p ((object cross-reference)) t)

(defparameter *cross-reference-superscript-scale* 0.7
  "上标标记（作者单位角标）的字号比例。")

(defparameter *cross-reference-superscript-rise* 0.35
  "上标标记相对基线的抬升，按字号的比例算（em）。")

(defun cross-reference-render-text (object)
  "标记实际绘制/度量的文字：缓存的显示文字 + 可选分隔符（多单位角标间的逗号）。"
  (let ((base (or (cross-reference-cached-display-text object)
                  (cross-reference-label object)
                  "⟦引用⟧"))
        (suffix (cross-reference-suffix object)))
    (if suffix (concatenate 'string base suffix) base)))

(defmethod eikonal.typesetting.clim:inline-object-caret-cover-p ((object cross-reference))
  "引用标记本身就是文字：光标格用对象盒宽度，盖住整个 1,2（用户 2026-12-16）。"
  (declare (ignore object))
  t)

(defun %cross-reference-style-size (style &optional (fallback 10))
  ; swallow-ok: 交叉引用显示样式/度量回落；引用条目数据不受影响
  (let ((size (and style (ignore-errors (eikonal.clim:text-style-size style)))))
    (if (numberp size) size fallback)))

(defmethod eikonal.typesetting.clim:inline-object-caret-extent ((object cross-reference)
                                                                ascent descent &key style)
  "上标角标的光标块贴住角标本身：按绘制时的抬升和缩小后的字号算上下高度。

绘制（DRAW-INLINE-OBJECT）用行字号抬升 *cross-reference-superscript-rise* 并把
字号缩到 *cross-reference-superscript-scale*；光标块用同一组数，而不是整行高
（用户 2026-12-16：盖是盖住了，但整行高、贴不住上标）。"
  (if (cross-reference-superscript object)
      (let* ((base-size (let ((fallback (max 6 (round ascent))))
                          (if style
                              (%cross-reference-style-size style fallback)
                              fallback)))
             (super-size (max 6 (round (* base-size *cross-reference-superscript-scale*))))
             (k (/ super-size base-size))
             (rise (* *cross-reference-superscript-rise* base-size)))
        (values rise (* ascent k) (* descent k)))
      (values 0.0 ascent descent)))

(defun %cross-reference-inline-pieces (value)
  (labels ((piece (item)
             (cond
               ((stringp item) (list (list item nil)))
               ((typep item 'eikonal.document:node)
                (case (eikonal.document:node-kind item)
                  (:text (list (list (eikonal.document:node-text item)
                                     (eikonal.document:node-attributes item))))
                  (:line-break (list (list " " nil)))
                  (t (list (list (eikonal.document:node-rendered-text item)
                                 nil)))))
               ((listp item)
                (loop for sub in item append (piece sub)))
               (t nil))))
    (piece value)))

(defun %cross-reference-display-runs (value suffix metrics &optional base-style)
  (let* ((pieces (append (%cross-reference-inline-pieces value)
                         (when (and suffix (plusp (length suffix)))
                           (list (list suffix nil)))))
         (runs (loop for (text attributes) in pieces
                     when (and text (plusp (length text)))
                       collect (let ((style (and base-style
                                                 ; swallow-ok: 交叉引用显示样式/度量回落；引用条目数据不受影响
                                                 (ignore-errors
                                                   (%cross-reference-run-style
                                                    base-style attributes)))))
                                 (list text attributes
                                       (or (and metrics
                                                (nth-value
                                                 0
                                                 (eikonal.typesetting:measure-run
                                                  metrics style text)))
                                           (length text)))))))
    runs))

(defun %cross-reference-script-ratio (attributes)
  (if (member (getf attributes :script) '(:super :sub))
      eikonal.typesetting.clim:+script-size-ratio+
      1.0))

(defun %cross-reference-run-style (base attributes &optional (size nil))
  (let* ((base-family (eikonal.clim:text-style-family base))
         (family (if (getf attributes :code) :fix base-family))
         (bold (getf attributes :bold))
         (italic (getf attributes :italic))
         (face (cond
                 ((and bold italic) :bold-italic)
                 (bold :bold)
                 (italic :italic)
                 (t (eikonal.clim:text-style-face base))))
         (size (or size (%cross-reference-style-size base 10))))
    ; swallow-ok: 交叉引用显示样式/度量回落；引用条目数据不受影响
    (or (ignore-errors
         (eikonal.clim:make-text-style family face size))
        base)))

(defmethod api:inline-object-typeset-box ((object cross-reference)
                                          &key stream width document numbering
                                            metrics)
  "Measure the cross-reference text as one inline box.

DOCUMENT is the typeset context's document; NUMBERING is accepted for future
style-scoped formats.  The box is painted by DRAW-INLINE-OBJECT below."
  (declare (ignore width numbering))
  (let* ((base-style (and stream
                          ; swallow-ok: 交叉引用显示样式/度量回落；引用条目数据不受影响
                          (ignore-errors
                            (eikonal.clim:medium-text-style stream))))
         (text (cross-reference-display-text object :document document))
         (render (if (cross-reference-suffix object)
                     (concatenate 'string text (cross-reference-suffix object))
                     text))
         (scale (if (cross-reference-superscript object)
                    *cross-reference-superscript-scale*
                    1.0))
         (inline-value (and document
                            (typep document 'eikon-document)
                            (fboundp 'eikon-reference-label-value)
                            (eikon-reference-label-value document object)))
         (runs (or (and inline-value
                        (%cross-reference-display-runs
                         inline-value (cross-reference-suffix object)
                         metrics base-style))
                   (%cross-reference-display-runs render nil metrics base-style)))
         (measured (and metrics
                        (nth-value 0 (eikonal.typesetting:measure-run
                                      metrics nil render)))))
    (setf (cross-reference-cached-display-text object) text
          (cross-reference-cached-display-runs object) runs)
    (eikonal.typesetting:make-hbox
     :width (max 0.0 (* scale (if runs
                                  (reduce #'+
                                          runs
                                          :key (lambda (run)
                                                 (* (third run)
                                                    (%cross-reference-script-ratio
                                                     (second run))))
                                          :initial-value 0.0)
                                  (or measured (length render)))))
     :height (if metrics
                 (nth-value 1 (eikonal.typesetting:measure-run metrics nil render))
                 10.0)
     :depth (if metrics
                (nth-value 2 (eikonal.typesetting:measure-run metrics nil render))
                2.0))))

(defmethod api:inline-object-metrics ((object cross-reference) stream)
  "Fallback metrics outside the typesetter (presentation/describe)."
  (let* ((render (cross-reference-render-text object))
         (style (eikonal.clim:medium-text-style stream))
         (size (%cross-reference-style-size style 10))
         (scale (if (cross-reference-superscript object)
                    *cross-reference-superscript-scale*
                    1.0)))
    ; swallow-ok: 交叉引用显示样式/度量回落；引用条目数据不受影响
    (values (or (ignore-errors
                 (* scale (eikonal.clim:stream-string-width stream render)))
                (* scale size (length render) 0.5))
            (* size 0.75)
            (* size 0.25))))

(defmethod api:draw-inline-object ((object cross-reference) stream x y ascent)
  (declare (ignore ascent))
  (let* ((render (cross-reference-render-text object))
         (style (eikonal.clim:medium-text-style stream))
         (super (cross-reference-superscript object))
         (size (%cross-reference-style-size style 10))
         (scale (if super *cross-reference-superscript-scale* 1.0))
         (style (if super
                    ; swallow-ok: 交叉引用显示样式/度量回落；引用条目数据不受影响
                    (or (ignore-errors
                        (eikonal.clim:make-text-style
                         (eikonal.clim:text-style-family style)
                         (eikonal.clim:text-style-face style)
                         (max 6 (round (* size *cross-reference-superscript-scale*)))))
                        style)
                    style))
         (runs (cross-reference-cached-display-runs object))
         (ink (or eikonal.typesetting.clim:*inline-object-ink*
                  eikonal.clim:+black+))
         (draw-y (if super
                     (- y (* *cross-reference-superscript-rise* size))
                     y))
         (style-size (%cross-reference-style-size style 10)))
    (if runs
        (eikonal.clim:with-drawing-options (stream :ink ink)
          (let ((cursor x))
            (dolist (run runs)
              (destructuring-bind (text attributes width) run
                (when (plusp (length text))
                  (let* ((script (getf attributes :script))
                         (run-size (if (member script '(:super :sub))
                                       (max 6 (round
                                               (* style-size
                                                  eikonal.typesetting.clim:+script-size-ratio+)))
                                       style-size))
                         (run-y (cond
                                  ((eq script :super)
                                   (- draw-y (* eikonal.typesetting.clim:+script-super-rise+
                                               style-size)))
                                  ((eq script :sub)
                                   (+ draw-y (* eikonal.typesetting.clim:+script-sub-rise+
                                               style-size)))
                                  (t draw-y)))
                         (advance (* width
                                     (if super scale 1.0)
                                     (%cross-reference-script-ratio attributes))))
                    (eikonal.clim:with-drawing-options
                        (stream :text-style
                                (%cross-reference-run-style
                                 style attributes run-size))
                      (eikonal.clim:draw-text* stream text cursor run-y)
                      (when (getf attributes :strikethrough)
                        (let ((strike-y (- run-y (* style-size 0.3))))
                          (eikonal.clim:draw-line*
                           stream cursor strike-y
                           (+ cursor advance) strike-y))))
                    (incf cursor advance))))))
        (eikonal.clim:with-drawing-options
            (stream :text-style style :ink ink)
          (eikonal.clim:draw-text* stream render x draw-y))))))

(defmethod api:inline-object-presentation-type ((object cross-reference))
  'cross-reference)

(eikonal.clim:define-presentation-type cross-reference ()
  :inherit-from t)

(defmethod eikonal.typesetting:typeset-display-object-p
    ((object cross-reference))
  (declare (ignore object))
  nil)

;;; Page operator: (xref "fig/bands") in a .eikon page.
;;; XR1 X3: table/code captions are rendered by the core above the block; the
;;; number comes from the same style-scoped index as cross-references.
(defmethod eikonal.typesetting:typeset-block-caption
    ((node eikonal.document:block) context)
  (let* ((kind (eikonal.document:node-block-kind node))
         (caption (getf (eikonal.document:node-attributes node) :caption)))
    (when (and caption (member kind '(:table :code) :test #'eq))
      (let* ((document (eikonal.typesetting:typeset-context-document context))
             (index (and document (eikon-cross-reference-index document)))
             (entry (and index (cross-reference-entry-by-node index node)))
             (label (or (and entry document
                             (eikon-object-slot-value
                              document entry :caption-prefix))
                        (and entry
                             (cross-reference-caption-label
                              entry
                              ; swallow-ok: 交叉引用显示样式/度量回落；引用条目数据不受影响
                              (ignore-errors (eikon-document-style document))))
                        (if (eq kind :table) "表" "代码"))))
        (if (stringp label)
            (format nil "~a  ~a" label caption)
            (append (if (listp label) label (list label))
                    (list "  "
                          (eikonal.document:make-text-run caption))))))))

(defmethod eikonal.typesetting:typeset-block-prefix
    ((node eikonal.document:block) context)
  "题注块的生成前缀：题注块只存内容，前缀由所属块的编号/样式派生。

图/表/代码的 `:CAPTION` 子块共用这一条；前缀格式由 style 的 :CROSS-REFERENCES
和文档顺序决定，不写进题注块。"
  (let ((parent eikonal.typesetting:*typeset-parent-block*))
    (cond
      ((and (eikonal.document::caption-block-p node)
            parent
            (eq (eikonal.document::block-caption-node parent) node))
       (let* ((document (eikonal.typesetting:typeset-context-document context))
              (index (and document (eikon-cross-reference-index document)))
              (entry (and index (cross-reference-entry-by-node index parent)))
              (style (and document
                          ; swallow-ok: 交叉引用显示样式/度量回落；引用条目数据不受影响
                          (ignore-errors (eikon-document-style document))))
              (label (or (and entry document
                              (eikon-object-slot-value
                               document entry :caption-prefix))
                         (and entry
                              (cross-reference-caption-label entry style)))))
         (when label
           (if (plusp (length (eikonal.document:node-rendered-text node)))
               (if (stringp label)
                   (concatenate 'string label "  ")
                   (append (if (listp label) label (list label))
                           (list "  ")))
               label))))
      ((member (eikonal.document:node-block-kind node) '(:keywords :abstract)
               :test #'eq)
       (let* ((kind (eikonal.document:node-block-kind node))
              (document (eikonal.typesetting:typeset-context-document context))
              (label (or (and document
                              (fboundp 'eikon-front-matter-label-value)
                              (eikon-front-matter-label-value document kind))
                         (eikon-front-matter-label kind))))
         (when (and label
                    (plusp (length (if (stringp label)
                                       label
                                       (eikonal.document:node-rendered-text
                                        (first (if (listp label)
                                                   label
                                                   (list label)))))))
                    (plusp (length (eikonal.document:node-rendered-text node))))
           (if (stringp label)
               (concatenate 'string label "  ")
               (append (if (listp label) label (list label))
                       (list "  "))))))
      (t
       (let ((provider
               (find-eikon-block-prefix
                (eikonal.document:node-block-kind node))))
         (when provider
           (funcall provider node context)))))))

(defmethod eikonal.typesetting:typeset-block-paragraph-style
    ((node eikonal.document:block) paragraph context)
  "图片块里的图片段落居中；块级段落不走文档级 paragraph-style，所以走这个口。"
  (declare (ignore context))
  (when (and (figure-block-p node)
             (listp paragraph)
             (= (length paragraph) 1)
             (eq (eikonal.document:node-kind (first paragraph)) :inline-object))
    (list :align :center :after 4.0)))

(eikonal.page:define-page-operator 'xref :provider :eikonal.eikon)
