;;; surface 命令表选择（GB1：从 DOCUMENT-SURFACE-COMMANDS.LISP 拆出）。
(cl:in-package #:eikonal.editor.surface)

(defun document-surface-sync-command-table (frame)
  "按 SESSION 的能力给 FRAME 选命令表：可编辑用 document-editor，否则只读表。

窗格还没造出来（make-application-frame 之后、adopt 之前）时用 frame 自己的
session，不要求 pane 已经存在。只在 frame run 之前调用：已经 graft 的 frame 换表
会触发菜单栏重建，离屏 frame 没有 port 时会报 NO-APPLICABLE-METHOD。"
  (when frame
    (let* ((pane (document-surface-pane-of-frame frame))
           (session (or (and pane (document-surface-session pane))
                        (document-surface-frame-session frame))))
      (when session
        (setf (eikonal.clim:frame-command-table frame)
              (or (and (typep frame 'document-editor)
                       (with-noted-errors ()
                         (document-editor-command-table-override frame)))
                  (%document-surface-command-table-designator-for-session
                   session))))))
  frame)

(define-internal-command (com-document-surface-quit
                          :name "Quit document surface"
                          :command-table document-surface-table)
    ()
  (eikonal.clim:frame-exit eikonal.clim:*application-frame*))

(define-internal-command (com-document-surface-scroll-down
                          :name "Scroll document down"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (eikonal.editor.surface:document-surface-scroll pane 32))))

(define-internal-command (com-document-surface-scroll-up
                          :name "Scroll document up"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (eikonal.editor.surface:document-surface-scroll pane -32))))

(define-internal-command (com-document-surface-page-down
                          :name "Scroll document page down"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (eikonal.editor.surface:document-surface-page pane :down))))

(define-internal-command (com-document-surface-page-up
                          :name "Scroll document page up"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (eikonal.editor.surface:document-surface-page pane :up))))

(define-internal-command (com-document-surface-scroll-top
                          :name "Scroll document to top"
                          :command-table document-surface-table)
    ()
  "Home：光标到文档开头并滚到顶。只滚视图会把光标留在原处，下一次方向键又把视图
拽回光标（`DOCUMENT-SURFACE-GOTO-POSITION`）。"
  (let ((pane (document-surface-current-pane)))
    (when pane
      (eikonal.editor.surface:document-surface-goto-position
       pane (doc:make-document-position 0 0) :direction :up))))

(define-internal-command (com-document-surface-scroll-bottom
                          :name "Scroll document to bottom"
                          :command-table document-surface-table)
    ()
  "End：光标到文档末尾并滚到底（同上的另一半）。"
  (let ((pane (document-surface-current-pane)))
    (when pane
      (let* ((session (document-surface-session pane))
             (document (and session (base:session-document session))))
        (when document
          (eikonal.editor.surface:document-surface-goto-position
           pane (doc:document-end-position document)
           :direction :down))))))

(define-internal-command (com-document-surface-up
                          :name "Document caret up"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane
      (unless (eikonal.editor.surface:document-surface-try-inline-object-move pane :up)
        (eikonal.editor.surface:document-surface-move-caret pane :up)))))

(define-internal-command (com-document-surface-down
                          :name "Document caret down"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane
      (unless (eikonal.editor.surface:document-surface-try-inline-object-move pane :down)
        (eikonal.editor.surface:document-surface-move-caret pane :down)))))

(define-internal-command (com-document-surface-left
                          :name "Document caret left"
                          :command-table document-surface-table)
    ()
  ;; CM1.3：左/右只有一套规则 —— 行内对象先吃键，文本光标移动后再让对象接管。
  ;; 与编辑区的 com-document-editor-left/right 共用同一个函数。
  (let ((pane (document-surface-current-pane)))
    (when pane (eikonal.editor.surface:document-surface-move-caret-with-object pane :left))))

(define-internal-command (com-document-surface-right
                          :name "Document caret right"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (eikonal.editor.surface:document-surface-move-caret-with-object pane :right))))

(define-internal-command (com-document-surface-extend-selection
                          :name "Extend document selection"
                          :command-table document-surface-table)
    ((direction 'keyword :prompt "direction"))
  "Shift+方向键：没有选区锚点时先把锚点放在光标处，再按 DIRECTION 移动光标。

选区本身由 `DOCUMENT-SURFACE-SET-CARET` 从 mark..光标推出，所以这里只做两件事：
补锚点、走已有的移动命令（它同时负责软换行边界与只重画选区/光标）。"
  (let ((pane (document-surface-current-pane)))
    (when pane
      (unless (eikonal.editor.surface:document-surface-try-inline-object-extend-selection pane direction)
        (unless (document-surface-mark pane)
          (eikonal.editor.surface:document-surface-set-mark pane))
        (eikonal.editor.surface:document-surface-move-caret pane direction)))))

(define-internal-command (com-document-surface-set-mark
                          :name "Set document selection mark"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane
      (eikonal.editor.surface:document-surface-set-mark pane)
      (display-message "选区锚点已设置"))))

(define-internal-command (com-document-surface-clear-mark
                          :name "Clear document selection"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane
      (eikonal.editor.surface:document-surface-clear-mark pane)
      (document-surface-refresh pane))))

;;; HX1.4：M-n/M-p 走同一套 follow 目标（hyperlink + cross-reference）。
(eikonal.clim.esa.command-table-manipulation:set-key
 'eikonal.hyperlink:hyperlink-goto-next 'document-surface-table '((#\n :meta)))
(eikonal.clim.esa.command-table-manipulation:set-key
 'eikonal.hyperlink:hyperlink-goto-previous 'document-surface-table '((#\p :meta)))
