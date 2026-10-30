;;; 审计：包列表的只读 document session（roadmap Phase G）。
;;;
;;;   * M-x package-menu-document 开 document-editor，不再是普通行视图；
;;;   * session 只读、read-only-document-mode、package-document-table；
;;;   * 行级标记命令仍作用于同一个 *Packages* 缓冲区；
;;;   * 只读编辑被拒绝。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-package-document.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.package" :silent t))

(defun wait-until (predicate &key (seconds 15))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defun close-frame (frame)
  (ignore-errors (eikonal.clim:frame-exit frame)))

(let ((frame nil))
  (unwind-protect
       (progn
         (setf frame (eikonal.editor.base::package-menu-show nil))
         (check "包列表能开成 document session"
                (typep frame 'eikonal.editor.base::document-editor))
         (wait-until (lambda ()
                       (let ((pane (eikonal.editor.base:document-surface-pane-of-frame
                                    frame)))
                         (and pane
                              (plusp
                               (eikonal.editor.base:document-surface-content-height
                                pane))))))
         (let* ((pane (eikonal.editor.base:document-surface-pane-of-frame frame))
                (session (and pane
                              (eikonal.editor.base:document-surface-session pane)))
                (document (and session
                               (eikonal.base:session-document session))))
           (check "包列表 session 是只读"
                  (eikonal.base:session-read-only-p session))
           ;; T8d：只读 session 现在用**缓冲区自己的模式**（这样 help/q 一类的模式按键
           ;; 才生效）；只读性看 session 标志，模式允许 package-mode 或只读模式。
           (check "包列表 session 用只读模式（缓冲区自己的模式）"
                  (or (eq (eikonal.base:session-mode session)
                          (eikonal.base:find-mode "read-only-document-mode"))
                      (eq (eikonal.base:session-mode session)
                          (eikonal.base:find-mode "package-menu-mode")))
                  (format nil "mode=~s~%"
                          (ignore-errors
                            (eikonal.base:mode-name
                             (eikonal.base:session-mode session)))))
           (check "包列表 frame 用 package-document-table"
                  (eq (eikonal.clim:frame-command-table frame)
                      'eikonal.editor.base::package-document-table))
           (check "包列表 document 有表头"
                  (search "Name"
                          (eikonal.document:document-plain-text document)))
           (check "包列表 session 指向 *Packages* 缓冲区"
                  (and (typep document 'eikonal.base:buffer)
                       (search "Packages"
                               (eikonal.esclados.utils:name document))))
           (check "只读包列表拒绝编辑"
                  (handler-case
                      (progn
                        (eikonal.base:session-edit
                         session :insert-text
                         :range (eikonal.document:make-document-range
                                 (eikonal.document:make-document-position 0 0)
                                 (eikonal.document:make-document-position 0 0))
                         :nodes "X")
                        nil)
                    (eikonal.base:document-operation-not-allowed () t)))
           ;; 行级命令仍能读同一个缓冲区的包名（表头行给 NIL）。
           (check "表头行不是包"
                  (null (eikonal.editor.base::package-menu-document-current-name
                         frame)))))
    (when frame (close-frame frame))
    (sleep 0.5)))

(unless (report-audit :label "包列表 document 检查")
  (uiop:quit 1))
