;;; v12：包的 frame 入口。
;;;
;;; 从 packages.lisp 拆出来（LF1 ratchet）：那个文件只放 DEFPACKAGE，不该有函数定义。
;;; MAKE-EDITOR-FRAME 是 frame 类名 eikonal.editor.base::eikonal 的公共替代入口。
(cl:in-package #:eikonal.editor.api)

(defun make-editor-frame (&rest initargs)
  "Create an eikonal editor frame; pass INITARGS to MAKE-APPLICATION-FRAME.

This is the package-facing replacement for naming the frame class directly
(`eikonal.editor.base::eikonal`): it is a thin wrapper around
`eikonal.clim:make-application-frame` and copies no initialization logic, so
the frame is built exactly as the editor builds it.  Geometry initargs
(`:left', `:top', `:width', `:height') are forwarded when the backend accepts
them; the caller decides, this function does not pick a size."
  (let ((frame (apply #'eikonal.clim:make-application-frame 'eikonal initargs)))
    ;; TX1.3：frame 的编辑入口绑定到创建它的线程。
    (eikonal.base:note-editor-thread)
    ;; FM1.3：多 frame 焦点路由的 registry；adopt-frame 在不同后端上不一定每次
    ;; 都会为第二个 frame 触发，所以在创建点也登记一次。
    ; swallow-ok: 创建 frame 后登记 UI 通知失败不影响 frame/文档
    (ignore-errors (eikonal.editor.base::note-eikonal-frame frame))
    frame))
