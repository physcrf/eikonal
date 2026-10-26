;;; global-table 命令表（继承 key:global-table）与 com-set-font-size：调字号并
;;; 绑定 C-+ / C-- / C-0 和 Ctrl+滚轮。
(cl:in-package #:eikonal.editor.base)

(eikonal.clim:define-command-table global-table
  :inherit-from (key:global-table))

;;; Font size commands

(eikonal.editor.base:define-internal-command (com-set-font-size :name t :command-table global-table)
    ((size '(or integer (member :smaller :larger :normal)))
     &key (window 't :default (frame:current-window)))
  ;; TODO: this should be tied into a configuration system, of course
  ;; FIXME: This is so that the command does not signal an error on
  ;; upstream CLIM.
  (let ((set-text-style (fdefinition '(setf eikonal.clim:pane-text-style))))
    (unless (null set-text-style)
      (funcall set-text-style
               (eikonal.clim:merge-text-styles
                (eikonal.clim:make-text-style nil nil size)
                (eikonal.clim:pane-text-style window))
               window)))
  ;; HACK: not applied otherwise
  (let ((medium (eikonal.clim:sheet-medium window)))
    (setf (eikonal.clim:medium-text-style medium) (eikonal.clim:medium-default-text-style medium))))

(eikonal.editor.base:define-user-command (set-font-size
                                            :name "Set font size"
                                            :command-table eikonal.editor.base::global-table)
    ((size '(or integer (member :smaller :larger :normal)))
     &key (window 't :default (frame:current-window)))
  "用户入口：调当前窗口的字号。"
  (com-set-font-size size :window window))

(bind-key 'global-table '(#\+ :control) 'set-font-size :larger)
(bind-key 'global-table '(#\- :control) 'set-font-size :smaller)
(bind-key 'global-table '(#\0 :control) 'set-font-size :normal)

(eikonal.clim:define-gesture-name :increase-font-size :pointer-scroll
  (:wheel-up :control))

(eikonal.clim:define-presentation-to-command-translator blank-area->increase-font-size
    (eikonal.clim:blank-area set-font-size global-table
     :gesture :increase-font-size)
    (object)
  '(:larger))

(eikonal.clim:define-gesture-name :decrease-font-size :pointer-scroll
  (:wheel-down :control))

(eikonal.clim:define-presentation-to-command-translator blank-area->decrease-font-size
    (eikonal.clim:blank-area set-font-size global-table
     :gesture :decrease-font-size)
    (object)
  '(:smaller))

;; 系统剪贴板里的纯文本粘到点上；C-y 仍是 kill ring，避免抢 Emacs 的 yank。
(tbl:set-key 'com-paste-clipboard 'global-table '((#\y :control :meta)))
