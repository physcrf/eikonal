;;; 审计：`.md` 树文档在 document surface 上的命令层（UD1 Stage 4.4 收口）。
;;;
;;; 走真实命令：插入字符、换行、Backspace、撤销/重做，然后看序列化出来的源码。
;;; 这一层最容易漏：session-edit 支持嵌套路径，但命令层如果还按扁平 (index, offset)
;;; 算邻居，块内 Backspace 就会删错节点。
;;;
;;;   sbcl --non-interactive --load check-markdown-surface.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.markdown" :silent t))

(defun wait-for-surface (frame)
  (wait-until (lambda ()
                (let ((pane (eikonal.editor.base:document-surface-pane-of-frame frame)))
                  (and pane
                       (plusp (eikonal.editor.base:document-surface-content-height
                               pane))))))
  (eikonal.editor.base:document-surface-pane-of-frame frame))

(defun close-frame (frame)
  (ignore-errors (eikonal.clim:frame-exit frame))
  (let ((process (eikonal.clim.internals::frame-process frame)))
    (when process
      (loop repeat 200
            while (bordeaux-threads:thread-alive-p process)
            do (sleep 0.01))))
  (sleep 0.05))

(defun p (path &optional (offset 0))
  (eikonal.document:make-document-position-path path offset))

(defparameter *source*
  (format nil "# H~%~%para~%~%```lisp~%(a)~%(b)~%```~%"))

(defun make-tree-session ()
  (eikonal.base:make-document-session
   (eikonal.document:document-parse *source* :markdown)
   :mode (eikonal.api:find-mode "markdown-mode")
   :backend :tree))

(defun block-index (document kind)
  (position-if (lambda (node)
                 (and (eq (eikonal.document:node-kind node) :block)
                      (eq (eikonal.document:node-block-kind node) kind)))
               (eikonal.document:document-nodes document)))

(defun serialize (document)
  (eikonal.document:document-serialize document :markdown))

(let* ((session (make-tree-session))
       (document (eikonal.base:session-document session))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let ((pane (wait-for-surface frame)))
         (check "`.md` 树文档在 surface 上可编辑"
                (eikonal.editor.base:document-surface-editable-p pane))
         ;; 段落里打字：命令走 session-edit。
         (let ((run-index (position-if
                           (lambda (node)
                             (and (eq (eikonal.document:node-kind node) :text)
                                  (string= "para"
                                           (eikonal.document:node-text node))))
                           (eikonal.document:document-nodes document))))
           (eikonal.editor.base:document-surface-set-caret pane (p (vector run-index) 2))
           (let ((eikonal.clim:*application-frame* frame))
             (eikonal.editor.base::com-document-editor-insert #\X))
           (check "段落打字：保存只改这一行"
                  (string= (format nil "# H~%~%paXra~%~%```lisp~%(a)~%(b)~%```~%")
                           (serialize document))
                  (format nil "~s" (serialize document)))
           ;; Enter 拆行。
           (let ((eikonal.clim:*application-frame* frame))
             (eikonal.editor.base::com-document-editor-newline))
           (check "段落 Enter：拆成两行"
                  (string= (format nil "# H~%~%paX~%ra~%~%```lisp~%(a)~%(b)~%```~%")
                           (serialize document))
                  (format nil "~s" (serialize document))))
         ;; 代码块里：打字 + 块内 Backspace（命令层必须按路径算邻居）。
         (let* ((code-index (block-index document :code)))
           (eikonal.editor.base:document-surface-set-caret
            pane (p (vector code-index 0) 2))
           (let ((eikonal.clim:*application-frame* frame))
             (eikonal.editor.base::com-document-editor-insert #\Z))
           (check "代码块打字：只改该块"
                  (search "(aZ)" (serialize document))
                  (format nil "~s" (serialize document)))
           (let ((eikonal.clim:*application-frame* frame))
             (eikonal.editor.base::com-document-editor-backspace))
           (check "代码块 Backspace：删掉刚打的字"
                  (and (search "(a)" (serialize document))
                       (not (search "(aZ)" (serialize document))))
                  (format nil "~s" (serialize document))))
         ;; 撤销回到原文。
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::com-document-editor-undo)
           (eikonal.editor.base::com-document-editor-undo)
           (eikonal.editor.base::com-document-editor-undo)
           (eikonal.editor.base::com-document-editor-undo))
         (check "命令层撤销后逐字节回原文"
                (string= *source* (serialize document))
                (format nil "~s" (serialize document))))
    (close-frame frame)
    (sleep 0.3)))

;;; 任务复选框：树 session 里的 C-c C-t 等价命令（`.md` 现在不是 buffer）。
(let* ((source (format nil "- [ ] task~%~%end~%"))
       (session (eikonal.base:make-document-session
                 (eikonal.document:document-parse source :markdown)
                 :mode (eikonal.api:find-mode "markdown-mode")
                 :backend :tree))
       (document (eikonal.base:session-document session))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let ((pane (wait-for-surface frame))
             (index (position-if
                     (lambda (node)
                       (and (eq (eikonal.document:node-kind node) :block)
                            (eq (eikonal.document:node-block-kind node) :list-item)))
                     (eikonal.document:document-nodes document))))
         (eikonal.editor.base:document-surface-set-caret pane (p (vector index 0) 0))
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.markdown::com-markdown-tree-toggle-task))
         (check "树 session 里能勾选任务"
                (search "- [x] task" (serialize document))
                (format nil "~s" (serialize document)))
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::com-document-editor-undo))
         (check "勾选任务撤销后逐字节回原文"
                (string= source (serialize document))
                (format nil "~s" (serialize document))))
    (close-frame frame)
    (sleep 0.3)))

