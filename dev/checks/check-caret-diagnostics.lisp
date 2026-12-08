(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))
(load (merge-pathnames "support.lisp" *load-truename*))

(defun description (document position)
  (eikonal.editor.surface:document-caret-description document position))

;; 块内叶节点：描述必须带 path，而不是只看根层 index。
(let* ((block (eikonal.document:make-block
               :paragraph
               (list (eikonal.document:make-text-run "a")
                     (eikonal.document:make-text-run "bc"))))
       (document (eikonal.base:make-tree-document :nodes (list block)))
       (position (eikonal.document:make-document-position-path #(0 1) 1)))
  (check "块内光标描述带 path"
         (string= "0.1:1 text" (description document position))
         (description document position))
  (check "块内光标节点是叶 text-run"
         (let ((node (eikonal.document:document-node-at-path
                      document (eikonal.document:document-position-path position))))
           (and node (eq (eikonal.document:node-kind node) :text)
                (string= "bc" (eikonal.document:node-text node))))))

;; 173 个节点的页：描述仍只读路径，不扫全篇。
(let* ((nodes (loop for i below 173
                    collect (eikonal.document:make-text-run
                             (format nil "line-~d" i))))
       (document (eikonal.base:make-tree-document :nodes nodes))
       (position (eikonal.document:make-document-position 172 3)))
  (check "173 节点页的光标描述"
         (string= "172:3 text" (description document position))
         (description document position)))

;; where-is 的命令表扫描不应超过 5s（探针只测不判定原因的慢路径）。
(let ((start (get-internal-real-time)))
  (let ((bindings (eikonal.editor.base::help-command-bindings
                   'eikonal.editor.surface:com-document-editor-backspace)))
    (declare (ignore bindings)))
  (let ((ms (round (* 1000 (/ (- (get-internal-real-time) start)
                              internal-time-units-per-second)))))
    (check "where-is 绑定扫描 < 5000ms" (< ms 5000) (format nil "~dms" ms))
    (format t "~&~~ where-is bindings ~dms~%" ms)))

(report-audit :label "光标诊断")
