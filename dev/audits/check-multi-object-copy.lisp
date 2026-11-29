;;; 审计：跨多个 inline object 的混合选区复制（P4 多父选区）。
;;;
;;;   sbcl --non-interactive --load check-multi-object-copy.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defun formula-with (a b)
  (eikonal.math:make-math-formula
   (eikonal.math:seq (eikonal.math:text a) (eikonal.math:text b))
   :style :inline))

(defun internal-position (index path offset)
  (eikonal.document:make-document-position
   index 0 (eikonal.math::formula-internal-coordinate path offset)))

(let* ((f1 (formula-with "aa" "bb"))
       (f2 (formula-with "cc" "dd"))
       (document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-inline-object f1)
                               (eikonal.document:make-text-run "-")
                               (eikonal.document:make-inline-object f2))))
       (start (internal-position 0 '(0) 1))
       (end (internal-position 2 '(0) 1))
       (fragment (eikonal.editor.base::document-copy-fragment-for-range
                  document
                  (eikonal.document:make-document-range start end)))
       (nodes (eikonal.document:document-fragment-nodes fragment)))
  (check "跨两个公式的复制保留中间文本"
         (equal '("a" "-" "c")
                (mapcar #'eikonal.document:node-text nodes))
         (mapcar #'eikonal.document:node-text nodes))
  (check "结果都是文本节点"
         (every (lambda (node) (eq (eikonal.document:node-kind node) :text)) nodes)
         (mapcar #'eikonal.document:node-kind nodes)))

;;; 起点在公式、终点在普通文本：仍按两个端点裁剪。
(let* ((f1 (formula-with "aa" "bb"))
       (document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-inline-object f1)
                               (eikonal.document:make-text-run "tail"))))
       (fragment (eikonal.editor.base::document-copy-fragment-for-range
                  document
                  (eikonal.document:make-document-range
                   (internal-position 0 '(1) 0)
                   (eikonal.document:make-document-position 1 2)))))
  (check "公式 + 普通文本的混合复制"
         (equal '("bb" "ta")
                (mapcar #'eikonal.document:node-text
                        (eikonal.document:document-fragment-nodes fragment)))
         (mapcar #'eikonal.document:node-text
                 (eikonal.document:document-fragment-nodes fragment))))

;;; 显示公式在块里（真正的数学环境）：对象盒不是行的直接孩子。
;;; 过去命中只扫 LINE-BOX-BOXES，点/拖都碰不到它；复制 nested path 又给空 fragment。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:sup (eikonal.math:var "x") 2)
                                   #\= (eikonal.math:var "z"))
                 :style :display))
       (document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "before ")
                               (eikonal.document:make-block
                                :equation
                                (list (eikonal.document:make-inline-object formula)))
                               (eikonal.document:make-text-run " after")))))
  (eikonal.clim.raster-image:with-output-to-rgba-pattern
      (stream :width 500 :height 200)
    (let* ((metrics (eikonal.editor.api:make-clim-metrics stream))
           (layout (eikonal.typesetting:typeset-document
                    document metrics :width 500))
           (found nil))
      (eikonal.typesetting:map-box-tree
       layout
       (lambda (box x y line)
         (declare (ignore line))
         (when (and (not found)
                    (typep box 'eikonal.editor.api:typeset-object-box))
           (setf found (list box x y)))))
      (check "块里的显示公式有对象盒" (not (null found)) (format nil "~s" found))
      (when found
        (destructuring-bind (box x y) found
          (let ((cx (+ x (/ (eikonal.typesetting:box-width box) 2)))
                (cy (+ y (/ (eikonal.typesetting:box-height box) 2))))
            (multiple-value-bind (hit hit-object index path)
                (eikonal.editor.base::document-surface-object-box-at-pixel
                 layout cx cy document)
              (declare (ignore index))
              (check "块里的显示公式能被命中"
                     (and hit (eq hit-object formula))
                     (format nil "hit=~s object=~s" hit hit-object))
              (check "显示公式的命中带文档路径" (equalp path #(1 0))
                     (format nil "path=~s" path))
              (let* ((start (eikonal.document:make-document-position-path path 0))
                     (after (copy-seq path))
                     (_ (incf (aref after (1- (length after)))))
                     (end (eikonal.document:make-document-position-path after 0))
                     (fragment (eikonal.editor.base::document-copy-fragment-for-range
                                document
                                (eikonal.document:make-document-range start end)))
                     (nodes (eikonal.document:document-fragment-nodes fragment)))
                (declare (ignore _))
                (check "显示公式整个节点的复制不是空 fragment"
                       (and (= 1 (length nodes))
                            (eq (eikonal.document:node-kind (first nodes))
                                :inline-object))
                       (format nil "~s" (mapcar #'eikonal.document:node-kind nodes)))))))))))

(report-audit :label "多对象混合复制")
(unless (eq :ok (report-audit :label "多对象混合复制"))
  (uiop:quit 1))
(format t "~&@@@ MULTI-OBJECT-COPY-OK~%")
(finish-output)
