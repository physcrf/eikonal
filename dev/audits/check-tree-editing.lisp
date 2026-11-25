;;; 审计：树文档块内编辑（UD1 Stage 4.1/4.2/4.3 的 session 层）。
;;;
;;; 验的是 `SESSION-EDIT` 在**嵌套路径**的位置上工作：块里的 run 内插入/替换只重建
;;; 那条祖先链，序列化时只重写那一个块的 span；代码行与表格单元格都用真实 session。
;;;
;;;   sbcl --non-interactive --load check-tree-editing.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.markdown" :silent t))

(defun parse-tree (text)
  (eikonal.document:document-parse text :markdown))

(defun make-session (document)
  (eikonal.base:make-document-session
   document :mode (eikonal.api:find-mode "markdown-mode") :backend :tree))

(defun set-caret (session path offset)
  (setf (eikonal.base:view-state-caret
         (eikonal.base:session-view-state session))
        (eikonal.document:make-document-position-path path offset))
  session)

(defun serialize (document)
  (eikonal.document:document-serialize document :markdown))

(defun block-index (document kind)
  (position-if (lambda (node)
                 (and (eq (eikonal.document:node-kind node) :block)
                      (eq (eikonal.document:node-block-kind node) kind)))
               (eikonal.document:document-nodes document)))

;;; ---------------------------------------------------------------------------
;;; 1. 代码块：光标在行内，打字只改这一行
;;; ---------------------------------------------------------------------------

(let* ((text (format nil "# H~%~%```lisp~%(a)~%(b)~%```~%~%end~%"))
       (document (parse-tree text))
       (session (make-session document))
       (code-index (block-index document :code))
       (_ (set-caret session (vector code-index 0) 2))
       (_ (eikonal.base:session-edit session :insert-text :nodes "X"))
       (out (serialize document)))
  (check "代码块：路径光标能编辑"
         (string= (format nil "# H~%~%```lisp~%(aX)~%(b)~%```~%~%end~%") out)
         (format nil "~s" out) )
  (check "代码块：编辑后光标在插入内容之后"
         (let ((caret (eikonal.base:view-state-caret
                       (eikonal.base:session-view-state session))))
           (equalp (vector code-index 0)
                   (eikonal.document:document-position-path caret)))
         (format nil "~s" (eikonal.base:view-state-caret
                           (eikonal.base:session-view-state session))))
  (check "代码块：撤销回到原文"
         (progn (eikonal.base:session-undo session)
                (string= text (serialize document)))
         (format nil "~s" (serialize document))))

;;; ---------------------------------------------------------------------------
;;; 2. 表格单元格：光标在格里，打字只改这一块
;;; ---------------------------------------------------------------------------

(let* ((text (format nil "| a | bb |~%|---|---|~%| c | d |~%~%after~%"))
       (document (parse-tree text))
       (session (make-session document))
       (table-index (block-index document :table))
       (_ (set-caret session (vector table-index 0 1 0) 1))
       (_ (eikonal.base:session-edit session :insert-text :nodes "Z"))
       (out (serialize document)))
  (check "表格：路径光标能编辑单元格"
         (string= (format nil "| a | bZb |~%|---|---|~%| c | d |~%~%after~%") out)
         (format nil "~s" out))
  (check "表格：撤销回到原文"
         (progn (eikonal.base:session-undo session)
                (string= text (serialize document)))
         (format nil "~s" (serialize document))))

;;; 2a. 表格单元格清空：不留下零长度 text-run
(let* ((text (format nil "| a | bb |~%|---|---|~%| c | d |~%~%tail~%"))
       (document (parse-tree text))
       (session (make-session document))
       (table-index (block-index document :table))
       (range (eikonal.document:make-document-range
               (eikonal.document:make-document-position-path
                (vector table-index 0 1 0) 0)
               (eikonal.document:make-document-position-path
                (vector table-index 0 1 0) 2))))
  (eikonal.base:session-edit session :delete-text :range range)
  (let* ((table (eikonal.document:document-node-at document table-index))
         (row (first (eikonal.document:node-children table)))
         (cell (second (eikonal.document:node-children row))))
    (check "清空单元格后不留零长度 text-run"
           (null (eikonal.document:node-children cell))
           (mapcar (lambda (node)
                     (list (eikonal.document:node-kind node)
                           (ignore-errors (eikonal.document:node-text node))))
                   (eikonal.document:node-children cell)))
    (check "清空单元格的写回保留表格结构"
           (string= (format nil "| a |  |~%|---|---|~%| c | d |~%~%tail~%")
                    (serialize document))
           (format nil "~s" (serialize document))))
  (check "清空单元格可撤销"
         (progn (eikonal.base:session-undo session)
                (string= text (serialize document)))
         (format nil "~s" (serialize document))))

