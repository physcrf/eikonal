;;; 审计：EDITOR.API 的 frame 入口还能造出 EIKONAL 类。
;;;
;;; 2026-11-29：收 editor.api 死 import 时误删了 #:eikonal（frame.lisp 用），
;;; 结果 smex/eikon/ebib 的 UI 测试都在 MAKE-EDITOR-FRAME 里报
;;; CLASS-NOT-FOUND EIKONAL.EDITOR.API::EIKONAL。这条审计直接验运行时类解析。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(let* ((class-name (find-symbol "EIKONAL" "EIKONAL.EDITOR.BASE"))
       (make-frame (find-symbol "MAKE-EDITOR-FRAME" "EIKONAL.EDITOR.API"))
       (class (and class-name (find-class class-name nil))))
  (check "frame class EIKONAL.EDITOR.BASE:EIKONAL exists"
         (not (null class))
         class-name)
  (check "MAKE-EDITOR-FRAME is exported and bound"
         (and make-frame (fboundp make-frame))
         make-frame)
  (when (and class make-frame)
    (handler-case
        (let ((frame (funcall make-frame)))
          (unwind-protect
               (check "MAKE-EDITOR-FRAME returns the frame class"
                      (typep frame class)
                      (type-of frame))
            (ignore-errors
              (eikonal.clim:disown-frame
               (eikonal.clim:frame-manager frame) frame))))
      (error (condition)
        (check "MAKE-EDITOR-FRAME does not signal" nil condition)))))

(let ((result (report-audit :label "editor.api frame")))
  (unless (eq result :ok) (uiop:quit 1)))
(format t "~&@@@ EDITOR-API-FRAME-OK~%")
(finish-output)
