;;; 结构化文本折叠命令、键位与折叠标记。
;;;
;;; 纯逻辑在 BASE/BLOCK-FOLD.LISP：折叠状态属于 view state，layout 只看隐藏节点
;;; 谓词。这里只做命令入口、C-c TAB 键位，以及折叠块右侧的 `…` 提示。
(cl:in-package #:eikonal.editor.surface)

(defun block-fold-session-and-pane ()
  (multiple-value-bind (frame pane session)
      (eikonal.editor.surface:%document-editor-session-and-pane)
    (declare (ignore frame))
    (unless session
      (error "当前没有编辑中的文档。"))
    (values pane session)))

(defun block-fold-message (session block folded)
  (declare (ignore session))
  (display-message "~a ~a。"
                        (case (doc:node-block-kind block)
                          (:heading "标题") (:list-item "列表项") (t "块"))
                        (if folded "已折叠" "已展开")))

(define-user-command (block-toggle-fold :name "Toggle block fold"
                       :command-table global-table
                       :safety :read :approval :never :agent-callable :yes)
    ((block 'block :prompt "单击一个标题或列表项"))
  "折叠/展开一个 heading 或 list-item。"
  (multiple-value-bind (pane session) (block-fold-session-and-pane)
    (unless (block-foldable-p block)
      (error "只有 heading / list-item 能折叠。"))
    (let ((folded (block-fold-toggle session block)))
      ;; 折叠后光标不能留在被隐藏的正文里：把它放到块开头。
      (when folded
        (let* ((document (base:session-document session))
               (index (eikonal.editor.surface:top-level-block-index document block)))
          (when index
            ;; 块路径本身现在可能是上一行行尾（块前面的缝隙），折叠后要的是块内
            ;; 第一行，不是那个行尾；走 GAP-NEXT 进入块内容。
            (eikonal.editor.surface:document-surface-set-caret
             pane (or (doc:document-gap-next
                       document (doc:make-document-position index 0))
                      (doc:make-document-position index 0))))))
      (eikonal.editor.surface:document-surface-invalidate-layout pane)
      (eikonal.editor.surface:document-surface-refresh pane)
      (block-fold-message session block folded)
      folded)))

(define-user-command (block-fold-all :name "Fold all blocks"
                       :command-table global-table
                       :safety :read :approval :never :agent-callable :yes)
    ()
  "折叠所有 heading / list-item。"
  (multiple-value-bind (pane session) (block-fold-session-and-pane)
    (block-fold-collapse-all-blocks session)
    (eikonal.editor.surface:document-surface-invalidate-layout pane)
    (eikonal.editor.surface:document-surface-refresh pane)
    (display-message "已折叠全部标题/列表项。")))

(define-user-command (block-unfold-all :name "Unfold all blocks"
                       :command-table global-table
                       :safety :read :approval :never :agent-callable :yes)
    ()
  "展开所有折叠。"
  (multiple-value-bind (pane session) (block-fold-session-and-pane)
    (block-fold-expand-all-blocks session)
    (eikonal.editor.surface:document-surface-invalidate-layout pane)
    (eikonal.editor.surface:document-surface-refresh pane)
    (display-message "已展开所有折叠。")))

(define-internal-command (com-block-toggle-fold-at-caret
                          :name "Toggle fold at point"
                          :command-table document-surface-table)
    ()
  "C-c TAB：切换光标所在标题/列表项的折叠。"
  (let ((block (eikonal.editor.surface:block-at-caret)))
    (cond
      ((null block) (display-message "光标不在块里。"))
      ((not (block-foldable-p block))
       (display-message "只有 heading / list-item 能折叠。"))
      (t (block-toggle-fold block)))))

;;; C-c TAB：Tab 本身留给表格换格，折叠不抢它。
(bind-key 'document-surface-table '((#\c :control) (#\Tab))
          'com-block-toggle-fold-at-caret)

;;; ---------------------------------------------------------------------------
;;; 折叠块的 `…` 标记
;;; ---------------------------------------------------------------------------

(defun block-fold-indicator-ink ()
  (or (with-noted-errors () (eikonal.theme:face-ink :shadow :foreground nil))
      (eikonal.clim:make-gray-color 0.5)))

(defun paint-block-fold-indicators (pane)
  "在已记录的折叠块右侧画 `…`；只读缓存，不重新排版。"
  (let ((session (eikonal.editor.surface:document-surface-session pane))
        (seen (make-hash-table :test #'eq)))
    (when session
      (dolist (segment (pane-presentation-segments pane))
        (destructuring-bind (kind handle x1 y1 x2 y2) segment
          (declare (ignore x1))
          (when (and (member kind '(:heading :list-item) :test #'eq)
                     (not (gethash handle seen)))
            (setf (gethash handle seen) t)
            (let ((block (eikonal.presentation:presentation-handle-resolve handle)))
              (when (and block (block-folded-p session block))
                (let ((height (- y2 y1))
                      (style (or (with-noted-errors ()
                                  (eikonal.clim:medium-text-style pane))
                                 (eikonal.clim:make-text-style
                                  :fix :roman 14))))
                  (eikonal.clim:draw-text*
                   pane "…"
                   (+ x2 4)
                   (+ y1 (round (* height 0.75)))
                   :ink (block-fold-indicator-ink)
                   :text-style style)))))))))
  pane)
