;;; 表格单元格导航：Tab / Shift-Tab 在表格里走格，行尾到下一行行首。
;;;
;;; 与具体文档格式无关：只认 document 的 :table-row / :table-cell 块节点，
;;; 所以 `.md` 树文档和其他用块表格的文档都能用。
(cl:in-package #:eikonal.editor.surface)

;;; ---------------------------------------------------------------------------
;;; 表格单元格导航（Tab / Shift-Tab）
;;; ---------------------------------------------------------------------------

;;; FM2 CE2：GUI 的单一子环境移动入口。位置派生的 scope 决定单位所有权；
;;; 表格 scope 由 eikonal.base 的 table-navigable 提供，GUI 不认识内容类型，
;;; 只看 capabilities 是否声明了这个单位。

(defun document-surface-focus-move (pane unit direction &key (count 1))
  "按 UNIT/DIRECTION 在当前 caret 的子环境里移动；返回是否消费。

1. `DOCUMENT-NAVIGABLE-AT` 解析 caret 所在 scope；
2. `NAVIGABLE-FOCUS-MOVE` 算目标/边界；
3. 正常目标走 `DOCUMENT-SURFACE-APPLY-CARET`；
4. `:exit` 走 `NAVIGABLE-EXIT`，落到父 scope 给的第一个可停位置（不写死“下一段”）。

scope 不声明 UNIT 时返回 NIL，命令层保持原来的 no-op（Tab 在非表格里不动）。
"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (state (and session (base:session-view-state session)))
         (caret (eikonal.editor.surface:document-surface-caret pane)))
    (when (and document caret state)
      (let ((scope (eikonal.base:document-navigable-at
                    document caret :view-state state)))
        (when (member unit (eikonal.focus:navigable-capabilities scope) :test #'eq)
          (let* ((move (eikonal.focus:navigable-focus-move
                        scope caret direction unit :count count))
                 (position (and (eikonal.focus:focus-move-location move)
                                (eikonal.focus:location-position
                                 (eikonal.focus:focus-move-location move)))))
            (case (eikonal.focus:focus-move-boundary move)
              (:exit
               (multiple-value-bind (parent exit-position)
                   (eikonal.focus:navigable-exit scope caret)
                 (declare (ignore parent))
                 (when exit-position
                   (eikonal.editor.surface:document-surface-apply-caret
                    pane exit-position
                    :direction direction
                    :refresh :full)
                   t)))
              (t
               (when (and position
                          (not (eikonal.document:position= position caret)))
                 (eikonal.editor.surface:document-surface-apply-caret
                  pane position
                  :direction direction
                  :refresh :full)
                 t)))))))))

(define-internal-command (com-document-editor-next-table-cell
                          :name "Next table cell"
                          :command-table document-editor)
    ()
  "光标在表格单元格里时移到下一个单元格（行尾换到下一行行首；最后一格退出表格）。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame session))
    (when pane
      (document-surface-focus-move pane :cell :forward))))

(define-internal-command (com-document-editor-previous-table-cell
                          :name "Previous table cell"
                          :command-table document-editor)
    ()
  "光标在表格单元格里时移到上一个单元格（第一格退出到表前）。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame session))
    (when pane
      (document-surface-focus-move pane :cell :backward))))

(set-key 'com-document-editor-next-table-cell 'document-editor
             (list #\Tab))
(set-key 'com-document-editor-previous-table-cell 'document-editor
             (list (list #\Tab :shift)))


