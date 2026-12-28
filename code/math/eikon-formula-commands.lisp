;;;; `.eikon` 的公式命令与对象打开/编辑集成。
;;;;
;;;; 公式对象由 math 子系统提供，命令也归 math：核心 eikonal.eikon 不引用
;;;; 这里的任何符号。命令名与键位保持用户可见行为不变。
(cl:in-package #:eikonal.math)

(defun eikon-formula-edit-state ()
  "当前 view 的公式编辑状态；不在这条路径上就是 NIL。"
  ; swallow-ok: 公式编辑状态探测回落；无状态时命令再报告
  (ignore-errors (current-formula-edit-state)))

(defun eikon-formula-active-p ()
  (let ((state (eikon-formula-edit-state)))
    (and state (formula-edit-state-formula state))))

(defun eikon-formula-surface-p (session)
  "SESSION 的文档能不能装行内对象（公式）？

判据是**模式声明的能力**，不是模式类：eikon 页面与聊天输入框都开了
`:inline.object`，纯文本 / 日志这类模式没开。"
  ; swallow-ok: 公式 surface 判定探测回落
  (let ((mode (and session (ignore-errors (api:session-mode session)))))
    (and mode
         (member :inline.object
                 ; swallow-ok: 公式 surface 判定探测回落
                 (ignore-errors (api:mode-document-capabilities mode))
                 :test #'eq))))

(api:define-user-command (eikon-insert-formula
                          :name "Insert a formula"
                          :command-table api:global-table
                          :safety :write :approval :ask
                          :undo-group nil :agent-callable :no) ()
  "在光标处插入一个空公式并进入 math 的输入模式。"
  (handler-case
      (let ((formula (insert-formula-at-caret)))
        (if formula
            (api:display-message
             "已插入空公式：直接键入；Tab/Shift-Tab 跳空槽；C-c C-] 退出。")
            (api:display-message "当前窗口不是可编辑的 document surface。")))
    (error (condition)
      (api:display-message "没有插入公式：~a" condition))))

(defun eikon-insert-formula-with-style (style)
  "插入一个空公式（STYLE 为 :INLINE 或 :DISPLAY）并进入 math 的输入模式。"
  ;; Session discovery is part of the insert path: a lookup failure must reach
  ;; the command boundary instead of silently turning into "not a surface".
  (let ((session (api:current-document-session)))
    (when (eikon-formula-surface-p session)
      (cond
        ((eikon-formula-active-p)
         (formula-editor-exit (current-formula-edit-state))
         (api:display-message "已退出公式输入：光标在公式后。"))
        (t
         (handler-case
             (let ((formula (insert-formula-at-caret
                             :style style :session session)))
               (api:display-message
                (if formula
                    (if (eq style :inline)
                        "行内公式：直接键入；Tab/Shift-Tab 跳空槽；C-c C-] 退出。"
                        "Display 样式公式（仍是行内对象，不单独成行）：直接键入；Tab/Shift-Tab 跳空槽；C-c C-] 退出。")
                    "当前窗口不是可编辑的 document surface。")))
           (error (condition)
             (api:display-message "没有插入公式：~a" condition))))))))

(api:define-user-command (eikon-insert-inline-formula
                          :name "Insert an inline formula"
                          :command-table api:global-table) ()
  "C-m：在光标处插入一个行内公式（TeX 行内样式）并进入公式输入。"
  (eikon-insert-formula-with-style :inline))

(api:define-user-command (eikon-insert-display-formula
                          :name "Insert a display formula"
                          :command-table api:global-table) ()
  "C-M：在光标处插入一个 display 样式公式并进入公式输入。"
  (eikon-insert-formula-with-style :display))

(defun eikon-edit-formula (formula)
  "进入公式输入；已经在编辑这条公式时退出（C-c C-e 作为开关）。"
  (let ((state (current-formula-edit-state)))
    (cond
      ((null state)
       (api:display-message "当前 surface 没有公式编辑状态。"))
      ((eq formula (formula-edit-state-formula state))
       (formula-editor-exit state)
       (api:display-message "已退出公式编辑。"))
      (t
       (formula-editor-focus state formula nil)
       (formula-refresh-focus-object formula)
       (api:display-message
        "公式输入：直接键入；Tab/Shift-Tab 跳空槽；C-c C-] 或 C-c C-e 退出。")))))

(defmethod eikonal.hyperlink:followable-p ((object formula))
  (declare (ignore object))
  t)

(defmethod api:open-link ((object formula))
  "公式：进入结构编辑。"
  (eikon-edit-formula object))

(defmethod eikonal.document:edit-document-object ((object formula))
  (eikon-edit-formula object)
  t)

(eval-when (:load-toplevel :execute)
  (api:bind-key 'api:global-table '((#\c :control) (#\m :control))
                'eikon-insert-formula)
  (api:bind-key 'api:global-table '((#\m :control))
                'eikon-insert-inline-formula)
  (api:bind-key 'api:global-table '((#\M :control :shift))
                'eikon-insert-display-formula))

;;; MF1 document-level default switch (UI entry for the :mnsymbol-p field).

(defun toggle-document-mnsymbol-mode (&optional session)
  "Toggle the current document's :mnsymbol-p default for new formulas.

Existing CM formulas are marked as explicit CM before enabling the default, so
saving with the field true cannot silently turn them into mode formulas on the
next load.  Returns the new boolean field value."
  ;; A session lookup failure must fail the switch, not look like "no document".
  (let* ((session (or session (api:current-document-session)))
         (document (and session (api:session-document session))))
    (unless (and document
                 (typep document 'eikonal.eikon:eikon-document))
      (error "当前文档不支持 :mnsymbol-p 字段。"))
    (let* ((current (eikonal.eikon:eikon-document-field
                     document "mnsymbol-p"))
           (enabled (and current t))
           (new (not enabled)))
      (when new
        (dolist (formula
                  (eikonal.eikon::eikon-all-document-objects
                   document :type 'formula))
          (unless (formula-mnsymbol-p formula)
            (setf (formula-mnsymbol-p-explicit-p formula) t))))
      (setf (eikonal.eikon:eikon-document-field document "mnsymbol-p") new)
      (eikonal.base:tree-document-mark-modified document)
      new)))

(api:define-user-command (eikon-toggle-document-mnsymbol-mode
                          :name "Toggle document MnSymbol mode"
                          :command-table api:global-table) ()
  "切换当前文档后续新公式的 MnSymbol 默认模式。
已有公式保持现有模式；开启时现有 CM 公式会记成显式 CM，以便页面保存/重开保留。"
  (handler-case
      (let ((new (toggle-document-mnsymbol-mode)))
        (api:display-message
         (if new
             "后续新公式默认使用 MnSymbol 模式（已有公式保持不变）。"
             "后续新公式默认使用 CM 模式（已有公式保持不变）。")))
    (error (condition)
      (api:display-message "没有切换 MnSymbol 模式：~a" condition))))
