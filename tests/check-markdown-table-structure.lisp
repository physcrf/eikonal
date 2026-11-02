;;; Markdown 表格结构编辑：插/删行、插/删列、对齐循环、单事务撤销。
;;;
;;; 只验纯数据/源码 span，不开窗。所有结构命令都必须：
;;;   * 一次命令只产生一个撤销步；
;;;   * 失败或越界时源码逐字不变，也不留下空撤销步；
;;;   * 列操作后每行列数仍然一致，表格还能解析成 :TABLE。
(cl:in-package #:cl-user)

(load (merge-pathnames "../../eikonal/dev/bootstrap.lisp" *load-truename*))
(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *repo-directory*
  (uiop:pathname-parent-directory-pathname *tests-directory*))
(defparameter *eikonal-directory*
  (merge-pathnames "eikonal/"
                   (uiop:pathname-parent-directory-pathname *repo-directory*)))
(load (merge-pathnames "dev/audits/audit-support.lisp" *eikonal-directory*))
(asdf:load-asd (merge-pathnames "eikonal.markdown.asd" *repo-directory*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.markdown"))

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defun make-buffer (text)
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (eikonal.text.editing:insert-items
     (eikonal.text.editing:point buffer) text)
    (eikonal.document:document-clear-undo-history buffer)
    buffer))

(defun make-markdown-buffer (text)
  (let ((buffer (make-buffer text)))
    (eikonal.editor.base:set-buffer-mode
     buffer (eikonal.base:find-mode "markdown-mode") nil)
    buffer))

(defun text-of (buffer) (eikonal.base:buffer-text buffer))

(defun move-to (buffer line column)
  (eikonal.text.editing:move-cursor-to-line
   (eikonal.api:point buffer) line column)
  buffer)

(defun table-block (buffer)
  (first (eikonal.markdown:markdown-document-blocks
          (eikonal.markdown::markdown-buffer-document buffer))))

(defun undo-once (buffer original label)
  "命令后应恰好有一个撤销步；撤一次回到 ORIGINAL，再撤没有东西。"
  (check (format nil "~a：产生撤销步" label)
         (eikonal.document:document-undoable-p buffer))
  (eikonal.document:document-undo buffer)
  (check (format nil "~a：撤销一次恢复原文" label)
         (string= (text-of buffer) original)
         (format nil "~s" (text-of buffer)))
  (check (format nil "~a：只有一个撤销步" label)
         (not (eikonal.document:document-undoable-p buffer))))

(defun expect-error (label function buffer original)
  "命令应报错；源码不变，且不产生空撤销步。"
  (check (format nil "~a：报错" label)
         (handler-case
             (progn (funcall function buffer) nil)
           (error () t)))
  (check (format nil "~a：源码不变" label)
         (string= (text-of buffer) original)
         (format nil "~s" (text-of buffer)))
  (check (format nil "~a：没有空撤销步" label)
         (not (eikonal.document:document-undoable-p buffer))))

(defun table-columns-consistent-p (buffer)
  "表头/分隔行/每条数据行的列数一致，且 :ALIGNS 长度也一致。"
  (let ((block (table-block buffer)))
    (and (eq (getf block :kind) :table)
         (let ((count (length (getf block :header))))
           (and (= count (length (getf block :aligns)))
                (every (lambda (row) (= (length row) count))
                       (getf block :rows)))))))

(defparameter *base*
  (format nil "| a | b |~%| --- | --- |~%| 1 | 2 |~%| 3 | 4 |~%tail~%"))

(defparameter *no-edge*
  (format nil "a | b~%--- | ---~%1 | 2~%"))

;;; ---------------------------------------------------------------------------
;;; 1. 行：上方/下方插入，首尾行，表头/分隔行边界
;;; ---------------------------------------------------------------------------

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 2)
  (eikonal.markdown::markdown-table-insert-row buffer :above)
  (check "第一行数据上方插入空行"
         (string= (text-of buffer)
                  (format nil "| a | b |~%| --- | --- |~%|  |  |~%| 1 | 2 |~%| 3 | 4 |~%tail~%"))
         (format nil "~s" (text-of buffer)))
  (check "上方插行后表格列数仍一致"
         (table-columns-consistent-p buffer))
  (check "上方插行后数据行数增加"
         (= 3 (length (getf (table-block buffer) :rows))))
  (undo-once buffer source "上方插行"))

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 3 2)
  (eikonal.markdown::markdown-table-insert-row buffer :below)
  (check "最后一行数据下方插入空行"
         (string= (text-of buffer)
                  (format nil "| a | b |~%| --- | --- |~%| 1 | 2 |~%| 3 | 4 |~%|  |  |~%tail~%"))
         (format nil "~s" (text-of buffer)))
  (undo-once buffer source "下方插行"))

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 3 2)
  (eikonal.markdown::markdown-table-insert-row buffer :above)
  (check "第二行数据上方插入落点正确"
         (string= (text-of buffer)
                  (format nil "| a | b |~%| --- | --- |~%| 1 | 2 |~%|  |  |~%| 3 | 4 |~%tail~%"))))

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 0 2)
  (eikonal.markdown::markdown-table-insert-row buffer :below)
  (check "表头下方插行落在分隔行之后"
         (string= (text-of buffer)
                  (format nil "| a | b |~%| --- | --- |~%|  |  |~%| 1 | 2 |~%| 3 | 4 |~%tail~%"))
         (format nil "~s" (text-of buffer))))

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 1 2)
  (eikonal.markdown::markdown-table-insert-row buffer :below)
  (check "分隔行下方插行成为第一条数据行"
         (string= (text-of buffer)
                  (format nil "| a | b |~%| --- | --- |~%|  |  |~%| 1 | 2 |~%| 3 | 4 |~%tail~%"))))

