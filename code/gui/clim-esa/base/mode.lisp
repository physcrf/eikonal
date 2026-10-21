;;; CLIM 侧的模式支持：显示一个缓冲区时该用哪个视图。
;;;
;;; 模式本身（名字、变量、命令表、视图工厂）在 EIKONAL.BASE 里（code/base/mode.lisp），
;;; 那个文件与界面管理器无关。这里只补核心编辑器要的那一步：建视图之前问一下模式。
;;;
;;; 「切模式」不在这里 —— 它要把已经挂着的视图换掉，那要动窗格和 frame 的视图表，
;;; 属于应用系统，见 code/gui/clim-esa/mode.lisp。
(cl:in-package #:eikonal.editor.base)

(defun make-view-for-buffer (buffer)
  "显示 BUFFER 该用哪个视图：它模式给的（BASE:MODE-VIEW-MAKER）；缓冲区没有模式、
或模式没给视图工厂时用编辑器默认的纯文本视图。

**每次显示缓冲区时都现问一遍**，不要把结果缓存起来：模式可以换（M-x set-mode），
换过之后显示这个缓冲区的每个窗格都得重新建视图。"
  (let* ((mode (base:buffer-mode buffer))
         (maker (and mode (base:mode-view-maker mode))))
    (if maker
        (funcall maker buffer)
        (make-instance 'fundamental-syntax:view :buffer buffer))))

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
