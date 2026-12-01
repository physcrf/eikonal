;;; 审计：Markdown 源保真树（UD1 Stage 2.2）——块 plist → document block 节点。
;;;
;;;   sbcl --non-interactive --load tests/check-markdown-tree.lisp
;;;
;;; 断言：
;;;   1. `:MARKDOWN-TREE` 解析出的是 tree-document，顶层结构块是 `block` 节点；
;;;   2. kind 与子节点形状：heading/quote/list-item/rule/code/table→row→cell/raw；
;;;   3. 普通段落按 D1 仍是摊平的行内节点，不升级成 block；
;;;   4. 每个结构块带 `:RAW` 和源码区间，切片等于 raw；
;;;   5. CRLF/BOM 的整篇往返逐字节相同（未编辑）；
;;;   6. 路径位置能走进块（`document-node-at-path` / `document-position-from-path`）。
(cl:in-package #:cl-user)

(load (merge-pathnames "../../eikonal/dev/bootstrap.lisp" *load-truename*))

(defparameter *repo-directory*
  (uiop:pathname-parent-directory-pathname
   (uiop:pathname-directory-pathname *load-truename*)))
(defparameter *workspace*
  (uiop:pathname-parent-directory-pathname *repo-directory*))

(asdf:load-asd (merge-pathnames "eikonal.markdown.asd" *repo-directory*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.markdown" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun fixture (&rest lines)
  "把 LINES 用换行拼成一段 Markdown（测试里写真实换行）。"
  (with-output-to-string (out)
    (dolist (line lines)
      (write-string line out)
      (write-char #\Newline out))))

(defparameter *fixtures*
  (list (cons "标题" (fixture "# T"))
        (cons "表格" (fixture "| a | b |" "| --- | :---: |" "| 1 | 2 |" "| 3 | 4 |"))
        (cons "围栏" (fixture "```lisp" "(a)" "(b)" "```"))
        (cons "引用" (fixture "> hi"))
        (cons "多行引用" (fixture "> a" "> b"))
        (cons "无序列表" (fixture "- x"))
        (cons "有序列表" (fixture "1. y"))
        (cons "任务" (fixture "- [x] done"))
        (cons "分隔线" (fixture "---"))
        (cons "HTML" (fixture "<div>" "x" "</div>"))
        (cons "行内标记段" (fixture "**b** _i_ `c`"))
        (cons "CRLF" (format nil "a~c~%b~c~%" #\Return #\Return))
        (cons "BOM" (concatenate 'string (string (code-char #xFEFF))
                                 "# B" (string #\Newline)))))

(defun parse-tree (text)
  (eikonal.document:document-parse text :markdown-tree))

(defun tree-nodes (document)
  (loop for index below (eikonal.document:document-node-count document)
        collect (eikonal.document:document-node-at document index)))

(defun block-node-p (node kind)
  (and (eq (eikonal.document:node-kind node) :block)
       (eq (eikonal.document:node-block-kind node) kind)))

(defun first-block (document kind)
  (find-if (lambda (node) (block-node-p node kind)) (tree-nodes document)))

(defun block-children (node)
  (eikonal.document:node-children node))

(defun child-text (node)
  "块 children 里第一个 text-run 的文本。"
  (let ((child (find-if (lambda (item)
                          (eq (eikonal.document:node-kind item) :text))
                        (block-children node))))
    (and child (eikonal.document:node-text child))))

;;; ---------------------------------------------------------------------------
;;; 1. 文档类与结构块
;;; ---------------------------------------------------------------------------

(let ((document (parse-tree (cdr (assoc "标题" *fixtures* :test #'string=)))))
  (check "解析结果是 tree-document"
         (typep document 'eikonal.editor.api:tree-document)
         (format nil "~s" (type-of document))))

(let* ((text (cdr (assoc "标题" *fixtures* :test #'string=)))
       (document (parse-tree text))
       (heading (first-block document :heading)))
  (check "标题成 :heading 块" (not (null heading)))
  (check "标题块有 :level 属性" (eql 1 (getf (eikonal.document:node-attributes heading) :level)))
  (check "标题块 children 是行内节点（没有行尾换行）"
         (and heading
              (= 1 (length (block-children heading)))
              (eq :text (eikonal.document:node-kind (first (block-children heading))))))
  (check "标题块文本" (equal "T" (child-text heading)))
  (check "标题块 raw 是原文切片"
         (equal "# T" (getf (eikonal.document:node-attributes heading) :raw))))

(let* ((text (cdr (assoc "表格" *fixtures* :test #'string=)))
       (document (parse-tree text))
       (table (first-block document :table)))
  (check "表格成 :table 块" (not (null table))
         (format nil "~s" (mapcar #'eikonal.document:node-kind (tree-nodes document))))
  (when table
    (check "表格有 3 行（表头 + 2 数据行）"
           (eql 3 (length (block-children table))))
    (let* ((rows (block-children table))
           (header (first rows))
           (row (second rows))
           (cell (first (block-children row))))
      (check "表格行是 :table-row 块"
             (every (lambda (item) (block-node-p item :table-row)) rows))
      (check "表头行带 :header 属性"
             (eq t (getf (eikonal.document:node-attributes header) :header)))
      (check "表格有 :aligns 属性"
             (equal '(:left :center)
                    (getf (eikonal.document:node-attributes table) :aligns)))
      (check "单元格是 :table-cell 块"
             (every (lambda (item) (block-node-p item :table-cell))
                    (block-children row)))
      (check "单元格文本" (equal "1" (child-text cell)))
      ;; AT1.5：表格的对齐只有表级 :aligns 一份真源；单元格不再重复写
      ;; :align（旧的每格 :align 仍被排版层当显式覆盖读取，但不生成）。
      (check "单元格不再重复写 :align（对齐只有表级 :aligns）"
             (null (getf (eikonal.document:node-attributes cell) :align))))))

(let* ((text (cdr (assoc "围栏" *fixtures* :test #'string=)))
       (document (parse-tree text))
       (code (first-block document :code)))
  (check "围栏成 :code 块" (not (null code)))
  (check ":code 块带 :language" (equal "lisp"
                                       (getf (eikonal.document:node-attributes code) :language)))
  (check "连续代码行合成一个块，行间有换行"
         (and code
              (equal '("(a)" :line "(b)")
                     (loop for child in (block-children code)
                           collect (if (eq (eikonal.document:node-kind child) :text)
                                       (eikonal.document:node-text child)
                                       :line)))))
  (check "代码块 raw 是两个代码行（围栏行是语法，Stage 2.3 再聚合）"
         (equal (format nil "(a)~%(b)")
                (getf (eikonal.document:node-attributes code) :raw))))

(let* ((text (cdr (assoc "多行引用" *fixtures* :test #'string=)))
       (document (parse-tree text))
       (quotes (remove-if-not
                (lambda (node) (block-node-p node :quote))
                (tree-nodes document))))
  (check "多行引用合并成一个 :quote 块"
         (= 1 (length quotes))
         (format nil "~d 个" (length quotes)))
  (check "多行引用块内有 LINE-BREAK"
         (and (= 1 (length quotes))
              (some (lambda (child)
                      (eq :line-break (eikonal.document:node-kind child)))
                    (block-children (first quotes)))))
  (check "多行引用 raw 是两行原文"
         (and (= 1 (length quotes))
              (equal (format nil "> a~%> b")
                     (getf (eikonal.document:node-attributes (first quotes))
                           :raw)))))

(let* ((text (format nil "> a~c~%> b~c~%" #\Return #\Return))
       (document (parse-tree text))
       (quote (first-block document :quote))
       (raw (and quote (getf (eikonal.document:node-attributes quote) :raw))))
  (check "CRLF 多行引用 raw 保留 \r"
         (equal (format nil "> a~c~%> b" #\Return #\Return) raw)
         (format nil "~s" raw))
  (let ((output (eikonal.document:document-serialize
                 document :markdown-tree)))
    (check "CRLF 多行引用 canonical 写回（LF 规范、shape 相等）"
           (and (not (find #\Return output))
                (equal (eikonal.markdown:markdown-canonical-shape text)
                       (eikonal.markdown:markdown-canonical-shape output))))))

(let* ((text (format nil "a~%"))
       (document (parse-tree text))
       (nodes (tree-nodes document)))
  (check "a\n 不再多造一个空白节点（2 节点：文字 + 行尾）"
         (= 2 (length nodes))
         (format nil "~s" (mapcar #'eikonal.document:node-kind nodes)))
  (check "a\n 最后一个是行尾 LINE-BREAK"
         (eq :line-break
             (eikonal.document:node-kind (car (last nodes))))))

(let* ((text (format nil "# H~%~%body~%"))
       (document (parse-tree text))
       (nodes (tree-nodes document)))
  (check "标题与正文之间的空行保留成 LINE-BREAK"
         (and (>= (length nodes) 3)
              (eq :line-break (eikonal.document:node-kind (second nodes))))
         (format nil "~s" (mapcar #'eikonal.document:node-kind nodes))))

(dolist (case '(("引用" :quote) ("无序列表" :list-item) ("有序列表" :list-item)
                ("任务" :list-item) ("分隔线" :rule) ("HTML" :raw)))
  (let* ((name (first case))
         (kind (second case))
         (document (parse-tree (cdr (assoc name *fixtures* :test #'string=)))))
    (check (format nil "~a 成 ~a 块" name kind)
           (not (null (first-block document kind)))
           (format nil "~s" (mapcar #'eikonal.document:node-block-kind (tree-nodes document))))))

(let ((document (parse-tree (cdr (assoc "任务" *fixtures* :test #'string=)))))
  (let ((item (first-block document :list-item)))
    (check "任务项带 :checked t"
           (eq t (getf (eikonal.document:node-attributes item) :checked)))))
(let ((document (parse-tree (cdr (assoc "有序列表" *fixtures* :test #'string=)))))
  (let ((item (first-block document :list-item)))
    (check "有序列表项带 :ordered t"
           (eq t (getf (eikonal.document:node-attributes item) :ordered)))))
(let ((document (parse-tree (cdr (assoc "HTML" *fixtures* :test #'string=)))))
  (let ((raw (first-block document :raw)))
    (check "HTML 落成 :raw 块，带 :syntax"
           (eq :html (getf (eikonal.document:node-attributes raw) :syntax)))))

;; 普通段落不升级成 block（D1）。
(let* ((text "**b** _i_ `c`~%")
       (document (parse-tree text))
       (nodes (tree-nodes document)))
  (check "行内标记段仍是摊平节点（没有 block）"
         (notany (lambda (node) (eq (eikonal.document:node-kind node) :block)) nodes))
  (check "行内标记段有加粗 text-run"
         (some (lambda (node)
                 (and (eq (eikonal.document:node-kind node) :text)
                      (getf (eikonal.document:node-attributes node) :bold)))
               nodes)))

;;; ---------------------------------------------------------------------------
;;; 2. raw 与区间
;;; ---------------------------------------------------------------------------

(dolist (fixture *fixtures*)
  (let* ((name (car fixture))
         (text (cdr fixture))
         (document (parse-tree text)))
    (dolist (node (tree-nodes document))
      (when (eq (eikonal.document:node-kind node) :block)
        (let* ((attributes (eikonal.document:node-attributes node))
               (raw (getf attributes :raw))
               (start (getf attributes :source-start))
               (end (getf attributes :source-end)))
          (check (format nil "~a：~a 块 raw 切片与区间一致"
                         name (eikonal.document:node-block-kind node))
                 (and raw start end
                      (string= raw (subseq text start end)))
                 (format nil "~s..~s" start end))))))
  (let ((output (eikonal.document:document-serialize
                 (parse-tree (cdr fixture)) :markdown-tree)))
    (check (format nil "~a：canonical 写回 shape 相等" (car fixture))
           (if (string= (car fixture) "HTML")
               (and (search "<div>" output) (search "</div>" output))
               (equal (eikonal.markdown:markdown-canonical-shape (cdr fixture))
                      (eikonal.markdown:markdown-canonical-shape output))))))

;;; ---------------------------------------------------------------------------
;;; 3. 路径位置走进块
;;; ---------------------------------------------------------------------------

(let* ((text (cdr (assoc "表格" *fixtures* :test #'string=)))
       (document (parse-tree text))
       ;; table(0) → 第 1 行（第一行数据）→ cell 0 → text-run 0
       (leaf (eikonal.document:document-node-at-path document (vector 0 1 0 0))))
  (check "NODE-AT-PATH 走进表格单元格的 text-run"
         (and leaf
              (eq :text (eikonal.document:node-kind leaf))
              (equal "1" (eikonal.document:node-text leaf)))
         (format nil "~s" (and leaf (eikonal.document:node-text leaf))))
  (check "POSITION-FROM-PATH 给块内位置"
         (eikonal.document:document-position-from-path document (vector 0 1 0 0) 1)))

(let* ((text (format nil "```lisp~%(a)~%```"))
       (block (first (eikonal.markdown::markdown-blocks text)))
       (nodes (eikonal.markdown:markdown-block-tree-nodes block)))
  (check "单块转换：代码块 → :CODE 块节点"
         (and (= 1 (length nodes))
              (block-node-p (first nodes) :code))
         (format nil "~s" (mapcar #'eikonal.document:node-kind nodes)))
  (check "单块转换：块里是带块身份的 text-run"
         (let ((child (first (eikonal.document:node-children (first nodes)))))
           (and (eq :text (eikonal.document:node-kind child))
                (getf (eikonal.document:node-attributes child) :block-id)
                (getf (eikonal.document:node-attributes child) :block-kind)))))

(let* ((blocks (eikonal.markdown::markdown-blocks
                (format nil "```~%a~%b~%```")))
       (first-block (first blocks))
       (last-block (car (last blocks))))
  (check "解析器：围栏首/末行带 :BLOCK-FIRST / :BLOCK-LAST"
         (and (getf first-block :block-first)
              (getf last-block :block-last)
              (not (getf first-block :block-last)))
         (format nil "~s" (mapcar (lambda (b)
                                    (list (getf b :block-first)
                                          (getf b :block-last)))
                                  blocks))))

(let* ((blocks (eikonal.markdown::markdown-blocks
                (format nil "```~%a~%b~%```")))
       (starts (mapcar (lambda (b) (getf b :block-start)) blocks)))
  (check "解析器：同围栏每行共享 :BLOCK-START"
         (and (= 2 (length blocks))
              (first starts)
              (= 1 (length (remove-duplicates starts))))
         (format nil "~s" starts)))

;;; ---------------------------------------------------------------------------
;;; 报告
;;; ---------------------------------------------------------------------------

(format t "~&@@@ Markdown 树检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ MARKDOWN-TREE ~d 项，失败 ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
