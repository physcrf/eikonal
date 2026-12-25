;;; DE2.3: page display functions, style heading slots and raw heading counters.
;;;
;;; The pure interpreter lives in EIKONAL.DISPLAY.  This file wires the eikonal
;;; document's :functions/:helpers preamble fields, the style's display-slot
;;; defaults and the heading three slots.  The raw counters come from
;;; EIKONAL.TYPESETTING:DOCUMENT-NUMBERING.

(cl:in-package #:eikonal.eikon)

(defun %eikon-proper-list-p (value)
  (and (or (null value) (consp value))
       (handler-case (integerp (list-length value))
         (type-error () nil))))

(defun eikon-document-display-functions (document)
  "The page :functions source entries, validated as (slot function-source)."
  (let ((value (eikon-document-field document "functions")))
    (when value
      (unless (%eikon-proper-list-p value)
        (error 'eikonal.display:display-helper-error
               :message (format nil "页头 :functions 必须是列表：~s" value)))
      (dolist (entry value)
        (unless (and (%eikon-proper-list-p entry)
                     (= (length entry) 2))
          (error 'eikonal.display:display-helper-error
                 :message (format nil ":functions 每项必须是 (slot function)：~s"
                                  entry)))
        (let ((slot-name (first entry)))
          (unless (and (or (symbolp slot-name) (stringp slot-name))
                       (eikonal.display:find-display-slot slot-name))
            (error 'eikonal.display:display-slot-error
                   :message (format nil "未知展示槽：~s" slot-name))))))
    value))

(defun eikon-document-display-helpers (document)
  "The page :helpers source entries."
  (eikon-document-field document "helpers"))

(defun %eikon-display-function-source (document slot-name)
  (let ((needle (string-downcase (string slot-name)))
        (entries (eikon-document-display-functions document)))
    (second
     (find needle entries
           :key (lambda (entry)
                  (string-downcase (string (first entry))))
           :test #'string=))))

(defun %eikon-display-environment (document)
  (eikonal.display:make-display-environment
   :helpers (eikon-document-display-helpers document)))

(defun %eikon-style-slot-source (style slot-name)
  (let ((needle (string-downcase (string slot-name)))
        (entries (and style (eikon-style-display-slots style))))
    (cdr (find needle entries
               :key (lambda (entry)
                      (string-downcase (string (car entry))))
               :test #'string=))))

(defun %eikon-heading-default-name (style level)
  (let ((entry (and style (assoc level (eikon-style-levels style)))))
    (or (and entry (getf (rest entry) :name))
        (format nil "Heading ~d" level))))

(defun %eikon-appendix-letter (number)
  (let ((letters '()))
    (loop while (plusp number)
          do (push (code-char (+ (char-code #\A) (mod (1- number) 26)))
                   letters)
             (setf number (floor (1- number) 26)))
    (coerce letters 'string)))

(defun %eikon-style-counters (counters appendix-level)
  "Counter vector with the appendix dimension turned into its letter."
  (let ((vector (make-array (length counters))))
    (loop for value in counters
          for index from 1
          do (setf (aref vector (1- index))
                   (if (and appendix-level (= index appendix-level))
                       (%eikon-appendix-letter value)
                       value)))
    vector))

(defun %eikon-heading-number-from-counters (style counters appendix-level level)
  (let* ((format (or (second (assoc level (eikon-style-numbering style)))
                     "~d"))
         (arguments (loop for value in counters
                          for index from 1
                          collect (if (and appendix-level (= index appendix-level))
                                      (%eikon-appendix-letter value)
                                      value))))
    (if (every #'integerp arguments)
        (apply #'format nil format arguments)
        (apply #'format nil (%style-label-string-format format)
               (mapcar (lambda (argument)
                         (if (integerp argument)
                             (princ-to-string argument)
                             argument))
                       arguments)))))

(defun %eikon-heading-default-label (style counters appendix-level level
                                     fallback)
  (let ((label (and style
                    (eikon-style-heading-label
                     style (%eikon-style-counters counters appendix-level)
                     level))))
    (if label (concatenate 'string label " ") (concatenate 'string fallback " "))))

(defun eikon-heading-display-context (document node)
  "The read-only display context for heading NODE (without :NUMBER/:NAME)."
  (let* ((style (eikon-document-style document))
         (numbering (eikonal.typesetting:document-numbering document))
         (level (or (gethash node
                             (eikonal.typesetting:document-numbering-heading-levels
                              numbering))
                    1))
         (counters (or (gethash node
                                (eikonal.typesetting:document-numbering-heading-counters
                                 numbering))
                       (list 1)))
         (appendix-level
           (gethash node
                    (eikonal.typesetting:document-numbering-heading-appendix-levels
                     numbering)))
         (default-number
           (or (and style
                    (%eikon-heading-number-from-counters
                     style counters appendix-level level))
               (gethash node (eikonal.typesetting:document-numbering-headings
                              numbering))
               "1"))
         (default-name (%eikon-heading-default-name style level))
         (default-label (%eikon-heading-default-label
                         style counters appendix-level level default-number)))
    (list :level level
          :counters counters
          :appendix (not (null appendix-level))
          :appendix-level appendix-level
          :style (or (eikon-document-style-name document)
                     (and style (eikon-style-name style))
                     "")
          :default-number (or default-number "")
          :default-name default-name
          :default-label default-label)))

(defun eikon-clear-display-slot-cache (document)
  "Drop all cached display-slot results for DOCUMENT."
  (clrhash (eikon-document-display-slot-cache document))
  document)

(defun %eikon-evaluate-slot (document slot context)
  (let* ((slot-name (eikonal.display:display-slot-name slot))
         (source (or (%eikon-display-function-source document slot-name)
                     (%eikon-style-slot-source
                      (eikon-document-style document) slot-name)
                     (eikonal.display:display-slot-default slot)))
         (value (if source
                    (eikonal.display:display-call-form
                     source (list (eikon-display-context-snapshot context))
                     :environment (%eikon-display-environment document))
                    (getf context
                          (case (string-downcase (string slot-name))
                            ("heading-number" :default-number)
                            ("heading-name" :default-name)
                            ("heading-label" :default-label)
                            ("footnote-marker" :default-marker)
                            (otherwise :default-label)))))
         (expected (eikonal.display:display-slot-output-type slot)))
    (unless (eikonal.display:display-output-valid-p value expected)
      (error 'eikonal.display:display-type-error
             :message (format nil "展示槽 ~a 的输出不符合 ~a：~s"
                              slot-name expected value)))
    value))

(defun %eikon-display-value-key (value)
  "Canonical revision key for a context value, so freshly built inline nodes
with the same text/attributes reuse a display-slot cache entry."
  (cond
    ((typep value 'eikonal.document:text-run)
     (list :text
           (eikonal.document:node-text value)
           (eikonal.document:node-attributes value)))
    ((typep value 'eikonal.document:line-break)
     (list :line-break (eikonal.document:node-attributes value)))
    ((typep value 'eikonal.document:inline-object)
     (list :inline-object
           (eikonal.document:node-object value)
           (eikonal.document:node-attributes value)))
    ((typep value 'eikonal.document:block)
     (list :block
           (eikonal.document:node-block-kind value)
           (eikonal.document:node-attributes value)
           (mapcar #'%eikon-display-value-key
                   (coerce (eikonal.document:node-children value) 'list))))
    ((listp value)
     (mapcar #'%eikon-display-value-key value))
    (t value)))

(defun eikon-display-context-revision-token (slot context)
  "Canonical revision token for SLOT's context schema field values."
  (loop for field in (eikonal.display:display-slot-context-schema slot)
        for name = (eikonal.display:display-slot-field-name field)
        collect (cons name (%eikon-display-value-key (getf context name)))))

(defun eikon-display-context-snapshot (context)
  "Return an opaque read-only snapshot of CONTEXT for a display-function call.

The pure display language has no mutation primitives; the snapshot keeps the
engine's cached context structure isolated from any Lisp helper that might
touch the plist."
  (eikonal.display:make-display-snapshot (copy-tree context)))

(defun %eikon-slot-cache-key (document slot node context)
  (let ((style (eikon-document-style document))
        (slot-name (eikonal.display:display-slot-name slot)))
    (list slot-name
          node
          style
          (%eikon-display-function-source document slot-name)
          (%eikon-style-slot-source style slot-name)
          (eikon-document-display-functions document)
          (eikon-document-display-helpers document)
          (eikon-display-context-revision-token slot context))))

(defun %eikon-cached-slot-value (document slot node context)
  (let* ((cache (eikon-document-display-slot-cache document))
         (key (%eikon-slot-cache-key document slot node context)))
    (multiple-value-bind (value found)
        (gethash key cache)
      (if found
          value
          (let ((value (%eikon-evaluate-slot document slot context)))
            (setf (gethash key cache) value)
            value)))))

(defun eikon-heading-slot-value (document node slot-name)
  (let ((slot (or (eikonal.display:find-display-slot slot-name)
                  (error 'eikonal.display:display-slot-error
                         :message (format nil "未知展示槽：~s" slot-name)))))
    (let ((context (eikon-heading-display-context document node)))
      (if (string= (string-downcase (string slot-name)) "heading-label")
          (let* ((number (eikon-heading-slot-value
                          document node :heading-number))
                 (name (eikon-heading-slot-value
                        document node :heading-name))
                 (full-context (append (list :number number :name name)
                                       context)))
            (%eikon-cached-slot-value document slot node full-context))
          (%eikon-cached-slot-value document slot node context)))))

(defun eikon-footnote-marker-context (document footnote mode)
  (let* ((number (or (footnote-number footnote) 0))
         (style (eikon-document-style document)))
    (list :number number
          :style (or (eikon-document-style-name document)
                     (and style (eikon-style-name style))
                     "")
          :mode mode
          :default-marker (if (eq mode :reference)
                              (format nil "~a" number)
                              (format nil "[~a]" number)))))

(defun eikon-footnote-marker-value (document footnote mode)
  "Resolve the :footnote-marker slot for FOOTNOTE in MODE (:reference/:text)."
  (let ((slot (or (eikonal.display:find-display-slot :footnote-marker)
                  (error 'eikonal.display:display-slot-error
                         :message "未知展示槽：:footnote-marker"))))
    (%eikon-cached-slot-value
     document slot footnote
     (eikon-footnote-marker-context document footnote mode))))

(defun eikon-list-ordinal (document node)
  "NODE 在一串连续的自动编号 (:ordered) 列表项里的序号，1 起；非自动编号项为 NIL。

序号从文档树现算，不落在节点属性里：往回数到 NODE 为止，连续的同缩进
:ordered :list-item 计数（中间的 :line-break 不算断开），遇到别的节点清零。
"
  (let* ((attributes (eikonal.document:node-attributes node))
         (indent (getf attributes :indent)))
    (when (getf attributes :ordered)
      (let ((count 0)
            (ordinal 1))
        (loop for i below (eikonal.document:document-node-count document)
              for current = (eikonal.document:document-node-at document i)
              do (cond
                   ((eq current node)
                    (setf ordinal (1+ count))
                    (return))
                   ((eq (eikonal.document:node-kind current) :line-break)
                    nil)
                   ((and (eq (eikonal.document:node-kind current) :block)
                         (eq (eikonal.document:node-block-kind current) :list-item)
                         (getf (eikonal.document:node-attributes current) :ordered)
                         (eql (getf (eikonal.document:node-attributes current) :indent)
                              indent))
                    (incf count))
                   (t (setf count 0))))
        ordinal))))

(defun eikon-list-marker-default (node &optional document)
  "Core default marker for a :list-item node, mirroring typesetting's rules.

DOCUMENT 给了、该项是 :ordered 又没有显式 :marker 时，marker 用现算的序号
（\"1. \" …）：编号是派生值，增删项后自动重排。
"
  (let* ((attributes (eikonal.document:node-attributes node))
         (checked (getf attributes :checked :eikonal-absent)))
    (cond
      ((not (eq checked :eikonal-absent))
       (if checked "☑ " "☐ "))
      (t
       (let ((marker (getf attributes :marker)))
         (cond
           ((and document (null marker) (getf attributes :ordered))
            (format nil "~d. " (eikon-list-ordinal document node)))
           ((null marker) "• ")
           ((member marker '("-" "*" "+") :test #'string=) "• ")
           ((and (stringp marker) (plusp (length marker)))
            (concatenate 'string marker " "))
           (t "• ")))))))

(defun eikon-list-marker-context (document node)
  (let* ((attributes (eikonal.document:node-attributes node))
         (checked (getf attributes :checked :eikonal-absent))
         (marker (getf attributes :marker))
         (task-p (not (eq checked :eikonal-absent)))
         (ordered-auto (and (null marker) (getf attributes :ordered)))
         (kind (cond
                 (task-p :task)
                 (ordered-auto :ordered)
                 ((or (null marker)
                      (member marker '("-" "*" "+") :test #'string=))
                  :unordered)
                 (t :ordered)))
         (style (eikon-document-style document)))
    (list :kind kind
          :marker (if (stringp marker) marker "")
          :checked (and task-p (and checked t))
          :style (or (eikon-document-style-name document)
                     (and style (eikon-style-name style))
                     "")
          :default-marker (eikon-list-marker-default node document))))

(defun eikon-list-marker-value (document node)
  "Resolve the :list-marker slot for a :list-item NODE."
  (let ((slot (or (eikonal.display:find-display-slot :list-marker)
                  (error 'eikonal.display:display-slot-error
                         :message "未知展示槽：:list-marker"))))
    (%eikon-cached-slot-value
     document slot node
     (eikon-list-marker-context document node))))

(defmethod eikonal.typesetting:typeset-document-list-marker
    ((document eikon-document) node context)
  (declare (ignore context))
  (when (eq (eikonal.document:node-block-kind node) :list-item)
    (eikon-list-marker-value document node)))

(defun eikon-equation-display-context (document node)
  (let* ((numbering (eikonal.typesetting:document-numbering
                     document :sections nil :equations t))
         (raw (gethash node (eikonal.typesetting:document-numbering-equations
                             numbering)))
         (object (and node
                      (eq (eikonal.document:node-kind node) :inline-object)
                      (eikonal.document:node-object node)))
         (label (or (and object (cross-reference-object-label object)) ""))
         (style (eikon-document-style document))
         (counter (and raw (parse-integer raw :junk-allowed t))))
    (list :number (or raw "")
          :counter (or counter 0)
          :label label
          :style (or (eikon-document-style-name document)
                     (and style (eikon-style-name style))
                     "")
          :default-number (or raw "")
          :default-label (if raw (format nil "(~a)" raw) ""))))

(defun eikon-equation-slot-value (document node slot-name)
  (let ((slot (or (eikonal.display:find-display-slot slot-name)
                  (error 'eikonal.display:display-slot-error
                         :message (format nil "未知展示槽：~s" slot-name)))))
    (let ((context (eikon-equation-display-context document node)))
      (if (string= (string-downcase (string slot-name)) "equation-label")
          (let ((number (eikon-equation-slot-value
                         document node :equation-number)))
            (%eikon-cached-slot-value
             document slot node
             (append (list :number number) context)))
          (%eikon-cached-slot-value document slot node context)))))

(defmethod eikonal.typesetting:typeset-document-equation-label-map
    ((document eikon-document) &key numbering)
  (let ((table (make-hash-table :test #'eq))
        (numbering (or numbering
                       (eikonal.typesetting:document-numbering
                        document :sections nil :equations t))))
    (dolist (entry (eikonal.typesetting:document-numbering-equation-order
                    numbering)
            table)
      (setf (gethash (car entry) table)
            (eikon-equation-slot-value document (car entry) :equation-label)))
    table))

(defun eikon-reference-label-context (document entry style)
  (list :kind (or (cross-reference-entry-kind entry) :unknown)
        :number (or (cross-reference-entry-number entry) "")
        :label (or (cross-reference-entry-label entry) "")
        :caption (or (cross-reference-entry-caption entry) "")
        :style (or (eikon-document-style-name document)
                   (and style (eikon-style-name style))
                   "")
        :default-label (cross-reference-display-label entry style document)))

(defun eikon-reference-label-value (document object &key entry index)
  "Resolve :reference-label for a cross-reference OBJECT via its entry."
  (let* ((entry (or entry
                    (cross-reference-index-entry
                     object :document document :index index)))
         (slot (or (eikonal.display:find-display-slot :reference-label)
                   (error 'eikonal.display:display-slot-error
                          :message "未知展示槽：:reference-label"))))
    (when entry
      (%eikon-cached-slot-value
       document slot object
       (eikon-reference-label-context
        ; swallow-ok: 显示样式查询回落默认；标签内容/引用数据不受影响
        document entry (ignore-errors (eikon-document-style document)))))))

(defun eikon-front-matter-label-context (document kind)
  ; swallow-ok: 显示样式查询回落默认
  (let ((style (ignore-errors (eikon-document-style document))))
    (list :kind kind
          :style (or (eikon-document-style-name document)
                     (and style (eikon-style-name style))
                     "")
          :default-label (or (eikon-front-matter-label kind) ""))))

(defun eikon-front-matter-label-value (document kind)
  (let ((slot (or (eikonal.display:find-display-slot :front-matter-label)
                  (error 'eikonal.display:display-slot-error
                         :message "未知展示槽：:front-matter-label"))))
    (%eikon-cached-slot-value
     document slot kind
     (eikon-front-matter-label-context document kind))))

(defun eikon-metadata-label-context (document field)
  ; swallow-ok: 显示样式查询回落默认
  (let ((style (ignore-errors (eikon-document-style document))))
    (list :field field
          :style (or (eikon-document-style-name document)
                     (and style (eikon-style-name style))
                     "")
          :default-label "")))

(defun eikon-metadata-label-value (document field)
  (let ((slot (or (eikonal.display:find-display-slot :metadata-label)
                  (error 'eikonal.display:display-slot-error
                         :message "未知展示槽：:metadata-label"))))
    (%eikon-cached-slot-value
     document slot field
     (eikon-metadata-label-context document field))))

(defun %eikon-citation-numeric-body (keys index)
  (let ((parts (loop for key in keys
                     for number = (document-citation-number index key)
                     collect (if number
                                 number
                                 (format nil "~a?" key)))))
    (when parts
      (format nil "[~{~a~^, ~}]" parts))))

(defun eikon-citation-label-context (document object)
  (let* ((index (eikon-cross-reference-index document))
         (keys (or (eikon-citation-keys-of-object object) '()))
         (numbers (loop for key in keys
                        collect (document-citation-number index key)))
         (database (and (typep document 'eikon-document)
                        (eikon-document-bibliography-database document)))
         (labels (loop for key in keys
                       collect (eikon-citation-label key database)))
         (missing (loop for key in keys
                        for label in labels
                        unless label collect key))
         ; swallow-ok: 显示样式查询回落默认
         (style (ignore-errors (eikon-document-style document)))
         (numeric (eikon-citation-numeric-p document)))
    (list :keys keys
          :numbers numbers
          :labels labels
          :missing missing
          :style (or (eikon-document-style-name document)
                     (and style (eikon-style-name style))
                     "")
          :default-label (if numeric
                             (or (%eikon-citation-numeric-body keys index) "")
                             ""))))

(defun eikon-citation-label-value (document object)
  (let ((slot (or (eikonal.display:find-display-slot :citation-label)
                  (error 'eikonal.display:display-slot-error
                         :message "未知展示槽：:citation-label"))))
    (%eikon-cached-slot-value
     document slot object
     (eikon-citation-label-context document object))))

(defun eikon-bibliography-entry-context (document key record database numeric)
  ; swallow-ok: 显示样式查询回落默认
  (let* ((style (ignore-errors (eikon-document-style document)))
         (title (or (eikon-citation-display-title
                     (eikon-citation-title key database))
                    key)))
    (list :key key
          :number (or (getf record :number) "")
          :label (or (getf record :label) "")
          :title title
          :style (or (eikon-document-style-name document)
                     (and style (eikon-style-name style))
                     "")
          :default-entry (%eikon-bibliography-line
                          key record database numeric))))

(defun eikon-bibliography-entry-value (document key record database numeric)
  (let ((slot (or (eikonal.display:find-display-slot :bibliography-entry)
                  (error 'eikonal.display:display-slot-error
                         :message "未知展示槽：:bibliography-entry"))))
    (%eikon-cached-slot-value
     document slot key
     (eikon-bibliography-entry-context
      document key record database numeric))))

(defun eikon-toc-entry-context (document node entry)
  (let* ((number (eikon-heading-number-for-node document node))
         (name (eikon-heading-name-for-node document node))
         (label (eikon-heading-label-for-node document node))
         (title (or (getf entry :text) ""))
         (id (or (getf entry :id) ""))
         ; swallow-ok: 显示样式查询回落默认
         (style (ignore-errors (eikon-document-style document)))
         (default-entry
           (append (%eikon-inline-label-nodes label)
                   (list (eikonal.document:make-text-run " ")
                         (eikonal.document:make-text-run title)))))
    (list :level (or (getf entry :level) 1)
          :number (or number "")
          :name (or name "")
          :label label
          :title title
          :id id
          :style (or (eikon-document-style-name document)
                     (and style (eikon-style-name style))
                     "")
          :default-entry default-entry)))

(defun eikon-toc-entry-value (document node entry)
  (let ((slot (or (eikonal.display:find-display-slot :toc-entry)
                  (error 'eikonal.display:display-slot-error
                         :message "未知展示槽：:toc-entry"))))
    (%eikon-cached-slot-value
     document slot node
     (eikon-toc-entry-context document node entry))))

(defun eikon-list-of-entry-context (document entry)
  ; swallow-ok: 显示样式查询回落默认
  (let* ((style (ignore-errors (eikon-document-style document)))
         (kind (or (cross-reference-entry-kind entry) :unknown))
         (number (or (cross-reference-entry-number entry) ""))
         (label (or (cross-reference-entry-label entry) ""))
         (caption (or (cross-reference-entry-caption entry) ""))
         (reference-label (cross-reference-display-label entry style document))
         (default-entry (format nil "~a~@[  ~a~]~@[  [~a]~]"
                                reference-label
                                (cross-reference-entry-caption entry)
                                (cross-reference-entry-label entry))))
    (list :kind kind
          :number number
          :label label
          :caption caption
          :reference-label reference-label
          :style (or (eikon-document-style-name document)
                     (and style (eikon-style-name style))
                     "")
          :default-entry default-entry)))

(defun eikon-list-of-entry-value (document entry)
  (let* ((slot (or (eikonal.display:find-display-slot :list-of-entry)
                   (error 'eikonal.display:display-slot-error
                          :message "未知展示槽：:list-of-entry")))
         (node (or (cross-reference-entry-node entry)
                   (cross-reference-entry-object entry)
                   entry)))
    (%eikon-cached-slot-value
     document slot node
     (eikon-list-of-entry-context document entry))))

(defun eikon-heading-number-for-node (document node)
  (eikon-heading-slot-value document node :heading-number))

(defun eikon-heading-name-for-node (document node)
  (eikon-heading-slot-value document node :heading-name))

(defun eikon-heading-label-for-node (document node)
  "The resolved :heading-label value; may be a string or inline display nodes."
  (eikon-heading-slot-value document node :heading-label))

(defun eikon-heading-label-string (value)
  "Flatten an inline heading-label value to the string used by string-only consumers."
  (cond
    ((stringp value) value)
    ((typep value 'eikonal.document:node)
     (eikonal.document:node-plain-text value))
    ((%eikon-proper-list-p value)
     (with-output-to-string (stream)
       (dolist (item value)
         (write-string (eikon-heading-label-string item) stream))))
    ((null value) "")
    (t (format nil "~a" value))))

(defun eikon-heading-reference-label (document node)
  "Heading label for cross-references: resolved, with outer whitespace trimmed."
  (string-trim '(#\Space #\Tab #\Newline #\Return)
               (eikon-heading-label-string
                (eikon-heading-label-for-node document node))))

(defun %eikon-format-directive-spans (format)
  "Start/end spans of ~ directives in FORMAT, ignoring escaped ~~."
  (let ((spans '())
        (index 0)
        (length (length format)))
    (loop while (< index length)
          do (let ((character (char format index)))
               (cond
                 ((char= character #\~)
                  (if (and (< (1+ index) length)
                           (char= (char format (1+ index)) #\~))
                      (incf index 2)
                      (let ((start index)
                            (cursor (1+ index)))
                        (loop while (and (< cursor length)
                                         (not (alpha-char-p
                                               (char format cursor))))
                              do (incf cursor))
                        (if (< cursor length)
                            (progn
                              (incf cursor)
                              (push (cons start cursor) spans)
                              (setf index cursor))
                            (setf index length)))))
                 (t (incf index)))))
    (nreverse spans)))

(defun %eikon-format-literal-prefix (format)
  (let ((spans (%eikon-format-directive-spans format)))
    (if spans
        (subseq format 0 (caar spans))
        format)))

(defun %eikon-format-literal-suffix (format)
  (let ((spans (%eikon-format-directive-spans format)))
    (if spans
        (subseq format (cdar (last spans)))
        "")))

(defun eikon-object-name-default (style kind)
  (let* ((spec (eikon-effective-cross-reference-spec style kind))
         (format (or (getf (rest spec) :caption-format)
                     (getf (rest spec) :format)))
         (prefix (and format (%eikon-format-literal-prefix format)))
         (name (string-trim '(#\Space #\Tab #\Newline)
                            (or prefix ""))))
    (if (plusp (length name))
        name
        (case kind
          (:figure "图")
          (:table "表")
          (:code "代码")
          (t "")))))

(defun eikon-object-number-default (style kind entry-number)
  (let* ((spec (eikon-effective-cross-reference-spec style kind))
         (format (and spec (getf (rest spec) :format)))
         (number (or entry-number "")))
    (if (null format)
        number
        (let* ((prefix (%eikon-format-literal-prefix format))
               (suffix (%eikon-format-literal-suffix format))
               (start 0)
               (end (length number)))
          (when (and (plusp (length prefix))
                     (<= (length prefix) end)
                     (string= prefix number :end2 (length prefix)))
            (setf start (length prefix)))
          (when (and (plusp (length suffix))
                     (<= (length suffix) (- end start))
                     (string= suffix number
                              :start1 (- end (length suffix))))
            (setf end (- end (length suffix))))
          (string-trim '(#\Space #\Tab) (subseq number start end))))))

(defun eikon-caption-prefix-default (style kind name number)
  (let* ((spec (eikon-effective-cross-reference-spec style kind))
         (caption-format (and spec (getf (rest spec) :caption-format)))
         (name (or name ""))
         (number (or number "")))
    (cond
      ((and caption-format (plusp (length number)))
       (format nil caption-format number))
      ((and (plusp (length name)) (plusp (length number)))
       (format nil "~a ~a" name number))
      ((plusp (length name)) name)
      ((plusp (length number)) number)
      (t ""))))

(defun eikon-object-context (document entry)
  ; swallow-ok: 显示样式查询回落默认
  (let* ((style (ignore-errors (eikon-document-style document)))
         (kind (or (cross-reference-entry-kind entry) :unknown))
         (entry-number (or (cross-reference-entry-number entry) ""))
         (name (eikon-object-name-default style kind))
         (number (eikon-object-number-default style kind entry-number))
         (prefix (eikon-caption-prefix-default style kind name number)))
    (list :kind kind
          :number entry-number
          :name name
          :label (or (cross-reference-entry-label entry) "")
          :caption (or (cross-reference-entry-caption entry) "")
          :style (or (eikon-document-style-name document)
                     (and style (eikon-style-name style))
                     "")
          :default-name name
          :default-number number
          :default-prefix prefix)))

(defun eikon-object-slot-value (document entry slot-name)
  (let* ((slot (or (eikonal.display:find-display-slot slot-name)
                   (error 'eikonal.display:display-slot-error
                          :message (format nil "未知展示槽：~s" slot-name))))
         (node (or (cross-reference-entry-node entry)
                   (cross-reference-entry-object entry)
                   entry))
         (context (eikon-object-context document entry)))
    (if (string= (string-downcase (string slot-name)) "caption-prefix")
        (let* ((name (eikon-object-slot-value document entry :object-name))
               (number (eikon-object-slot-value document entry :object-number))
               (prefix (eikon-caption-prefix-default
                        ; swallow-ok: 显示样式查询回落默认
                        (ignore-errors (eikon-document-style document))
                        (cross-reference-entry-kind entry)
                        name number)))
          (%eikon-cached-slot-value
           document slot node
           (append (list :name name :number number :default-prefix prefix)
                   context)))
        (%eikon-cached-slot-value document slot node context))))

(defun eikon-caption-prefix-for-entry (document entry)
  "Flatten the effective :caption-prefix for ENTRY, or NIL without an entry."
  (when (and document entry)
    (eikon-heading-label-string
     (eikon-object-slot-value document entry :caption-prefix))))

(defun %eikon-register-slot (name output-type fields)
  (unless (eikonal.display:find-display-slot name)
    (eikonal.display:register-display-slot
     name
     :owner :eikonal.eikon
     :contract-version 1
     :context-schema fields
     :output-type output-type
     :input-revisions '(:heading-counters :heading-appendix
                        :heading-levels :document-numbering
                        :style :function-config)
     :cache-dependencies '(:heading-counters :heading-appendix
                           :style :function-config))))

(let ((level-field (eikonal.display:make-display-slot-field
                    :name :level :type :integer :revision :heading-levels))
      (counters-field (eikonal.display:make-display-slot-field
                       :name :counters :type :list :revision :heading-counters))
      (appendix-field (eikonal.display:make-display-slot-field
                       :name :appendix :type :boolean :revision :heading-appendix))
      (appendix-level-field (eikonal.display:make-display-slot-field
                             :name :appendix-level :type :integer
                             :revision :heading-appendix))
      (style-field (eikonal.display:make-display-slot-field
                    :name :style :type :string :revision :style))
      (default-number-field (eikonal.display:make-display-slot-field
                             :name :default-number :type :string
                             :revision :heading-counters))
      (default-name-field (eikonal.display:make-display-slot-field
                           :name :default-name :type :string
                           :revision :style))
      (default-label-field (eikonal.display:make-display-slot-field
                            :name :default-label :type :string
                            :revision :style))
      (number-field (eikonal.display:make-display-slot-field
                     :name :number :type :string :revision :style))
      (name-field (eikonal.display:make-display-slot-field
                   :name :name :type :string :revision :style)))
  (%eikon-register-slot
   :heading-number :string
   (list level-field counters-field appendix-field appendix-level-field
         style-field default-number-field default-name-field default-label-field))
  (%eikon-register-slot
   :heading-name :string
   (list level-field appendix-field appendix-level-field style-field
         default-name-field default-label-field))
  (%eikon-register-slot
   :heading-label :inline
   (list level-field counters-field appendix-field appendix-level-field
         style-field default-number-field default-name-field default-label-field
         number-field name-field))
  (unless (eikonal.display:find-display-slot :footnote-marker)
    (eikonal.display:register-display-slot
     :footnote-marker
     :owner :eikonal.eikon
     :contract-version 1
     :context-schema
     (list (eikonal.display:make-display-slot-field
            :name :number :type :integer :revision :footnote-number)
           (eikonal.display:make-display-slot-field
            :name :style :type :string :revision :style)
           (eikonal.display:make-display-slot-field
            :name :mode :type :keyword :revision :function-config)
           (eikonal.display:make-display-slot-field
            :name :default-marker :type :string :revision :footnote-number))
     :output-type :inline
     :input-revisions '(:footnote-number :style :function-config)
     :cache-dependencies '(:footnote-number :style :function-config)))
  (unless (eikonal.display:find-display-slot :list-marker)
    (eikonal.display:register-display-slot
     :list-marker
     :owner :eikonal.eikon
     :contract-version 1
     :context-schema
     (list (eikonal.display:make-display-slot-field
            :name :kind :type :keyword :revision :list-item)
           (eikonal.display:make-display-slot-field
            :name :marker :type :string :revision :list-item)
           (eikonal.display:make-display-slot-field
            :name :checked :type :boolean :revision :list-item)
           (eikonal.display:make-display-slot-field
            :name :style :type :string :revision :style)
           (eikonal.display:make-display-slot-field
            :name :default-marker :type :string :revision :list-item))
     :output-type :inline
     :input-revisions '(:list-item :style :function-config)
     :cache-dependencies '(:list-item :style :function-config)))
  (unless (eikonal.display:find-display-slot :bibliography-entry)
    (eikonal.display:register-display-slot
     :bibliography-entry
     :owner :eikonal.eikon
     :contract-version 1
     :context-schema
     (list (eikonal.display:make-display-slot-field
            :name :key :type :string :revision :bibliography)
           (eikonal.display:make-display-slot-field
            :name :number :type :string :revision :bibliography)
           (eikonal.display:make-display-slot-field
            :name :label :type :string :revision :bibliography)
           (eikonal.display:make-display-slot-field
            :name :title :type :string :revision :bibliography)
           (eikonal.display:make-display-slot-field
            :name :style :type :string :revision :style)
           (eikonal.display:make-display-slot-field
            :name :default-entry :type :string :revision :bibliography))
     :output-type :blocks
     :input-revisions '(:bibliography :style :function-config)
     :cache-dependencies '(:bibliography :style :function-config)))
  (unless (eikonal.display:find-display-slot :citation-label)
    (eikonal.display:register-display-slot
     :citation-label
     :owner :eikonal.eikon
     :contract-version 1
     :context-schema
     (list (eikonal.display:make-display-slot-field
            :name :keys :type :list :revision :citation)
           (eikonal.display:make-display-slot-field
            :name :numbers :type :list :revision :citation)
           (eikonal.display:make-display-slot-field
            :name :labels :type :list :revision :citation)
           (eikonal.display:make-display-slot-field
            :name :missing :type :list :revision :citation)
           (eikonal.display:make-display-slot-field
            :name :style :type :string :revision :style)
           (eikonal.display:make-display-slot-field
            :name :default-label :type :string :revision :citation))
     :output-type :inline
     :input-revisions '(:citation :style :function-config)
     :cache-dependencies '(:citation :style :function-config)))
  (unless (eikonal.display:find-display-slot :list-of-entry)
    (eikonal.display:register-display-slot
     :list-of-entry
     :owner :eikonal.eikon
     :contract-version 1
     :context-schema
     (list (eikonal.display:make-display-slot-field
            :name :kind :type :keyword :revision :list-of-entry)
           (eikonal.display:make-display-slot-field
            :name :number :type :string :revision :list-of-entry)
           (eikonal.display:make-display-slot-field
            :name :label :type :string :revision :list-of-entry)
           (eikonal.display:make-display-slot-field
            :name :caption :type :string :revision :list-of-entry)
           (eikonal.display:make-display-slot-field
            :name :reference-label :type :string :revision :list-of-entry)
           (eikonal.display:make-display-slot-field
            :name :style :type :string :revision :style)
           (eikonal.display:make-display-slot-field
            :name :default-entry :type :inline :revision :list-of-entry))
     :output-type :inline
     :input-revisions '(:list-of-entry :style :function-config)
     :cache-dependencies '(:list-of-entry :style :function-config)))
  (unless (eikonal.display:find-display-slot :toc-entry)
    (eikonal.display:register-display-slot
     :toc-entry
     :owner :eikonal.eikon
     :contract-version 1
     :context-schema
     (list (eikonal.display:make-display-slot-field
            :name :level :type :integer :revision :toc)
           (eikonal.display:make-display-slot-field
            :name :number :type :string :revision :heading-number)
           (eikonal.display:make-display-slot-field
            :name :name :type :string :revision :heading-name)
           (eikonal.display:make-display-slot-field
            :name :label :type :inline :revision :heading-label)
           (eikonal.display:make-display-slot-field
            :name :title :type :string :revision :toc)
           (eikonal.display:make-display-slot-field
            :name :id :type :string :revision :toc)
           (eikonal.display:make-display-slot-field
            :name :style :type :string :revision :style)
           (eikonal.display:make-display-slot-field
            :name :default-entry :type :inline :revision :toc))
     :output-type :inline
     :input-revisions '(:toc :heading-number :heading-name :heading-label
                        :style :function-config)
     :cache-dependencies '(:toc :heading-number :heading-name :heading-label
                           :style :function-config)))
  (unless (eikonal.display:find-display-slot :front-matter-label)
    (eikonal.display:register-display-slot
     :front-matter-label
     :owner :eikonal.eikon
     :contract-version 1
     :context-schema
     (list (eikonal.display:make-display-slot-field
            :name :kind :type :keyword :revision :front-matter)
           (eikonal.display:make-display-slot-field
            :name :style :type :string :revision :style)
           (eikonal.display:make-display-slot-field
            :name :default-label :type :string :revision :front-matter))
     :output-type :inline
     :input-revisions '(:front-matter :style :function-config)
     :cache-dependencies '(:front-matter :style :function-config)))
  (unless (eikonal.display:find-display-slot :metadata-label)
    (eikonal.display:register-display-slot
     :metadata-label
     :owner :eikonal.eikon
     :contract-version 1
     :context-schema
     (list (eikonal.display:make-display-slot-field
            :name :field :type :keyword :revision :metadata)
           (eikonal.display:make-display-slot-field
            :name :style :type :string :revision :style)
           (eikonal.display:make-display-slot-field
            :name :default-label :type :string :revision :metadata))
     :output-type :inline
     :input-revisions '(:metadata :style :function-config)
     :cache-dependencies '(:metadata :style :function-config)))
  (unless (eikonal.display:find-display-slot :title-page-content)
    (eikonal.display:register-display-slot
     :title-page-content
     :owner :eikonal.eikon
     :contract-version 1
     :context-schema
     (list (eikonal.display:make-display-slot-field
            :name :title :type :string :revision :metadata)
           (eikonal.display:make-display-slot-field
            :name :subtitle :type :string :revision :metadata)
           (eikonal.display:make-display-slot-field
            :name :author :type :string :revision :metadata)
           (eikonal.display:make-display-slot-field
            :name :date :type :string :revision :metadata)
           (eikonal.display:make-display-slot-field
            :name :edition :type :string :revision :metadata)
           (eikonal.display:make-display-slot-field
            :name :title-label :type :inline :revision :metadata)
           (eikonal.display:make-display-slot-field
            :name :subtitle-label :type :inline :revision :metadata)
           (eikonal.display:make-display-slot-field
            :name :author-label :type :inline :revision :metadata)
           (eikonal.display:make-display-slot-field
            :name :date-label :type :inline :revision :metadata)
           (eikonal.display:make-display-slot-field
            :name :edition-label :type :inline :revision :metadata)
           (eikonal.display:make-display-slot-field
            :name :style :type :string :revision :style)
           (eikonal.display:make-display-slot-field
            :name :default-nodes :type :inline :revision :metadata))
     :output-type :inline
     :input-revisions '(:metadata :style :function-config)
     :cache-dependencies '(:metadata :style :function-config)))
  (unless (eikonal.display:find-display-slot :generated-block-content)
    (eikonal.display:register-display-slot
     :generated-block-content
     :owner :eikonal.eikon
     :contract-version 1
     :context-schema
     (list (eikonal.display:make-display-slot-field
            :name :kind :type :keyword :revision :toc)
           (eikonal.display:make-display-slot-field
            :name :style :type :string :revision :style)
           (eikonal.display:make-display-slot-field
            :name :default-nodes :type :generated-inline :revision :toc))
     :output-type :generated-inline
     :input-revisions '(:toc :style :function-config)
     :cache-dependencies '(:toc :style :function-config)))
  (unless (eikonal.display:find-display-slot :bibliography-content)
    (eikonal.display:register-display-slot
     :bibliography-content
     :owner :eikonal.eikon
     :contract-version 1
     :context-schema
     (list (eikonal.display:make-display-slot-field
            :name :style :type :string :revision :style)
           (eikonal.display:make-display-slot-field
            :name :default-blocks :type :blocks :revision :bibliography))
     :output-type :blocks
     :input-revisions '(:bibliography :style :function-config)
     :cache-dependencies '(:bibliography :style :function-config)))
  (dolist (spec '((:object-name :string)
                  (:object-number :string)
                  (:caption-prefix :inline)))
    (unless (eikonal.display:find-display-slot (first spec))
      (eikonal.display:register-display-slot
       (first spec)
       :owner :eikonal.eikon
       :contract-version 1
       :context-schema
       (list (eikonal.display:make-display-slot-field
              :name :kind :type :keyword :revision :object)
             (eikonal.display:make-display-slot-field
              :name :number :type :string :revision :object)
             (eikonal.display:make-display-slot-field
              :name :name :type :string :revision :object)
             (eikonal.display:make-display-slot-field
              :name :label :type :string :revision :object)
             (eikonal.display:make-display-slot-field
              :name :caption :type :string :revision :object)
             (eikonal.display:make-display-slot-field
              :name :style :type :string :revision :style)
             (eikonal.display:make-display-slot-field
              :name :default-name :type :string :revision :object)
             (eikonal.display:make-display-slot-field
              :name :default-number :type :string :revision :object)
             (eikonal.display:make-display-slot-field
              :name :default-prefix :type :string :revision :object))
       :output-type (second spec)
       :input-revisions '(:object :style :function-config)
       :cache-dependencies '(:object :style :function-config))))
  (unless (eikonal.display:find-display-slot :reference-label)
    (eikonal.display:register-display-slot
     :reference-label
     :owner :eikonal.eikon
     :contract-version 1
     :context-schema
     (list (eikonal.display:make-display-slot-field
            :name :kind :type :keyword :revision :reference)
           (eikonal.display:make-display-slot-field
            :name :number :type :string :revision :reference)
           (eikonal.display:make-display-slot-field
            :name :label :type :string :revision :reference)
           (eikonal.display:make-display-slot-field
            :name :caption :type :string :revision :reference)
           (eikonal.display:make-display-slot-field
            :name :style :type :string :revision :style)
           (eikonal.display:make-display-slot-field
            :name :default-label :type :string :revision :reference))
     :output-type :inline
     :input-revisions '(:reference :style :function-config)
     :cache-dependencies '(:reference :style :function-config)))
  (dolist (spec '((:equation-number :string)
                  (:equation-label :inline)))
    (unless (eikonal.display:find-display-slot (first spec))
      (eikonal.display:register-display-slot
       (first spec)
       :owner :eikonal.eikon
       :contract-version 1
       :context-schema
       (list (eikonal.display:make-display-slot-field
              :name :number :type :string :revision :equation-number)
             (eikonal.display:make-display-slot-field
              :name :counter :type :integer :revision :equation-number)
             (eikonal.display:make-display-slot-field
              :name :label :type :string :revision :equation-label)
             (eikonal.display:make-display-slot-field
              :name :style :type :string :revision :style)
             (eikonal.display:make-display-slot-field
              :name :default-number :type :string :revision :equation-number)
             (eikonal.display:make-display-slot-field
              :name :default-label :type :string :revision :equation-label))
       :output-type (second spec)
       :input-revisions '(:equation-number :equation-label :style :function-config)
       :cache-dependencies '(:equation-number :equation-label :style :function-config)))))

(defun eikon-validate-display-configuration (document)
  "Validate the page :functions/:helpers fields before they are used."
  (eikon-document-display-functions document)
  (when (eikon-document-display-helpers document)
    (%eikon-display-environment document))
  t)

(defun %eikon-display-configuration-changed (document)
  (eikon-clear-display-slot-cache document)
  (base:tree-document-mark-modified document)
  (eikonal.typesetting:layout-invalidate-all)
  (when (fboundp 'cross-reference-index-clear-cache)
    (cross-reference-index-clear-cache document))
  (when (fboundp 'eikon-update-footnotes)
    (eikon-update-footnotes document))
  ; swallow-debt: 生成块（TOC/编号等）刷新失败会陈旧；需报告
  (ignore-errors (eikon-update-generated-blocks document))
  document)

(defun %eikon-display-slot-name-string (slot)
  (string-left-trim '(#\:) (string slot)))

(defun eikon-display-functions-updated (functions slot source)
  "Return FUNCTIONS with SLOT replaced by SOURCE; NIL SOURCE removes the slot."
  (let* ((name (string-downcase (%eikon-display-slot-name-string slot)))
         (existing (find name functions
                         :key (lambda (entry)
                                (string-downcase
                                 (%eikon-display-slot-name-string
                                  (first entry))))
                         :test #'string=))
         (slot-symbol (if existing
                          (first existing)
                          (intern (string-upcase name) :keyword)))
         (remaining (remove-if
                     (lambda (entry)
                       (string= name
                                (string-downcase
                                 (%eikon-display-slot-name-string
                                  (first entry)))))
                     functions)))
    (if source
        (append remaining (list (list slot-symbol source)))
        remaining)))

(defun eikon-display-helpers-updated (helpers name source)
  "Return HELPERS with NAME replaced by SOURCE; NIL SOURCE removes the helper."
  (let* ((normalized (string-downcase (string name)))
         (existing (find normalized helpers
                         :key (lambda (entry)
                                (string-downcase (string (first entry))))
                         :test #'string=))
         (symbol (if existing
                     (first existing)
                     (intern (string-upcase normalized) :eikonal.eikon)))
         (remaining (remove-if
                     (lambda (entry)
                       (string= normalized
                                (string-downcase (string (first entry)))))
                     helpers)))
    (if source
        (append remaining (list (list symbol source)))
        remaining)))

(defun %eikon-display-owner-provider (owner)
  (cond
    ((null owner) nil)
    ((eq owner :core) nil)
    ((eq owner :eikonal.display) nil)
    ((stringp owner) owner)
    ((packagep owner) (string-downcase (package-name owner)))
    ((symbolp owner) (string-downcase (symbol-name owner)))
    (t (string-downcase (string owner)))))

(defun %eikon-add-display-provider (name providers)
  (let* ((helper (eikonal.display:find-display-helper name))
         (provider (and helper
                        (%eikon-display-owner-provider
                         (eikonal.display:display-helper-owner helper)))))
    (if (and provider (plusp (length provider)))
        (adjoin provider providers :test #'string-equal)
        providers)))

(defun %eikon-walk-display-form (form providers)
  (labels ((walk (value)
             (cond
               ((consp value)
                (let ((operator (first value)))
                  (cond
                    ((and (symbolp operator) (string-equal (symbol-name operator)
                                                            "quote"))
                     nil)
                    ((and (symbolp operator)
                          (member (string-downcase (symbol-name operator))
                                  '("lambda") :test #'string=))
                     (dolist (body (cddr value)) (walk body)))
                    ((and (symbolp operator)
                          (member (string-downcase (symbol-name operator))
                                  '("let" "let*") :test #'string=))
                     (dolist (binding (second value))
                       (when (consp binding) (walk (second binding))))
                     (dolist (body (cddr value)) (walk body)))
                    ((and (symbolp operator)
                          (string-equal (symbol-name operator) "cond"))
                     (dolist (clause (rest value))
                       (dolist (part clause) (walk part))))
                    ((and (symbolp operator)
                          (string-equal (symbol-name operator) "function"))
                     (let ((target (second value)))
                       (cond
                         ((symbolp target)
                          (setf providers
                                (%eikon-add-display-provider
                                 target providers)))
                         (t (walk target)))))
                    (t
                     (when (symbolp operator)
                       (setf providers
                             (%eikon-add-display-provider
                              operator providers)))
                     (dolist (argument (rest value)) (walk argument))))))
               ((vectorp value)
                (map nil #'walk value)))))
    (walk form))
  providers)

(defun eikon-heading-display-overridden-p (document)
  "True when the page :functions overrides a heading display slot."
  (some (lambda (entry)
          (member (string-downcase (string (first entry)))
                  '("heading-number" "heading-name" "heading-label")
                  :test #'string=))
        (eikon-document-display-functions document)))

(defun eikon-style-heading-display-overridden-p (style)
  "True when STYLE supplies a heading display slot source not used by the
built-in generic/book styles."
  (when style
    (let ((accepted '()))
      (dolist (name '("generic" "book"))
        (let ((parent (find-eikon-style name)))
          (dolist (slot '(:heading-number :heading-name :heading-label))
            (let ((source (and parent
                               (%eikon-style-slot-source parent slot))))
              (when source
                (pushnew source accepted :test #'equal))))))
      (some (lambda (slot)
              (let ((source (%eikon-style-slot-source style slot)))
                (and source (not (member source accepted :test #'equal)))))
            '(:heading-number :heading-name :heading-label)))))

(defun eikon-style-heading-levels-overridden-p (style)
  "True when STYLE's :levels differ from the built-in generic/book levels."
  (when style
    (let* ((levels (eikon-style-levels style))
           (accepted
             (loop for name in '("generic" "book")
                   for parent = (find-eikon-style name)
                   when parent
                     collect (eikon-style-levels parent))))
      (and levels (not (member levels accepted :test #'equal))))))

(defun eikon-display-required-providers (document)
  "Providers required by the page's display :functions/:helpers source forms."
  (let ((providers '()))
    (dolist (entry (eikon-document-display-functions document))
      (when (second entry)
        (setf providers
              (%eikon-walk-display-form (second entry) providers))))
    (dolist (entry (eikon-document-display-helpers document))
      (when (second entry)
        (setf providers
              (%eikon-walk-display-form (second entry) providers))))
    (sort (remove-duplicates providers :test #'string-equal) #'string-lessp)))

(defun eikon-document-set-display-functions (document functions)
  "Replace DOCUMENT's page :functions field, validating and invalidating caches."
  (let ((old (eikon-document-field document "functions")))
    (setf (eikon-document-field document "functions") functions)
    (handler-case (eikon-validate-display-configuration document)
      (error (condition)
        (setf (eikon-document-field document "functions") old)
        (error condition))))
  (%eikon-display-configuration-changed document))

(defun eikon-document-set-display-helpers (document helpers)
  "Replace DOCUMENT's page :helpers field, validating and invalidating caches."
  (let ((old (eikon-document-field document "helpers")))
    (setf (eikon-document-field document "helpers") helpers)
    (handler-case (eikon-validate-display-configuration document)
      (error (condition)
        (setf (eikon-document-field document "helpers") old)
        (error condition))))
  (%eikon-display-configuration-changed document))

(defmethod eikonal.typesetting:typeset-document-heading-label-map
    ((document eikon-document) &key numbering)
  "Heading prefix table for the eikonal layout, using the shared display slots."
  (let ((table (make-hash-table :test #'eq))
        (numbering (or numbering
                       (eikonal.typesetting:document-numbering document))))
    (dolist (entry (eikonal.typesetting:document-numbering-heading-order numbering)
            table)
      (setf (gethash (car entry) table)
            (eikon-heading-label-for-node document (car entry))))))
