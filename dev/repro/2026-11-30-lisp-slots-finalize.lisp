;;; 现象：lisp-slots 对未 finalize 的类（如 text-buffer）只给 COUNT 0。
;;; 复现：platform-lisp-slots "text-buffer"。
;;; 期望：至少有 %read-only-p 等槽；修复：先 SB-MOP:FINALIZE-INHERITANCE。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "scenario.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(eikonal.repro:with-editor-scenario (:name "lisp-slots-finalize")
  (let* ((row (eikonal.editor.platform:platform-lisp-slots "text-buffer"))
         (slots (getf row :slots)))
    (eikonal.repro:check 'slot-count
                         (and slots (>= (length slots) 10))
                         (format nil "count=~a slots=~a"
                                 (getf row :count) (length slots)))
    (eikonal.repro:check 'read-only-slot
                         (find "%read-only-p" slots
                               :key (lambda (slot) (getf slot :name))
                               :test #'string=)
                         "缺少 %read-only-p")))