(let* ((source (format nil "| a | b |~%| --- | --- |~%| 1 | 2 |"))
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 2)
  (eikonal.markdown::markdown-table-insert-row buffer :below)
  (check "文件末尾无换行时也能在下方插行"
         (string= (text-of buffer)
                  (format nil "| a | b |~%| --- | --- |~%| 1 | 2 |~%|  |  |"))
         (format nil "~s" (text-of buffer)))
  (undo-once buffer source "文件末尾插行"))

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 0 2)
  (expect-error "表头上方插行"
                (lambda (buffer)
                  (eikonal.markdown::markdown-table-insert-row buffer :above))
                buffer source))

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 1 2)
  (expect-error "分隔行上方插行"
                (lambda (buffer)
                  (eikonal.markdown::markdown-table-insert-row buffer :above))
                buffer source))

;;; ---------------------------------------------------------------------------
;;; 2. 行：删除首/尾/唯一数据行，表头与分隔行拒绝删除
;;; ---------------------------------------------------------------------------

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 2)
  (eikonal.markdown::markdown-remove-table-row buffer)
  (check "删除第一条数据行只删那一行"
         (string= (text-of buffer)
                  (format nil "| a | b |~%| --- | --- |~%| 3 | 4 |~%tail~%"))
         (format nil "~s" (text-of buffer)))
  (undo-once buffer source "删除第一行"))

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 3 2)
  (eikonal.markdown::markdown-remove-table-row buffer)
  (check "删除最后一条数据行"
         (string= (text-of buffer)
                  (format nil "| a | b |~%| --- | --- |~%| 1 | 2 |~%tail~%"))
         (format nil "~s" (text-of buffer)))
  (undo-once buffer source "删除最后一行"))

(let* ((source (format nil "| a |~%| --- |~%| 1 |~%tail~%"))
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 2)
  (eikonal.markdown::markdown-remove-table-row buffer)
  (check "删除唯一数据行后留下表头与分隔行"
         (string= (text-of buffer)
                  (format nil "| a |~%| --- |~%tail~%"))
         (format nil "~s" (text-of buffer)))
  (check "删除唯一数据行后仍是合法表格"
         (eq (getf (table-block buffer) :kind) :table)))

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 0 2)
  (expect-error "删除表头"
                #'eikonal.markdown::markdown-remove-table-row
                buffer source))

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 1 2)
  (expect-error "删除分隔行"
                #'eikonal.markdown::markdown-remove-table-row
                buffer source))

