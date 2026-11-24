;;; 审计：Markdown 源保真树的最小重写（UD1 Stage 2.3）。
;;;
;;;   sbcl --non-interactive --load tests/check-markdown-rewrite.lisp
;;;
;;; 断言：
;;;   1. 没有块级改动时逐字节回原文；
;;;   2. 改一个块只动那个区间 —— 前后字节（含空行、尾换行、BOM）原样保留；
;;;   3. LF 文档里重写块：新 raw 原样写入；
;;;   4. CRLF 文档里重写块：新 raw 的 LF 换成本文档的 CRLF，不出现裸 LF；
;;;   5. 一次改多个块互不干扰；恒等重写等于没改；
;;;   6. 路径不指向结构块时报错，不静默写坏文档。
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
  (with-output-to-string (out)
    (dolist (line lines)
      (write-string line out)
      (write-char #\Newline out))))

(defun parse-tree (text)
  (eikonal.document:document-parse text :markdown-tree))

(defun serialize-tree (document)
  (eikonal.document:document-serialize document :markdown-tree))

(defun block-path-p (document path)
  (let ((node (eikonal.document:document-node-at-path document path)))
    (and node (eq :block (eikonal.document:node-kind node)))))

(defun node-raw (document path)
  (let ((node (eikonal.document:document-node-at-path document path)))
    (and node (getf (eikonal.document:node-attributes node) :raw))))

(defun find-block-path (document kind)
  "第一个 KIND 块的路径（顶层节点下标；测试 fixture 里结构块都在顶层）。"
  (loop for index below (eikonal.document:document-node-count document)
        for node = (eikonal.document:document-node-at document index)
        when (and (eq :block (eikonal.document:node-kind node))
                  (eq kind (eikonal.document:node-block-kind node)))
          return (vector index)))

;;; ---------------------------------------------------------------------------
;;; 1. 没改动：逐字节
;;; ---------------------------------------------------------------------------

(let* ((text (fixture "# T" "" "para" "" "```" "code" "```"))
       (document (parse-tree text)))
  (check "没有重写时逐字节回原文" (string= text (serialize-tree document))))

;;; ---------------------------------------------------------------------------
;;; 2. 只改一个块
;;; ---------------------------------------------------------------------------

(let* ((text (fixture "# Old" "" "| a | b |" "| --- | --- |" "| 1 | 2 |" "" "tail"))
       (document (parse-tree text))
       (heading (find-block-path document :heading))
       (output (progn (eikonal.markdown:markdown-tree-rewrite-block
                       document heading "# New")
                      (serialize-tree document)))
       (expected (fixture "# New" "" "| a | b |" "| --- | --- |" "| 1 | 2 |" "" "tail")))
  (check "改标题只动标题行" (string= expected output)
         (format nil "~s" output))
  (check "改标题之后仍以原尾换行结尾" (char= #\Newline (char output (1- (length output)))))
  (check "改标题不动表格" (search "| 1 | 2 |" output)))

(let* ((text (fixture "| a | b |" "| --- | --- |" "| 1 | 2 |" "" "after"))
       (document (parse-tree text))
       (table (find-block-path document :table))
       (old-raw (node-raw document table))
       (new-raw (concatenate 'string old-raw (string #\Newline) "| 3 | 4 |"))
       (output (progn (eikonal.markdown:markdown-tree-rewrite-block
                       document table new-raw)
                      (serialize-tree document))))
  (check "改表格只动表格区间"
         (string= (fixture "| a | b |" "| --- | --- |" "| 1 | 2 |" "| 3 | 4 |" "" "after")
                  output))
  (check "改表格后前后空行/尾行都在" (search "after" output)))

;; 恒等重写 == 原文。
(let* ((text (fixture "# T" "" "para"))
       (document (parse-tree text))
       (heading (find-block-path document :heading)))
  (eikonal.markdown:markdown-tree-rewrite-block
   document heading (node-raw document heading))
  (check "恒等重写等于原文" (string= text (serialize-tree document))))

;; 两个块一起改。
(let* ((text (fixture "# A" "" "```" "x" "```" "" "tail"))
       (document (parse-tree text))
       (heading (find-block-path document :heading))
       (code (find-block-path document :code)))
  (eikonal.markdown:markdown-tree-rewrite-block document heading "# B")
  (eikonal.markdown:markdown-tree-rewrite-block document code "y")
  (check "同时改标题和代码块"
         (string= (fixture "# B" "" "```" "y" "```" "" "tail")
                  (serialize-tree document))
         (format nil "~s" (serialize-tree document))))

;;; ---------------------------------------------------------------------------
;;; 3. CRLF / BOM
;;; ---------------------------------------------------------------------------

(defun crlf-fixture (&rest lines)
  (with-output-to-string (out)
    (dolist (line lines)
      (write-string line out)
      (write-char #\Return out)
      (write-char #\Newline out))))

(let* ((text (crlf-fixture "# T" "" "para"))
       (document (parse-tree text))
       (heading (find-block-path document :heading)))
  (eikonal.markdown:markdown-tree-rewrite-block document heading "# New")
  (let ((output (serialize-tree document)))
    (check "CRLF：重写后仍是 CRLF"
           (string= (crlf-fixture "# New" "" "para") output)
           (format nil "~s" output))
    (check "CRLF：没有裸 LF"
           (loop for i below (length output)
                 always (or (not (char= #\Newline (char output i)))
                            (and (plusp i) (char= #\Return (char output (1- i)))))))))

(let* ((text (crlf-fixture "# T" "" "para"))
       (document (parse-tree text))
       (heading (find-block-path document :heading)))
  ;; 新 raw 自己带多行（LF）：要换成本文档的 CRLF。
  (eikonal.markdown:markdown-tree-rewrite-block
   document heading (format nil "# a~%# b"))
  (check "CRLF：多行新 raw 的 LF 也换行"
         (string= (crlf-fixture "# a" "# b" "" "para")
                  (serialize-tree document))
         (format nil "~s" (serialize-tree document))))

(let* ((text (concatenate 'string (string (code-char #xFEFF))
                          (fixture "# T" "" "para")))
       (document (parse-tree text))
       (heading (find-block-path document :heading)))
  (eikonal.markdown:markdown-tree-rewrite-block document heading "# New")
  (let ((output (serialize-tree document)))
    (check "BOM：重写别的块时 BOM 保留"
           (and (char= (code-char #xFEFF) (char output 0))
                (search "# New" output)))))

;;; ---------------------------------------------------------------------------
;;; 4. 错误路径
;;; ---------------------------------------------------------------------------

(let ((document (parse-tree (fixture "# T" "" "para"))))
  (check "路径不指向块时报错"
         (handler-case
             (progn
               (eikonal.markdown:markdown-tree-rewrite-block document (vector 99) "x")
               nil)
           (error () t)))
  (check "路径指向行内节点时报错"
         (handler-case
             (progn
               (eikonal.markdown:markdown-tree-rewrite-block document (vector 0 0) "x")
               nil)
           (error () t))))

;;; ---------------------------------------------------------------------------
;;; 5. 节点编辑 → 最小重写（Stage 4.2：编辑一行只改那一块 span）
;;; ---------------------------------------------------------------------------

(let* ((text (format nil "# H~%~%```lisp~%(a)~%(b)~%```~%~%end~%"))
       (document (eikonal.document:document-parse text :markdown))
       (nodes (eikonal.document:document-nodes document))
       (index (position-if (lambda (node)
                             (and (eq (eikonal.document:node-kind node) :block)
                                  (eq (eikonal.document:node-block-kind node) :code)))
                           nodes))
       (code (and index (nth index nodes))))
  (check "文档里找得到代码块" (not (null code)))
  (when code
    ;; 整块替换（命令/session 编辑块时就是这个形状）：块的 raw 属性仍是旧的，
    ;; 子节点是编辑后的两行。序列化前 sync 会把它登记成最小重写。
    (let* ((attributes (eikonal.document:node-attributes code))
           (children (eikonal.document:node-children code))
           (new-block
             (eikonal.document:make-block
              :code
              (list (eikonal.document:make-text-run
                     "(A)" :attributes (eikonal.document:node-attributes (first children)))
                    (eikonal.document:make-line-break)
                    (eikonal.document:make-text-run
                     "(b)" :attributes (eikonal.document:node-attributes (third children))))
              :attributes attributes)))
      (eikonal.document:document-replace
       document
       (eikonal.document:make-document-range
        (eikonal.document:make-document-position-path (vector index) 0)
        (eikonal.document:make-document-position-path (vector (1+ index)) 0))
       (list new-block)))
    (let ((out (eikonal.markdown::markdown-tree-serialize document))
          (expected (format nil "# H~%~%```lisp~%(A)~%(b)~%```~%~%end~%")))
      (check "编辑代码行后序列化逐字节只改那一行"
             (string= expected out)
             (format nil "~s" out))
      (check "编辑后的块重新解析能看到新内容"
             (search "(A)"
                     (eikonal.document:document-plain-text
                      (eikonal.document:document-parse out :markdown)))))))

;;; ---------------------------------------------------------------------------
;;; 6. 表格块编辑 → 最小重写（Stage 4.3 数据层）
;;; ---------------------------------------------------------------------------

(defun table-fixture ()
  (format nil "| a | bb |~%|---|---|~%| c | d |~%~%after~%"))

(defun table-index (document)
  (position-if (lambda (node)
                 (and (eq (eikonal.document:node-kind node) :block)
                      (eq (eikonal.document:node-block-kind node) :table)))
               (eikonal.document:document-nodes document)))

;; 改一个单元格：只有表格块的 span 变。
(let* ((document (eikonal.document:document-parse (table-fixture) :markdown))
       (index (table-index document)))
  (check "文档里找得到表格块" (not (null index)))
  (when index
    (eikonal.markdown:markdown-tree-set-table-cell document index 0 1 "ZZ")
    (let ((out (eikonal.markdown::markdown-tree-serialize document)))
      (check "改单元格：序列化逐字节只改表格块"
             (string= (format nil "| a | ZZ |~%|---|---|~%| c | d |~%~%after~%") out)
             (format nil "~s" out))
      (check "改单元格：重解析看到新内容"
             (search "ZZ"
                     (eikonal.document:document-plain-text
                      (eikonal.document:document-parse out :markdown)))))))

;; 2026-11-16 回归：改一格不能把其他格的 `\|` 转义和行内格式（粗体/代码/链接）
;; 一起洗掉。旧实现用 NODE-PLAIN-TEXT 按 `| ` 拼整表：转义丢了会把一格拆成两格，
;; 粗体/代码/链接的标记也全没。
(let* ((source (format nil "| a | b | c | d |~%| --- | --- | --- | --- |~%| x \\| y | **bold** | `code` [l](http://x) | z |~%"))
       (document (eikonal.document:document-parse source :markdown))
       (index (table-index document)))
  (check "四列转义表找得到表格块" (not (null index)))
  (when index
    (eikonal.markdown:markdown-tree-set-table-cell document index 1 3 "NEW")
    (let* ((out (eikonal.markdown::markdown-tree-serialize document))
           (lines (uiop:split-string out :separator '(#\Newline))))
      (check "改一格：其他格的转义竖线仍是 \\|"
             (and (search "x \\| y" out) t)
             (format nil "~s" out))
      (check "改一格：其他格的粗体标记还在"
             (and (search "**bold**" out) t)
             (format nil "~s" out))
      (check "改一格：其他格的行内代码/链接标记还在"
             (and (search "`code`" out) (search "[l](http://x)" out) t)
             (format nil "~s" out))
      (check "改一格：重解析后列数仍是 4"
             (= 4 (length (eikonal.markdown::markdown-md-table-cells (third lines))))
             (format nil "~s" out)))))

;; 单元格里混进换行时不能把表格行拆开（换行在 Markdown 表格里是行结束符）。
(let* ((document (eikonal.document:document-parse (table-fixture) :markdown))
       (index (table-index document)))
  (when index
    (eikonal.markdown:markdown-tree-set-table-cell document index 0 1 (format nil "a~%b"))
    (let ((out (eikonal.markdown::markdown-tree-serialize document)))
      (check "单元格内的换行被压平、不拆行"
             (not (search (format nil "a~%b") out))
             (format nil "~s" out)))))

;; 插一行。
(let* ((document (eikonal.document:document-parse (table-fixture) :markdown))
       (index (table-index document)))
  (when index
    (eikonal.markdown:markdown-tree-insert-table-row document index 1 (list "x" "y"))
    (check "插行：序列化只改表格块"
           (string= (format nil "| a | bb |~%|---|---|~%| x | y |~%| c | d |~%~%after~%")
                    (eikonal.markdown::markdown-tree-serialize document))
           (format nil "~s" (eikonal.markdown::markdown-tree-serialize document)))))

;; 2026-11-23 回归：插一行**空**单元格时纯文本不变，序列化也必须写回。
;; 旧同步只比 `:PLAIN`，`:EDITED` 被忽略；内核的 table-insert-row 正好插空行。
(let* ((document (eikonal.document:document-parse (table-fixture) :markdown))
       (index (table-index document)))
  (when index
    (eikonal.markdown:markdown-tree-insert-table-row document index 1 (list "" ""))
    (let ((out (eikonal.markdown::markdown-tree-serialize document)))
      (check "插空行：纯文本没变也要写回"
             (string= (format nil "| a | bb |~%|---|---|~%|  |  |~%| c | d |~%~%after~%")
                      out)
             (format nil "~s" out)))))

;; 删一行。
(let* ((document (eikonal.document:document-parse (table-fixture) :markdown))
       (index (table-index document)))
  (when index
    (eikonal.markdown:markdown-tree-delete-table-row document index 1)
    (check "删行：序列化只改表格块"
           (string= (format nil "| a | bb |~%|---|---|~%~%after~%")
                    (eikonal.markdown::markdown-tree-serialize document))
           (format nil "~s" (eikonal.markdown::markdown-tree-serialize document)))))

;; 表头行不能删。
(let* ((document (eikonal.document:document-parse (table-fixture) :markdown))
       (index (table-index document)))
  (when index
    (check "删表头行被拒绝"
           (handler-case
               (progn (eikonal.markdown:markdown-tree-delete-table-row document index 0)
                      nil)
             (error () t)))))

;;; ---------------------------------------------------------------------------
;;; 7. 段落/标题/引用/列表的节点编辑 → 按行/块最小重写
;;; ---------------------------------------------------------------------------

(defun find-text-path (document text)
  "在整棵树里找第一个文字等于 TEXT 的节点，回答路径（含顶层下标）；没有给 NIL。"
  (labels ((walk (node path)
             (when (and (eq (eikonal.document:node-kind node) :text)
                        (string= text (eikonal.document:node-text node)))
               (return-from find-text-path path))
             (loop for child in (eikonal.document:node-children node)
                   for index from 0
                   do (walk child (concatenate 'vector path (vector index))))
             nil))
    (loop for node in (eikonal.document:document-nodes document)
          for index from 0
          do (let ((found (walk node (vector index))))
               (when found (return found))))))

(defun replace-text-run (document old-text new-text)
  "把第一个等于 OLD-TEXT 的文字 run 换成 NEW-TEXT（保留属性）；回答是否换了。"
  (let ((path (find-text-path document old-text)))
    (when path
      (let* ((node (eikonal.document:document-node-at-path document path))
             (range (eikonal.document:make-document-range
                     (eikonal.document:make-document-position-path path 0)
                     (eikonal.document:make-document-position-path path
                                                                    (length old-text))))
             (session (eikonal.editor.api:make-document-session
                       document :mode eikonal.markdown:markdown-mode
                       :backend :tree)))
        (eikonal.editor.api:session-edit
         session :replace-text :range range
         :nodes (list (eikonal.document:make-text-run
                       new-text
                       :attributes (eikonal.document:node-attributes node))))
        t))))

(let* ((text (format nil "para **bold** end~%"))
       (document (eikonal.document:document-parse text :markdown)))
  (check "能定位段落里的粗体 run"
         (replace-text-run document "bold" "BOLD"))
  (check "段落行的编辑只重写这一行"
         (string= (format nil "para **BOLD** end~%")
                  (eikonal.markdown::markdown-tree-serialize document))
         (format nil "~s" (eikonal.markdown::markdown-tree-serialize document))))

(let* ((document (eikonal.document:document-parse
                  (format nil "# H~%~%> q~%~%- a~%") :markdown)))
  (check "能定位标题文字" (replace-text-run document "H" "Head"))
  (check "标题编辑只重写标题块"
         (search "# Head" (eikonal.markdown::markdown-tree-serialize document))
         (format nil "~s" (eikonal.markdown::markdown-tree-serialize document)))
  (check "引用编辑只重写引用块"
         (and (replace-text-run document "q" "qq")
              (search "> qq" (eikonal.markdown::markdown-tree-serialize document))))
  (check "列表编辑只重写列表项"
         (and (replace-text-run document "a" "aa")
              (search "- aa" (eikonal.markdown::markdown-tree-serialize document)))))

;;; ---------------------------------------------------------------------------
;;; 7b. 表格列/对齐：插列、删列、设对齐（Stage 4.3 数据层）

(let* ((document (eikonal.document:document-parse (table-fixture) :markdown))
       (index (table-index document)))
  (when index
    (eikonal.markdown:markdown-tree-insert-table-column document index 1 '("h" "x"))
    (check "插列：序列化只改表格块"
           (string= (format nil "| a | h | bb |~%| --- | --- | --- |~%| c | x | d |~%~%after~%")
                    (eikonal.markdown::markdown-tree-serialize document))
           (format nil "~s" (eikonal.markdown::markdown-tree-serialize document)))))

(let* ((document (eikonal.document:document-parse (table-fixture) :markdown))
       (index (table-index document)))
  (when index
    (eikonal.markdown:markdown-tree-delete-table-column document index 1)
    (check "删列：序列化只改表格块"
           (string= (format nil "| a |~%| --- |~%| c |~%~%after~%")
                    (eikonal.markdown::markdown-tree-serialize document))
           (format nil "~s" (eikonal.markdown::markdown-tree-serialize document)))))

(let* ((document (eikonal.document:document-parse (table-fixture) :markdown))
       (index (table-index document)))
  (when index
    (eikonal.markdown:markdown-tree-set-table-align document index 0 :right)
    (check "设对齐：分隔行重写成右对齐"
           (string= (format nil "| a | bb |~%| ---: | --- |~%| c | d |~%~%after~%")
                    (eikonal.markdown::markdown-tree-serialize document))
           (format nil "~s" (eikonal.markdown::markdown-tree-serialize document)))))

;;; 7c. 缩进代码块：编辑后按四格缩进重建

(let* ((document (eikonal.document:document-parse
                  (format nil "    (a)~%    (b)~%") :markdown)))
  (check "缩进代码块：能定位文字"
         (replace-text-run document "(b)" "(c)"))
  (check "缩进代码块：编辑后每行仍有四格缩进"
         (string= (format nil "    (a)~%    (c)~%")
                  (eikonal.markdown::markdown-tree-serialize document))
         (format nil "~s" (eikonal.markdown::markdown-tree-serialize document))))

;;; 8. 行结构转换：段落 ↔ 标题/引用/列表（Stage 4.4 结构命令数据层）

(let* ((document (eikonal.document:document-parse (format nil "para~%") :markdown))
       (break-index (position-if
                     (lambda (node)
                       (getf (eikonal.document:node-attributes node) :source-start))
                     (eikonal.document:document-nodes document))))
  (eikonal.markdown:markdown-tree-convert-line-to-block
   document break-index :heading :level 2)
  (check "段落转二级标题：只改这一行"
         (string= (format nil "## para~%")
                  (eikonal.markdown::markdown-tree-serialize document))
         (format nil "~s" (eikonal.markdown::markdown-tree-serialize document))))

(let* ((document (eikonal.document:document-parse (format nil "## head~%") :markdown)))
  (eikonal.markdown:markdown-tree-convert-block-to-paragraph document 0)
  (check "标题转段落：去掉标记"
         (string= (format nil "head~%")
                  (eikonal.markdown::markdown-tree-serialize document))
         (format nil "~s" (eikonal.markdown::markdown-tree-serialize document))))

(let* ((document (eikonal.document:document-parse (format nil "- item~%") :markdown)))
  (eikonal.markdown:markdown-tree-convert-line-to-block document 0 :quote)
  (check "列表转引用：只改这一行"
         (string= (format nil "> item~%")
                  (eikonal.markdown::markdown-tree-serialize document))
         (format nil "~s" (eikonal.markdown::markdown-tree-serialize document))))

;;; 9. 插入新块：序列化按位置把新块源码插进原文
(let* ((document (eikonal.document:document-parse
                  (format nil "para~%~%end~%") :markdown))
       (index (position-if
               (lambda (node)
                 (and (eq (eikonal.document:node-kind node) :text)
                      (string= "end" (eikonal.document:node-text node))))
               (eikonal.document:document-nodes document))))
  (eikonal.markdown:markdown-tree-insert-block document index :heading :level 2)
  (check "插入标题块：源码里多一行标题、位置在 end 前"
         (string= (format nil "para~%~%## 标题~%end~%")
                  (eikonal.markdown::markdown-tree-serialize document))
         (format nil "~s" (eikonal.markdown::markdown-tree-serialize document))))

(let* ((document (eikonal.document:document-parse
                  (format nil "para~%") :markdown))
       (count (length (eikonal.document:document-nodes document))))
  (eikonal.markdown:markdown-tree-insert-block document count :code)
  (check "末尾插入代码块：源码接在原文后"
         (string= (format nil "para~%```~%~%```~%")
                  (eikonal.markdown::markdown-tree-serialize document))
         (format nil "~s" (eikonal.markdown::markdown-tree-serialize document))))

;;; ---------------------------------------------------------------------------
;;; 10. 属性类结构命令：标题级别 / 列表缩进 / 代码语言写回
;;; ---------------------------------------------------------------------------

(defun block-of-kind (document kind)
  (find-if (lambda (node)
             (and (eq (eikonal.document:node-kind node) :block)
                  (eq (eikonal.document:node-block-kind node) kind)))
           (eikonal.document:document-nodes document)))

(defun replace-top-block (document block new-block)
  (let ((index (position block (eikonal.document:document-nodes document)
                         :test #'eq)))
    (eikonal.document:with-document-transaction (document)
      (eikonal.editor.base::replace-top-level-block document index new-block))))

(let* ((document (eikonal.document:document-parse
                  (format nil "# A~%~%para~%") :markdown))
       (heading (block-of-kind document :heading)))
  (replace-top-block document heading
                     (eikonal.editor.base::heading-with-level heading 3))
  (let ((out (eikonal.markdown::markdown-tree-serialize document)))
    (check "改标题级别：只改这一行"
           (string= (format nil "### A~%~%para~%") out)
           (format nil "~s" out))))

(let* ((document (eikonal.document:document-parse
                  (format nil "- item~%") :markdown))
       (item (block-of-kind document :list-item)))
  (replace-top-block document item
                     (eikonal.editor.base::list-item-with-indent item 2))
  (let ((out (eikonal.markdown::markdown-tree-serialize document)))
    (check "列表缩进：写回两格空格"
           (string= (format nil "  - item~%") out)
           (format nil "~s" out))))

(let* ((document (eikonal.document:document-parse
                  (format nil "```lisp~%(a)~%```~%") :markdown))
       (code (block-of-kind document :code)))
  (replace-top-block document code
                     (eikonal.editor.base::code-block-with-language code "python"))
  (let ((out (eikonal.markdown::markdown-tree-serialize document)))
    (check "代码语言：围栏 info 串写回"
           (string= (format nil "```python~%(a)~%```~%") out)
           (format nil "~s" out))))

;;; ---------------------------------------------------------------------------
;;; 报告
;;; ---------------------------------------------------------------------------

(format t "~&@@@ Markdown 最小重写检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(format t "~&@@@ MARKDOWN-REWRITE ~d 项，失败 ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
