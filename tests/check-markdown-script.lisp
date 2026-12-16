;;; 正文上下标：Markdown 用原始 HTML 的 <sup>/<sub> 承载 :SCRIPT 属性。
;;;   sbcl --non-interactive --load tests/check-markdown-script.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../../eikonal/dev/bootstrap.lisp" *load-truename*))

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *repo-directory*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(asdf:load-asd (merge-pathnames "eikonal.markdown.asd" *repo-directory*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.markdown" :silent t))

(load (merge-pathnames "test-support.lisp" *tests-directory*))

(defun run-script-runs (markdown)
  (eikonal.markdown::markdown-md-inline markdown))

(defun run-script-of (run)
  (getf run :script))

(check "H<sub>2</sub>O 解析出下标 run"
       (let ((runs (run-script-runs "H<sub>2</sub>O")))
         (and (find "2" runs :key (lambda (run) (getf run :text))
                    :test #'string=)
              (eq :sub (run-script-of
                        (find "2" runs :key (lambda (run) (getf run :text))
                              :test #'string=))))))

(check "x<sup>2</sup> 解析出上标 run"
       (let ((runs (run-script-runs "x<sup>2</sup>")))
         (and (find "2" runs :key (lambda (run) (getf run :text))
                    :test #'string=)
              (eq :super (run-script-of
                          (find "2" runs :key (lambda (run) (getf run :text))
                                :test #'string=))))))

(check "上下标没有闭合标签时保留成普通文本"
       (let ((runs (run-script-runs "<sup>2")))
         (and (= 1 (length runs))
              (string= "<sup>2" (getf (first runs) :text))
              (null (getf (first runs) :script)))))

(check "Markdown run 转成文档 text-run 时保留 :SCRIPT"
       (let* ((runs (run-script-runs "x<sup>2</sup>"))
              (nodes (eikonal.markdown::markdown-run-nodes runs))
              (node (find "2" nodes :key #'eikonal.document:node-text
                          :test #'string=)))
         (and node (eq :super (getf (eikonal.document:node-attributes node)
                                    :script)))))

(check "文档 text-run 的 :SCRIPT 写回 Markdown"
       (let ((nodes (list (eikonal.document:make-text-run "x")
                          (eikonal.document:make-text-run
                           "2" :attributes '(:script :super)))))
         (and (string= "x<sup>2</sup>"
                       (eikonal.markdown::tree-inline-markdown
                        nodes :canonical t))
              (string= "x<sup>2</sup>"
                       (eikonal.markdown::tree-inline-markdown nodes)))))

(let ((canonical (eikonal.markdown:markdown-canonical-serialize
                  (format nil "H<sub>2</sub>O and x<sup>2</sup>~%"))))
  (check "canonical 写回 <sub>/<sup>"
         (and (search "<sub>2</sub>" canonical)
              (search "<sup>2</sup>" canonical))
         canonical)
  (check "上下标文档 shape 往返"
         (eikonal.markdown:markdown-canonical-fixed-point-p
          (format nil "H<sub>2</sub>O and x<sup>2</sup>~%"))))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ MARKDOWN-SCRIPT-OK~%")
           (finish-output)
           (uiop:quit 0))
    (progn (format t "~&@@@ MARKDOWN-SCRIPT-FAILED~%")
           (finish-output)
           (uiop:quit 1)))