;;; 表格结构命令：树 session 里的插/删行、插/删列、循环对齐。
(let* ((source (format nil "| a | bb |~%|---|---|~%| c | d |~%~%end~%"))
       (session (eikonal.base:make-document-session
                 (eikonal.document:document-parse source :markdown)
                 :mode (eikonal.api:find-mode "markdown-mode")
                 :backend :tree))
       (document (eikonal.base:session-document session))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let ((pane (wait-for-surface frame)))
         (labels ((table-index ()
                  (position-if
                   (lambda (node)
                     (and (eq (eikonal.document:node-kind node) :block)
                          (eq (eikonal.document:node-block-kind node) :table)))
                   (eikonal.document:document-nodes document)))
                (rows (document)
                  (let ((table (nth (table-index) (eikonal.document:document-nodes
                                                  document))))
                    (remove-if-not
                     (lambda (child)
                       (and (eq (eikonal.document:node-kind child) :block)
                            (eq (eikonal.document:node-block-kind child) :table-row)))
                     (eikonal.document:node-children table))))
                (cells (row)
                  (remove-if-not
                   (lambda (child)
                     (and (eq (eikonal.document:node-kind child) :block)
                          (eq (eikonal.document:node-block-kind child) :table-cell)))
                   (eikonal.document:node-children row)))
                (set-cell (r c)
                  (eikonal.editor.base:document-surface-set-caret
                   pane (p (vector (table-index) r c 0) 0))))
           (set-cell 0 0)
           (let ((eikonal.clim:*application-frame* frame))
             (eikonal.markdown::com-markdown-tree-insert-row))
           (check "表格命令：插行后三行"
                  (eql 3 (length (rows document)))
                  (format nil "行数 ~d" (length (rows document))))
           (set-cell 1 0)
           (let ((eikonal.clim:*application-frame* frame))
             (eikonal.markdown::com-markdown-tree-delete-row))
           (check "表格命令：删行后两行"
                  (eql 2 (length (rows document)))
                  (format nil "行数 ~d" (length (rows document))))
           (set-cell 0 0)
           (let ((eikonal.clim:*application-frame* frame))
             (eikonal.markdown::com-markdown-tree-insert-column))
           (check "表格命令：插列后三列"
                  (eql 3 (length (cells (first (rows document)))))
                  (format nil "列数 ~d" (length (cells (first (rows document))))))
           (set-cell 0 0)
           (let ((eikonal.clim:*application-frame* frame))
             (eikonal.markdown::com-markdown-tree-delete-column))
           (check "表格命令：删列后两列"
                  (eql 2 (length (cells (first (rows document)))))
                  (format nil "列数 ~d" (length (cells (first (rows document))))))
           (set-cell 0 0)
           (let ((eikonal.clim:*application-frame* frame))
             (eikonal.markdown::com-markdown-tree-cycle-align))
           (check "表格命令：循环对齐写成居中标记"
                  (search "| :---: |" (serialize document))
                  (format nil "~s" (serialize document)))))
    (close-frame frame)
    (sleep 0.3)))

