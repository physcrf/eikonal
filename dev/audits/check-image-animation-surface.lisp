;;; 审计：APNG 在真实 document surface 上自动播放（P5）。
;;;
;;;   sbcl --non-interactive --load check-image-animation-surface.lisp
;;;
;;; 开一个 document-editor，里面放 APNG；surface 第一次显示会异步解码，然后
;;; 动画时钟应把帧从 0 推到 1，并且窗格的动画对象表和下一拍都还在。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.image" :silent t)
  (ql:quickload "eikonal.clim.bitmaps" :silent t))

(defparameter *fixture*
  (merge-pathnames "eikonal.image/tests/fixtures/big.png" (truename *workspace*)))

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defun close-frame (frame)
  (ignore-errors (eikonal.clim:frame-exit frame))
  (let ((process (ignore-errors (eikonal.clim::frame-process frame))))
    (when process
      (loop repeat 200
            while (bordeaux-threads:thread-alive-p process)
            do (sleep 0.01))))
  (sleep 0.05))

(let* ((image (eikonal.image:make-image (namestring *fixture*)))
       (document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "APNG ")
                               (eikonal.document:make-inline-object image))))
       (session (eikonal.base:make-document-session document :mode nil))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let ((pane (wait-until
                    (lambda ()
                      (let ((pane (eikonal.editor.base:document-surface-pane-of-frame
                                   frame)))
                        (and pane
                             (plusp (eikonal.editor.base:document-surface-content-height
                                     pane))
                             pane))))))
         (check "document surface 建好并显示 APNG" (not (null pane)))
         (check "surface 的 session 就是传入的 session"
                (eq (eikonal.editor.base:document-surface-session pane) session))
         ;; 第一次显示是异步占位；等后台解码/重画把动画对象登记进来。
         (check "动画对象登记进 surface"
                (wait-until
                 (lambda ()
                   (not (null (eikonal.editor.base::document-surface-animation-objects
                               pane))))
                 :seconds 10))
         (check "surface 排了下一拍"
                (wait-until
                 (lambda ()
                   (eikonal.editor.base::document-surface-animation-pending-p pane))
                 :seconds 5))
         (check "异步解码完成后 animated-p"
                (wait-until
                 (lambda () (eikonal.image:image-object-animated-p image))
                 :seconds 10))
         (let ((before (eikonal.image:image-object-animation-frame-index image)))
           (check "动画时钟把帧推进"
                  (wait-until
                   (lambda ()
                     (let ((now (eikonal.image:image-object-animation-frame-index
                                 image)))
                       (and now (/= before now))))
                   :seconds 5)
                  (format nil "before=~a after=~a"
                          before
                          (eikonal.image:image-object-animation-frame-index image))))
         (check "播放中的动画仍有下一帧"
                (let ((delay (eikonal.image:image-object-animation-next-delay image)))
                  (and delay (plusp delay)))))
    (close-frame frame)))

;;; 独立 document window 走另一条 display 路径，也要自动播放。
(let* ((image (eikonal.image:make-image (namestring *fixture*)))
       (document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "APNG ")
                               (eikonal.document:make-inline-object image))))
       (frame (eikonal.api:open-document-window document :title "APNG audit")))
  (unwind-protect
       (let ((pane (wait-until
                    (lambda ()
                      (let ((pane (eikonal.editor.base::document-window-document-pane
                                   frame)))
                        (and pane
                             (plusp (eikonal.editor.base::document-window-pane-content-height
                                     pane))
                             pane))))))
         (check "document window 建好并显示 APNG" (not (null pane)))
         (check "动画对象登记进 document window"
                (wait-until
                 (lambda ()
                   (not (null
                         (eikonal.editor.base::document-window-pane-animation-objects
                          pane))))
                 :seconds 10))
         (check "document window 排了下一拍"
                (wait-until
                 (lambda ()
                   (eikonal.editor.base::document-window-pane-animation-pending-p pane))
                 :seconds 5))
         (check "document window 的动画时钟推进"
                (wait-until
                 (lambda ()
                   (let ((index (eikonal.image:image-object-animation-frame-index
                                 image)))
                     (and index (plusp index))))
                 :seconds 5)))
    (close-frame frame)))

(unless (report-audit :label "APNG surface 播放检查") (uiop:quit 1))
(format t "~&@@@ IMAGE-ANIMATION-SURFACE-OK~%")
(finish-output)
