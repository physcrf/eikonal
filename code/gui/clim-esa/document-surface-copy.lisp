;;; 选区/节点复制（GB1：从 DOCUMENT-SURFACE-MOTION.LISP 拆出）。
(cl:in-package #:eikonal.editor.surface)

(defun document-surface-copy-selection-or-node (pane)
  "有选区复制选区；没有就复制光标所在的节点（聊天里是整条消息）。"
  (let* ((session (document-surface-session pane))
         (state (and session (base:session-view-state session))))
    (when session
      (let ((range (and state (base:view-state-selection state))))
        (when (or (null range) (doc:range-empty-p range))
          ;; An inline object may have an internal selection even though the
          ;; document has none (a formula with a marked subexpression).  Ask it
          ;; before falling back to "copy the whole node".
          (multiple-value-bind (object node)
              (document-surface-inline-object-at-caret pane)
            (declare (ignore node))
            (when object
              (let ((copy (inline-object-copy-object object)))
                (cond
                  ((stringp copy)
                   (base:kill-ring-push copy)
                   (return-from document-surface-copy-selection-or-node
                     (base:kill-ring-current)))
                  (copy
                   (base:kill-ring-push
                    (doc:make-document-fragment
                     :nodes (list (doc:make-inline-object copy))))
                   (return-from document-surface-copy-selection-or-node
                     (base:kill-ring-current)))))))
          (setf range (document-surface-unit-range pane))
          (when range
            (eikonal.editor.surface:document-surface-set-selection pane range)))
        (when range
          (eikonal.editor.surface:document-surface-copy pane))))))

(define-internal-command (com-document-surface-select-all
                          :name "Select the whole document"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (if (and pane (document-surface-select-all pane))
        (progn
          (document-surface-refresh pane)
          (display-message "已全选"))
        (display-message "没有 document"))))

(define-internal-command (com-document-surface-copy-selection-or-node
                          :name "Copy selection or the node at point"
                          :command-table document-surface-table)
    ()
  (let* ((pane (document-surface-current-pane))
         (fragment (and pane (document-surface-copy-selection-or-node pane))))
    (if fragment
        (display-message "已复制 ~d 个字符到 kill ring"
                              (length (doc:document-fragment-plain-text
                                       fragment)))
        (display-message "没有可选的内容"))))

(define-internal-command (com-document-surface-copy
                          :name "Copy document selection"
                          :command-table document-surface-table)
    ()
  (let* ((pane (document-surface-current-pane))
         (fragment (and pane (eikonal.editor.surface:document-surface-copy pane))))
    (if fragment
        (display-message "已复制 ~d 个字符到 kill ring"
                              (length (doc:document-fragment-plain-text
                                       fragment)))
        (display-message "没有选区"))))


(bind-key 'document-surface-table '(#\n) 'com-document-surface-scroll-down)
(bind-key 'document-surface-table '(#\p) 'com-document-surface-scroll-up)
;; 翻页键有两个名字：CLIM II 的 :NEXT / :PRIOR，和 SDL2 后端实际交出来的
;; :PAGE-DOWN / :PAGE-UP（见 EIKONAL.CLIM/BACKENDS/SDL2/TEXT-INPUT.LISP）。只绑前者时
;; 真按 PageUp / PageDown 会掉到 UNBOUND-GESTURE-SEQUENCE；两个都绑，换后端也不丢键。
(bind-key 'document-surface-table '(:page-down) 'com-document-surface-page-down)
(bind-key 'document-surface-table '(:page-up) 'com-document-surface-page-up)
(bind-key 'document-surface-table '(:next) 'com-document-surface-page-down)
(bind-key 'document-surface-table '(:prior) 'com-document-surface-page-up)
(bind-key 'document-surface-table '(#\v :control) 'com-document-surface-page-down)
(bind-key 'document-surface-table '(#\v :meta) 'com-document-surface-page-up)
(bind-key 'document-surface-table '(#\Space) 'com-document-surface-page-down)
(bind-key 'document-surface-table '(#\Backspace) 'com-document-surface-page-up)
(bind-key 'document-surface-table '(:home) 'com-document-surface-scroll-top)
(bind-key 'document-surface-table '(:end) 'com-document-surface-scroll-bottom)
;; Emacs 的 M-< / M->：文档头 / 尾（光标跟着走）。DOCUMENT-SURFACE-TABLE 是
;; 编辑区、帮助页、聊天 transcript 的共同祖先；TEXT-EDITING-TABLE 只覆盖 Home/End
;; 为行首/行尾，M-< / M-> 不再覆盖，于是编辑区和输入框都落到这里。
(bind-key 'document-surface-table '(#\< :meta) 'com-document-surface-scroll-top)
(bind-key 'document-surface-table '(#\> :meta) 'com-document-surface-scroll-bottom)
(bind-key 'document-surface-table '(:up) 'com-document-surface-up)
(bind-key 'document-surface-table '(:down) 'com-document-surface-down)
(bind-key 'document-surface-table '(:left) 'com-document-surface-left)
(bind-key 'document-surface-table '(:right) 'com-document-surface-right)
;; Shift+方向键 = 从头开始（或接着）扩选区。命令只收一个位置参数（:LEFT / :RIGHT /
;; :UP / :DOWN）；这样编辑区、帮助页和聊天面板（都继承 document-surface-table）一起得到。
(bind-key 'document-surface-table '(:left :shift)
          'com-document-surface-extend-selection :left)
(bind-key 'document-surface-table '(:right :shift)
          'com-document-surface-extend-selection :right)
(bind-key 'document-surface-table '(:up :shift)
          'com-document-surface-extend-selection :up)
(bind-key 'document-surface-table '(:down :shift)
          'com-document-surface-extend-selection :down)
(define-internal-command (com-document-surface-line-start
                          :name "Move to line start"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-line-edge pane :start))))

(define-internal-command (com-document-surface-line-end
                          :name "Move to line end"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-line-edge pane :end))))

(define-internal-command (com-document-surface-forward-paragraph
                          :name "Move forward by paragraph"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-move-by-paragraph pane :forward))))

(define-internal-command (com-document-surface-backward-paragraph
                          :name "Move backward by paragraph"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-move-by-paragraph pane :backward))))

(bind-key 'document-surface-table '(#\a :control) 'com-document-surface-line-start)
(bind-key 'document-surface-table '(#\e :control) 'com-document-surface-line-end)
;; C-左/右 与 M-@ 的词边界命令在 WORD-MOTION.LISP 里定义：surface 与纯文本缓冲区
;; 共用同一个 `NEXT-WORD-BOUNDARY`，旧的两套词判定已经删掉（WB1 Stage 2/5）。
(bind-key 'document-surface-table '(:up :control) 'com-document-surface-backward-paragraph)
(bind-key 'document-surface-table '(:down :control) 'com-document-surface-forward-paragraph)

;;; C-SPC is not bound to set-mark here either: GLOBAL-TABLE maps it to
;;; TOGGLE-INPUT-METHOD so Ctrl+Space switches the system input method.
;;; The command stays available for M-x; Shift+arrow selection still sets
;;; the anchor itself.
(bind-key 'document-surface-table '(#\w :meta) 'com-document-surface-copy)
;; 与编辑区的 C-x h / C-c C-w 对齐：全选，以及「有选区复制选区、没有就复制当前节点」。
(bind-key 'document-surface-table '((#\x :control) (#\h :control))
          'com-document-surface-select-all)
(bind-key 'document-surface-table '((#\c :control) (#\w :control))
          'com-document-surface-copy-selection-or-node)
(bind-key 'document-surface-table '(#\g :control)
          'com-document-surface-clear-mark)