;;; ---------------------------------------------------------------------------
;;; 2b. 代码块里跨行：Backspace 并行、Enter 拆行
;;; ---------------------------------------------------------------------------

(let* ((text (format nil "```lisp~%(aa)~%(bb)~%```~%"))
       (document (parse-tree text))
       (session (make-session document))
       (code-index (block-index document :code))
       (range (eikonal.document:make-document-range
               (eikonal.document:make-document-position-path
                (vector code-index 0) 4)
               (eikonal.document:make-document-position-path
                (vector code-index 2) 0))))
  (eikonal.base:session-edit session :delete-text :range range)
  (check "代码块：跨行删除把两行并起来"
         (string= (format nil "```lisp~%(aa)(bb)~%```~%") (serialize document))
         (format nil "~s" (serialize document)))
  (check "代码块：跨行删除后撤销回两行"
         (progn (eikonal.base:session-undo session)
                (string= text (serialize document)))
         (format nil "~s" (serialize document))))

(let* ((text (format nil "```lisp~%(aa)~%(bb)~%```~%"))
       (document (parse-tree text))
       (session (make-session document))
       (code-index (block-index document :code))
       (_ (set-caret session (vector code-index 0) 2))
       (_ (eikonal.base:session-edit
           session :insert-text :nodes (list (eikonal.document:make-line-break))))
       (out (serialize document)))
  (check "代码块：Enter 把一行拆成两行"
         (string= (format nil "```lisp~%(a~%a)~%(bb)~%```~%") out)
         (format nil "~s" out))
  (check "代码块：拆行后光标在下一行行首"
         (let ((caret (eikonal.base:view-state-caret
                       (eikonal.base:session-view-state session))))
           (and (equalp (vector code-index 2)
                        (eikonal.document:document-position-path caret))
                (zerop (eikonal.document:document-position-offset caret))))
         (format nil "~s" (eikonal.base:view-state-caret
                           (eikonal.base:session-view-state session)))))

;;; ---------------------------------------------------------------------------
;;; 2c. 段落行：Enter 拆行、行末打字都按行最小重写
;;; ---------------------------------------------------------------------------

(let* ((text (format nil "hello world~%~%next~%"))
       (document (parse-tree text))
       (session (make-session document))
       (_ (set-caret session (vector 0) 5))
       (_ (eikonal.base:session-edit
           session :insert-text :nodes (list (eikonal.document:make-line-break))))
       (out (serialize document)))
  (check "段落：Enter 把一行拆成两行"
         (string= (format nil "hello~% world~%~%next~%") out)
         (format nil "~s" out))
  (check "段落：拆行后撤销回原文"
         (progn (eikonal.base:session-undo session)
                (string= text (serialize document)))
         (format nil "~s" (serialize document))))

(let* ((text (format nil "hello world~%~%next~%"))
       (document (parse-tree text))
       (session (make-session document))
       (_ (set-caret session (vector 0) 11))
       (_ (eikonal.base:session-edit session :insert-text :nodes "!"))
       (out (serialize document)))
  (check "段落：行末打字只重写这一行"
         (string= (format nil "hello world!~%~%next~%") out)
         (format nil "~s" out))
  (check "段落：行末打字后撤销回原文"
         (progn (eikonal.base:session-undo session)
                (string= text (serialize document)))
         (format nil "~s" (serialize document))))

;;; ---------------------------------------------------------------------------
;;; 2d. 文档末尾：追加新行（没有源码区间 → 序列化时接在原文末尾）
;;; ---------------------------------------------------------------------------

