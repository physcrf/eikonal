;;; global-table 命令表（继承 eikonal.esclados.standard-key-bindings:global-table）与 com-set-font-size：调字号并
;;; 绑定 C-+ / C-- / C-0 和 Ctrl+滚轮。
(cl:in-package #:eikonal.editor.base)

(eikonal.clim:define-command-table global-table
  :inherit-from (eikonal.esclados.standard-key-bindings:global-table))

;;; 字号命令

(eikonal.editor.base:define-internal-command (com-set-font-size :name t :command-table global-table)
    ((size '(or integer (member :smaller :larger :normal)))
     &key (window 't :default (eikonal.esclados.frame:current-window)))
  ;; TODO：字号当然应该接进配置系统。
  ;; FIXME：这样命令在上游 CLIM 里不会直接报错。
  (let ((set-text-style (fdefinition '(setf eikonal.clim:pane-text-style))))
    (unless (null set-text-style)
      (funcall set-text-style
               (eikonal.clim:merge-text-styles
                (eikonal.clim:make-text-style nil nil size)
                (eikonal.clim:pane-text-style window))
               window)))
  ;; HACK：不这么写不会生效。
  (let ((medium (eikonal.clim:sheet-medium window)))
    (setf (eikonal.clim:medium-text-style medium) (eikonal.clim:medium-default-text-style medium))))

(eikonal.editor.base:define-user-command (set-font-size
                                            :name "Set font size"
                                            :command-table global-table)
    ((size '(or integer (member :smaller :larger :normal)))
     &key (window 't :default (eikonal.esclados.frame:current-window)))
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

;;; 纯文本命令表：打字、删除、移动，加上全局表。
;;;
;;; 这张表原本住在 `EIKONAL.EDITOR.FUNDAMENTAL-VIEW` 里，于是每一个「只是显示一段
;;; 纯文本」的面板（帮助、补全、聊天输入框、包列表）都在依赖一套迟早要删掉的视图
;;; 系统（T8）。表本身与视图无关，只是几张 base 表的叠加，所以在 base 里定义：
;;; 面板继承它，不需要认识 `FUNDAMENTAL-VIEW`。
(eikonal.clim:define-command-table fundamental-table
  :inherit-from (global-table
                 ascii-insert-table
                 delete-table
                 motion-table))
