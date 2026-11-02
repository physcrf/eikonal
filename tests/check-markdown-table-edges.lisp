;;; Markdown 表格边界：转义竖线、空单元格、无首尾竖线、分隔行、单元格编辑。
;;;
;;; 目标 3：把表格边界扩到 40+ 项。只验纯数据/源码 span，不开窗。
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

(defun cells (line)
  (eikonal.markdown::markdown-md-table-cells line))

(defun ranges (line)
  (eikonal.markdown::markdown-table-cell-ranges line))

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

;;; ---------------------------------------------------------------------------
;;; 1. 单元格切分：转义、空单元、首尾竖线
;;; ---------------------------------------------------------------------------

(check "带首尾竖线" (equal (cells "| a | b |") '("a" "b")))
(check "不带首尾竖线" (equal (cells "a | b") '("a" "b")))
(check "只有行内竖线" (equal (cells "a|b|c") '("a" "b" "c")))
(check "空单元格保留" (equal (cells "| a |  | b |") '("a" "" "b")))
(check "相邻竖线是两个空单元格" (equal (cells "||a||") '("" "a" "")))
(check "只有一个单元格" (equal (cells "| lone |") '("lone")))
(check "没有竖线不是表格行" (null (cells "plain")))
(check "转义竖线不切开" (equal (cells "| a\\|b | c |") '("a|b" "c")))
(check "转义反斜线后竖线仍分隔" (equal (cells "| a\\\\ | b |") '("a\\" "b")))
(check "单元格两端空白去掉" (equal (cells (format nil "|   a   |~cb~c|" #\Tab #\Tab)) '("a" "b")))
(check "尾竖线不产生空尾格" (equal (cells "| a | b |") '("a" "b")))
(check "无首竖线时首格是第一个" (equal (cells "a | b |") '("a" "b")))

;;; ---------------------------------------------------------------------------
;;; 2. 分隔行对齐
;;; ---------------------------------------------------------------------------

(flet ((align (text) (eikonal.markdown::markdown-md-table-align text)))
  (check "--- 是左对齐" (eq (align "---") :left))
  (check ":--- 是左对齐" (eq (align ":---") :left))
  (check "---: 是右对齐" (eq (align "---:") :right))
  (check ":---: 是居中" (eq (align ":---:") :center))
  (check "两横不够" (null (align "--")))
  (check "非横线不合法" (null (align ":a:")))
  (check "空格包围仍合法" (eq (align " :---: ") :center))
  (check "空单元不合法" (null (align ""))))

;;; ---------------------------------------------------------------------------
;;; 3. 表头 + 分隔行识别
;;; ---------------------------------------------------------------------------

(defun table-start (head sep)
  (multiple-value-list (eikonal.markdown::markdown-md-table-start-p head sep)))

(check "表头与分隔行列数一致"
       (let ((result (table-start "| a | b |" "| --- | ---: |")))
         (and (equal (first result) '("a" "b"))
              (equal (second result) '(:left :right)))))
(check "列数不一致不算表格"
       (null (first (table-start "| a | b |" "| --- |"))))
(check "没有分隔行不算表格"
       (null (first (table-start "| a | b |" nil))))
(check "分隔行不合法不算表格"
       (null (first (table-start "| a | b |" "| --- | nope |"))))
(check "无首尾竖线也能识别"
       (let ((result (table-start "a | b" "--- | ---")))
         (and (equal (first result) '("a" "b"))
              (equal (second result) '(:left :left)))))

;;; ---------------------------------------------------------------------------
;;; 4. 序列化：竖线转义与对齐
;;; ---------------------------------------------------------------------------

(check "行序列化格式"
       (string= "| a | b |"
                (eikonal.markdown::markdown-md-table-row '("a" "b"))))
(check "行序列化转义竖线"
       (string= "| a\\|b | c |"
                (eikonal.markdown::markdown-md-table-row '("a|b" "c"))))
(check "已转义的竖线不重复转义"
       (string= "| a\\|b |"
                (eikonal.markdown::markdown-md-table-row '("a\\|b"))))
(check "左对齐分隔行"
       (string= "| :--- | ---: | :---: |"
                (eikonal.markdown::markdown-md-table-separator
                 '(:left :right :center))))
(let* ((block (list :kind :table
                    :header '("a|b" "c")
                    :aligns '(:left :right)
                    :rows '(("1|2" "3"))))
       (text (eikonal.markdown::markdown-md-serialize-table block))
       (blocks (eikonal.markdown:markdown-blocks
                (format nil "~a~%" text))))
  (check "含竖线的表格能序列化"
         (search "a\\|b" text))
  (check "序列化后的表格仍解析成 :TABLE"
         (eq (getf (first blocks) :kind) :table))
  (check "序列化往返保留单元格内容"
         (equal (getf (first blocks) :rows) '(("1|2" "3")))))

;;; ---------------------------------------------------------------------------
;;; 5. 源码单元格区间：无首尾竖线也要全
;;; ---------------------------------------------------------------------------

(check "带首尾竖线的区间是两格"
       (= 2 (length (ranges "| a | b |"))))
(check "无首尾竖线的区间也是两格"
       (= 2 (length (ranges "a | b"))))
(check "尾竖线不产生第三个空区间"
       (= 2 (length (ranges "| a | b |"))))
(check "空单元格区间 start=end"
       (let ((second (second (ranges "| a |  | b |"))))
         (= (first second) (second second))))
(check "转义竖线不切区间"
       (= 2 (length (ranges "| a\\|b | c |"))))
(check "制表符当空白去掉"
       (let* ((line (format nil "|~ca~c| b |" #\Tab #\Tab))
              (range (first (ranges line))))
         (string= "a" (subseq line (first range) (second range)))))

;;; ---------------------------------------------------------------------------
;;; 6. 结构编辑：无首尾竖线、首/尾/空格
;;; ---------------------------------------------------------------------------

(let* ((source (format nil "a | b~%--- | ---~%1 | 2~%"))
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 0)
  (multiple-value-bind (block line index start end)
      (eikonal.markdown::markdown-table-cell-at-point buffer)
    (declare (ignore block))
    (check "无首尾竖线时第一格可定位"
           (and (= line 2) (= index 0) (= start 16) (= end 17))
           (format nil "line=~a index=~a start=~a end=~a"
                   line index start end)))
  (eikonal.markdown::markdown-set-table-cell buffer 2 0 "9")
  (check "无首尾竖线时改第一格只动内容"
         (string= (text-of buffer) (format nil "a | b~%--- | ---~%9 | 2~%")))
  (eikonal.markdown::markdown-set-table-cell buffer 2 1 "")
  (check "清空最后一格"
         (string= (text-of buffer) (format nil "a | b~%--- | ---~%9 | ~%"))))

(let* ((source (format nil "| a | b |~%| --- | --- |~%| 1 | 2 |~%"))
       (buffer (make-markdown-buffer source)))
  (move-to buffer 2 6)
  (eikonal.markdown::markdown-table-move-cell buffer 1)
  (check "最后一个单元格 next 回绕到第一个"
         (= 2 (eikonal.cluffer:cursor-position (eikonal.api:point buffer))))
  (eikonal.markdown::markdown-table-move-cell buffer -1)
  (check "第一个单元格 previous 回绕到最后一个"
         (= 6 (eikonal.cluffer:cursor-position (eikonal.api:point buffer))))
  (check "非法单元格索引报错"
         (handler-case
             (progn (eikonal.markdown::markdown-set-table-cell buffer 2 9 "x") nil)
           (error () t))))

;;; ---------------------------------------------------------------------------
;;; 7. 解析：列数不齐的行截断表格
;;; ---------------------------------------------------------------------------

(defun table-blocks (text)
  (eikonal.markdown:markdown-blocks text))

(let ((blocks (table-blocks
               (format nil "| a | b |~%| --- | --- |~%| 1 | 2 |~%~%tail~%"))))
  (check "标准两列表格"
         (and (eq (getf (first blocks) :kind) :table)
              (equal (getf (first blocks) :rows) '(("1" "2"))))))

(let ((blocks (table-blocks
               (format nil "| a | b |~%| --- | --- |~%| 1 |~%| 2 | 3 |~%"))))
  (check "列数不足的行截断表格"
         (equal (getf (first blocks) :rows) '()))
  (check "截断后的下一行成为正文"
         (not (eq (getf (second blocks) :kind) :table))))

(let ((blocks (table-blocks
               (format nil "| a | b |~%| --- | --- |~%| 1 | 2 | 3 |~%"))))
  (check "列数过多的行截断表格"
         (equal (getf (first blocks) :rows) '())))

(report-audit :label "检查")
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
