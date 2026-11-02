;;; 审计：markdown 结构编辑（roadmap Phase E）。
;;;
;;;   * bold/italic/code 包/拆选区；
;;;   * 标题 set / promote / demote；
;;;   * 列表、任务、引用、围栏；
;;;   * 链接；
;;;   * 所有编辑走 session-edit（可撤销），未碰到的区域逐字不变；
;;;   * 表格仍能被解析认出（不做复杂结构编辑）。
;;;
;;;   sbcl --non-interactive --load tests/check-markdown-structure.lisp
;;;
;;; 同 check-markdown：路径从 tests/ 算，markdown 用本仓 .asd 显式加载；
;;; audit-support 仍从 ../eikonal/dev/audits 读（只读，不复制核心工具）。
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

(defun make-buffer (&optional (text ""))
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

(defun text-of (buffer)
  (eikonal.base:buffer-text buffer))

(defun move-to (buffer line column)
  (eikonal.text.editing:move-cursor-to-line
   (eikonal.api:point buffer) line column)
  buffer)

(defun set-mark-at-point (buffer)
  (let ((site (eikonal.text.editing:site buffer)))
    (setf (eikonal.text.editing:mark site)
          (eikonal.text.editing:clone-cursor (eikonal.api:point buffer)))
    (setf (eikonal.text.editing:mark-active-p site) t))
  buffer)

(defun select (buffer point-line point-column mark-line mark-column)
  (move-to buffer mark-line mark-column)
  (set-mark-at-point buffer)
  (move-to buffer point-line point-column)
  buffer)

(defun clear-mark (buffer)
  (ignore-errors
    (eikonal.text.editing:deactivate-mark (eikonal.text.editing:site buffer)))
  buffer)

(defun block-kinds (buffer)
  (mapcar (lambda (block) (getf block :kind))
          (eikonal.markdown:markdown-document-blocks
           (eikonal.markdown::markdown-buffer-document buffer))))

;;; ---------------------------------------------------------------------------
;;; 1. 行内标记
;;; ---------------------------------------------------------------------------

(let ((buffer (make-markdown-buffer (format nil "plain intro here~%"))))
  (select buffer 0 11 0 6)
  (eikonal.markdown::markdown-wrap-inline buffer "**" "**")
  (check "粗体包住选区"
         (string= (text-of buffer) (format nil "plain **intro** here~%"))
         (format nil "~s" (text-of buffer)))
  (clear-mark buffer)
  (check "粗体编辑进 document 撤销历史"
         (eikonal.document:document-undoable-p buffer))
  (eikonal.document:document-undo buffer)
  (check "撤销粗体后原文恢复"
         (string= (text-of buffer) (format nil "plain intro here~%"))))

(let ((buffer (make-markdown-buffer (format nil "plain intro here~%"))))
  (select buffer 0 11 0 6)
  (eikonal.markdown::markdown-wrap-inline buffer "_" "_")
  (check "斜体包住选区"
         (string= (text-of buffer) (format nil "plain _intro_ here~%"))))

(let ((buffer (make-markdown-buffer (format nil "plain intro here~%"))))
  (select buffer 0 11 0 6)
  (eikonal.markdown::markdown-wrap-inline buffer "`" "`")
  (check "行内代码包住选区"
         (string= (text-of buffer) (format nil "plain `intro` here~%"))))

(let ((buffer (make-markdown-buffer (format nil "plain **intro** here~%"))))
  (select buffer 0 15 0 6)
  (eikonal.markdown::markdown-wrap-inline buffer "**" "**")
  (check "已有粗体再按一次拆掉"
         (string= (text-of buffer) (format nil "plain intro here~%"))))

;;; ---------------------------------------------------------------------------
;;; 2. 标题
;;; ---------------------------------------------------------------------------

(let ((buffer (make-markdown-buffer (format nil "# Title~%body~%"))))
  (move-to buffer 0 0)
  (eikonal.markdown::markdown-set-heading-level buffer 3)
  (check "标题级别设成 3"
         (string= (text-of buffer) (format nil "### Title~%body~%"))
         (format nil "~s" (text-of buffer)))
  (check "未碰到的正文逐字不变"
         (string= (subseq (text-of buffer) (length (format nil "### Title~%")))
                  (format nil "body~%")))
  (move-to buffer 0 0)
  (eikonal.markdown::markdown-promote-current-heading buffer)
  (check "标题升级到 2"
         (string= (text-of buffer) (format nil "## Title~%body~%")))
  (move-to buffer 0 0)
  (eikonal.markdown::markdown-demote-current-heading buffer)
  (check "标题降级到 3"
         (string= (text-of buffer) (format nil "### Title~%body~%"))))

(let ((buffer (make-markdown-buffer (format nil "plain~%"))))
  (move-to buffer 0 0)
  (eikonal.markdown::markdown-set-heading-level buffer 2)
  (check "普通行加标题前缀"
         (string= (text-of buffer) (format nil "## plain~%"))))

;;; ---------------------------------------------------------------------------
;;; 3. 列表 / 任务 / 引用 / 围栏
;;; ---------------------------------------------------------------------------

(let ((buffer (make-markdown-buffer (format nil "item~%"))))
  (move-to buffer 0 0)
  (eikonal.markdown::markdown-toggle-bullet-line buffer)
  (check "普通行变列表项"
         (string= (text-of buffer) (format nil "- item~%")))
  (move-to buffer 0 0)
  (eikonal.markdown::markdown-toggle-bullet-line buffer)
  (check "列表项再按一次变回普通行"
         (string= (text-of buffer) (format nil "item~%"))))

(let ((buffer (make-markdown-buffer (format nil "- item one~%- item two~%"))))
  (move-to buffer 1 0)
  (eikonal.markdown::markdown-toggle-bullet-line buffer)
  (check "只改当前列表行，别行逐字不变"
         (string= (text-of buffer)
                  (format nil "- item one~%item two~%"))
         (format nil "~s" (text-of buffer))))

(let ((buffer (make-markdown-buffer (format nil "- [ ] task~%"))))
  (move-to buffer 0 0)
  (eikonal.markdown::markdown-toggle-task buffer)
  (check "任务复选框切换（走 session-edit）"
         (string= (text-of buffer) (format nil "- [x] task~%"))
         (format nil "~s" (text-of buffer)))
  (eikonal.document:document-undo buffer)
  (check "任务切换可撤销"
         (string= (text-of buffer) (format nil "- [ ] task~%"))))

(let ((buffer (make-markdown-buffer (format nil "one~%two~%three~%"))))
  (select buffer 1 3 0 0)
  (eikonal.markdown::markdown-prefix-lines buffer "> ")
  (check "引用包住选中的两行"
         (string= (text-of buffer)
                  (format nil "> one~%> two~%three~%"))
         (format nil "~s" (text-of buffer)))
  (clear-mark buffer)
  (select buffer 1 5 0 0)
  (eikonal.markdown::markdown-prefix-lines buffer "> ")
  (check "引用再按一次拆掉前缀"
         (string= (text-of buffer)
                  (format nil "one~%two~%three~%"))))

(let ((buffer (make-markdown-buffer (format nil "one~%two~%three~%"))))
  (select buffer 1 3 0 0)
  (eikonal.markdown::markdown-wrap-fence buffer)
  (check "围栏包住选中的两行"
         (string= (text-of buffer)
                  (format nil "```~%one~%two~%```~%three~%"))
         (format nil "~s" (text-of buffer)))
  (clear-mark buffer)
  (select buffer 3 3 0 0)
  (eikonal.markdown::markdown-wrap-fence buffer)
  (check "围栏再按一次拆掉"
         (string= (text-of buffer)
                  (format nil "one~%two~%three~%"))))

;;; ---------------------------------------------------------------------------
;;; 4. 链接
;;; ---------------------------------------------------------------------------

(let ((buffer (make-markdown-buffer (format nil "see site now~%"))))
  (select buffer 0 8 0 4)
  (eikonal.markdown::markdown-wrap-link buffer "https://example.com")
  (check "选区包成链接"
         (string= (text-of buffer)
                  (format nil "see [site](https://example.com) now~%"))))

;;; ---------------------------------------------------------------------------
;;; 5. 表格仍能被解析认出（不做复杂结构编辑）
;;; ---------------------------------------------------------------------------

(let* ((source (format nil "| a | b |~%| --- | --- |~%| 1 | 2 |~%"))
       (buffer (make-markdown-buffer source))
       (document (eikonal.markdown::markdown-buffer-document buffer))
       (block (first (eikonal.markdown:markdown-document-blocks document))))
  (check "表格被解析成 :TABLE 块"
         (eq (getf block :kind) :table))
  (check "表格保留源文本"
         (string= (getf block :source) (string-right-trim '(#\Newline) source)))
  ;; 单元格编辑：只替换那一个单元格的内容。
  (move-to buffer 2 6)
  (multiple-value-bind (block line index start end)
      (eikonal.markdown::markdown-table-cell-at-point buffer)
    (declare (ignore block))
    (check "光标定位到第二行第二列单元格"
           (and block (= line 2) (= index 1) (= start 30) (= end 31))
           (format nil "line=~a index=~a start=~a end=~a"
                   line index start end)))
  (eikonal.markdown::markdown-set-table-cell buffer 2 1 "new")
  (check "表格单元格编辑只改单元格内容"
         (string= (text-of buffer)
                  (format nil "| a | b |~%| --- | --- |~%| 1 | new |~%"))
         (format nil "~s" (text-of buffer)))
  ;; 单元格间移动。
  (move-to buffer 2 6)
  (eikonal.markdown::markdown-table-move-cell buffer -1)
  (check "上一个单元格把光标移到第一列"
         (= (eikonal.cluffer:cursor-position
             (eikonal.api:point buffer))
            2))
  (eikonal.markdown::markdown-table-move-cell buffer 1)
  (check "下一个单元格把光标移回第二列"
         (= (eikonal.cluffer:cursor-position
             (eikonal.api:point buffer))
            6)))

;;; ---------------------------------------------------------------------------
;;; 6. 未碰到的区域逐字不变（整体对照）
;;; ---------------------------------------------------------------------------

(let* ((source (format nil "# Head~%para~%| x | y |~%| - | - |~%| 1 | 2 |~%tail~%"))
       (buffer (make-markdown-buffer source)))
  (move-to buffer 1 0)
  (eikonal.markdown::markdown-set-heading-level buffer 2)
  (check "改一行后其余行逐字不变"
         (string= (text-of buffer)
                  (format nil "# Head~%## para~%| x | y |~%| - | - |~%| 1 | 2 |~%tail~%"))
         (format nil "~s" (text-of buffer))))

;;; ---------------------------------------------------------------------------
;;; 7. 命令已登记到 Markdown 命令表（M-x 能看见）
;;; ---------------------------------------------------------------------------

(let ((names (eikonal.editor.base::command-line-names-of-table
              'eikonal.markdown:markdown-table)))
  (dolist (name '("Markdown Bold" "Markdown Italic" "Markdown Code"
                  "Markdown Promote Heading" "Markdown Demote Heading"
                  "Markdown Toggle Bullet" "Markdown Toggle Quote"
                  "Markdown Toggle Fence" "Markdown Insert Link"))
    (check (format nil "M-x 里有 ~a" name)
           (and (member name names :test #'string=) t))))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

(report-audit :label "markdown 结构检查")
(if (zerop *failures*)
    (progn (format t "~&@@@ MARKDOWN-STRUCTURE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ MARKDOWN-STRUCTURE-FAILED~%") (uiop:quit 1)))
