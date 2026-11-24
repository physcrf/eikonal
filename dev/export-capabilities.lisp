;;;; export-capabilities.lisp --- eikonal 侧 capability manifest
;;;;
;;;; SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/export-capabilities.lisp
;;;;
;;;; 从命令登记表导出 `:agent-callable :yes` 的用户命令：名字、safety、approval、
;;;; undo-group。与 harness 的 docs/capabilities.sexp 同形，供跨仓 parity 比较。

(cl:in-package #:cl-user)
(load (merge-pathnames "bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.api" :silent t))

(let* ((all (eikonal.editor.api:platform-commands))
       (rows (sort (remove-if-not
                    (lambda (row)
                      (member (getf row :agent-callable) '(:yes :conditional) :test #'eq))
                    all)
                   #'string< :key (lambda (row) (getf row :name))))
       (root (uiop:pathname-parent-directory-pathname
              (uiop:pathname-directory-pathname *load-truename*)))
       (out (merge-pathnames "documentation/capabilities.sexp" root)))
  (with-open-file (stream out :direction :output :if-exists :supersede)
    (let ((*print-pretty* t) (*print-case* :downcase))
      (prin1 (list :tool_count (length rows)
                   :tools (mapcar (lambda (row)
                                    (list :name (getf row :name)
                                          :kind :command
                                          :safety (getf row :safety)
                                          :approval (getf row :approval)
                                          :undo_group (getf row :undo-group)
                                          :description (getf row :doc)))
                                  rows))
             stream)
      (terpri stream)))
  (format t "~&EIKONAL-CAPABILITIES-EXPORTED ~d -> ~a~%" (length rows) out))
