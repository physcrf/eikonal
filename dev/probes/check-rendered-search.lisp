;;; CM3 T5：搜索匹配渲染文本（公式/图片的显示投影），命中映射回文档位置。
;;;   sbcl --non-interactive --load dev/probes/check-rendered-search.lisp
(cl:in-package #:cl-user)
(defparameter *failures* 0)
(defun check (name condition &optional detail)
  (if condition (format t "~&@@@ 通过 ~a~%" name)
      (progn (incf *failures*) (format t "~&@@@ 失败 ~a~@[（~a）~]~%" name detail))))

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning)) (ql:quickload "eikonal.editor" :silent t))

(defclass probe-object ()
  ((plain :initarg :plain :reader probe-plain)
   (display :initarg :display :reader probe-display)))
(defmethod eikonal.document:document-object-plain-text ((o probe-object)) (probe-plain o))
(defmethod eikonal.document:document-object-display-text ((o probe-object)) (probe-display o))

(let* ((document (eikonal.base:make-tree-document
                  :nodes (list (eikonal.document:make-text-run "see ")
                               (eikonal.document:make-inline-object
                                (make-instance 'probe-object :plain "" :display "$G$"))
                               (eikonal.document:make-text-run " end"))))
       (data (eikonal.editor.base::%isearch-rendered-data document)))
  (check "渲染文本包含公式显示文本"
         (equal "see $G$ end" (second data))
         (second data))
  (check "plain 文本不包含公式"
         (equal "see  end" (eikonal.document:document-plain-text document)))
  (let* ((offset (eikonal.editor.base::isearch-rendered-search-forward
                  data "$G$" 0))
         (starts (third data))
         (ends (fourth data))
         (start-position (and offset (aref starts offset)))
         (end-position (and offset (aref ends (+ offset 2)))))
    (check "正向搜索命中公式（渲染偏移 4）" (= 4 offset) offset)
    (check "命中起点映射到对象位置"
           (eikonal.document:position=
            start-position
            (eikonal.document:make-document-position 1 0)))
    (check "命中终点映射到对象之后"
           (eikonal.document:position=
            end-position
            (eikonal.document:make-document-position 2 0))))
  (check "反向搜索命中同一处"
         (= 4 (eikonal.editor.base::isearch-rendered-search-backward
               data "$G$" (length (second data)))))
  (check "从文档位置反查渲染偏移"
         (= 4 (eikonal.editor.base::%isearch-rendered-offset-for-position
               data (eikonal.document:make-document-position 1 0)))))

(format t "~&@@@ rendered search 探针：失败 ~d~%" *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
