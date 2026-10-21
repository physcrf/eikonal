;;; CLIM 侧的模式支持：显示一个缓冲区时该用哪个视图。
;;;
;;; 模式本身（名字、变量、命令表、视图工厂）在 EIKONAL.BASE 里（code/base/mode.lisp），
;;; 那个文件与界面管理器无关。这里只补核心编辑器要的那一步：建视图之前问一下模式。
;;;
;;; 「切模式」不在这里 —— 它要把已经挂着的视图换掉，那要动窗格和 frame 的视图表，
;;; 属于应用系统，见 code/gui/clim-esa/mode.lisp。
(cl:in-package #:eikonal.editor.base)

(defgeneric make-mode-view (mode buffer)
  (:documentation "按 MODE 给 BUFFER 造一个视图。

默认方法按 `:VIEW-MAKER`（逃生口，优先）> `:VIEW-CLASS` > 编辑器默认纯文本视图的顺序
取。需要更细的控制就直接 `DEFMETHOD` —— 模式是类，可以特化。"))

(defmethod make-mode-view ((mode base:mode) buffer)
  "模式给视图的三条路：函数槽（旧）、视图类（声明式）、fundamental（兜底）。"
  (let ((maker (base:mode-view-maker mode))
        (class (base:mode-view-class mode)))
    (cond (maker
           (funcall maker buffer))
          (class
           (make-instance class :buffer buffer))
          (t
           (make-instance 'fundamental-syntax:view :buffer buffer)))))

(defun make-view-for-buffer (buffer)
  "显示 BUFFER 该用哪个视图：有模式就问 `MAKE-MODE-VIEW`，没有就用默认纯文本视图。

**每次显示缓冲区时都现问一遍**，不要把结果缓存起来：模式可以换（M-x set-mode），
换过之后显示这个缓冲区的每个窗格都得重新建视图。"
  (let ((mode (base:buffer-mode buffer)))
    (if mode
        (make-mode-view mode buffer)
        (make-instance 'fundamental-syntax:view :buffer buffer))))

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

FUNDAMENTAL-TABLE 在 EIKONAL.CLIM.VIEW.FUNDAMENTAL 包里，而本系统不能依赖它
（那个系统依赖本系统），所以按**名字**在运行时找符号，不在读代码时写包限定名。"
  (or (let ((package (find-package '#:eikonal.editor.fundamental-view)))
        (when package
          (multiple-value-bind (symbol status)
              (find-symbol "FUNDAMENTAL-TABLE" package)
            (when status
              (eikonal.clim:find-command-table symbol :errorp nil)))))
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
