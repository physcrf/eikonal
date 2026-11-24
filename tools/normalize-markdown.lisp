;;; G6f 批量归一化工具：对给定目录下的 .md 做 canonical 输出。
;;;   sbcl --non-interactive --load tools/normalize-markdown.lisp -- <dir>... [--write]
;;; 默认只报告会改多少文件；--write 才写回。
(cl:in-package #:cl-user)
(load (merge-pathnames "../../eikonal/dev/bootstrap.lisp" *load-truename*))
(asdf:load-asd (merge-pathnames "../eikonal.markdown.asd" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.markdown" :silent t))

(defun directory-markdown-files (directory)
  (directory (merge-pathnames "**/*.md" (uiop:ensure-directory-pathname directory))))

(let* ((args (rest (member "--" sb-ext:*posix-argv* :test #'string=)))
       (write-p (member "--write" args :test #'string=))
       (roots (remove "--write" args :test #'string=))
       (files (remove-duplicates
               (loop for root in roots
                     append (directory-markdown-files root))
               :test #'equal))
       (changed '()))
  (format t "~&canonical normalize ~d files~%" (length files))
  (dolist (path files)
    (let* ((text (uiop:read-file-string path))
           (canonical (eikonal.markdown:markdown-canonical-serialize text)))
      (unless (string= text canonical)
        (push path changed)
        (when write-p
          (with-open-file (out path :direction :output :if-exists :supersede
                                    :external-format :utf-8)
            (write-string canonical out)
            (terpri out))))))
  (format t "~&changed ~d~%" (length changed))
  (dolist (path (subseq changed 0 (min 20 (length changed))))
    (format t "  ~a~%" path))
  (finish-output)
  (uiop:quit 0))
