;;; C-k：kill 一**折**（软换行之后的视觉行），不是一整条源码行。
;;;
;;; 从 document-editor.lisp 拆出（LF1 文件大小 ratchet）：C-k 现在要问排版层「这一折
;;; 到哪结束」，比原来的源码行版本多一段几何判断，把 document-editor 顶过了 allowlist。
;;; 命令依赖 DOCUMENT-EDITOR 里的 %DOCUMENT-EDITOR-KILL-RANGE，所以加载顺序放在它之后。
(cl:in-package #:eikonal.editor.surface)

(defun %tree-paragraph-node-p (node)
  "NODE 是正文段落里的节点：顶层连续的文字 / inline 对象。

排版层（`%PARAGRAPHS`）把中间没有 line-break、也没有块的顶层节点拼成**一个**段落，所以
.eikon 页面里一个段落常常是好几棵树节点（连续几个字符串、夹着 inline 数学）。
"
  (case (doc:node-kind node)
    (:text t)
    (:inline-object
     (not (eikonal.typesetting:typeset-display-object-p (doc:node-object node))))
    (t nil)))

(defun document-editor-tree-source-line-range (document caret)
  "tree 文档的源码行范围：以光标所在的**顶层单位**为一行。

树文档里行尾那个换行属于**下一个**顶层 line-break 节点。按整篇纯文本偏移算出来的行尾
会落进下一个顶层节点里（通常是块，路径变嵌套），整行删除就成了跨块编辑，被树编辑层
拒掉（「跨块编辑未支持」）。

  * 顶层 line-break（空行）：删这一个换行符。
  * 正文段落：整段删——光标左右所有连续的段落节点，连段后的顶层 line-break。只看
    「光标所在的那个节点」会只删掉一段话的第一个字符串（页面里相邻字符串同属一段）。
  * 块（标题 / 表格 / 图 / display 公式…）：块自身一行，连块后的顶层 line-break；
    块内有多行（代码块等）时行还在块里，把纯文本行夹在块的扁平区间内，最后一行到块尾
    时不跨出块（返回 NIL）。"
  (let* ((path (doc:document-position-path caret))
         (index (if (plusp (length path)) (aref path 0) 0))
         (count (doc:document-node-count document))
         (node (and (< index count) (doc:document-node-at document index))))
    (when node
      (cond
        ((eq (doc:node-kind node) :line-break)
         (doc:make-document-range
          (doc:make-document-position index 0)
          (doc:make-document-position (1+ index) 0)))
        ((%tree-paragraph-node-p node)
         (let ((start index) (end index))
           (loop while (and (plusp start)
                            (%tree-paragraph-node-p
                             (doc:document-node-at document (1- start))))
                 do (decf start))
           (loop while (and (< (1+ end) count)
                            (%tree-paragraph-node-p
                             (doc:document-node-at document (1+ end))))
                 do (incf end))
           (let* ((after (and (< (1+ end) count)
                              (doc:document-node-at document (1+ end))))
                  (stop (if (and after (eq (doc:node-kind after) :line-break))
                            (+ end 2)
                            (1+ end))))
             (doc:make-document-range
              (doc:make-document-position start 0)
              (doc:make-document-position (min stop count) 0)))))
        (t
         (let ((text (doc:node-plain-text node)))
           (if (not (find #\Newline text))
               (let* ((next (and (< (1+ index) count)
                                 (doc:document-node-at document (1+ index))))
                      (end (if (and next (eq (doc:node-kind next) :line-break))
                               (+ index 2)
                               (1+ index))))
                 (doc:make-document-range
                  (doc:make-document-position index 0)
                  (doc:make-document-position (min end count) 0)))
               (let* ((all (doc:document-plain-text document))
                      (node-start (loop for i below index
                                        sum (length (doc:node-plain-text
                                                     (doc:document-node-at document i)))))
                      (node-end (+ node-start (length text)))
                      (flat (min (eikonal.editor.surface:document-surface-flat-position
                                  document caret)
                                 (length all)))
                      (start (max node-start
                                  (eikonal.editor.surface:document-surface-line-start-offset
                                   all flat)))
                      (line-end (min node-end
                                     (eikonal.editor.surface:document-surface-line-end-offset
                                      all flat)))
                      (end (if (< line-end node-end) (1+ line-end) line-end)))
                 (when (and (< start end) (< end node-end))
                   (doc:make-document-range
                    (eikonal.editor.surface:document-surface-position-from-flat document start)
                    (eikonal.editor.surface:document-surface-position-from-flat document end)))))))))))

(defun document-editor-source-line-range (pane session)
  "光标所在的**源码行**范围（连同行尾换行）；最后一行没有换行就只到行尾。

`Shift-C-Backspace` / `Shift-M-Backspace` 用它删整行。这里不按视觉折行算：折行是排版层
的事，删掉一折只会在软断点处接上一截，不是「删掉这一行」。

tree 文档（.eikon / .md）按顶层节点算（见 DOCUMENT-EDITOR-TREE-SOURCE-LINE-RANGE）；
文本后端仍按整篇纯文本的偏移算。"
  (let* ((document (base:session-document session))
         (caret (eikonal.editor.surface:document-surface-caret pane)))
    (if (typep document 'base:tree-document)
        (document-editor-tree-source-line-range document caret)
        (let* ((text (doc:document-plain-text document))
               (flat (min (eikonal.editor.surface:document-surface-flat-position document caret)
                          (length text)))
               (start (eikonal.editor.surface:document-surface-line-start-offset text flat))
               (line-end (eikonal.editor.surface:document-surface-line-end-offset text flat))
               (end (if (< line-end (length text)) (1+ line-end) line-end)))
          (when (< start end)
            (doc:make-document-range
             (eikonal.editor.surface:document-surface-position-from-flat document start)
             (eikonal.editor.surface:document-surface-position-from-flat document end)))))))

(define-internal-command (com-document-editor-kill-whole-line
                          :name "Kill whole source line"
                          :command-table document-editor)
    ()
  "Shift-C-Backspace / Shift-M-Backspace：杀掉光标所在的整条源码行（含行尾换行）。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (document-surface-edit-at-caret-p pane))
      (let ((range (document-editor-source-line-range pane session)))
        (when range (%document-editor-kill-range pane session range))))))

(define-internal-command (com-document-editor-kill-line
                          :name "Kill document line"
                          :command-table document-editor)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (document-surface-edit-at-caret-p pane))
      ;; CM2.2：对象先吃 C-k。公式清当前格内容（保留槽），不与 C-c C-k 的删格重复。
      (when (document-surface-try-inline-object-kill pane)
        (return-from com-document-editor-kill-line nil))
      (let* ((document (base:session-document session))
             (caret (eikonal.editor.surface:document-surface-caret pane))
             (layout (with-noted-errors () (eikonal.editor.surface:document-surface-layout pane)))
             (path (doc:document-position-path caret))
             (nested-p (> (length path) 1))
             (node (and document
                        (with-noted-errors ()
                          (doc:document-node-at-path document path))))
             ;; 嵌套的 LINE-BREAK 不能走顶层源码行逻辑：那会拿块下标去拼
             ;; 顶层位置，range 覆盖整块。这里只对顶层 line-break 保留旧语义。
             (hard-line-p (and node
                               (eq (doc:node-kind node) :line-break))))
        (labels
            ((kill-source-line ()
               ;; 源码行语义（没有版面时的回落；也是「光标在行首 line-break 上」那条：
               ;; Emacs 的 C-k 连换行一起杀）。
               (let* ((index (doc:document-position-index caret))
                      (offset (doc:document-position-offset caret))
                      (count (doc:document-node-count document))
                      (node (and (< index count)
                                 (doc:document-node-at document index)))
                      (next (and (< (1+ index) count)
                                 (doc:document-node-at document (1+ index))))
                      ;; 光标落在行首的 line-break 上时，杀的是下一行文本。
                      (line-index (cond ((and node
                                              (eq (doc:node-kind node)
                                                  :text))
                                         index)
                                        ((and node
                                              (eq (doc:node-kind node)
                                                  :line-break)
                                              next
                                              (eq (doc:node-kind next)
                                                  :text))
                                         (1+ index))
                                        (t nil)))
                      (line-node (and line-index
                                      (doc:document-node-at
                                       document line-index))))
                 (cond
                   ;; 整行文本：从光标杀到文本节点之后的 gap（不是节点内 len，那个位置
                   ;; 在 fragment 协议里不是合法 boundary）。
                   ((and line-node
                         (eq (doc:node-kind line-node) :text)
                         (or (/= line-index index)
                             (< offset (length (doc:node-text line-node)))))
                    (%document-editor-kill-range
                     pane session
                     (doc:make-document-range
                      (if (= line-index index)
                          caret
                          ;; 光标在行首 line-break 上：连换行一起杀，Emacs 的 C-k 行为。
                          (doc:make-document-position index 0))
                      (doc:make-document-position (1+ line-index) 0))))
                   ;; 空行：杀掉那个 line-break。
                   ((and node
                         (eq (doc:node-kind node) :line-break))
                    (%document-editor-kill-range
                     pane session
                     (doc:make-document-range
                      (doc:make-document-position index 0)
                      (doc:make-document-position (1+ index) 0)))))))
             (kill-to (end)
               (when (and end (doc:position< caret end))
                 (%document-editor-kill-range
                  pane session
                  (doc:make-document-range caret end))))
             (at-line-end ()
               ;; 路径版下一折：块内只在同一块里走，块末给 NIL。
               (multiple-value-bind (next-path next-offset)
                   (and layout
                        (eikonal.typesetting:layout-line-next-row-start-path
                         layout caret
                         :prefer-next-line
                         (eq (document-surface-caret-affinity pane) :next)))
                 (let ((next (and next-path
                                  (doc:make-document-position-path
                                   next-path next-offset))))
                   (cond
                     ((and next (doc:position< caret next))
                      (kill-to next))
                     ;; 块末没有下一折：不跨出块，也不回落到源码行
                     ;; （源码行会折成块首，删掉整块）。
                     (nested-p nil)
                     (t (kill-source-line)))))))
          (cond
            ((and layout (not hard-line-p))
             (multiple-value-bind (end-path end-offset)
                 (eikonal.typesetting:layout-line-edge-path-at
                  layout caret :end
                  :prefer-next-line
                  (eq (document-surface-caret-affinity pane) :next))
               (if end-path
                   (let ((visual-end (doc:make-document-position-path
                                      end-path end-offset)))
                     (if (doc:position< caret visual-end)
                         ;; 光标在这一折中间：杀掉这一折剩下的部分。
                         (kill-to visual-end)
                         ;; 光标正好在这一折行尾：接下一折；块末不动。
                         (at-line-end)))
                   (if nested-p nil (kill-source-line)))))
            ;; 嵌套 line-break / 无版面的块内光标：宁可不动，也不能算出
            ;; 覆盖整块的 range。
            (nested-p nil)
            (t (kill-source-line))))))))
