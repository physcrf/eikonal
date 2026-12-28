;;; Stage explicit inline-object endpoints before a document range edit.
;;;
;;; The document layer accepts only same-container edits, but a selection can
;;; still begin/end inside an inline object in that container.  This file
;;; resolves each endpoint through INLINE-OBJECT-SLICE, writes the surviving
;;; prefix/suffix wrapper nodes into their endpoint slots, and returns the
;;; remaining node-boundary range.  Tree code calls the same resolver for
;;; cross-container ranges.
(cl:in-package #:eikonal.document)

(defun %document-slice-node-at (document position)
  "The inline-object node at POSITION, or an unsupported-coordinate error."
  (let ((node (document-node-at-path
               document (document-position-path position))))
    (unless (and node (eq (node-kind node) :inline-object))
      (error 'inline-object-slice-unsupported
             :document document
             :start position
             :end nil
             :reason "internal 端点所在的节点不是 inline-object"))
    node))

(defun %document-slice-nodes (document node start-internal end-internal)
  "Preflight one endpoint; return the surviving INLINE-OBJECT wrapper nodes."
  (multiple-value-bind (objects text)
      (inline-object-slice (node-object node) start-internal end-internal)
    (unless (listp objects)
      (error 'inline-object-slice-unsupported
             :document document
             :start start-internal
             :end end-internal
             :reason "INLINE-OBJECT-SLICE 的 OBJECTS 必须是列表"))
    (when (and (null objects)
               text
               (or (not (stringp text)) (plusp (length text))))
      ;; Text is a copy projection, not something the document can retain.
      (error 'inline-object-slice-unsupported
             :document document
             :start start-internal
             :end end-internal
             :reason "保留路径需要 OBJECTS，不能只有 TEXT"))
    (let ((attributes (node-attributes node)))
      (mapcar (lambda (object)
                (make-inline-object object :attributes attributes))
              objects))))

(defun %document-slice-node-range (position)
  "The same-container node range at POSITION (an inline-object node)."
  (let* ((path (copy-seq (document-position-path position)))
         (start (make-document-position-path path 0)))
    (incf (aref path (1- (length path))))
    (make-document-range start (make-document-position-path path 0))))

(defun %document-slice-map-position (position node-range replacement-count)
  "Map POSITION through replacing NODE-RANGE with REPLACEMENT-COUNT nodes."
  (let* ((after (map-position-after-deletion position node-range))
         (insertion (document-range-start node-range)))
    (map-position-after-insertion after insertion replacement-count
                                  :advance t)))

(defun %document-internal-staging-range-p (document range)
  "True when the same-container RANGE needs inline-object endpoint staging."
  (let ((start (document-position-canonical
                document (document-range-start range)))
        (end (document-position-canonical
              document (document-range-end range))))
    (and (not (range-empty-p (make-document-range start end)))
         (or (document-position-internal start)
             (document-position-internal end))
         (document-position-same-container-p start end))))

(defun document-resolve-internal-range (document range)
  "Preflight/stage internal endpoints and return a boundary-only RANGE.

Both endpoint slices are computed before the first write.  The start object's
prefix nodes and the end object's suffix nodes are written into their endpoint
slots, and the returned range covers only the content between the survivors.
Same-object closed ranges require SPLICE and signal
INLINE-OBJECT-SLICE-UNSUPPORTED.  A range with no internal endpoint is returned
unchanged."
  (let* ((start (document-position-canonical
                 document (document-range-start range)))
         (end (document-position-canonical
               document (document-range-end range)))
         (start-internal (document-position-internal start))
         (end-internal (document-position-internal end)))
    (unless (or start-internal end-internal)
      (return-from document-resolve-internal-range range))
    (when (range-empty-p (make-document-range start end))
      (return-from document-resolve-internal-range
        (make-document-range start end)))
    (let* ((start-node (and start-internal
                           (%document-slice-node-at document start)))
           (end-node (and end-internal
                         (%document-slice-node-at document end)))
           (prefix-nodes
             (and start-node
                  (%document-slice-nodes document start-node nil start-internal)))
           (suffix-nodes
             (and end-node
                  (%document-slice-nodes document end-node end-internal nil))))
      (when (and start-node end-node (eq start-node end-node))
        ;; Keeping both sides of one object's interior requires rebuilding that
        ;; object as one legal value; that is INLINE-OBJECT-SPLICE.
        (error 'inline-object-slice-unsupported
               :document document
               :start start-internal
               :end end-internal
               :reason "同一 inline object 内部起止的闭合范围需要 SPLICE"))
      (let ((final-start start)
            (final-end end))
        (when start-node
          (let* ((start-range (%document-slice-node-range start))
                 (new-start (document-replace
                             document start-range prefix-nodes)))
            (setf final-start new-start)
            (setf final-end
                  (if end-node
                      (%document-slice-map-position
                       (make-document-position-path
                        (document-position-path end) 0)
                       start-range (length prefix-nodes))
                      (%document-slice-map-position
                       end start-range (length prefix-nodes))))))
        (when end-node
          (let* ((end-start (if start-node
                                final-end
                                (make-document-position-path
                                 (document-position-path end) 0)))
                 (end-range (%document-slice-node-range end-start))
                 (current-node (document-node-at-path
                                document
                                (document-position-path end-start))))
            (unless (eq current-node end-node)
              (error 'inline-object-slice-unsupported
                     :document document
                     :start start-internal
                     :end end-internal
                     :reason "end 端点对象在 staging 后不再位于原位置"))
            (setf final-end end-start)
            (document-replace document end-range suffix-nodes)))
        (make-document-range final-start final-end)))))
