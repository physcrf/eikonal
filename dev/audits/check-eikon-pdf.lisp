;;; 审计：BK1 P4 / XR1 X5 的 LaTeX → PDF 导出（需要 XeLaTeX + ctex）。
;;;
;;;   sbcl --non-interactive --load check-eikon-pdf.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.eikon.generic")
  (asdf:load-system "eikonal.eikon.book"))

(defparameter *dir* (merge-pathnames "_eikon-pdf/" (uiop:getcwd)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(let* ((document
         (eikonal.eikon:make-eikon-document
          :nodes (list (eikonal.editor.api:make-block
                        :heading (list (eikonal.editor.api:make-text-run "A & B"))
                        :attributes '(:heading-level 1))
                       (eikonal.editor.api:make-text-run "100% & done")
                       (eikonal.editor.api:make-block
                        :paragraph (list (eikonal.editor.api:make-text-run "body")))
                       (eikonal.editor.api:make-block
                        :heading (list (eikonal.editor.api:make-text-run "Section"))
                        :attributes '(:heading-level 2))
                       (eikonal.editor.api:make-block
                        :paragraph (list (eikonal.editor.api:make-text-run "more body")))
                       ;; XR1 X5 end-to-end: a display formula + a CJK reference
                       ;; (式 (1)) must compile, not just appear in the .tex.
                       (eikonal.editor.api:make-inline-object
                        (eikonal.math:make-math-formula
                         (eikonal.math:seq (eikonal.math:var "a") #\= 1)
                         :label "eq/one"))
                       (eikonal.editor.api:make-block
                        :paragraph
                        (list (eikonal.editor.api:make-text-run "See ")
                              (eikonal.editor.api:make-inline-object
                               (eikonal.eikon:cross-reference "eq/one")))))
          :fields '(("eikonal-title" . "PDF Probe")
                    ("eikonal-author" . "Audit"))
          :style (eikonal.eikon:find-eikon-style "book")
          :style-name "book"))
       (pdf (eikonal.eikon:eikon-export-pdf document *dir* :basename "probe")))
  (check "导出生成 PDF 文件" (and pdf (probe-file pdf)))
  (when (and pdf (probe-file pdf))
    (let ((size (with-open-file (in pdf :element-type '(unsigned-byte 8))
                  (file-length in))))
      (check "PDF 非空且带头标记" (> size 1000)
             (format nil "~d 字节" size))
      (let ((head (with-open-file (in pdf :element-type '(unsigned-byte 8))
                    (let ((bytes (make-array 4 :element-type '(unsigned-byte 8))))
                      (read-sequence bytes in)
                      bytes))))
        (check "PDF 头是 %PDF"
               (equalp head #(37 80 68 70))
               (format nil "~s" head)))))
  (check "导出不改文档"
         (not (eikonal.base:tree-document-modified-p document)))
  (check "主 .tex 也在" (probe-file (merge-pathnames "probe.tex" *dir*))))

(ignore-errors (uiop:delete-directory-tree *dir* :validate t))
(unless (report-audit :label "PDF 导出")
  (uiop:quit 1))
(uiop:quit 0)