;;; ---------------------------------------------------------------------------
;;; 3. 列：左/右插入，首尾列，无首尾竖线
;;; ---------------------------------------------------------------------------

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 2)
  (eikonal.markdown::markdown-table-insert-column buffer :left)
  (check "第一列左侧插入空列"
         (string= (text-of buffer)
                  (format nil "|  | a | b |~%| --- | --- | --- |~%|  | 1 | 2 |~%|  | 3 | 4 |~%tail~%"))
         (format nil "~s" (text-of buffer)))
  (check "左侧插列后列数一致"
         (table-columns-consistent-p buffer))
  (check "左侧插列后表头变成三列"
         (= 3 (length (getf (table-block buffer) :header))))
  (undo-once buffer source "左侧插列"))

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 3 6)
  (eikonal.markdown::markdown-table-insert-column buffer :right)
  (check "最后一列右侧插入空列"
         (string= (text-of buffer)
                  (format nil "| a | b |  |~%| --- | --- | --- |~%| 1 | 2 |  |~%| 3 | 4 |  |~%tail~%"))
         (format nil "~s" (text-of buffer)))
  (check "右侧插列后列数一致"
         (table-columns-consistent-p buffer))
  (undo-once buffer source "右侧插列"))

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 6)
  (eikonal.markdown::markdown-table-insert-column buffer :left)
  (check "第二列左侧插入空列"
         (string= (text-of buffer)
                  (format nil "| a |  | b |~%| --- | --- | --- |~%| 1 |  | 2 |~%| 3 |  | 4 |~%tail~%"))
         (format nil "~s" (text-of buffer))))

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 2)
  (eikonal.markdown::markdown-table-insert-column buffer :right)
  (check "第一列右侧插入空列"
         (string= (text-of buffer)
                  (format nil "| a |  | b |~%| --- | --- | --- |~%| 1 |  | 2 |~%| 3 |  | 4 |~%tail~%"))))

(let* ((source *no-edge*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 0)
  (eikonal.markdown::markdown-table-insert-column buffer :left)
  (check "无首竖线的表格在首列左侧插列"
         (string= (text-of buffer)
                  (format nil "|  | a | b~%| --- | --- | ---~%|  | 1 | 2~%"))
         (format nil "~s" (text-of buffer)))
  (check "无首竖线插列后仍解析成表格"
         (table-columns-consistent-p buffer)))

(let* ((source *no-edge*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 4)
  (eikonal.markdown::markdown-table-insert-column buffer :right)
  (check "无尾竖线的表格在末列右侧插列"
         (string= (text-of buffer)
                  (format nil "a | b |  |~%--- | --- | --- |~%1 | 2 |  |~%"))
         (format nil "~s" (text-of buffer)))
  (check "无尾竖线插列后仍解析成表格"
         (table-columns-consistent-p buffer)))

;;; ---------------------------------------------------------------------------
;;; 4. 列：删除首/中/尾列，最后一列拒绝删除
;;; ---------------------------------------------------------------------------

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 2)
  (eikonal.markdown::markdown-remove-table-column buffer)
  (check "删除第一列"
         (string= (text-of buffer)
                  (format nil "| b |~%| --- |~%| 2 |~%| 4 |~%tail~%"))
         (format nil "~s" (text-of buffer)))
  (check "删除第一列后列数一致"
         (table-columns-consistent-p buffer))
  (undo-once buffer source "删除第一列"))

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 3 6)
  (eikonal.markdown::markdown-remove-table-column buffer)
  (check "删除最后一列"
         (string= (text-of buffer)
                  (format nil "| a |~%| --- |~%| 1 |~%| 3 |~%tail~%"))
         (format nil "~s" (text-of buffer)))
  (check "删除最后一列后列数一致"
         (table-columns-consistent-p buffer))
  (undo-once buffer source "删除最后一列"))

(let* ((source (format nil "| a | b | c |~%| --- | --- | --- |~%| 1 | 2 | 3 |~%"))
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 6)
  (eikonal.markdown::markdown-remove-table-column buffer)
  (check "删除中间一列"
         (string= (text-of buffer)
                  (format nil "| a | c |~%| --- | --- |~%| 1 | 3 |~%"))
         (format nil "~s" (text-of buffer))))

