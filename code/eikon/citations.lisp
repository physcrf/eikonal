;;; 书内引用汇总（BK1 P4 第一片）：walk 整棵树（含已加载 include），
;;; 用 CB1 的 citation 对象协议取 key；不复制 ebib 的解析规则。
;;;
;;; 不静态依赖 eikonal.ebib.page：按对象 kind `:citation` 与运行时符号查找，
;;; 没装 ebib 页面插件时只是没有引用，不会让 eikonal.eikon 加载失败。
(cl:in-package #:eikonal.eikon)

(defun %ebib-page-symbol (name)
  (let ((package (find-package "EIKONAL.EBIB.PAGE")))
    (and package (find-symbol name package))))

(defun eikon-citation-keys-of-object (object)
  "OBJECT 是 citation 时给 keys 列表；否则 NIL。"
  (when (and object
             ; swallow-ok: citation object-kind 探测是可选 ebib 协议路径；取不到时没有 citation keys
             (ignore-errors
               (eq (eikonal.document:document-object-kind object) :citation)))
    (let ((fn (%ebib-page-symbol "CITATION-KEYS")))
      (when (and fn (fboundp fn))
        (funcall fn object)))))

(defun eikon-citation-label (key &optional database)
  "KEY 的 author-year 标签；DATABASE 优先，没有/缺 key 给 NIL。"
  (let ((fn (%ebib-page-symbol "CITATION-ENTRY-LABEL")))
    (and fn (fboundp fn)
         (if database (funcall fn key database) (funcall fn key)))))

(defun eikon-citation-title (key &optional database)
  "KEY 的标题（ebib 公开字段）；缺库/缺 key 给 NIL。

ENTRY-TITLE lives in the EBIB core package, not EIKONAL.EBIB.PAGE; looking it
up in the eikon package always failed and made every bibliography line fall
back to the key."
  (let* ((entry-fn (%ebib-page-symbol "CITATION-KEY-ENTRY"))
         (title-package (find-package "EBIB"))
         (title-fn (and title-package (find-symbol "ENTRY-TITLE" title-package))))
    (when (and entry-fn title-fn (fboundp entry-fn) (fboundp title-fn))
      (let ((entry (funcall entry-fn key database)))
        (and entry (funcall title-fn entry))))))

(defun eikon-citation-style (document)
  ; swallow-ok: 引用显示样式查询回落默认
  (let ((style (and document (ignore-errors (eikon-document-style document)))))
    (and style (eikon-style-citation style))))

(defun eikon-citation-numeric-p (document)
  (eq (getf (eikon-citation-style document) :style) :numeric))

(defun eikon-citation-label-customized-p (document)
  "True when the page or a non-default style provides :citation-label."
  ; swallow-ok: 引用标签样式探测回落默认
  (let* ((style (ignore-errors (eikon-document-style document)))
         (generic (find-eikon-style "generic")))
    (or (%eikon-display-function-source document :citation-label)
        (let ((source (and style
                           (%eikon-style-slot-source style :citation-label)))
              (default (and generic
                            (%eikon-style-slot-source generic :citation-label))))
          (and source (not (equal source default)))))))

(defun %eikon-citation-inline-runs (value)
  "Return (text attributes) pieces when VALUE carries effective styles."
  (labels ((piece (item)
             (cond
               ((stringp item)
                (when (plusp (length item)) (list (list item nil))))
               ((typep item 'eikonal.document:node)
                (let ((text (eikonal.document:node-plain-text item)))
                  (when (plusp (length text))
                    (list (list text
                                (if (typep item 'eikonal.document:text-run)
                                    (eikonal.document:node-attributes item)
                                    nil))))))
               ((listp item)
                (loop for sub in item append (piece sub)))
               (t nil))))
    (let ((pieces (piece value)))
      (when (some #'second pieces)
        pieces))))

(defun eikon-citation-display-body (object document)
  "XR1 X4 provider: numeric body for OBJECT in DOCUMENT, or NIL (author-year).

Returns \`[1, 3]\` by first-citation order, reusing the same index numbers as the
bibliography block and cross-references.  Missing keys keep \`[key?]\`.

For a non-numeric style, a customized :citation-label returns the body as a
second-value NIL (so ebib keeps the author-year prefix/parentheses path); an
uncustomized style returns NIL and lets ebib fall back to its own author-year
labels."
  (when (and document object)
    (if (eikon-citation-numeric-p document)
        (let* ((index (eikon-cross-reference-index document))
               (keys (eikon-citation-keys-of-object object))
               (default
                 (let ((parts
                         (loop for key in keys
                               for number = (document-citation-number index key)
                               collect (if number
                                           number
                                           (format nil "~a?" key)))))
                   (when parts
                     (format nil "[~{~a~^, ~}]" parts)))))
          (if (fboundp 'eikon-citation-label-value)
              (let* ((value (eikon-citation-label-value document object))
                     (text (if (fboundp 'eikon-heading-label-string)
                               (eikon-heading-label-string value)
                               value)))
                (if (and text (plusp (length text)))
                    (values text t
                            (%eikon-citation-inline-runs value))
                    (values default t nil)))
              (values default t nil)))
        (when (and (fboundp 'eikon-citation-label-value)
                   (eikon-citation-label-customized-p document))
          (let* ((value (eikon-citation-label-value document object))
                 (text (if (fboundp 'eikon-heading-label-string)
                           (eikon-heading-label-string value)
                           value)))
            (when (and text (plusp (length text)))
              (values text nil
                      (%eikon-citation-inline-runs value))))))))

(defun eikon-install-citation-provider ()
  "Install EIKON-CITATION-DISPLAY-BODY into ebib.page when that plugin is loaded."
  (let ((symbol (%ebib-page-symbol "*CITATION-TEXT-PROVIDER*")))
    (when symbol
      (setf (symbol-value symbol) #'eikon-citation-display-body)))
  t)

(eikon-install-citation-provider)

(defun eikon-reset-citation-display-bodies (document)
  "Drop cached citation bodies, e.g. before switching numeric/author-year."
  (let ((reset (%ebib-page-symbol "CITATION-RESET-DISPLAY-BODY")))
    (when (and reset (fboundp reset))
      (dolist (object (eikon-all-document-objects document))
        ; swallow-ok: 引用显示缓存对象类型探测回落
        (when (eq (ignore-errors
                   (eikonal.document:document-object-kind object))
                  :citation)
          (funcall reset object)))))
  document)

(defun eikon-citation-display-title (title)
  "TITLE 的显示形式：去掉 BibTeX 大小写保护用的花括号（`{L}andauer` → `Landauer`）。

条目的 title 字段按 BibTeX 原样保留了 `{...}`（导出 LaTeX 时还要用）；
页面里的参考文献块只是给人看，原样印出来就是花括号。这里只删未转义的
`{`/`}`，反斜杠和数学/TeX 片段（`$\\sigma$`）原样保留。"
  (if (null title)
      nil
      (with-output-to-string (out)
        (let ((escaped nil))
          (loop for character across title
                do (cond
                     (escaped
                      (write-char character out)
                      (setf escaped nil))
                     ((char= character #\\)
                      (write-char character out)
                      (setf escaped t))
                     ((or (char= character #\{) (char= character #\}))
                      nil)
                     (t (write-char character out))))))))

(defun eikon-bibliography-records (document)
  "Ordered bibliography records; returns (values records numeric database)."
  (let* ((index (eikon-cross-reference-index document))
         (database (and (typep document 'eikon-document)
                        (eikon-document-bibliography-database document)))
         (numeric (eikon-citation-numeric-p document))
         (sort (getf (eikon-citation-style document) :sort))
         (keys (cross-reference-index-citation-order index))
         (records
           (loop for key in keys
                 for record = (document-citation-record index key)
                 collect (cons key record))))
    (values
     (if (and (eq sort :alphabetical) (not numeric))
         (sort (copy-list records)
               #'string<
               :key (lambda (record)
                      (or (getf (cdr record) :label)
                          (car record))))
         records)
     numeric
     database)))

(defun %eikon-bibliography-line (key record database numeric)
  (let* ((number (getf record :number))
         (label (getf record :label))
         (title (eikon-citation-display-title
                 (eikon-citation-title key database))))
    (format nil "~a  ~a"
            (if numeric
                (if number (format nil "[~a]" number) "[?]")
                (or label key))
            (or title key))))

(defun eikon-bibliography-lines (document)
  "Bibliography block lines from the same citation index (numeric/author-year)."
  (multiple-value-bind (records numeric database)
      (eikon-bibliography-records document)
    (loop for (key . record) in records
          collect (%eikon-bibliography-line key record database numeric))))

(defun eikon-bibliography-entry-blocks (document)
  "Generated :bibliography children as display blocks via :bibliography-entry."
  (multiple-value-bind (records numeric database)
      (eikon-bibliography-records document)
    (loop for (key . record) in records
          append (if (fboundp 'eikon-bibliography-entry-value)
                     (eikon-bibliography-entry-value
                      document key record database numeric)
                     (let ((line (%eikon-bibliography-line
                                  key record database numeric)))
                       (list (api:make-block
                              :paragraph
                              (list (api:make-text-run line)))))))))

(defun eikon-document-citation-summary (document)
  "DOCUMENT（含已加载 include）的引用汇总：
`(:keys 有序唯一 key :counts ((key . 次数)…) :missing 无法解析的 key)`。"
  (let ((counts (make-hash-table :test #'equal))
        (order '()))
    (labels ((walk (nodes)
               (dolist (node nodes)
                 (case (eikonal.document:node-kind node)
                   (:inline-object
                    (dolist (key (eikon-citation-keys-of-object
                                  (eikonal.document:node-object node)))
                      (unless (gethash key counts) (push key order))
                      (incf (gethash key counts 0))))
                   (:block
                    (walk (coerce (eikonal.document:node-children node) 'list)))))))
      (walk (coerce (eikonal.document:document-nodes document) 'list)))
    (let* ((keys (nreverse order))
           (database (and (typep document 'eikon-document)
                          (eikon-document-bibliography-database document)))
           (missing (remove-if (lambda (key)
                                 (eikon-citation-label key database))
                               keys)))
      ; swallow-ok: 引用显示汇总的索引探测回落
      (let* ((index (ignore-errors (eikon-cross-reference-index document)))
             (order (and index (cross-reference-index-citation-order index)))
             (unresolved (and index (cross-reference-index-unresolved index))))
        (list :keys keys
              :counts (loop for key in keys collect (cons key (gethash key counts)))
              :missing missing
              :order order
              :numbers (and index
                            (loop for key in order
                                  collect (cons key (document-citation-number index key))))
              :unresolved unresolved)))))

(api:define-user-command (eikon-citation-summary
                          :name "Citation summary"
                          :command-table api:global-table) ()
  "汇总当前书的引用 key、次数与缺库/缺 key。"
  (handler-case
      (let* ((summary (eikon-document-citation-summary (eikon-document)))
             (keys (getf summary :keys))
             (missing (getf summary :missing)))
        (mini:display-message "引用 ~d 个 key~@[；缺 ~d 个：~{~a~^, ~}~]"
                              (length keys) (length missing) missing))
    (error (condition)
      (mini:display-message "引用汇总失败：~a" condition))))
