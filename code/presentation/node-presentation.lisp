;;; What a node is called, and what describes it.
;;;
;;; These two generic functions are the whole document-side protocol: the editor
;;; glue asks them while painting and maps the KIND to a CLIM presentation type.
;;; Nothing here knows about windows, records, or CLIM, so a package can answer
;;; them from headless code.
(cl:in-package #:eikonal.presentation)

;;; ---------------------------------------------------------------------------
;;; Kind -> presentation type (the six defaults)
;;; ---------------------------------------------------------------------------

(register-presentation-kind
 :document-node 'eikonal.presentation.types:document-node
 :documentation "Any document node: the base a pending DOCUMENT-NODE accept matches.")

(register-presentation-kind
 :text-run 'eikonal.presentation.types:text-run
 :supertype :document-node
 :documentation "A text-run node, painted as one or more text boxes.")

(register-presentation-kind
 :block 'eikonal.presentation.types:block
 :supertype :document-node
 :documentation "A block node other than HEADING and TABLE-CELL.")

(register-presentation-kind
 :heading 'eikonal.presentation.types:heading
 :supertype :block
 :documentation "A :HEADING block; also acceptable where a BLOCK is asked for.")

(register-presentation-kind
 :table-cell 'eikonal.presentation.types:table-cell
 :supertype :block
 :documentation "A :TABLE-CELL block; the typed argument TABLE-INSERT-ROW takes.")

(register-presentation-kind
 :inline-object 'eikonal.presentation.types:inline-object
 :supertype :document-node
 :documentation "A node wrapping an inline object (formula, image, ...).")

(register-presentation-kind
 :list-item 'eikonal.presentation.types:list-item
 :supertype :block
 :documentation "A :LIST-ITEM block; accepts where a BLOCK is asked for.")

(register-presentation-kind
 :code-block 'eikonal.presentation.types:code-block
 :supertype :block
 :documentation "A :CODE block; accepts where a BLOCK is asked for.")

(register-presentation-kind
 :quote 'eikonal.presentation.types:quote
 :supertype :block
 :documentation "A :QUOTE block; accepts where a BLOCK is asked for.")

(register-presentation-kind
 :link 'eikonal.presentation.types:link
 :supertype :document-node
 :documentation "A link: a text-run with :LINK or an inline object of kind :LINK.")

;;; ---------------------------------------------------------------------------
;;; Node -> kind
;;; ---------------------------------------------------------------------------

(defgeneric inline-object-presentation-kind (object)
  (:documentation
   "行内 OBJECT 投影成哪种 kind；默认 link/inline-object，公式包特化为 :math-formula。")
  (:method ((object t))
    (if (eq :link (eikonal.document:document-object-kind object))
        :link
        :inline-object)))

(defgeneric inline-object-sub-box-presentation-kind (object source)
  (:documentation
   "行内 OBJECT 的 SOURCE 子盒投影成哪种 kind，或 NIL（不投影）。

公式包用 :formula-subexpression / :formula-operator；默认不投影子盒。")
  (:method ((object t) source)
    (declare (ignore object source))
    nil))

(defgeneric inline-object-extra-presentation-boxes (object &key stream)
  (:documentation
   "行内 OBJECT 额外的 presentation 盒（公式算子这类没有 BOX-SOURCE 的盒子）。

返回 plist 列表：`:kind` `:source` `:box` `:parameters`；`:box` 的 x 相对对象左缘，
高/深相对基线。默认 NIL；公式包用它投影算子字形。")
  (:method ((object t) &key stream)
    (declare (ignore object stream))
    nil))

(defgeneric node-presentation-kind (node)
  (:documentation
   "The presentation kind of NODE (a keyword registered above).

Packages add a kind by specializing this generic function and calling
REGISTER-PRESENTATION-KIND with the matching CLIM type.  The default answers
:DOCUMENT-NODE, which paints as an ordinary node presentation.")
  (:method ((node t))
    (declare (ignore node))
    :document-node)
  (:method ((node eikonal.document:text-run))
    (if (getf (eikonal.document:node-attributes node) :link)
        :link
        :text-run))
  (:method ((node eikonal.document:line-break))
    (declare (ignore node))
    :document-node)
  (:method ((node eikonal.document:inline-object))
    ;; 对象包可以特化 INLINE-OBJECT-PRESENTATION-KIND（公式 → :MATH-FORMULA）。
    (inline-object-presentation-kind (eikonal.document:node-object node)))
  (:method ((node eikonal.document:block))
    (case (eikonal.document:node-block-kind node)
      (:heading :heading)
      (:table-cell :table-cell)
      (:list-item :list-item)
      (:code :code-block)
      (:quote :quote)
      (t :block))))

(defgeneric node-presentation-parameters (node)
  (:documentation
   "A plist describing NODE for the presentation handle, or NIL.

The parameters are for callers that want to know *which* heading or table cell
was accepted; painting does not need them and passes NIL to stay cheap.  Keep
them plain data: they live in the output history with the handle.")
  (:method ((node t))
    (declare (ignore node))
    nil)
  (:method ((node eikonal.document:text-run))
    (let ((attributes (eikonal.document:node-attributes node)))
      (append (list :text-length (length (eikonal.document:node-text node)))
              (when (getf attributes :link)
                (list :link (getf attributes :link))))))
  (:method ((node eikonal.document:inline-object))
    (let ((object (eikonal.document:node-object node)))
      (list :object-kind (eikonal.document:document-object-kind object))))
  (:method ((node eikonal.document:block))
    (let ((attributes (eikonal.document:node-attributes node)))
      (append (list :block-kind (eikonal.document:node-block-kind node))
              (when (getf attributes :level)
                (list :level (getf attributes :level)))
              (when (getf attributes :language)
                (list :language (getf attributes :language)))
              (when (getf attributes :marker)
                (list :marker (getf attributes :marker)))))))
