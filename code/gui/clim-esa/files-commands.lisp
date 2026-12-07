;;; 文件命令：打开对象与保存/还原入口（GB1：从 FILES.LISP 拆出）。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(eikonal.editor.base:define-internal-command (com-open-object :name "Open object" :command-table global-table) ()
  "问一条路径（目录或文件）打开成标签页：目录只当锚点，文件把正文读进来。

它的 AI 接到右边的面板上（见 chat.lisp）。路径用 READ-MINIBUFFER-LINE 在迷你缓冲里读
（**不用 ACCEPT**，理由见它的文档字符串）：空的就当取消 —— 于是「按一次键、敲路径、
回车」就够，不会出现「第一次按只吃掉那一下」。"
  (let* ((frame eikonal.clim:*application-frame*)
         (path (read-path-argument frame "Path: ")))
    (if path
        (open-path (namestring path))
        (display-message "没有输入路径，取消"))))

(eikonal.editor.base:define-user-command (open-object :from com-open-object
                                                      :name "Open object"
                                                      :command-table global-table) ()
  "用户入口：问一条路径（目录或文件）打开成标签页（C-M-o）。")

(eikonal.editor.base:define-internal-command (com-find-file :name "Find file" :command-table global-table) ()
  "问一条路径，把文件读进来（C-x C-f）。目录也收 —— 进 dired。"
  (let* ((frame eikonal.clim:*application-frame*)
         (path (read-path-argument frame "Find file: ")))
    (if path
        (open-path (namestring path))
        (display-message "没有输入路径，取消"))))

(eikonal.editor.base:define-user-command (find-file :from com-find-file :name "Find file"
                                                       :command-table global-table) ()
  "用户入口：问一条路径并打开文件（C-x C-f）。

真正的交互仍在内部实现里；用户层只固定公开名字、M-x 名字和键绑定。
")

(define-buffer-command (com-save-buffer global-table :name "Save buffer") ()
  "把当前缓冲区存回它的文件；还没有文件（或那是个目录标签页）就问一个路径，当成另存。

存不成的错误在这里接住：从命令里逃出去的错误会把窗口冻住（见 OPEN-PATH 里那段）。"
  (handler-case (save-buffer-file buffer)
    (error (condition)
      (display-message "存不了：~a" condition))))

(register-internal-command 'com-save-buffer)

(eikonal.editor.base:define-user-command (save-buffer :name "Save buffer"
                                                       :command-table global-table
                                                       :safety :write :approval :never
                                                       :undo-group nil :agent-callable :conditional
                                                       :condition "当前页面必须已有文件")
    (&key (buffer 'buffer :default nil))
  "用户入口：把当前页面存回它的文件（C-x C-s）。

不给 BUFFER 时问主编辑区的 session，所以 `.md` / `.eikon` 树文档与普通缓冲区走同一
条；显式给 BUFFER 的 agent/脚本调用仍只作用于那块缓冲区。
"
  (if buffer
      (com-save-buffer :buffer buffer)
      (eikonal.editor.surface:com-document-editor-save)))

(define-buffer-command (com-write-file global-table :name "Write file") ()
  "问一个路径把当前缓冲区存过去（另存为，C-x C-w）。"
  (handler-case (save-buffer-as buffer)
    (error (condition)
      (display-message "存不了：~a" condition))))

(register-internal-command 'com-write-file)

(eikonal.editor.base:define-user-command (write-file :name "Write file"
                                                       :command-table global-table)
    (&key (buffer 'buffer :default nil))
  "用户入口：把当前页面另存为（C-x C-w）；tree document 与缓冲区统一走 session。"
  (if buffer
      (com-write-file :buffer buffer)
      (eikonal.editor.surface:com-document-editor-write-file)))

(eikonal.editor.base:define-user-command (reload-document
                                          :from eikonal.editor.surface:com-reload-document
                                          :name "Reload document from disk"
                                          :command-table global-table
                                          :safety :write :approval :never
                                          :undo-group nil :agent-callable :yes)
    ()
  "用户入口：把当前页面（`.eikon` / `.md` tree document）从盘上重读。

与 C-x C-r（REVERT-BUFFER）只差一条，而这条差别就是它为什么不需要批准：**这条不丢改动**
—— 页面有未保存修改时直接拒绝；C-x C-r 是「我就是要丢掉盘上那份」，那一族照旧逐次问。

为什么需要它：页面是对象文档，公式、块、引用都是对象，`APPLY-EDITOR-TEXT-EDIT` 只肯改
同一行里连续的字符段、明确不重写对象本身。所以盘上改了公式之后，屏幕上那份只能靠重读
 跟上 —— 文字能逐字改，对象不能。")

;;; C-x C-f 找文件、C-x C-s 保存、C-x C-w 另存为（Emacs 的老键），C-M-O 打开对象
;;; （老规矩：目录与文件同一个入口）。C-x 那一族是**两个手势**，所以直接用 TBL:SET-KEY
;;; 写整串（BIND-KEY 是给单手势用的）。重读页面只挂 M-x reload-document：C-c C-r 已经
;;; 是 line view / Lisp REPL 的前缀，C-x C-r 是「丢改动」那条（REVERT-BUFFER）。
(set-key 'find-file 'global-table '((#\x :control) (#\f :control)))
(set-key 'save-buffer 'global-table '((#\x :control) (#\s :control)))
(set-key 'write-file 'global-table '((#\x :control) (#\w :control)))
(set-key 'open-object 'global-table '((#\o :control :meta)))


(define-internal-command (com-refresh-read-only
                 :name "Re-check read-only from the file's permissions"
                 :command-table global-table) ()
  "文件权限在编辑器运行期间变化后，手动重新应用只读状态。"
  (let ((buffer (current-buffer)))
    (if buffer
        (progn
          (refresh-buffer-read-only buffer)
          (display-message "只读：~:[否~;是~]"
                                (base:buffer-read-only-p buffer)))
        (display-message "没有当前缓冲区。"))))

(define-user-command (refresh-read-only :from com-refresh-read-only
                      :name "Re-check read-only from the file's permissions"
                      :command-table global-table) ()
  "用户入口：文件权限变化后重新应用只读状态。")
