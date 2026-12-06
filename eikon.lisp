;;;; eikon.lisp — Markdown → `.eikon` 页面正文（Q1）。
;;;;
;;;; 输出是 `.eikon` 页面里的**元素源文本**（不含页头、不含外层
;;;; `(eikonal.base:document ...)`）；调用方（wiki/ingest）自己写页头与 document 壳。
;;;;
;;;; 只依赖 markdown 自己的块解析 + eikonal.page 的打印器；公式通过可注入的
;;;; `:math-formatter`（wiki 传 `eikonal.math:latex-string->node`）变成公式对象，
;;;; markdown 包不硬依赖 math（Q-D2）。解析失败保留原文并记一条 diagnostic，
;;;; 绝不静默删除（Q-D8）。
(cl:in-package #:eikonal.markdown)

(defstruct (eikon-diagnostic (:constructor make-eikon-diagnostic (kind &key latex message)))
  kind
  latex
  message)

(defvar *eikon-diagnostics* nil
  "MARKDOWN->EIKON 期间收集的 diagnostic（动态绑定，避免把列表穿过每个 helper）。")

(defun %eikon-write-form (form)
  "用 eikonal.page 的打印器写一个页面形式（字符写成 #\\α 而不是长名字）。"
  (with-output-to-string (out)
    (eikonal.page:write-page-form form out)))

(defun %eikon-string (text)
  "TEXT 作为页面字符串元素写出来（保留换行/引号）。"
  (with-output-to-string (out)
    (eikonal.page:write-page-form text out)))

(defun %eikon-slug (text)
  "默认 slug：ASCII/字母数字保留，空白/标点变 `-`，CJK 原样保留。"
  (string-downcase
   (with-output-to-string (out)
     (let ((last-hyphen-p nil))
       (loop for character across text
             do (cond
                  ((or (alphanumericp character)
                       (member character '(#\_ #\-)))
                   (write-char character out)
                   (setf last-hyphen-p (char= character #\-)))
                  ((member character '(#\Space #\Tab #\Return #\Newline))
                   (unless last-hyphen-p
                     (write-char #\- out)
                     (setf last-hyphen-p t)))
                  (t nil)))))))

(defun %eikon-math-source (latex display math-formatter)
  "LATEX → 公式对象源；没有 formatter/解析失败 → 原文，返回第二个值 diagnostic。"
  (let ((node (and math-formatter
                   (handler-case (funcall math-formatter latex)
                     (error () nil)))))
    (if node
        (let* ((node-form-symbol (find-symbol "NODE->FORM" "EIKONAL.MATH"))
               (node-form (if (and node-form-symbol (fboundp node-form-symbol))
                              (funcall node-form-symbol node)
                              node))
               (math-symbol (find-symbol "MATH-FORMULA" "EIKONAL.MATH")))
          (unless math-symbol
            (error "math formatter 返回了节点，但 EIKONAL.MATH 没有 MATH-FORMULA"))
          (values (%eikon-write-form
                   (list math-symbol node-form
                         :style (if display :display :inline)))
                  nil))
        (let ((raw (if display
                       (format nil "$$~a$$" latex)
                       (format nil "$~a$" latex))))
          (values (%eikon-string raw)
                  (make-eikon-diagnostic
                   :formula-error :latex latex
                   :message (if math-formatter
                                "math formatter 解析失败，保留原文"
                                "没有提供 :math-formatter，保留原文")))))))

(defun %eikon-inline (text math-formatter)
  "把一行 TEXT 切成页面元素源：普通文本原样，公式变成对象/原文。

代码 span（反引号）里的 `$` 不解析；`\\$` 是转义文本。四个公式定界符都认：
`$...$` / `\\(...\\)` 行内，`$$...$$` / `\\[...\\]` 展示。
"
  (let ((length (length text))
        (index 0)
        (segments '())
        (buffer (make-string-output-stream)))
    (labels ((flush ()
               (let ((string (get-output-stream-string buffer)))
                 (when (plusp (length string))
                   (push (%eikon-string string) segments))))
             (math (latex display)
               (flush)
               (multiple-value-bind (source diagnostic)
                   (%eikon-math-source latex display math-formatter)
                 (push source segments)
                 (when diagnostic
                   (push diagnostic *eikon-diagnostics*))))
             (take (end) (setf index end)))
      (loop while (< index length)
            for character = (char text index)
            do (cond
                 ;; 行内代码：整段原样，不解析里面的 $。
                 ((char= character #\`)
                  (let ((run-end index))
                    (loop while (and (< run-end length)
                                     (char= (char text run-end) #\`))
                          do (incf run-end))
                    (let* ((run (- run-end index))
                           (marker (make-string run :initial-element #\`))
                           (end (search marker text :start2 run-end)))
                      (if end
                          (progn (write-string text buffer :start index :end (+ end run))
                                 (setf index (+ end run)))
                          (progn (write-char character buffer) (incf index))))))
                 ;; 反斜杠转义：\$ 是文本；\( \[ 开公式。
                 ((and (char= character #\\) (< (1+ index) length))
                  (let ((next (char text (1+ index))))
                    (cond
                      ((char= next #\$) (write-char #\$ buffer) (incf index 2))
                      ((char= next #\()
                       (let ((end (search "\\)" text :start2 (+ index 2))))
                         (if end
                             (progn (math (subseq text (+ index 2) end) nil)
                                    (setf index (+ end 2)))
                             (progn (write-char character buffer) (incf index)))))
                      ((char= next #\[)
                       (let ((end (search "\\]" text :start2 (+ index 2))))
                         (if end
                             (progn (math (subseq text (+ index 2) end) t)
                                    (setf index (+ end 2)))
                             (progn (write-char character buffer) (incf index)))))
                      (t (write-char character buffer) (incf index)))))
                 ;; $$...$$ 展示式。先于单个 $。
                 ((and (char= character #\$)
                       (< (1+ index) length)
                       (char= (char text (1+ index)) #\$))
                  (let ((end (search "$$" text :start2 (+ index 2))))
                    (if end
                        (progn (math (subseq text (+ index 2) end) t)
                               (setf index (+ end 2)))
                        (progn (write-char character buffer) (incf index)))))
                 ((char= character #\$)
                  (let ((end (search "$" text :start2 (1+ index))))
                    (if end
                        (progn (math (subseq text (1+ index) end) nil)
                               (setf index (1+ end)))
                        (progn (write-char character buffer) (incf index)))))
                 (t (write-char character buffer) (incf index))))
      (flush))
    (nreverse segments)))

(defun %eikon-block-source (kind child-sources &key attributes)
  "手工写 `(eikonal.base:block-page KIND (list ...) :attributes (list ...))`。"
  (let ((*print-pretty* nil)
        (*print-case* :downcase))
    (format nil "(eikonal.base:block-page ~s (list ~{~a~^ ~})~@[ :attributes (list ~{~s~^ ~})~])"
            kind
            child-sources
            (and attributes
                 (loop for (key value) on attributes by #'cddr
                       append (list key value))))))

(defun %eikon-strip-marker (source)
  "去掉 `- ` / `1. ` / `> ` 等前缀，保留行内内容。"
  (string-left-trim '(#\Space #\Tab #\> #\- #\+ #\*)
                    (or source "")))

(defun %eikon-heading-text (source)
  (string-left-trim '(#\Space #\Tab #\#) (or source "")))

(defun %eikon-inline-elements (text math-formatter)
  (or (%eikon-inline text math-formatter)
      (list (%eikon-string ""))))

(defun %eikon-table-cell (text math-formatter)
  (let ((elements (%eikon-inline-elements text math-formatter)))
    (%eikon-block-source :table-cell elements)))

(defun %eikon-table (block math-formatter)
  (let* ((header (getf block :header))
         (rows (getf block :rows))
         (aligns (getf block :aligns))
         (row-sources
           (cons
            (%eikon-block-source
             :table-row
             (loop for cell in header
                   collect (%eikon-table-cell cell math-formatter)))
            (loop for row in rows
                  collect (%eikon-block-source
                           :table-row
                           (loop for cell in row
                                 collect (%eikon-table-cell
                                          cell math-formatter)))))))
    (%eikon-block-source :table row-sources
                         :attributes (when aligns (list :aligns aligns)))))

(defun %eikon-block-elements (block math-formatter slug-function id-prefix)
  "一个 markdown 块 → 页面元素源列表（字符串）。"
  (let ((kind (getf block :kind))
        (source (or (getf block :source) "")))
    (case kind
      (:blank (list ":line"))
      (:heading
       (let* ((level (or (getf block :level) 1))
              (text (%eikon-heading-text source))
              (id (format nil "~a~a" id-prefix
                          (funcall slug-function text))))
         (list (%eikon-block-source
                :heading
                (list (%eikon-string text))
                :attributes (list :heading-level level :id id)))))
      (:bullet
       (list (%eikon-block-source
              :list-item
              (%eikon-inline-elements (%eikon-strip-marker source)
                                      math-formatter)
              :attributes (list :marker (format nil "~a " (getf block :marker "-"))
                                :indent (or (getf block :indent) 0)))))
      (:task
       (let ((text (%eikon-strip-marker source)))
         ;; `- [x] done` 去掉 marker 后还剩 `[x] done`；复选框由属性表达。
         (when (and (>= (length text) 3)
                    (char= (char text 0) #\[)
                    (char= (char text 2) #\]))
           (setf text (string-left-trim '(#\Space) (subseq text 3))))
         (list (%eikon-block-source
                :list-item
                (%eikon-inline-elements text math-formatter)
                :attributes (list :marker (if (getf block :checked) "[x] " "[ ] ")
                                  :indent (or (getf block :indent) 0)
                                  :checked (and (getf block :checked) t))))))
      (:numbered
       (list (%eikon-block-source
              :list-item
              (%eikon-inline-elements (%eikon-strip-marker source)
                                      math-formatter)
              :attributes (list :marker (format nil "~a " (getf block :marker "1."))
                                :indent (or (getf block :indent) 0)))))
      (:quote
       (list (%eikon-block-source
              :quote
              (list (%eikon-string
                     (string-left-trim '(#\Space #\Tab #\>) source))))))
      ((:code :indented-code)
       (let ((language (getf block :language)))
         (list (%eikon-block-source
                :code
                (list (%eikon-string (or (getf block :text) source)))
                :attributes (when language (list :language language))))))
      (:math-block
       (list (%eikon-math-source (or (getf block :text) source) t
                                  math-formatter)))
      (:table
       (list (%eikon-table block math-formatter)))
      (:rule
       (list (%eikon-block-source :rule '())))
      (:link-definition
       ;; 链接定义本身不是可见内容；引用时由 markdown 解析器展开。
       '())
      (t
       (%eikon-inline-elements source math-formatter)))))

(defun markdown->eikon (text &key math-formatter (slug-function #'%eikon-slug)
                                   (id-prefix ""))
  "Markdown TEXT → `.eikon` 页面正文源文本。

返回值：(values BODY DIAGNOSTICS)。BODY 是一行一个页面元素的字符串（不含页头与
`(eikonal.base:document ...)` 外壳）。MATH-FORMATTER 收 LaTeX 串，返回公式节点
（wiki 传 `eikonal.math:latex-string->node`）；NIL 时公式保留原文并记 diagnostic。
SLUG-FUNCTION 收标题文本，返回锚点 id；ID-PREFIX 加在 id 前。
"
  (let ((*eikon-diagnostics* nil)
        (elements '()))
    (dolist (block (markdown-blocks (or text "")))
      (dolist (element (%eikon-block-elements block math-formatter
                                              slug-function id-prefix))
        (push element elements)))
    (values (format nil "~{~a~%~}" (nreverse elements))
            (nreverse *eikon-diagnostics*))))

(defun markdown-string->eikon (text &rest args)
  "`MARKDOWN->EIKON` 的别名；调用方用哪个名字都行。"
  (apply #'markdown->eikon text args))