(let* ((text (format nil "a~%~%"))
       (document (parse-tree text))
       (session (make-session document))
       (end (eikonal.document:document-node-count document))
       (_ (set-caret session (vector end) 0))
       (_ (eikonal.base:session-edit session :insert-text :nodes "b"))
       (out (serialize document)))
  (check "末尾追加文字：接在原文后面"
         (string= (format nil "a~%~%~%~a~%" "b") out)
         (format nil "~s" out))
  (check "末尾追加文字：撤销回原文"
         (progn (eikonal.base:session-undo session)
                (string= (format nil "a~%") (serialize document)))
         (format nil "~s" (serialize document))))

(let* ((text (format nil "a~%~%"))
       (document (parse-tree text))
       (session (make-session document))
       (end (eikonal.document:document-node-count document))
       (_ (set-caret session (vector end) 0))
       (_ (eikonal.base:session-edit
           session :insert-text :nodes (list (eikonal.document:make-line-break))))
       (out (serialize document)))
  (check "末尾按 Enter：canonical 只留一个结尾换行"
         (string= (format nil "a~%") out)
         (format nil "~s" out)))

;;; ---------------------------------------------------------------------------
;;; 2e. 跨行删除：Backspace 把下一行并上来（软换行 / 段落间空行两种）
;;; ---------------------------------------------------------------------------

(let* ((text (format nil "hello~%world~%"))
       (document (parse-tree text))
       (session (make-session document))
       (range (eikonal.document:make-document-range
               (eikonal.document:make-document-position 0 5)
               (eikonal.document:make-document-position 2 0)))
       (_ (eikonal.base:session-edit session :delete-text :range range))
       (out (serialize document)))
  (check "软换行：Backspace 把两行并起来"
         (string= (format nil "helloworld~%") out)
         (format nil "~s" out))
  (check "软换行：撤销后逐字节回原文"
         (progn (eikonal.base:session-undo session)
                (string= text (serialize document)))
         (format nil "~s" (serialize document)))
  (check "软换行：重做回到并起来的状态"
         (progn (eikonal.base:session-redo session)
                (string= (format nil "helloworld~%") (serialize document)))
         (format nil "~s" (serialize document))))

(let* ((text (format nil "hello~%~%world~%"))
       (document (parse-tree text))
       (session (make-session document))
       (range (eikonal.document:make-document-range
               (eikonal.document:make-document-position 0 5)
               (eikonal.document:make-document-position 3 0)))
       (_ (eikonal.base:session-edit session :delete-text :range range))
       (out (serialize document)))
  (check "段落间空行：Backspace 把两段并起来"
         (string= (format nil "helloworld~%") out)
         (format nil "~s" out))
  (check "段落间空行：撤销后逐字节回原文"
         (progn (eikonal.base:session-undo session)
                (string= text (serialize document)))
         (format nil "~s" (serialize document))))

;;; 2f. 行尾/空行上的 Backspace：7:3 与 8:0 规范成同一点，旧命令删空区间，
;;; Backspace 因此完全没反应；范围必须直接覆盖 LINE-BREAK 节点。
(let* ((document (parse-tree (format nil "abc~%def")))
       (session (make-session document)))
  (multiple-value-bind (start end)
      (eikonal.editor.base::%document-editor-backspace-range document 1 0)
    (check "行尾 line-break 的 Backspace 范围覆盖换行节点"
           (and (= 1 (eikonal.document:document-position-index start))
                (= 0 (eikonal.document:document-position-offset start))
                (= 2 (eikonal.document:document-position-index end))
                (= 0 (eikonal.document:document-position-offset end)))
           (format nil "~s..~s" start end))
    (eikonal.base:session-edit session :delete-text
                               :range (eikonal.document:make-document-range start end))
    (check "行尾 Backspace 能删掉换行"
           (string= (format nil "abcdef~%") (serialize document))
           (format nil "~s" (serialize document)))))

(let* ((document (parse-tree "abc"))
       (session (make-session document)))
  (declare (ignore session))
  (multiple-value-bind (start end)
      (eikonal.editor.base::%document-editor-backspace-range document 0 3)
    (check "普通文本中间 Backspace 仍删前一个字符"
           (and (= 0 (eikonal.document:document-position-index start))
                (= 2 (eikonal.document:document-position-offset start))
                (= 0 (eikonal.document:document-position-index end))
                (= 3 (eikonal.document:document-position-offset end)))
           (format nil "~s..~s" start end))))

