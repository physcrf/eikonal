;;; 审计：EL1 第二道守卫 —— 单段过大拒绝，多段 20MB 仍可编辑。
;;;
;;;   sbcl --non-interactive --load check-eikon-element-guard.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.eikon.generic"))

(defparameter *dir* (merge-pathnames "_eikon-element-guard/" (uiop:getcwd)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defun write-page (name nodes)
  (let* ((path (merge-pathnames name *dir*))
         (document (eikonal.eikon:make-eikon-document :nodes nodes :path path)))
    (eikonal.eikon:eikon-document-save document path)
    path))

(defparameter *single*
  (write-page "single.eikon"
              (list (eikonal.editor.api:make-text-run
                     (make-string (* 20 1024 1024) :initial-element #\x)))))
(defparameter *many*
  (write-page "many.eikon"
              (loop repeat 20000
                    collect (eikonal.editor.api:make-block
                             :paragraph
                             (list (eikonal.editor.api:make-text-run
                                    (make-string 1000 :initial-element #\x)))))))

(handler-case
    (progn (eikonal.file-io:tree-document-load *single*)
           (check "20MB 单段被元素守卫拒绝" nil))
  (eikonal.base:document-too-complex (condition)
    (check "20MB 单段被元素守卫拒绝" t)
    (check "条件带最长单段与上限"
           (and (> (eikonal.base:document-too-complex-max-text condition)
                   (* 16 1024 1024))
                (= (eikonal.base:document-too-complex-limit-text condition)
                   (* 16 1024 1024)))
           (format nil "max=~d limit=~d"
                   (eikonal.base:document-too-complex-max-text condition)
                   (eikonal.base:document-too-complex-limit-text condition)))))

(let* ((start (get-internal-real-time))
       (document (eikonal.file-io:tree-document-load *many*))
       (elapsed (/ (* 1000.0 (- (get-internal-real-time) start))
                   internal-time-units-per-second)))
  (check "20MB / 20000 段仍可编辑载入" (typep document 'eikonal.eikon:eikon-document))
  (check "多段 20MB 载入 <5s" (< elapsed 5000.0)
         (format nil "~,1fms" elapsed))
  (check "多段文档节点数正确"
         (= 20000 (eikonal.document:document-node-count document))))

(ignore-errors (uiop:delete-directory-tree *dir* :validate t))
(unless (report-audit :label "元素守卫")
  (uiop:quit 1))
