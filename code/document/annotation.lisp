;;; Annotations: a property list attached to a span of a document.
;;;
;;; This is the protocol that DECORATIONS in EIKONAL.BASE adapts to.  A
;;; decoration keeps (line, column) endpoints because the existing decoration
;;; code (isearch, syntax colouring, replace) is written in those terms; an
;;; annotation stores document positions, because that is what a sequence needs
;;; to survive edits.  TEXT-BUFFER-DECORATIONS projects one onto the other.
;;;
;;; Attributes are a plain property list; the document layer never looks inside
;;; it.  The view reads :TEXT-STYLE / :INK / :BACKGROUND-INK today, and a
;;; :PRESENTATION annotation is what a rich-text object uses to say which part
;;; of itself it covers.  Later spans (links, diagnostics) are the same shape.
;;;
;;; Lists of annotations are NEWEST FIRST, matching the decoration list in the
;;; buffer: when two annotations cover the same position the later one wins.
;;; ANNOTATION-ATTRIBUTES-AT applies them in the opposite order (oldest first)
;;; for exactly that reason.
(cl:in-package #:eikonal.document)

(defstruct (annotation
             (:constructor make-annotation (start end attributes)))
  (start nil :type (or null document-position))
  (end nil :type (or null document-position))
  (attributes '() :type list))

(defmethod print-object ((annotation annotation) stream)
  (print-unreadable-object (annotation stream :type t)
    (format stream "~s..~s ~s"
            (annotation-start annotation)
            (annotation-end annotation)
            (annotation-attributes annotation))))

;;; ---------------------------------------------------------------------------
;;; 块内文字编辑的注解映射（DP1.2：规则只有这一份）
;;; ---------------------------------------------------------------------------
;;;
;;; 会话层重建块（clone 祖先链 + DOCUMENT-SWAP-NODE）时，块里被改的 run 前后偏移
;;; 会变；它需要一条「旧位置 → 新位置」的映射交给 DOCUMENT-REMAP-ANNOTATIONS。
;;; 规则放在 document：新 run 布局是 (子节点下标 . 长度) 的表，其他兄弟按节点数
;;; 差值平移；嵌套路径只看它所在的父容器，路径其余段原样保留。

(defun %path-replace-index (path index value)
  (let ((copy (copy-seq path)))
    (setf (aref copy index) value)
    copy))

(defun make-block-span-annotation-mapper (block-path start-index end-index delta)
  "为块内一次**跨 run** 重建造 position 映射。

BLOCK-PATH 是块自身的路径（例如 #(2)），START-INDEX/END-INDEX 是旧块里被替换的
子节点下标（含两端），DELTA 是新旧子节点数之差。块内其他容器的位置原样保留：
被替换区间之前的下标不变，之后的平移 DELTA，落在区间里的返回 NIL（那段文字已经
没了，调用方据此丢掉注解，而不是留下一个指向别人下标的位置）。
"
  (let ((depth (length block-path)))
    (lambda (position)
      (let ((path (document-position-path position)))
        (if (or (< (length path) (1+ depth))
                (not (equalp (subseq path 0 depth) block-path)))
            position
            (let ((child (aref path depth)))
              (cond ((< child start-index) position)
                    ((> child end-index)
                     (make-document-position-path
                      (%path-replace-index path depth (+ child delta))
                      (document-position-offset position)))
                    (t nil))))))))

(defun make-paths-drop-annotation-mapper (paths)
  "丢掉落在 PATHS 任一前缀下的位置，其余原样。

表格重建用：结构没变、只有被重新生成的单元格里的文字变了，那些单元格里的注解
无法按偏移平移（文字可能整段换掉），丢掉比留下旧下标安全；没碰到的单元格不受
影响。
"
  (let ((prefixes (mapcar (lambda (path) (coerce path 'vector)) paths)))
    (lambda (position)
      (let ((path (document-position-path position)))
        (if (some (lambda (prefix)
                    (and (>= (length path) (length prefix))
                         (equalp (subseq path 0 (length prefix)) prefix)))
                  prefixes)
            nil
            position)))))

(defun make-block-edit-annotation-mapper (path start end old-length new-runs)
  "为块内一次文字编辑造 position 映射。

PATH 是被改 run 的完整路径，START/END 是替换区间（旧 run 内偏移），OLD-LENGTH 是
旧 run 长度，NEW-RUNS 是新布局的（子节点下标 . 文字长度）表。只映射这个 run 及其
后面的兄弟节点；其他位置原样。"
  (let* ((parent-length (1- (length path)))
         (run-index (aref path parent-length))
         (new-total (reduce #'+ new-runs :key #'cdr :initial-value 0))
         (delta (- (length new-runs) 1)))
    (labels ((locate (offset)
               (let ((remaining (max 0 (min new-total offset))))
                 (loop for (index . length) in new-runs
                       if (< remaining length)
                         return (values index remaining)
                       else do (decf remaining length)
                       finally (let ((last (car (last new-runs))))
                                 (return (values (car last) (cdr last))))))))
      (lambda (position)
        (let* ((position-path (document-position-path position))
               (offset (document-position-offset position)))
          (if (or (< (length position-path) (1+ parent-length))
                  (not (equalp (subseq position-path 0 parent-length)
                               (subseq path 0 parent-length))))
              position
              (let ((child (aref position-path parent-length)))
                (cond
                  ((> child run-index)
                   (make-document-position-path
                    (%path-replace-index position-path parent-length
                                          (+ child delta))
                    offset))
                  ((= child run-index)
                   (let ((mapped (cond
                                   ((<= offset start) offset)
                                   ((>= offset end)
                                    (+ offset (- new-total old-length)))
                                   (t (reduce #'+ new-runs
                                              :key (lambda (pair)
                                                     (if (< (car pair) run-index)
                                                         (cdr pair) 0))
                                              :initial-value 0)))))
                     (multiple-value-bind (new-child new-offset) (locate mapped)
                       (make-document-position-path
                        (%path-replace-index position-path parent-length new-child)
                        new-offset))))
                  (t position)))))))))

(defun annotation-empty-p (annotation)
  "True when ANNOTATION covers no content."
  (not (position< (annotation-start annotation) (annotation-end annotation))))

(defun annotation-covers-p (annotation position)
  "True when POSITION lies inside ANNOTATION, half open as [START, END)."
  (and (position<= (annotation-start annotation) position)
       (position< position (annotation-end annotation))))

(defun annotation-attributes-at (annotations position)
  "The attributes in effect at POSITION, merged from ANNOTATIONS, newest first.
Later annotations override earlier ones key by key."
  (let ((attributes '()))
    (dolist (annotation (reverse annotations))
      (when (annotation-covers-p annotation position)
        (loop for (key value) on (annotation-attributes annotation) by #'cddr
              do (setf (getf attributes key) value))))
    attributes))

(defun trim-annotation (annotation range)
  "The part of ANNOTATION inside RANGE, or NIL when they do not overlap.
The result keeps ANNOTATION's attributes."
  (let ((start (document-range-start range))
        (end (document-range-end range))
        (annotation-start (annotation-start annotation))
        (annotation-end (annotation-end annotation)))
    (let ((trimmed-start (if (position< annotation-start start)
                             start
                             annotation-start))
          (trimmed-end (if (position< end annotation-end)
                           end
                           annotation-end)))
      (when (position< trimmed-start trimmed-end)
        (make-annotation trimmed-start trimmed-end
                         (annotation-attributes annotation))))))

(defun map-annotation-after-insertion (annotation insertion node-count)
  "Where ANNOTATION ends up after NODE-COUNT nodes are inserted at INSERTION.

Insertion at a span's start leaves the new nodes outside it (the start moves
past them), while insertion at its end also leaves them outside (the end stays
put); insertion strictly inside grows the span.  That is the same rule
ADJUST-DECORATIONS-FOR-INSERTION in EIKONAL.BASE applies to (line, column)
spans, and the rule Emacs text properties follow.

A zero-length span is rejected by DOCUMENT-ADD-ANNOTATION; this function keeps
the same invariant even when called directly, answering NIL instead of a span
whose start has overtaken its end."
  (when annotation
    (let ((start (map-position-after-insertion (annotation-start annotation)
                                               insertion node-count :advance t))
          (end (map-position-after-insertion (annotation-end annotation)
                                             insertion node-count :advance nil)))
      (when (position< start end)
        (make-annotation start end (annotation-attributes annotation))))))

(defun map-annotation-after-deletion (annotation range)
  "Where ANNOTATION ends up after RANGE is deleted, or NIL when nothing of it
is left."
  (when annotation
    (let ((start (map-position-after-deletion (annotation-start annotation) range))
          (end (map-position-after-deletion (annotation-end annotation) range)))
      (when (position< start end)
        (make-annotation start end (annotation-attributes annotation))))))
