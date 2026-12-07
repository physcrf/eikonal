;;; 按名字切缓冲区（C-x b）：迷你缓冲上读一个名字（TAB 补全），空输入取「上一个缓冲区」，
;;; 名字不认识就开一块同名的 —— 三条都是 Emacs 的行为（下面各自写明了理由）。
;;;
;;; 为什么单独一个文件、又排在 CHAT.LISP 之后：读那一行用的是 CHAT.LISP 的
;;; READ-MINIBUFFER-LINE（本树里读自由文本的唯一一条路，理由见那里 —— CLIM 的 ACCEPT
;;; 在迷你缓冲上不可用），所以这个文件必须在它之后加载。切缓冲区本身（SHOW-BUFFER、
;;; 缓冲区历史、OTHER-BUFFER）在 BUFFER-SWITCH.LISP。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 名字 → 缓冲区
;;; ---------------------------------------------------------------------------

(defun buffer-names (frame)
  "FRAME 里能当标签页的缓冲区名字（聊天输入框那块不算 —— FRAME:BUFFERS 已经把它滤掉了，
见 BUFFER-SWITCH.LISP）。"
  (loop for buffer in (eikonal.esclados.frame:buffers frame)
        for name = (with-noted-errors () (eikonal.esclados.utils:name buffer))
        when (stringp name)
          collect name))

(defun buffer-for-name (name buffers)
  "BUFFERS 里名字正好等于 NAME 的那一块；没有就给 NIL（调用方决定是新开还是别的）。

**纯函数**，审计直接验。大小写敏感（Emacs 的缓冲区名也一样敏感）。"
  (find name buffers
        :key (lambda (buffer) (with-noted-errors () (eikonal.esclados.utils:name buffer)))
        :test #'string=))

(defun switch-to-buffer-by-name (frame name)
  "把 FRAME 的编辑区切到 NAME 那块缓冲区；没有这个缓冲区就用这个名字新开一块。

**新开一条是 Emacs 的行为**（`C-x b 新名字 RET` 就是开一块新缓冲区），所以打错一个字不会
只得到一句报错。名字撞车由 MAKE-NEW-BUFFER → UNIQUE-BUFFER-NAME 处理（同名会带 `<2>`）。

编辑区收着时先把它开出来（SET-EDITOR-VISIBLE）：C-x b 的意思是「我要去编辑那块」，
不把编辑区开出来就什么也看不见；它顺带会把字从聊天输入框交回编辑器（见 WINDOWS.LISP）。"
  (when (or (null name) (zerop (length name)))
    (return-from switch-to-buffer-by-name nil))
  (let ((target (or (buffer-for-name name (eikonal.esclados.frame:buffers frame))
                    (make-new-buffer frame name))))
    (unless (frame-editor-visible-p frame)
      (set-editor-visible frame t))
    (show-buffer target frame)
    target))

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(eikonal.editor.base:define-command (com-switch-to-buffer-by-name
                              :name "Switch buffer (C-x b)"
                              :command-table eikonal) ()
  "C-x b：迷你缓冲上读一个缓冲区名字（TAB 补全到最长公共前缀）。

空输入 = 上一个缓冲区（Emacs 的 other-buffer，见 BUFFER-SWITCH.LISP 的 OTHER-BUFFER）；
Escape = 取消；名字不认识就开一块同名的（见 SWITCH-TO-BUFFER-BY-NAME）。"
  (let* ((frame eikonal.clim:*application-frame*)
         (default (other-buffer frame))
         (prompt (if default
                     (format nil "切到缓冲区（默认 ~a，TAB 补全）：" (eikonal.esclados.utils:name default))
                     "切到缓冲区（TAB 补全）：")))
    (multiple-value-bind (line cancelled-p)
        (eikonal.editor.chat:read-minibuffer-line (eikonal.clim:frame-standard-input frame) prompt
                              :default (and default (eikonal.esclados.utils:name default))
                              :completions (buffer-names frame))
      (if cancelled-p
          (display-message "取消。")
          (let* ((line (string-trim '(#\Space #\Tab) (or line "")))
                 (name (if (plusp (length line)) line (and default (eikonal.esclados.utils:name default)))))
            (if (null name)
                (display-message "只有一块标签，没有别的可切。")
                (let ((target (switch-to-buffer-by-name frame name)))
                  (display-message "~a" (eikonal.esclados.utils:name target)))))))))

;;; C-x b 是 Emacs 的老位置（C-x 一族在 FILES.LISP / WINDOWS.LISP 里各占一条）。
(set-key 'com-switch-to-buffer-by-name 'global-table '((#\x :control) (#\b)))
