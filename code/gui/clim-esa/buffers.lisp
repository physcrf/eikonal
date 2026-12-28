;;; C-x b：按标题/路径切标签，TAB 补全全部标签，空输入取最近用过的另一张；名字
;;; 不认识就开一块同名 scratch 标签。这三条沿用 Emacs 的 C-x b 行为。
;;;
;;; 为什么单独一个文件、又排在 CHAT.LISP 之后：读那一行用的是 CHAT.LISP 的
;;; READ-MINIBUFFER-LINE（本树读自由文本的公共入口，CLIM accept 的薄包装），所以
;;; 这个文件必须在它之后加载。标签模型与切页在 TABS.LISP。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 名字 → 缓冲区
;;; ---------------------------------------------------------------------------

(defun buffer-for-name (name buffers)
  "BUFFERS 里名字正好等于 NAME 的那一块；没有就给 NIL（调用方决定是新开还是别的）。

**纯函数**，审计直接验。大小写敏感（Emacs 的缓冲区名也一样敏感）。"
  (find name buffers
        :key (lambda (buffer) (with-noted-errors () (eikonal.clim.esa.utils:name buffer)))
        :test #'string=))

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(eikonal.editor.base:define-user-command (switch-tab
                                          :name "Switch tab (C-x b)"
                                          :command-table global-table
                                          :safety :read :approval :never
                                          :agent-callable :no)
    ()
  "C-x b：在迷你缓冲读一个标签标题/路径（TAB 补全）；空输入取最近用过的另一张。
Escape = 取消；不认识的标题开一张同名 scratch 标签。"
  (let* ((frame eikonal.clim:*application-frame*)
         (current (frame-current-tab frame))
         (default (tab-other-than current frame))
         (default-name (and default (tab-title default)))
         (prompt (if default-name
                     (format nil "切到标签（默认 ~a，TAB 补全）：" default-name)
                     "切到标签（TAB 补全）：")))
    (multiple-value-bind (line cancelled-p)
        (eikonal.editor.chat:read-minibuffer-line
         (eikonal.clim:frame-standard-input frame) prompt
         :default default-name
         :completions (tab-names frame))
      (if cancelled-p
          (display-message "取消。")
          (let* ((line (string-trim '(#\Space #\Tab) (or line "")))
                 (name (if (plusp (length line)) line default-name)))
            (if (null name)
                (display-message "只有一张标签，没有别的可切。")
                (let ((target (switch-to-tab-by-name name frame)))
                  (when target
                    (display-message "~a" (tab-title target))))))))))

;;; C-x b 是 Emacs 的老位置（C-x 一族在 FILES.LISP / WINDOWS.LISP 里各占一条）。
(set-key 'switch-tab 'global-table '((#\x :control) (#\b)))
