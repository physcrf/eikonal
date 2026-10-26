;;; 主编辑区 → document surface 的桥：Phase F 的第一步。
;;;
;;; 完整的主编辑区切换（把 text-pane 换成 document-surface-pane、所有命令改走
;;; session）还没做；这里先提供可验证的一步：把**当前缓冲区**的 view state
;;; （光标、选区、滚动）迁进一个 buffer backend 的 document session，在 document
;;; surface 窗口里继续编辑，返回时把光标放回主编辑区的 point。line view 仍是默认，
;;; 也是逃生口。
(cl:in-package #:eikonal.editor.base)

(defun document-main-mode-p (mode)
  "MODE 是否能在主编辑区用 document surface 编辑（源码 buffer 是 truth）。"
  (and mode
       (base:mode-document-editable-p mode)
       (base:mode-allows-operation-p mode :insert-text)))

(defun buffer-view-state-snapshot (buffer)
  "把 BUFFER 的 point/mark/滚动收成 (values caret selection scroll)。

document 位置用 BUFFER-DOCUMENT-POSITION 从行/列换；选区只在 mark 活动时给。
"
  (let* ((pane (ignore-errors (editor-window eikonal.clim:*application-frame*)))
         (point (eikonal.text.editing:point buffer))
         (line (eikonal.cluffer:line-number point))
         (column (eikonal.cluffer:cursor-position point))
         (caret (eikonal.base:buffer-document-position buffer line column))
         (selection nil)
         (scroll (and pane
                      (ignore-errors
                        (eikonal.editor.fundamental-view::pane-scroll-y pane)))))
    (let* ((site (eikonal.text.editing:site buffer))
           (mark (and (eikonal.text.editing:mark-active-p site)
                      (eikonal.text.editing:mark site))))
      (when mark
        (let ((mark-position
                (eikonal.base:buffer-document-position
                 buffer
                 (eikonal.cluffer:line-number mark)
                 (eikonal.cluffer:cursor-position mark))))
          (setf selection
                (if (eikonal.document:position<= mark-position caret)
                    (eikonal.document:make-document-range mark-position caret)
                    (eikonal.document:make-document-range caret mark-position))))))
    (values caret selection (or scroll 0))))

(defun document-position-line-column (document position)
  "BUFFER document 的 POSITION → (values line column)。

document 的节点是每行一个 text run + line-break；只对 buffer backend 有意义。
"
  (let ((index (eikonal.document:document-position-index position))
        (offset (eikonal.document:document-position-offset position))
        (line 0)
        (column 0))
    (loop for i below index
          for node = (eikonal.document:document-node-at document i)
          do (case (eikonal.document:node-kind node)
               (:text (incf column (length (eikonal.document:node-text node))))
               (:line-break (incf line) (setf column 0))))
    ;; 光标在文本节点里：offset 是列；在 line-break/对象上就是行首。
    (let ((node (and (< index (eikonal.document:document-node-count document))
                     (eikonal.document:document-node-at document index))))
      (case (and node (eikonal.document:node-kind node))
        (:text (setf column (+ column offset)))
        (:line-break (incf line) (setf column 0))))
    (values line column)))

(defun apply-view-state-to-session (session caret selection scroll)
  (let ((state (base:session-view-state session)))
    (setf (base:view-state-caret state) caret
          (base:view-state-selection state) selection
          (base:view-state-scroll state) (or scroll 0)))
  session)

(defun open-buffer-in-document-surface (&optional (buffer (current-buffer)))
  "把 BUFFER 以 buffer backend 的 document session 开在 document surface 里。

MODE 必须是 document-editable（txt/md 等）；返回 frame。已经开着同一个 BUFFER 就抬起来。
"
  (unless buffer
    (mini:display-message "当前没有缓冲区")
    (return-from open-buffer-in-document-surface nil))
  (let ((mode (base:buffer-mode buffer)))
    (unless (document-main-mode-p mode)
      (mini:display-message "模式 ~a 不支持 document surface"
                            (if mode (base:mode-name mode) "无"))
      (return-from open-buffer-in-document-surface nil))
    (multiple-value-bind (caret selection scroll)
        (buffer-view-state-snapshot buffer)
      (let* ((session (base:make-buffer-document-session buffer :mode mode))
             (frame (open-document-session
                     session
                     :title (format nil "~a — document surface"
                                    (or (ignore-errors
                                          (eikonal.esclados.utils:name buffer))
                                        "buffer")))))
        (apply-view-state-to-session session caret selection scroll)
        frame))))

(defun return-buffer-from-document-surface (frame)
  "把 FRAME 的 view state 写回它的 buffer point，然后退出 FRAME。"
  (let* ((session (document-editor-session frame))
         (document (and session (base:session-document session)))
         (buffer (and (typep document 'base:buffer) document)))
    (when (and session buffer)
      (let ((caret (base:view-state-caret (base:session-view-state session))))
        (multiple-value-bind (line column)
            (document-position-line-column document caret)
          (eikonal.text.editing:move-cursor-to-line
           (eikonal.text.editing:point buffer) line column))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    buffer))

(define-internal-command (com-open-buffer-document-surface
                          :name "Open buffer in document surface"
                          :command-table global-table)
    ()
  "当前缓冲区切到 document surface 窗口（Phase F 的第一步）。"
  (let ((frame (open-buffer-in-document-surface (current-buffer))))
    (when frame
      (mini:display-message "已在 document surface 中打开"))))

(define-user-command (open-buffer-document-surface
                      :name "Open buffer in document surface"
                      :command-table global-table)
    ()
  "用户入口：把当前缓冲区开在 document surface 里。"
  (com-open-buffer-document-surface))

(bind-key 'global-table
          '((#\x :control) (#\d :control))
          'open-buffer-document-surface)

(define-internal-command (com-return-buffer-from-document-surface
                          :name "Return buffer to line view"
                          :command-table document-editor)
    ()
  (return-buffer-from-document-surface (document-editor-current)))

(define-user-command (return-buffer-to-line-view
                      :name "Return buffer to line view"
                      :command-table document-editor)
    ()
  (com-return-buffer-from-document-surface))

(bind-key 'document-editor '((#\c :control) (#\r :control))
          'return-buffer-to-line-view)
