;;; CLIM 侧的模式支持：显示一个缓冲区时该用哪个视图。
;;;
;;; 模式本身（名字、变量、命令表、视图工厂）在 EIKONAL.BASE 里（code/base/mode.lisp），
;;; 那个文件与界面管理器无关。这里只补核心编辑器要的那一步：建视图之前问一下模式。
;;;
;;; 「切模式」不在这里 —— 它要把已经挂着的视图换掉，那要动窗格和 frame 的视图表，
;;; 属于应用系统，见 code/gui/mcclim-esa/mode.lisp。
(cl:in-package #:eikonal.clim.base)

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
