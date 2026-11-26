;;; 审计：顶栏身份菜单（2026-11-27）。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.editor"))

(let* ((items (eikonal.editor.base::ai-status-persona-menu-items))
       (values (loop for item in items collect (getf (rest item) :value)))
       (labels (mapcar #'first items)))
  (check "身份菜单第一项是 auto"
         (and (string= (first labels) "auto（按页面）")
              (eq (first values) :auto)))
  (check "身份菜单覆盖全部登记身份"
         (and (= (length items) (length (eikonal.chat:chat-persona-names)))
              (loop for name in (rest (eikonal.chat:chat-persona-names))
                    for key = (eikonal.chat:chat-persona-from-name name)
                    always (member key values))))
  (check "身份菜单标签不重复"
         (= (length labels) (length (remove-duplicates labels :test #'string=))))
  (check "身份 piece 可携带 presentation"
         (let ((piece (eikonal.editor.base::make-ai-status-piece
                       "Lisp master" eikonal.clim:+gray20+
                       :presentation 'ai-status-identity)))
           (eq (eikonal.editor.base::ai-status-piece-presentation piece)
               'ai-status-identity))))

(report-audit :label "身份菜单检查")
