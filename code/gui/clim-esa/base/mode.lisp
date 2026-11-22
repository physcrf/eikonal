;;; CLIM 侧的模式支持：显示一个缓冲区时该用哪个视图。
;;;
;;; 模式本身（名字、变量、命令表、视图工厂）在 EIKONAL.BASE 里（code/base/mode.lisp），
;;; 那个文件与界面管理器无关。这里只补核心编辑器要的那一步：建视图之前问一下模式。
;;;
;;; 「切模式」不在这里 —— 它要把已经挂着的视图换掉，那要动窗格和 frame 的视图表，
;;; 属于应用系统，见 code/gui/clim-esa/mode.lisp。
(cl:in-package #:eikonal.editor.base)

;; T8d-3：视图工厂随渲染器一起删除。模式仍声明 :VIEW 元数据（历史/扩展可能在读），
;; 但编辑器不再为缓冲区造视图 —— 显示由 document surface 的 session 负责。

;;; ---------------------------------------------------------------------------
;;; :KEYS 的落表
;;;
;;; 模式把 `:KEYS` 声明存在自己身上（见 BASE:MODE-KEY-BINDINGS）；base 只发
;;; `INSTALL-MODE-KEYS-HOOK`，这里挂一个安装器把声明写进 CLIM 命令表 —— 于是
;;; EIKONAL.BASE 仍然不依赖界面管理器。

(defun install-mode-key-bindings (mode)
  "把 MODE 的 `:KEYS` 声明写进它的命令表；没有表或表还没定义就跳过。"
  (let ((designator (base:mode-command-table mode)))
    (when (and designator
               (eikonal.clim:find-command-table designator :errorp nil))
      (dolist (binding (base:mode-key-bindings mode))
        (destructuring-bind (command gestures) binding
          (tbl:set-key command designator gestures)))))
  mode)

(base:add-hook 'base:install-mode-keys-hook #'install-mode-key-bindings)

;; 在 GUI 加载之前定义的模式（base 自己的）也要补一次；表还没建好的会被上面的
;; FIND-COMMAND-TABLE 跳过，等扩展自己定义表时再靠 hook 落。
(dolist (mode (base:all-registered-modes))
  (install-mode-key-bindings mode))

(defun %fallback-command-table ()
  "没有模式表时退回 `FUNDAMENTAL-TABLE`；它还没建好就退回 `GLOBAL-TABLE`。

两张表都在本系统里（见 GLOBAL-COMMAND-TABLE.LISP）：纯文本命令表不再住在
`EIKONAL.EDITOR.FUNDAMENTAL-VIEW` 包里，所以这里直接按符号取，不用运行时找包。"
  (or (eikonal.clim:find-command-table 'fundamental-table :errorp nil)
      (eikonal.clim:find-command-table 'global-table :errorp nil)))

(defun effective-command-table (buffer)
  "BUFFER 的有效命令表：局部 minor、major、global minor 的表按优先级叠起来。

单张表直接返回它；多张就现造一张匿名 CLIM 命令表，`:INHERIT-FROM` 的顺序就是
优先级（CLIM 先查第一张）。结果缓存在 BUFFER 上，模式一变由
`BASE:INVALIDATE-BUFFER-COMMAND-TABLE` 丢掉。

缓存还带**全局代数**（`BASE:*COMMAND-TABLE-GENERATION*`）：global minor mode 对所有
缓冲区生效，开关它只失效调用方那一个缓冲区是不够的。代数对不上就重算，于是别的缓冲区
下一次按键就能看见这次开关。"
  (let ((cache (base:buffer-command-table-cache buffer)))
    (if (and cache
             (eql (base:buffer-command-table-generation buffer)
                  base:*command-table-generation*))
        cache
        (let* ((designators (base:active-mode-command-tables buffer))
               (tables (loop for designator in designators
                             for table = (eikonal.clim:find-command-table
                                          designator :errorp nil)
                             when table collect table))
               (table (cond ((null tables) (%fallback-command-table))
                            ((null (cdr tables)) (first tables))
                            (t (eikonal.clim:make-command-table
                                nil :inherit-from tables :errorp nil)))))
          (setf (base:buffer-command-table-cache buffer) table
                (base:buffer-command-table-generation buffer)
                base:*command-table-generation*)
          table))))

;;; ---------------------------------------------------------------------------
;;; 没有文件后缀可问的新缓冲区用什么模式
;;; ---------------------------------------------------------------------------

(defun default-scratch-mode ()
  "新临时缓冲区（开窗的 `*scratch*`、`C-M-N` / `M-x new buffer`）的主模式。

`MAKE-SCRATCH-BUFFER` 把外部表示记成 `:DOCUMENT`（eikon 页面），模式跟着它走：运行时的
eikon 包登记了 `eikon-mode` 就用它；没登记（只跑核心、审计、`EIKONAL_PACKAGES=0`）
退回 `text-mode`。没有文件后缀可问，所以 **格式是页面、模式就得是页面的模式** ——
不然 info 行写 `fundamental`、`C-m` / eikon 的块命令在这块缓冲区上都不认它
（用户 2026-11-21 报）。

调用方要把结果传进 `MAKE-SCRATCH-BUFFER :MODE`：底部 info 行读的是 `BUFFER-MODE`，
只给 session 设模式会让那一行仍是 fundamental。"
  (or (base:find-mode "eikon-mode")
      (base:find-mode "text-mode")))