;;; Tab / Shift-Tab 换格：光标按路径在单元格间走，行尾换到下一行行首。
(let* ((source (format nil "| a | bb |~%|---|---|~%| c | d |~%"))
       (session (eikonal.base:make-document-session
                 (eikonal.document:document-parse source :markdown)
                 :mode (eikonal.api:find-mode "markdown-mode")
                 :backend :tree))
       (document (eikonal.base:session-document session))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let* ((pane (wait-for-surface frame))
              (table-index (position-if
                            (lambda (node)
                              (and (eq (eikonal.document:node-kind node) :block)
                                   (eq (eikonal.document:node-block-kind node)
                                       :table)))
                            (eikonal.document:document-nodes document)))
              (caret-path (lambda ()
                            (eikonal.document:document-position-path
                             (eikonal.editor.base:document-surface-caret pane)))))
         (eikonal.editor.base:document-surface-set-caret
          pane (p (vector table-index 0 0 0) 0))
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::com-document-editor-next-table-cell))
         (check "Tab：走到同一行下一格"
                (equalp (vector table-index 0 1 0) (funcall caret-path))
                (format nil "~s" (funcall caret-path)))
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::com-document-editor-next-table-cell))
         (check "Tab：行尾换到下一行行首"
                (equalp (vector table-index 1 0 0) (funcall caret-path))
                (format nil "~s" (funcall caret-path)))
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::com-document-editor-previous-table-cell))
         (check "Shift-Tab：回到上一行最后一格"
                (equalp (vector table-index 0 1 0) (funcall caret-path))
                (format nil "~s" (funcall caret-path))))
    (close-frame frame)
    (sleep 0.3)))

;;; 复制代码块：光标在代码块里时 C-c C-b 把整块放进 kill ring。
(let* ((source (format nil "```lisp~%(a)~%(b)~%```~%~%tail~%"))
       (session (eikonal.base:make-document-session
                 (eikonal.document:document-parse source :markdown)
                 :mode (eikonal.api:find-mode "markdown-mode")
                 :backend :tree))
       (document (eikonal.base:session-document session))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let* ((pane (wait-for-surface frame))
              (code-index (position-if
                           (lambda (node)
                             (and (eq (eikonal.document:node-kind node) :block)
                                  (eq (eikonal.document:node-block-kind node) :code)))
                           (eikonal.document:document-nodes document))))
         (eikonal.editor.base:document-surface-set-caret
          pane (p (vector code-index 0) 1))
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::com-document-editor-copy-code-block))
         (check "复制代码块：kill ring 里是整块文字（含换行）"
                (string= (format nil "(a)~%(b)") (eikonal.base:kill-ring-current-text))
                (format nil "~s" (eikonal.base:kill-ring-current-text)))
         (let ((before (eikonal.base:kill-ring-current-text)))
           (eikonal.editor.base:document-surface-set-caret
            pane (p (vector (1- (eikonal.document:document-node-count document))) 0))
           (let ((eikonal.clim:*application-frame* frame))
             (eikonal.editor.base::com-document-editor-copy-code-block))
           (check "复制代码块：不在代码块里不动 kill ring"
                  (string= before (eikonal.base:kill-ring-current-text)))))
    (close-frame frame)
    (sleep 0.3)))

;;; 插入新块：结构命令把骨架块源码插到光标行之后（撤销后字节回原文）。
(let* ((source (format nil "para~%~%end~%"))
       (session (eikonal.base:make-document-session
                 (eikonal.document:document-parse source :markdown)
                 :mode (eikonal.api:find-mode "markdown-mode")
                 :backend :tree))
       (document (eikonal.base:session-document session))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let ((pane (wait-for-surface frame)))
         (eikonal.editor.base:document-surface-set-caret pane (p (vector 0) 0))
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.markdown::com-markdown-tree-insert-code-block))
         (let ((out (serialize document)))
           (check "插入代码块：源码里出现围栏且在原段落之后"
                  (and (search "para" out)
                       (search "```" out)
                       (search "end" out)
                       (< (search "```" out) (search "end" out)))
                  (format nil "~s" out)))
         (let* ((inserted (position-if
                           (lambda (node)
                             (getf (eikonal.document:node-attributes node)
                                   :inserted-at))
                           (eikonal.document:document-nodes document))))
           (eikonal.editor.base:document-surface-set-caret
            pane (p (vector inserted 0) 0))
           (let ((eikonal.clim:*application-frame* frame))
             (eikonal.editor.base::com-document-editor-insert #\h)
             (eikonal.editor.base::com-document-editor-insert #\i))
           (check "新插入的代码块里打字也能保存"
                  (search (format nil "```~%hi") (serialize document))
                  (format nil "~s" (serialize document))))
         (let ((eikonal.clim:*application-frame* frame))
           (loop repeat 5
                 do (eikonal.editor.base::com-document-editor-undo)))
         (check "插入代码块：撤销后字节回原文"
                (string= source (serialize document))
                (format nil "~s" (serialize document))))
    (close-frame frame)
    (sleep 0.3)))

