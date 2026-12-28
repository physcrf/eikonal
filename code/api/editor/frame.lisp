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

(defun %document-surface-panes-for-session (session)
  (let* ((frame eikonal.clim:*application-frame*)
         (panes
           (when (and frame session)
             (let ((candidate-panes
                     (append
                      ; swallow-ok: optional pane enumeration for repaint; a lookup failure just skips that pane list
                      (ignore-errors (eikonal.clim:frame-current-panes frame))
                      ; swallow-ok: optional main-surface lookup for repaint; fallback refresh still runs when no pane is found
                      (list (ignore-errors (frame-main-surface-pane frame))))))
               (remove-duplicates
                (remove-if-not
                 (lambda (pane)
                   (and pane
                        (typep pane 'eikonal.editor.surface:document-surface-pane)
                        ; swallow-ok: this pane's session is optional filtering metadata for repaint
                        (eq (ignore-errors (document-surface-session pane)) session)))
                 candidate-panes)
                :test #'eq)))))
    panes))

(defun refresh-document-surface-for-session (&optional (session (current-document-session)))
  "RD8: after an in-place object/formula edit, incrementally repaint its document surface.

Only panes that show SESSION are touched; the old API path forced every current
pane of the frame to re-record and replay.  The surface's shared edit tail picks
the changed band, keeps the input-queue coalescing (defer while keys are queued)
and falls back to a full refresh only when the band cannot be computed.

Returns T when at least one pane was handled, NIL when no matching pane exists
(callers keep the old forced refresh as a fallback)."
  (let ((session (or session (current-document-session)))
        (panes nil))
    (setf panes (%document-surface-panes-for-session session))
    (dolist (pane panes)
      (eikonal.editor.surface:document-surface-edit-finished pane))
    (and panes t)))

(defun repaint-document-surface-object (object &optional (session (current-document-session)))
  "RD8.2: repaint only OBJECT's box on the document surface showing SESSION.

Focus/structure-cursor changes inside a formula do not change layout; repainting
the formula box plus the caret clears the old internal cursor without replaying
the whole page.  Returns T when a pane showing SESSION was found, NIL otherwise
(callers keep the forced refresh as a fallback)."
  (let* ((session (or session (current-document-session)))
         (panes (%document-surface-panes-for-session session)))
    (dolist (pane panes)
      ; swallow-ok: an object repaint is best-effort; the caller retains the forced-refresh fallback
      (ignore-errors
        (eikonal.editor.surface:document-surface-repaint-inline-object pane object)))
    (and panes t)))