(let* ((source *no-edge*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 0)
  (eikonal.markdown::markdown-remove-table-column buffer)
  (check "无首竖线时删除第一列"
         (string= (text-of buffer)
                  (format nil "| b~%| ---~%| 2~%"))
         (format nil "~s" (text-of buffer))))

(let* ((source *no-edge*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 4)
  (eikonal.markdown::markdown-remove-table-column buffer)
  (check "无尾竖线时删除最后一列"
         (string= (text-of buffer)
                  (format nil "a |~%--- |~%1 |~%"))
         (format nil "~s" (text-of buffer))))

(let* ((source (format nil "| a |~%| --- |~%| 1 |~%"))
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 2)
  (expect-error "删除唯一一列"
                #'eikonal.markdown::markdown-remove-table-column
                buffer source))

;;; ---------------------------------------------------------------------------
;;; 5. 空单元格与转义竖线：结构编辑不切错、不重复转义
;;; ---------------------------------------------------------------------------

(let* ((source (format nil "| a |  | b |~%| --- | --- | --- |~%| 1 |  | 3 |~%"))
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 7)
  (eikonal.markdown::markdown-table-insert-column buffer :left)
  (check "在空单元格左侧插列不破坏相邻空单元"
         (string= (text-of buffer)
                  (format nil "| a |  |  | b |~%| --- | --- | --- | --- |~%| 1 |  |  | 3 |~%"))
         (format nil "~s" (text-of buffer))))

(let* ((source (format nil "| a |  | b |~%| --- | --- | --- |~%| 1 |  | 3 |~%"))
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 7)
  (eikonal.markdown::markdown-remove-table-column buffer)
  (check "删除空单元格所在的列"
         (string= (text-of buffer)
                  (format nil "| a | b |~%| --- | --- |~%| 1 | 3 |~%"))
         (format nil "~s" (text-of buffer))))

(let* ((source (format nil "| a\\|b | c |~%| --- | --- |~%| 1 | 2 |~%"))
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 3)
  (eikonal.markdown::markdown-table-insert-column buffer :right)
  (check "转义竖线不当作列分隔符"
         (string= (text-of buffer)
                  (format nil "| a\\|b |  | c |~%| --- | --- | --- |~%| 1 |  | 2 |~%"))
         (format nil "~s" (text-of buffer)))
  (check "转义竖线单元格内容仍解析成 a|b"
         (equal (first (getf (table-block buffer) :header)) "a|b")))

(let* ((source (format nil "| a\\|b | c |~%| --- | --- |~%| 1 | 2 |~%"))
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 6)
  (eikonal.markdown::markdown-remove-table-column buffer)
  (check "删除含转义竖线单元格旁边的列"
         (string= (text-of buffer)
                  (format nil "| a\\|b |~%| --- |~%| 1 |~%"))
         (format nil "~s" (text-of buffer))))

;;; ---------------------------------------------------------------------------
;;; 6. 缩进的表格行：切格与修改偏移都要算上缩进
;;; ---------------------------------------------------------------------------

(defparameter *indented*
  (format nil "  | a | b |~%  | --- | --- |~%  | 1 | 2 |~%tail~%"))

(let* ((source *indented*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 4)
  (eikonal.markdown::markdown-table-insert-column buffer :left)
  (check "缩进表格首列左侧插列保留缩进"
         (string= (text-of buffer)
                  (format nil "  |  | a | b |~%  | --- | --- | --- |~%  |  | 1 | 2 |~%tail~%"))
         (format nil "~s" (text-of buffer)))
  (check "缩进表格插列后列数一致"
         (table-columns-consistent-p buffer)))

(let* ((source *indented*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 4)
  (eikonal.markdown::markdown-remove-table-column buffer)
  (check "缩进表格删除首列保留缩进"
         (string= (text-of buffer)
                  (format nil "  | b |~%  | --- |~%  | 2 |~%tail~%"))
         (format nil "~s" (text-of buffer))))

(let* ((source *indented*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 4)
  (eikonal.markdown::markdown-table-cycle-column-alignment buffer)
  (check "缩进表格对齐循环保留缩进"
         (string= (text-of buffer)
                  (format nil "  | a | b |~%  | :---: | --- |~%  | 1 | 2 |~%tail~%"))
         (format nil "~s" (text-of buffer))))

;;; ---------------------------------------------------------------------------
;;; 7. 对齐循环：left → center → right → left，只重写分隔行当前格
;;; ---------------------------------------------------------------------------

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 2)
  (eikonal.markdown::markdown-table-cycle-column-alignment buffer)
  (check "左对齐循环到居中"
         (string= (text-of buffer)
                  (format nil "| a | b |~%| :---: | --- |~%| 1 | 2 |~%| 3 | 4 |~%tail~%"))
         (format nil "~s" (text-of buffer)))
  (check "对齐循环只改分隔行对应格"
         (string= (subseq (text-of buffer) 0 (length "| a | b |"))
                  "| a | b |"))
  (undo-once buffer source "对齐循环"))

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 2)
  (eikonal.markdown::markdown-table-cycle-column-alignment buffer)
  (eikonal.markdown::markdown-table-cycle-column-alignment buffer)
  (check "居中循环到右对齐"
         (string= (text-of buffer)
                  (format nil "| a | b |~%| ---: | --- |~%| 1 | 2 |~%| 3 | 4 |~%tail~%"))))

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 2)
  (eikonal.markdown::markdown-table-cycle-column-alignment buffer)
  (eikonal.markdown::markdown-table-cycle-column-alignment buffer)
  (eikonal.markdown::markdown-table-cycle-column-alignment buffer)
  (check "右对齐循环回左对齐"
         (string= (text-of buffer) source)))

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 6)
  (eikonal.markdown::markdown-table-cycle-column-alignment buffer)
  (check "第二列对齐循环只动第二格"
         (string= (text-of buffer)
                  (format nil "| a | b |~%| --- | :---: |~%| 1 | 2 |~%| 3 | 4 |~%tail~%"))
         (format nil "~s" (text-of buffer))))

