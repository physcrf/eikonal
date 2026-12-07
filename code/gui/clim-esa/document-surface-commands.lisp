;;; 链接命令、命令表同步与只读导航/滚动命令。
;;; 命令表定义在 DOCUMENT-SURFACE.LISP（必须最先）。
(cl:in-package #:eikonal.editor.surface)

(defun document-surface-open-link-at-point (&optional (pane (eikonal.editor.surface:document-surface-current-pane)))
  "打开 PANE 光标处的链接/对象；没有 pane 或没有链接给 NIL。"
  (let* ((session (and pane (eikonal.editor.surface:document-surface-session pane)))
         (document (and session (base:session-document session)))
         (caret (and session (base:view-state-caret (base:session-view-state session)))))
    (when (and document caret)
      (let ((link (link-value-at-position document caret)))
        (if link
            (progn (open-link link) t)
            (progn (display-message "光标处没有链接。") nil))))))

(define-internal-command (com-document-surface-open-link
                          :name "Open link at point"
                          :command-table document-surface-table)
    ()
  "打开光标处的链接/对象。"
  (document-surface-open-link-at-point))

(bind-key 'document-surface-table '((#\c :control) (#\o :control))
          'com-document-surface-open-link)

(defun document-surface-command-table-designator (pane)
  (if (eikonal.editor.surface:document-surface-editable-p pane)
      'document-editor
      'document-surface-table))

(defun %document-surface-command-table-designator-for-session (session)
  (if (eikonal.editor.surface:%document-surface-session-editable-p session)
      'document-editor
      'document-surface-table))

(define-user-command (describe-caret :name "Describe caret" :command-table global-table
                     :safety :read :approval :never :undo-group nil
                     :agent-callable :no)
    ()
  "M-x：打印光标的 document path、offset 与节点种类（CM1.6 诊断）。"
  (let* ((pane (eikonal.editor.surface:document-surface-current-pane))
         (session (and pane (eikonal.editor.surface:document-surface-session pane)))
         (document (and session (base:session-document session)))
         (caret (and session
                     (base:view-state-caret
                      (base:session-view-state session)))))
    (if (and document caret)
        (display-message "光标：~a" (eikonal.editor.surface:document-caret-description document caret))
        (display-message "没有可描述的光标。"))))
