;;; G6a/G6b：整文档 canonical writer 的语料审计（影子路径，不切换写路径）。
;;;   sbcl --non-interactive --load code/markdown/tests/check-markdown-canonical.lisp
;;;
;;; 对语料做两件事：
;;;   1. SHAPE 往返：parse(text) 的语义 shape == parse(canonical(text)) 的 shape；
;;;   2. canonical 固定点：canonical(canonical(text)) == canonical(text)。
(cl:in-package #:cl-user)

(load (merge-pathnames "../../../dev/bootstrap.lisp" *load-truename*))

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *repo-directory*
  (uiop:pathname-parent-directory-pathname *tests-directory*))
(defparameter *eikonal-directory*
  (uiop:pathname-parent-directory-pathname
   (uiop:pathname-parent-directory-pathname *repo-directory*)))
(defparameter *workspace*
  (uiop:pathname-parent-directory-pathname *eikonal-directory*))

(asdf:load-asd (merge-pathnames "eikonal.markdown.asd" *repo-directory*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.markdown" :silent t))

(load (merge-pathnames "test-support.lisp"
                            (uiop:pathname-directory-pathname *load-truename*)))

(defun corpus-files ()
  (remove-duplicates
   (append
    (directory (merge-pathnames "*.md" *repo-directory*))
    (directory (merge-pathnames "documentation/*.md" *eikonal-directory*))
    (directory (merge-pathnames "documentation/**/*.md" *eikonal-directory*))
    (directory (merge-pathnames "archive/*.md"
                                (merge-pathnames "documentation/" *eikonal-directory*)))
    (directory (merge-pathnames "*/docs/*.md" *workspace*)))
   :test #'equal))

(let ((files (corpus-files))
      (shape-bad '())
      (fixed-bad '()))
  (check "canonical 语料非空" (plusp (length files)) (length files))
  (dolist (path files)
    (let* ((text (uiop:read-file-string path))
           (canonical (eikonal.markdown:markdown-canonical-serialize text)))
      (unless (equal (eikonal.markdown:markdown-canonical-shape text)
                     (eikonal.markdown:markdown-canonical-shape canonical))
        (push path shape-bad))
      (unless (string= canonical
                       (eikonal.markdown:markdown-canonical-serialize canonical))
        (push path fixed-bad))))
  (check "语料 canonical shape 往返" (null shape-bad)
         (format nil "~d/~d 失败 ~{~a~^, ~}"
                 (length shape-bad) (length files)
                 (mapcar #'file-namestring (subseq shape-bad 0 (min 5 (length shape-bad))))))
  (check "canonical 是固定点" (null fixed-bad)
         (format nil "~d/~d 失败 ~{~a~^, ~}"
                 (length fixed-bad) (length files)
                 (mapcar #'file-namestring (subseq fixed-bad 0 (min 5 (length fixed-bad)))))))

(let ((front (format nil "---~%title: X~%tags: [a, b]~%---~%~%# H~%")))
  (check "frontmatter 解析成 :unknown 块"
         (eq (getf (first (eikonal.markdown:markdown-blocks front)) :kind)
             :unknown))
  (check "frontmatter 语义 shape 往返"
         (equal (eikonal.markdown:markdown-canonical-shape front)
                (eikonal.markdown:markdown-canonical-shape
                 (eikonal.markdown:markdown-canonical-serialize front))))
  (check "frontmatter canonical 固定点"
         (eikonal.markdown:markdown-canonical-fixed-point-p front))
  (check "frontmatter 在 profile 里是 :preserve"
         (eikonal.markdown:markdown-block-preserved-p :unknown))
  (check "heading 在 profile 里是 :supported"
         (eikonal.markdown:markdown-block-supported-p :heading))
  (let ((block (first (eikonal.markdown:markdown-blocks front))))
    (check "unknown 块通过 representable 检查（保留而非丢弃）"
           (eq (eikonal.markdown:markdown-check-block-representable block)
               block))))

(let* ((doc (eikonal.markdown:make-markdown-tree-document
             (format nil "* a~%* b~%")))
       (written (with-output-to-string (out)
                  (eikonal.markdown::markdown-tree-write doc out))))
  (check "文件写路径用 canonical（bullet 统一成 -）"
         (string= written (format nil "- a~%- b~%"))
         written)
  (check "文件写路径保持 shape 相等"
         (equal (eikonal.markdown:markdown-canonical-shape
                 (format nil "* a~%* b~%"))
                (eikonal.markdown:markdown-canonical-shape written))))

(let ((text (format nil "**bold~%continues** end~%")))
  (let ((canonical (eikonal.markdown:markdown-canonical-serialize text)))
    (check "跨行 bold 不被转义"
           (and (search "**bold" canonical)
                (not (search "\\*\\*" canonical)))
           canonical)))

(let ((text "> quote\n\n- a\n  - b\n\n| x | y |\n| --- | --- |\n| 1 | 2 |\n"))
  (check "嵌套列表/引用/表格 shape 往返"
         (equal (eikonal.markdown:markdown-canonical-shape text)
                (eikonal.markdown:markdown-canonical-shape
                 (eikonal.markdown:markdown-canonical-serialize text))))
  (check "canonical 固定点（小样本）"
         (eikonal.markdown:markdown-canonical-fixed-point-p text)))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ MARKDOWN-CANONICAL-OK~%")
           (finish-output)
           (uiop:quit 0))
    (progn (format t "~&@@@ MARKDOWN-CANONICAL-FAILED~%")
           (finish-output)
           (uiop:quit 1)))