(let* ((source *no-edge*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 0)
  (eikonal.markdown::markdown-table-cycle-column-alignment buffer)
  (check "无首尾竖线的对齐循环保持无首尾竖线"
         (string= (text-of buffer)
                  (format nil "a | b~%:---: | ---~%1 | 2~%"))
         (format nil "~s" (text-of buffer))))

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 1 2)
  (eikonal.markdown::markdown-table-cycle-column-alignment buffer)
  (check "光标在分隔行上也能循环对齐"
         (string= (text-of buffer)
                  (format nil "| a | b |~%| :---: | --- |~%| 1 | 2 |~%| 3 | 4 |~%tail~%"))))

;;; ---------------------------------------------------------------------------
;;; 8. 失败/越界：源码不变，没有半截改动，也没有空撤销
;;; ---------------------------------------------------------------------------

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 4 0)
  (expect-error "光标在表格外插行"
                (lambda (buffer)
                  (eikonal.markdown::markdown-table-insert-row buffer :below))
                buffer source))

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 4 0)
  (expect-error "光标在表格外插列"
                (lambda (buffer)
                  (eikonal.markdown::markdown-table-insert-column buffer :left))
                buffer source))

(let* ((source (format nil "plain text~%"))
       (buffer (make-markdown-buffer source)))
  (move-to buffer 0 2)
  (expect-error "光标在普通正文上循环对齐"
                #'eikonal.markdown::markdown-table-cycle-column-alignment
                buffer source))

;;; ---------------------------------------------------------------------------
;;; 9. 命令已登记到 Markdown 命令表（M-x 能看见）
;;; ---------------------------------------------------------------------------

(let ((names (eikonal.editor.base::command-line-names-of-table
              'eikonal.markdown:markdown-table)))
  (dolist (name '("Markdown Table Insert Row Above"
                  "Markdown Table Insert Row Below"
                  "Markdown Table Delete Row"
                  "Markdown Table Insert Column Left"
                  "Markdown Table Insert Column Right"
                  "Markdown Table Delete Column"
                  "Markdown Table Cycle Alignment"))
    (check (format nil "M-x 里有 ~a" name)
           (and (member name names :test #'string=) t))))

;;; ---------------------------------------------------------------------------
;;; 10. 结构编辑后重新解析：表格仍完整，列数一致，行数正确
;;; ---------------------------------------------------------------------------

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 2)
  (eikonal.markdown::markdown-table-insert-column buffer :right)
  (let ((block (table-block buffer)))
    (check "插列后仍是 :TABLE 块" (eq (getf block :kind) :table))
    (check "插列后每行列数一致" (table-columns-consistent-p buffer))
    (check "插列后表头三列内容不变"
           (equal (getf block :header) '("a" "" "b"))))
  (eikonal.document:document-undo buffer)
  (check "撤销插列后重新解析回收到两列"
         (equal (getf (table-block buffer) :header) '("a" "b"))))

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 2)
  (eikonal.markdown::markdown-remove-table-column buffer)
  (let ((block (table-block buffer)))
    (check "删列后仍是 :TABLE 块" (eq (getf block :kind) :table))
    (check "删列后每行列数一致" (table-columns-consistent-p buffer))
    (check "删列后只剩原第二列"
           (equal (getf block :header) '("b")))))

(let* ((source *base*)
       (buffer (make-markdown-buffer source)))
  (move-to buffer 3 2)
  (eikonal.markdown::markdown-table-insert-row buffer :below)
  (check "插行后表格仍完整" (table-columns-consistent-p buffer))
  (check "插行后数据行数变成三" (= 3 (length (getf (table-block buffer) :rows))))
  (eikonal.document:document-undo buffer)
  (check "撤销插行后数据行数回到二"
         (= 2 (length (getf (table-block buffer) :rows)))))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

(report-audit :label "Markdown 表格结构检查")
(if (zerop *failures*)
    (progn (format t "~&@@@ MARKDOWN-TABLE-STRUCTURE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ MARKDOWN-TABLE-STRUCTURE-FAILED~%") (uiop:quit 1)))
