;;; global-table 命令表（继承 eikonal.esclados.standard-key-bindings:global-table）与 com-set-font-size：调字号并
;;; 绑定 C-+ / C-- / C-0 和 Ctrl+滚轮。
(cl:in-package #:eikonal.editor.base)

;; SB-POSIX 不是所有 SBCL 镜像默认加载；config 权限复制要用它。
#+sbcl
(eval-when (:compile-toplevel :load-toplevel :execute)
  (cl:require :sb-posix))

(eikonal.clim:define-command-table global-table
  :inherit-from (eikonal.esclados.standard-key-bindings:global-table))

;;; 字号命令

(eikonal.editor.base:define-internal-command (com-set-font-size :name t :command-table global-table)
    ((raw-size '(or integer (member :smaller :larger :normal)))
     &key (window 't :default (eikonal.esclados.frame:current-window)))
  ;; :LARGER/:SMALLER/:NORMAL 先折成绝对字号，新窗格才能继承同一个值。
  (let* ((current (or (and window
                           (let ((s (ignore-errors
                                      (eikonal.clim:text-style-size
                                       (eikonal.clim:pane-text-style window)))))
                             (and (integerp s) s)))
                      *font-size*))
         (size (cond ((integerp raw-size) raw-size)
                     ((eq raw-size :normal) +base-font-size+)
                     ((eq raw-size :larger) (min 200 (1+ current)))
                     ((eq raw-size :smaller) (max 8 (1- current)))
                     (t *font-size*))))
  ;; FDEFINITION 在 setter 未定义时会直接报 UNDEFINED-FUNCTION，而不是返回 NIL；
  ;; 先 FBOUNDP 再取。上游 CLIM 不提供这个 setter 时，至少别让 C-+ 掉进调试器。
  (let ((set-text-style (and (fboundp '(setf eikonal.clim:pane-text-style))
                             (fdefinition '(setf eikonal.clim:pane-text-style)))))
    (when (and window set-text-style)
      (funcall set-text-style
               (eikonal.clim:merge-text-styles
                (eikonal.clim:make-text-style nil nil size)
                (eikonal.clim:pane-text-style window))
               window)))
  ;; 绝对字号同步到新窗格的默认 text style。
  (setf *font-size* size
        *default-text-style*
        (eikonal.clim:merge-text-styles
         (eikonal.clim:make-text-style nil nil size)
         *default-text-style*)
        ;; 聊天框单独字体时，新字号也要跟着走（已有窗格由上面的 setter 管）。
        *chat-text-style*
        (if (%chat-font-installed-p)
            (eikonal.clim:merge-text-styles
             (eikonal.clim:make-text-style nil nil size)
             *chat-text-style*)
            *default-text-style*))
  ;; HACK：不这么写不会生效。
  (when window
    (let ((medium (ignore-errors (eikonal.clim:sheet-medium window))))
      (when medium
        (setf (eikonal.clim:medium-text-style medium)
              (eikonal.clim:medium-default-text-style medium))))
    ;; 字号变了，行高/换行都会变；不清版面缓存的话，屏幕会等下一次编辑才更新。
    (if (typep window 'document-surface-pane)
        (progn
          (document-surface-invalidate-layout window)
          (document-surface-refresh window))
        ;; 聊天输入框/列表这类非 document surface：至少强制重画当前窗格，
        ;; 否则 setter 改了 text style，屏幕要等下一次自然重绘。
        (let ((frame (ignore-errors (eikonal.clim:pane-frame window))))
          (when frame
            (eikonal.clim:redisplay-frame-pane frame window :force-p t)))))))

(eikonal.editor.base:define-user-command (set-font-size
                                            :name "Set font size"
                                            :command-table global-table)
    ((size '(or integer (member :smaller :larger :normal)))
     &key (window 't :default (eikonal.esclados.frame:current-window)))
  "用户入口：调当前窗口的字号。"
  (com-set-font-size size :window window))

(defun save-font-size-to-file (pathname size)
  "把当前字号写进 init 文件；替换上一次的保存块，而不是不断追加。"
  (check-type size (integer 8 200))
  (setf pathname (uiop:ensure-absolute-pathname pathname *default-pathname-defaults*))
  (ensure-directories-exist pathname)
  (let ((lines (and (probe-file pathname) (uiop:read-file-lines pathname)))
        (kept '()))
    ;; 去掉上一次生成的标记行和它下面那行，保留用户其余配置。
    (loop while lines
          for line = (pop lines)
          if (string= line ";;; eikonal: saved font size")
            do (pop lines)
          else do (push line kept))
    (let ((tmp (make-pathname :name (format nil "~a.tmp" (pathname-name pathname))
                              :type (pathname-type pathname)
                              :defaults pathname)))
      (unwind-protect
           (progn
             (with-open-file (out tmp :direction :output
                                       :if-exists :supersede
                                       :if-does-not-exist :create)
               (dolist (line (nreverse kept))
                 (write-line line out))
               (write-line ";;; eikonal: saved font size" out)
               (format out "(eikonal.editor.base:set-initial-font-size ~d)~%" size))
             ;; 临时文件按 umask 创建；config 里可能有 API key，替换前把原文件的
             ;; 权限位抄过去，别把 0600 变成 0644。
             #+sbcl
             (let ((original (probe-file pathname)))
               (if original
                   (let ((mode (sb-posix:stat-mode (sb-posix:stat original))))
                     (sb-posix:chmod tmp (logand #o7777 mode)))
                   ;; 新建的 config 可能以后会放 API key；默认按 0600 创建。
                   (sb-posix:chmod tmp #o600)))
             ;; 写完再原子替换；中途失败时旧 config 还在。
             (uiop:rename-file-overwriting-target tmp pathname))
        ;; 成功时 tmp 已被 rename 掉；失败时清掉半截临时文件。
        (when (probe-file tmp)
          (ignore-errors (delete-file tmp))))))
  pathname)

(eikonal.editor.base:define-user-command (save-font-size :name "Save font size"
                                                        :command-table global-table
                                                        :safety :write
                                                        :approval :never
                                                        :undo-group nil
                                                        :agent-callable :no)
    ()
  "把当前正文字号写进初始化文件，下次启动继续用。"
  (let ((pathname (or (find-init-file) (init-file-pathname))))
    (handler-case
        (progn
          (save-font-size-to-file pathname *font-size*)
          (display-message "已保存字号 ~d 到 ~a" *font-size* pathname))
      (error (condition)
        (display-message "保存字号失败：~a" condition)))))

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
(set-key 'com-paste-clipboard 'global-table '((#\y :control :meta)))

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
