;;; 主 surface 内的 yank / isearch 命令。
;;; surface 安装与切换见 MAIN-SURFACE.LISP。
(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-main-surface-yank
                          :name "Yank into document surface"
                          :command-table main-document-surface-table)
    ()
  "把 kill ring 当前项当纯文本插到 surface 光标处。"
  (let* ((pane (document-surface-pane-of-frame eikonal.clim:*application-frame*))
         (session (and pane (document-surface-session pane)))
         (fragment (and session (base:kill-ring-current))))
    (cond
      ((null session)
       (mini:display-message "当前没有 document surface"))
      ((null fragment)
       (mini:display-message "kill ring 是空的"))
      (t
       (let* ((text (eikonal.document:document-fragment-plain-text fragment))
              (caret (document-surface-caret pane))
              (index (eikonal.document:document-position-index caret))
              (offset (eikonal.document:document-position-offset caret)))
         (eikonal.base:session-edit
          session :insert-text
          :range (eikonal.document:make-document-range caret caret)
          :nodes text)
         ;; 光标放到插入文本之后（同一 text node 时用 offset；跨行时退到行首）。
         (let ((node (and (< index
                             (eikonal.document:document-node-count
                              (base:session-document session)))
                          (eikonal.document:document-node-at
                           (base:session-document session) index))))
           (when (and node (eq (eikonal.document:node-kind node) :text))
             (setf (base:view-state-caret
                    (base:session-view-state session))
                   (eikonal.document:make-document-position
                    index (+ offset (length text))))))
         (document-surface-ensure-caret-visible pane)
         (document-surface-refresh (eikonal.clim:pane-frame pane))
         (mini:display-message "已粘贴 ~d 个字符" (length text)))))))

(bind-key 'main-document-surface-table '(#\y :control)
          'com-main-surface-yank)

(bind-key 'global-table '((#\x :control) (#\v :control))
          'toggle-main-document-surface)
(bind-key 'main-document-surface-table '(:escape) 'return-main-surface)
(bind-key 'main-document-surface-table '((#\c :control) (#\r :control))
          'return-main-surface)

;;; C-s / C-r 在 surface 上直接搜 document，不依赖 PRESENT-WINDOW 是不是 surface。
(define-internal-command (com-main-surface-isearch-forward
                          :name "Search document surface forward"
                          :command-table main-document-surface-table)
    ()
  (isearch-document-surface eikonal.clim:*application-frame* :forward))

(define-internal-command (com-main-surface-isearch-backward
                          :name "Search document surface backward"
                          :command-table main-document-surface-table)
    ()
  (isearch-document-surface eikonal.clim:*application-frame* :backward))

(bind-key 'main-document-surface-table '(#\s :control)
          'com-main-surface-isearch-forward)
(bind-key 'main-document-surface-table '(#\r :control)
          'com-main-surface-isearch-backward)
