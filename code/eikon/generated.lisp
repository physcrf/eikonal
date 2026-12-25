;;; 生成块（`:toc` / `:title-page`）的样式解释（BK1 P3 第一片）。
;;;
;;; 生成块只存声明与属性，children 是**派生数据**：打开/切 style 时按当前 style 与
;;; 页头字段算出来放进内存，写盘时由 EIKON-SAVE-ELEMENTS 丢掉 children。因此：
;;;   * 保存不把 TOC/标题页实体化；
;;;   * 换 style 只换解释，不重写树；
;;;   * 文档改动（改标题/换序）后用 `M-x eikon-update-generated-blocks` 显式重算。
(cl:in-package #:eikonal.eikon)

(defun %eikon-inline-label-nodes (value)
  "Normalize a :heading-label value to inline document nodes."
  (cond
    ((stringp value) (list (api:make-text-run value)))
    ((typep value 'eikonal.document:node) (list value))
    ((listp value)
     (loop for item in value
           append (cond ((stringp item) (list (api:make-text-run item)))
                        ((typep item 'eikonal.document:node) (list item))
                        (t nil))))
    (t nil)))

(defun %eikon-toc-line-nodes (indent entry-value link)
  (let* ((nodes
           (append
            (when (and indent (plusp (length indent)))
              (list (api:make-text-run indent)))
            (%eikon-inline-label-nodes entry-value)))
         (linked
           (if link
               (mapcar (lambda (node)
                         (if (typep node 'eikonal.document:text-run)
                             (eikonal.document:make-text-run
                              (eikonal.document:node-text node)
                              :attributes
                              (list* :link link
                                     (eikonal.document:node-attributes node)))
                             node))
                       nodes)
               nodes)))
    linked))

(defun %generated-lines->children (lines)
  "字符串行或 `(:text :link)` / `(:nodes ...)` → 块 children。

`:link` 让 TOC 条目可点击，走 core OPEN-LINK 的 `#anchor` 钩子。`:nodes` 保留
标题标签的 inline 文字 run 样式/属性；标题页第一行仍可带大标题属性。"
  (let ((children '()))
    (loop for line in lines
          for index from 0
          for text = (if (listp line) (getf line :text) line)
          for nodes = (and (listp line) (getf line :nodes))
          for link = (and (listp line) (getf line :link))
          do (cond
               (nodes
                (dolist (node nodes) (push node children)))
               ((and text (plusp (length text)))
                (push (cond
                        (link
                         (api:make-text-run
                          text :attributes (list :link link)))
                        ((and (zerop index)
                              (>= (length text) 6)
                              (string= "title:" text :end2 6))
                         (api:make-text-run
                          (subseq text 6) :attributes '(:heading-level 1)))
                        ((and (>= (length text) 9)
                              (string= "subtitle:" text :end2 9))
                         (api:make-text-run
                          (subseq text 9) :attributes '(:heading-level 2)))
                        (t (api:make-text-run text)))
                      children)))
             (when (< index (1- (length lines)))
               (push (api:make-line-break) children)))
    (nreverse children)))

(defun eikon-front-matter-label (kind)
  "Default label for generic front-matter block KIND.

DE2.5 的 metadata-label / front-matter-label 展示槽落地后，这里应改为读取 style
展示槽；当前只提供核心 generic 的默认前缀，供视图和导出共用。"
  (case kind
    (:keywords "关键词")
    (t nil)))

(defun %style-label-string-format (label)
  "Copy LABEL with its ~d/~D directives rewritten as ~a.

Used when appendix counters are letters: the style's decoration ("第 ~d 章",
"~d.~d") stays, but the arguments are strings."
  (with-output-to-string (out)
    (loop with index = 0
          with length = (length label)
          while (< index length)
          do (let ((character (char label index)))
               (cond
                 ((not (char= character #\~))
                  (write-char character out)
                  (incf index))
                 ((>= (1+ index) length)
                  (write-char character out)
                  (incf index))
                 ((char= (char label (1+ index)) #\~)
                  (write-string "~~" out)
                  (incf index 2))
                 (t
                  (let ((cursor (1+ index)))
                    (loop while (and (< cursor length)
                                     (find (char label cursor)
                                           "0123456789,:@'#"))
                          do (incf cursor))
                    (cond
                      ((>= cursor length)
                       (write-string (subseq label index) out)
                       (setf index length))
                      ((member (char label cursor) '(#\d #\D))
                       (write-string "~a" out)
                       (setf index (1+ cursor)))
                      (t
                       (write-string (subseq label index (1+ cursor)) out)
                       (setf index (1+ cursor)))))))))))

(defun eikon-style-heading-label (style counters level)
  "按 STYLE 的层级 :LABEL 给 LEVEL 的编号文字（COUNTERS 是 0 起计数器向量）。"
  (let* ((entry (assoc level (eikon-style-levels style)))
         (label (and entry (getf (rest entry) :label))))
    (and label
         (let ((arguments (loop for index from 0 below level
                                collect (aref counters index))))
           ;; Appendix numbers are letters ("A", "A.1").  A style whose :LABEL
           ;; uses ~a can still decorate those; one using ~d cannot format a
           ;; letter, so fall back to the bare dotted number instead of
           ;; signalling a format error.
           (cond
             ((every #'integerp arguments)
              (apply #'format nil label arguments))
             (t
              (apply #'format nil (%style-label-string-format label)
                     (mapcar (lambda (argument)
                               (if (integerp argument)
                                   (princ-to-string argument)
                                   argument))
                             arguments))))))))

(defun eikon-toc-counters (raw-number)
  "把 DOCUMENT-NUMBERING 的原始编号串（\"2.1\"）拆成 0 起计数器向量。

TOC 不再自己数一遍标题：编号来自排版层同一份 DOCUMENT-NUMBERING，这里只把
\"2.1\" 还原成 [2 1] 供 style 的 :label 格式串使用。附录的字母段（\"A\"
或 \"A.1\" 里的 \"A\"）保留为字符串。"
  (let ((counters (make-array 6 :initial-element 0))
        (index 0))
    (dolist (part (uiop:split-string (or raw-number "1") :separator "."))
      (when (< index 6)
        (setf (aref counters index)
              (or (parse-integer part :junk-allowed t)
                  (if (plusp (length part)) part 0)))
        (incf index)))
    counters))

(defun eikon-toc-lines (document style)
  "按 STYLE 的 TOC 深度/层级映射，从标题骨架生成 TOC 文本行。

编号读 DOCUMENT-NUMBERING（与 layout 同一份）；style 只决定层级深度与
:label 装饰，不再自己维护第二套计数器。"
  (let* ((depth (or (getf (eikon-style-toc style) :depth) 0))
         (numbering (eikonal.typesetting:document-numbering document))
         (lines '()))
    (dolist (entry (eikon-heading-skeleton document))
      (when (eq (getf entry :kind) :heading)
        (let* ((path (coerce (getf entry :path) 'vector))
               (node (eikonal.document:document-node-at-path document path))
               ;; 页标题（物化成首个 heading 块，带 `:title t'）是整篇的标题，不是一节：
               ;; 目录不把它列成条目。
               (title-p (not (null (getf (eikonal.document:node-attributes node)
                                         :title))))
               (level (or (gethash node
                                   (eikonal.typesetting:document-numbering-heading-levels
                                    numbering))
                          (getf entry :level)
                          1))
               (level-entry (assoc level (eikon-style-levels style))))
          (when (and level-entry
                     (not title-p)
                     (<= 1 level 6)
                     (<= level depth)
                     (getf (rest level-entry) :toc))
            (let* ((label (eikon-heading-label-for-node document node))
                   (entry-value (if (fboundp 'eikon-toc-entry-value)
                                    (eikon-toc-entry-value document node entry)
                                    label))
                   (id (getf entry :id))
                   (link (and id (format nil "#~a" id)))
                   (indent (make-string (* 2 (max 0 (1- level)))
                                        :initial-element #\Space))
                   (nodes (%eikon-toc-line-nodes indent entry-value link))
                   (text (%eikon-node-line-text nodes)))
              (push (list :text text :nodes nodes :link link)
                    lines))))))
    (nreverse lines)))

(defun %eikon-node-line-text (nodes)
  (with-output-to-string (out)
    (dolist (child nodes)
      (write-string
       (if (typep child 'eikonal.document:text-run)
           (eikonal.document:node-text child)
           (eikonal.document:node-rendered-text child))
       out))))

(defun eikon-generated-list-lines (document kind)
  "Entries for :LIST-OF-FIGURES / :LIST-OF-TABLES / :LABEL-INDEX."
  (let* ((index (eikon-cross-reference-index document))
         (entries (cross-reference-index-entries index))
         (kinds (case kind
                  (:list-of-figures '(:figure))
                  (:list-of-tables '(:table))
                  (t nil))))
    (loop for entry in entries
          when (or (null kinds) (member (cross-reference-entry-kind entry) kinds))
            collect (let* ((value
                             (if (fboundp 'eikon-list-of-entry-value)
                                 (eikon-list-of-entry-value document entry)
                                 (format nil "~a~@[  ~a~]~@[  [~a]~]"
                                         (cross-reference-display-label
                                          entry
                                          (eikon-document-style document)
                                          document)
                                         (cross-reference-entry-caption entry)
                                         (cross-reference-entry-label entry))))
                           (link (let ((label
                                         (cross-reference-entry-label entry)))
                                   (when label
                                     (format nil "#xref-~a" label))))
                           (nodes (%eikon-toc-line-nodes nil value link)))
                      (list :text (%eikon-node-line-text nodes)
                            :nodes nodes)))))

(defun %eikon-metadata-label-value (document field)
  (when (fboundp 'eikon-metadata-label-value)
    (eikon-metadata-label-value document field)))

(defun %eikon-title-page-line (label content heading-level)
  "One title-page line as `(:nodes ...)`, preserving inline label attributes.

HEADING-LEVEL (1/2) is added to title/subtitle line runs, matching the old
\"title:\"/\"subtitle:\" string path."
  (when content
    (let* ((label-nodes
             (remove-if (lambda (node)
                          (and (typep node 'eikonal.document:text-run)
                               (zerop (length
                                       (eikonal.document:node-text node)))))
                        (%eikon-inline-label-nodes label)))
           (content-node
             (api:make-text-run (format nil "~a" content)))
           (nodes (append label-nodes (list content-node))))
      (when heading-level
        (setf nodes
              (mapcar (lambda (node)
                        (if (typep node 'eikonal.document:text-run)
                            (let ((attributes
                                    (loop for (key value)
                                            on (eikonal.document:node-attributes
                                                node)
                                            by #'cddr
                                          unless (eq key :heading-level)
                                            append (list key value))))
                              (api:make-text-run
                               (eikonal.document:node-text node)
                               :attributes
                               (list* :heading-level heading-level
                                      attributes)))
                            node))
                      nodes)))
      (list :nodes nodes))))

(defun eikon-title-page-lines (document)
  "标题页：只读页头字段；缺的字段不编造。

标题页块只是声明，不再保存一份独立的 title/author 等元数据。核心固定按
title → subtitle → author → date → edition 顺序派生；每行返回 `(:nodes ...)`
以保留 metadata label 的 inline 属性，标题/副标题行给文字加标题层级。"
  (remove nil
          (list (let ((title (eikon-document-field document "eikonal-title")))
                  (and (stringp title)
                       (plusp (length title))
                       (%eikon-title-page-line
                        (%eikon-metadata-label-value document :title)
                        title 1)))
                (let ((subtitle (eikon-document-field document
                                                       "eikonal-subtitle")))
                  (and (stringp subtitle)
                       (plusp (length subtitle))
                       (%eikon-title-page-line
                        (%eikon-metadata-label-value document :subtitle)
                        subtitle 2)))
                (let ((author (eikon-document-field document "eikonal-author")))
                  (and author
                       (%eikon-title-page-line
                        (%eikon-metadata-label-value document :author)
                        author nil)))
                (let ((date (eikon-document-field document "eikonal-date")))
                  (and date
                       (%eikon-title-page-line
                        (%eikon-metadata-label-value document :date)
                        date nil)))
                (let ((edition (eikon-document-field document "eikonal-edition")))
                  (and edition
                       (%eikon-title-page-line
                        (%eikon-metadata-label-value document :edition)
                        edition nil))))))

(defun %eikon-title-band-suppressed-p (document title)
  "True when the first top-level node already owns the document title.

  A leading `:title-page` block renders the title itself, and a first heading
  whose text is the same title is already a visible title; drawing the band in
  either case would duplicate it.  `mnd.eikon` starts with a separate heading
  (\"The Model\"), so its preamble title still gets the band."
  (let ((first (and (plusp (eikonal.document:document-node-count document))
                    (eikonal.document:document-node-at document 0))))
    (and first
         (typep first 'eikonal.document:block)
         (let ((kind (eikonal.document:node-block-kind first)))
           (or (eq kind :title-page)
               (and (eq kind :heading)
                    (string-equal
                     (string-trim '(#\Space #\Tab #\Newline)
                                  (eikonal.document:node-plain-text first))
                     title)))))))

(defmethod eikonal.document:document-display-title ((document eikon-document))
  "The preamble `:title` as a read-only document title, or NIL.

  Only the generated `:title-page` block used to render this field; a normal
  `.eikon` page therefore showed no title at all (user 2026-12-15).  This
  derived value lets the surface draw the title band without adding a document
  node or writing anything back to the file."
  (let ((title (eikon-document-field document "eikonal-title")))
    (when (stringp title)
      (let ((title (string-trim '(#\Space #\Tab #\Newline) title)))
        (when (and (plusp (length title))
                   (not (%eikon-title-band-suppressed-p document title)))
          title)))))

(defmethod eikonal.document:document-display-subtitle ((document eikon-document))
  "The preamble `:subtitle` as a read-only subtitle, or NIL.

  The title band only draws a band when DOCUMENT-DISPLAY-TITLE is non-NIL; this
  value accompanies the title projection.  The generated :title-page block uses
  the same field through EIKON-TITLE-PAGE-LINES."
  (let ((subtitle (eikon-document-field document "eikonal-subtitle")))
    (when (stringp subtitle)
      (let ((subtitle (string-trim '(#\Space #\Tab #\Newline) subtitle)))
        (when (plusp (length subtitle))
          subtitle)))))

(defun eikon-title-page-content-context (document)
  (labels ((string-field (field)
             (let ((value (eikon-document-field document field)))
               (if value (format nil "~a" value) "")))
           (label-field (field)
             (or (%eikon-metadata-label-value document field) "")))
    (list :title (string-field "eikonal-title")
          :subtitle (string-field "eikonal-subtitle")
          :author (string-field "eikonal-author")
          :date (string-field "eikonal-date")
          :edition (string-field "eikonal-edition")
          :title-label (label-field :title)
          :subtitle-label (label-field :subtitle)
          :author-label (label-field :author)
          :date-label (label-field :date)
          :edition-label (label-field :edition)
          :style (or (eikon-document-style-name document)
                     (let ((style (eikon-document-style document)))
                       (and style (eikon-style-name style)))
                     "")
          :default-nodes
          (%generated-lines->children (eikon-title-page-lines document)))))

(defun eikon-title-page-content-value (document block)
  "Resolve :title-page-content for BLOCK; fall back to generated lines if no source."
  (let* ((slot (or (eikonal.display:find-display-slot :title-page-content)
                   (error 'eikonal.display:display-slot-error
                          :message "未知展示槽：:title-page-content")))
         (style (eikon-document-style document)))
    (if (or (%eikon-display-function-source document :title-page-content)
            (%eikon-style-slot-source style :title-page-content))
        (%eikon-cached-slot-value
         document slot block
         (eikon-title-page-content-context document))
        (%generated-lines->children (eikon-title-page-lines document)))))

(defun eikon-generated-block-default-nodes (document block)
  (let* ((kind (and (typep block 'eikonal.document:block)
                    (eikonal.document:node-block-kind block)))
         (style (eikon-document-style document)))
    (case kind
      (:toc
       (%generated-lines->children
        (if style (eikon-toc-lines document style) '())))
      ((:list-of-figures :list-of-tables :label-index)
       (%generated-lines->children
        (eikon-generated-list-lines document kind)))
      (t nil))))

(defun eikon-generated-block-content-context (document block)
  (list :kind (eikonal.document:node-block-kind block)
        :style (or (eikon-document-style-name document)
                   (let ((style (eikon-document-style document)))
                     (and style (eikon-style-name style)))
                   "")
        :default-nodes
        (eikon-generated-block-default-nodes document block)))

(defun eikon-generated-block-content-value (document block)
  "Resolve :generated-block-content for BLOCK; fall back to generated lines."
  (let* ((slot (or (eikonal.display:find-display-slot :generated-block-content)
                   (error 'eikonal.display:display-slot-error
                          :message "未知展示槽：:generated-block-content")))
         (style (eikon-document-style document)))
    (if (or (%eikon-display-function-source document :generated-block-content)
            (%eikon-style-slot-source style :generated-block-content))
        (%eikon-cached-slot-value
         document slot block
         (eikon-generated-block-content-context document block))
        (eikon-generated-block-default-nodes document block))))

(defun eikon-bibliography-default-blocks (document)
  (if (fboundp 'eikon-bibliography-entry-blocks)
      (eikon-bibliography-entry-blocks document)
      (mapcar (lambda (line)
                (api:make-block
                 :paragraph (list (api:make-text-run line))))
              (eikon-bibliography-lines document))))

(defun eikon-bibliography-content-context (document)
  (list :style (or (eikon-document-style-name document)
                   (let ((style (eikon-document-style document)))
                     (and style (eikon-style-name style)))
                   "")
        :default-blocks (eikon-bibliography-default-blocks document)))

(defun eikon-bibliography-content-value (document block)
  "Resolve :bibliography-content for BLOCK; fall back to generated entries."
  (let* ((slot (or (eikonal.display:find-display-slot :bibliography-content)
                   (error 'eikonal.display:display-slot-error
                          :message "未知展示槽：:bibliography-content")))
         (style (eikon-document-style document)))
    (if (or (%eikon-display-function-source document :bibliography-content)
            (%eikon-style-slot-source style :bibliography-content))
        (%eikon-cached-slot-value
         document slot block
         (eikon-bibliography-content-context document))
        (eikon-bibliography-default-blocks document))))

(defun eikon-generated-block-children (document block)
  "按当前 style 算 BLOCK 的 children；不是生成块给 NIL。"
  (let ((style (eikon-document-style document)))
    (case (and (typep block 'eikonal.document:block)
               (eikonal.document:node-block-kind block))
      (:toc
       (eikon-generated-block-content-value document block))
      (:title-page
       (eikon-title-page-content-value document block))
      ((:list-of-figures :list-of-tables :label-index)
       (eikon-generated-block-content-value document block))
      (:bibliography
       (eikon-bibliography-content-value document block))
      (t
       (let ((generator
               (find-eikon-generated-block
                (eikonal.document:node-block-kind block))))
         (when generator
           (funcall generator document block)))))))

(defun %generated-children-text (children)
  (mapcar (lambda (child)
            (eikonal.document:node-rendered-text child))
          (coerce children 'list)))

(defun eikon-update-generated-blocks (document &key only-changed)
  "重算 DOCUMENT 里所有顶层生成块的 children；返回更新的块数。

ONLY-CHANGED 时先比较派生文本，未变就不替换节点，layout 的 prepare 钩子用
它避免每次排版都推进 revision。不记 undo、不把父页标脏：生成内容是派生的，
保存时也不会写出去。"
  ;; Footnote markers can appear in headings/TOC entries; derive their runtime
  ;; numbers before any generated text reads the display projection.
  (eikonal.document:document-prepare-display document)
  (let ((count 0))
    (loop for node in (coerce (eikonal.document:document-nodes document) 'list)
          for index from 0
          when (eikon-generated-block-p node)
            do (let* ((children (eikon-generated-block-children document node))
                      (current (coerce (eikonal.document:node-children node) 'list)))
                 (when (or (not only-changed)
                           (not (equal (%generated-children-text children)
                                       (%generated-children-text current))))
                   ;; Replace even when CHILDREN is NIL: deleting the last
                   ;; citation/figure must clear the old generated rows instead
                   ;; of leaving them in the tree.
                   (let ((new-block (api:make-block
                                     (eikonal.document:node-block-kind node)
                                     children
                                     :attributes (eikonal.document:node-attributes node))))
                     (let ((eikonal.document:*document-undo-recording* nil))
                       (eikonal.document:document-swap-node document index new-block))
                     (base:tree-document-clear-dirty-root document index)
                     (incf count)))))
    count))

(defmethod eikonal.typesetting:typeset-document-prepare ((document eikon-document))
  "Refresh bibliography/list blocks from the current index before layout.

Generated children are a cache; the index/citation set can change through undo,
bibliography loading or a citation command.  Comparing text first keeps the
layout cache key stable when nothing changed."
  (eikon-update-generated-blocks document :only-changed t))

;;; ---------------------------------------------------------------------------
;;; style 切换
;;; ---------------------------------------------------------------------------

(defun eikon-style-representable-p (document style)
  "STYLE 能否表达 DOCUMENT 现有的标题层级；返回 (values 可以 不可表达的层级表)。"
  (let ((levels (mapcar #'first (eikon-style-levels style)))
        (seen '()))
    (labels ((walk (nodes)
               (dolist (node nodes)
                 (when (typep node 'eikonal.document:block)
                   (case (eikonal.document:node-block-kind node)
                     (:heading
                      (let ((level (getf (eikonal.document:node-attributes node)
                                         :heading-level)))
                        (when (and level (not (member level levels :test #'=)))
                          (pushnew level seen :test #'=))))
                     (t (walk (eikonal.document:node-children node))))))))
      (walk (coerce (eikonal.document:document-nodes document) 'list)))
    (values (null seen) (sort seen #'<))))

(defun eikon-document-set-style (document name &key (load t))
  "把 DOCUMENT 的解释切到 style NAME；不重写节点树。

目标 style 表达不了现有标题层级时报错（不静默改文档）。LOAD 时按
`eikonal.eikon.<name>` 约定加载系统。返回 style。"
  (let* ((key (string-downcase (string name)))
         (style (find-eikon-style key)))
    (when (and (null style) load)
      (handler-case (asdf:load-system (format nil "eikonal.eikon.~a" key))
        (error () nil))
      (setf style (find-eikon-style key)))
    (unless style
      (error "style ~a 没有登记（也不在 eikonal.eikon.~a 里）。" name key))
    (multiple-value-bind (ok unrepresentable)
        (eikon-style-representable-p document style)
      (unless ok
        (error "style ~a 表达不了标题层级 ~{~d~^, ~}；没有改文档。" key unrepresentable)))
    (setf (eikon-document-style document) style
          (eikon-document-style-name document) key
          (eikon-document-style-missing-p document) nil)
    (setf (eikon-document-field document "eikonal-style") key)
    (base:tree-document-mark-modified document)
    (when (fboundp 'eikon-clear-display-slot-cache)
      (eikon-clear-display-slot-cache document))
    (eikonal.typesetting:layout-invalidate-all)
    (when (fboundp 'eikon-update-footnotes)
      (eikon-update-footnotes document))
    (eikon-reset-citation-display-bodies document)
    (eikon-update-generated-blocks document)
    document))
