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
                     source (list context)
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
          (loop for field in (eikonal.display:display-slot-context-schema slot)
                for field-name = (eikonal.display:display-slot-field-name field)
                collect (cons field-name (getf context field-name))))))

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

(defun eikon-list-marker-default (node)
  "Core default marker for a :list-item node, mirroring typesetting's rules."
  (let* ((attributes (eikonal.document:node-attributes node))
         (checked (getf attributes :checked :eikonal-absent)))
    (cond
      ((not (eq checked :eikonal-absent))
       (if checked "☑ " "☐ "))
      (t
       (let ((marker (getf attributes :marker)))
         (cond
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
         (kind (cond
                 (task-p :task)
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
          :default-marker (eikon-list-marker-default node))))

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
    (eikon-heading-label-string
     (eikon-list-marker-value document node))))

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
    ((document eikon-document))
  (let ((table (make-hash-table :test #'eq))
        (numbering (eikonal.typesetting:document-numbering
                    document :sections nil :equations t)))
    (dolist (entry (eikonal.typesetting:document-numbering-equation-order
                    numbering)
            table)
      (setf (gethash (car entry) table)
            (eikon-heading-label-string
             (eikon-equation-slot-value document (car entry) :equation-label))))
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
        document entry (ignore-errors (eikon-document-style document)))))))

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
  (ignore-errors (eikon-update-generated-blocks document))
  document)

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
    ((document eikon-document))
  "Heading prefix table for the eikonal layout, using the shared display slots."
  (let ((table (make-hash-table :test #'eq))
        (numbering (eikonal.typesetting:document-numbering document)))
    (dolist (entry (eikonal.typesetting:document-numbering-heading-order numbering)
            table)
      (setf (gethash (car entry) table)
            (eikon-heading-label-for-node document (car entry))))))