(let* ((source (format nil "tail~%"))
       (session (eikonal.base:make-document-session
                 (eikonal.document:document-parse source :markdown)
                 :mode (eikonal.api:find-mode "markdown-mode")
                 :backend :tree))
       (document (eikonal.base:session-document session))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let ((pane (wait-for-surface frame)))
         (eikonal.editor.base:document-surface-set-caret pane (p (vector 0) 0))
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.markdown::com-markdown-tree-insert-heading))
         (let ((out (serialize document)))
           (check "插入标题块：源码里出现 ## 标题"
                  (search "## 标题" out)
                  (format nil "~s" out))))
    (close-frame frame)
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------
;;; 2026-11-16 回归：顶层块边界插入纯文本（粘贴）必须进序列化
;;; ---------------------------------------------------------------------------
;;;
;;; 旧实现把 text-run 直接插在顶层块前面。它没有 SOURCE-START/END，序列化
;;; （原 source + 最小重写）看不见它 —— 屏幕上在、C-x C-s 后文件里没有，modified
;;; 还是 NIL。现在 tree 后端把块边界的纯文本插入交给 markdown 登记源码插入。

(defun %temp-markdown-file (text)
  (let ((path (merge-pathnames
               (format nil "eikonal-paste-~d.md" (random 1000000))
               #p"/tmp/")))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :if-does-not-exist :create)
      (write-string text out))
    path))

(defun %slurp-file (path)
  (with-open-file (in path)
    (let ((text (make-string (file-length in))))
      (read-sequence text in)
      text)))

(defun %count-substring (needle haystack)
  (loop with count = 0
        with start = 0
        for at = (search needle haystack :start2 start)
        while at
        do (incf count)
           (setf start (+ at (length needle)))
        finally (return count)))

(labels ((run-insert (source line column text)
           (let* ((path (%temp-markdown-file source))
                  (document (eikonal.base:tree-document-load path))
                  (session (eikonal.base:make-document-session
                            document
                            :mode (eikonal.api:find-mode "markdown-mode")
                            :backend :tree))
                  (position (eikonal.document:make-document-position line column)))
             (eikonal.base:session-edit
              session :insert-text
              :range (eikonal.document:make-document-range position position)
              :nodes text)
             (let ((serialized (eikonal.document:document-serialize
                                document :markdown))
                   (modified (eikonal.base:tree-document-modified-p document)))
               (eikonal.base:tree-document-save document)
               (values modified serialized (%slurp-file path))))))
  (multiple-value-bind (modified serialized on-disk)
      (run-insert (format nil "# H~%~%para one~%~%") 0 0 "PASTED")
    (check "块边界插入：modified 为 T" modified)
    (check "块边界插入：序列化里有 PASTED"
           (and (search "PASTED" serialized) t)
           (format nil "~s" serialized))
    (check "块边界插入：文件里有 PASTED"
           (and (search "PASTED" on-disk) t)
           (format nil "~s" on-disk))
    (check "块边界插入：不吞掉原文"
           (and (search "# H" on-disk) (search "para one" on-disk) t)
           (format nil "~s" on-disk)))
  (multiple-value-bind (modified serialized on-disk)
      (run-insert (format nil "# H~%~%para one~%~%") 2 8 "TAIL")
    (declare (ignore modified))
    (check "文档末尾插入：序列化 / 文件里都只有一份 TAIL"
           (and (= 1 (%count-substring "TAIL" serialized))
                (= 1 (%count-substring "TAIL" on-disk)))
           (format nil "ser=~s file=~s" serialized on-disk))))

(unless (report-audit :label "Markdown surface 命令检查") (uiop:quit 1))
(format t "@@@ MARKDOWN-SURFACE-OK~%")
(finish-output)