;;; 跨块：从一个段落删到代码块之后，中间块与它的换行都消失。
(let* ((text (format nil "aaa~%~%```~%(x)~%```~%~%bbb~%"))
       (document (parse-tree text))
       (session (make-session document))
       (end-index (position-if
                   (lambda (node)
                     (and (eq (eikonal.document:node-kind node) :text)
                          (string= "bbb" (eikonal.document:node-text node))))
                   (eikonal.document:document-nodes document)))
       (range (eikonal.document:make-document-range
               (eikonal.document:make-document-position 0 1)
               (eikonal.document:make-document-position end-index 2)))
       (_ (eikonal.base:session-edit session :delete-text :range range))
       (out (serialize document)))
  (check "跨块删除：中间的代码块整块消失"
         (string= (format nil "ab~%") out)
         (format nil "~s" out))
  (check "跨块删除：撤销后逐字节回原文"
         (progn (eikonal.base:session-undo session)
                (string= text (serialize document)))
         (format nil "~s" (serialize document))))

;;; 2f. 缩进代码块：session 编辑 + 保存（每行四格缩进）
(let* ((text (format nil "    (a)~%"))
       (document (parse-tree text))
       (session (make-session document))
       (_ (set-caret session (vector 0 0) 2))
       (_ (eikonal.base:session-edit session :insert-text :nodes "X"))
       (out (serialize document)))
  (check "缩进代码块：打字后仍保留缩进"
         (string= (format nil "    (aX)~%") out)
         (format nil "~s" out))
  (check "缩进代码块：撤销逐字节回原文"
         (progn (eikonal.base:session-undo session)
                (string= text (serialize document)))
         (format nil "~s" (serialize document))))

;;; 2g. 表格跨单元格删除：保留结构、清掉选中文字
(let* ((text (format nil "| a | bb |~%|---|---|~%| c | d |~%~%tail~%"))
       (document (parse-tree text))
       (session (make-session document))
       (table-index (block-index document :table))
       (range (eikonal.document:make-document-range
               (eikonal.document:make-document-position-path
                (vector table-index 0 0 0) 1)
               (eikonal.document:make-document-position-path
                (vector table-index 0 1 0) 1))))
  (eikonal.base:session-edit session :delete-text :range range)
  (let ((out (serialize document)))
    (check "表格跨格删除：结构保留、只清选中文字"
           (string= (format nil "| a | b |~%|---|---|~%| c | d |~%~%tail~%")
                    out)
           (format nil "~s" out)))
  (check "表格跨格删除：撤销逐字节回原文"
         (progn (eikonal.base:session-undo session)
                (string= text (serialize document)))
         (format nil "~s" (serialize document))))

;;; ---------------------------------------------------------------------------
;;; 3. 块内非法位置：报边界错误，document 不变
;;; ---------------------------------------------------------------------------

(let* ((document (parse-tree (format nil "```~%(a)~%```~%")))
       (session (make-session document))
       (code-index (block-index document :code))
       (before (serialize document)))
  (check "块内越界偏移被拒绝"
         (handler-case
             (progn
               (set-caret session (vector code-index 0) 99)
               (eikonal.base:session-edit session :insert-text :nodes "X")
               nil)
           (error () t)))
  (check "被拒绝后 document 没变"
         (string= before (serialize document))
         (format nil "~s" (serialize document))))

;;; 只读 session 的 tree 另存：session 标志只读、document 不读，也要拒绝。
(let* ((path (merge-pathnames "tree-editing-read-only-save.md"
                              (uiop:temporary-directory)))
       (document (parse-tree "# hi"))
       (session (make-session document)))
  (setf (eikonal.base:tree-document-path document) path)
  (setf (eikonal.base:session-read-only-p session) t)
  (check "只读 session 的 tree 另存被拒绝"
         (handler-case
             (progn
               (eikonal.editor.base::document-surface-write-file session path)
               nil)
           (error () t)))
  (check "拒绝后没有写出文件" (not (probe-file path)))
  (ignore-errors (delete-file path)))

(unless (report-audit :label "树文档编辑检查") (uiop:quit 1))
(format t "@@@ TREE-EDITING-OK~%")
(finish-output)
