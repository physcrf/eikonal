;;; IMG-R5：figure/LaTeX 接受 SVG/PDF/DSL image-object，并生成 assets。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))
(load (merge-pathnames "../../../dev/bootstrap.lisp" *tests-directory*))
(load (merge-pathnames "test-support.lisp" *tests-directory*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.eikon" :silent t)
  (asdf:load-system "eikonal.math")
  (asdf:load-system "eikonal.image")
  (asdf:load-system "eikonal.export/latex")
  (ql:quickload "eikonal.pdf" :silent t))

(defparameter *dir* (merge-pathnames "eikonal-image-export-test/"
                                     (uiop:temporary-directory)))
; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
(ignore-errors (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defun write-file (path content)
  (ensure-directories-exist path)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (write-string content out))
  path)

(defun read-file (path)
  (with-open-file (in path :external-format :utf-8)
    (let ((text (make-string (file-length in))))
      (subseq text 0 (read-sequence text in)))))

(defun count-substring (needle haystack)
  (loop with start = 0
        for position = (search needle haystack :start2 start)
        while position
        do (setf start (+ position (length needle)))
        count 1))

(let* ((svg-path (write-file
                  (merge-pathnames "fig.svg" *dir*)
                  "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"120\" height=\"60\"><rect width=\"120\" height=\"60\" fill=\"#0a0\"/></svg>"))
       (pdf-path (merge-pathnames "paper.pdf" *dir*))
       (pdf-document (eikonal.document:make-text-document
                      (format nil "~{~a~%~}" (loop repeat 80 collect "line"))))
       (pdf-pages (pdf:write-text-pdf pdf-path pdf-document))
       (page (format nil "~s" `(eikonal.page:document
                                (eikonal.eikon:figure ,(namestring svg-path)
                                        :caption "SVG 图" :label "fig:svg")
                                (eikonal.eikon:figure (eikonal.image:image
                                         ,(namestring pdf-path) :page 2)
                                        :caption "PDF 图" :label "fig:pdf")
                                (eikonal.image:image
                                 "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"100\" height=\"50\"><circle cx=\"50\" cy=\"25\" r=\"20\"/></svg>"
                                 :format :svg :width 100)
                                (eikonal.image:drawing
                                 "(drawing :width 200 :height 100 (circle :cx 100 :cy 50 :r 40 :fill \"#eef\"))"
                                 :width 200))))
       (page-path (write-file
                   (merge-pathnames "images.eikon" *dir*)
                   (format nil "(preamble :version 1 :requires (\"eikonal.eikon\" \"eikonal.image\"))~%~a~%"
                           page)))
       (document (eikonal.eikon:eikon-document-load page-path))
       (export-dir (merge-pathnames "out/" *dir*))
       (paths (eikonal.eikon:eikon-export-latex document export-dir
                                                :basename "images"))
       (main (read-file (merge-pathnames "images.tex" export-dir)))
       (assets (merge-pathnames "assets/" export-dir)))
  (declare (ignore pdf-pages))
  (check "导出返回主文件" (and paths (probe-file (merge-pathnames "images.tex" export-dir))))
  (check "figure 仍生成 figure 环境"
         (= 2 (count-substring "\\begin{figure}" main)))
  (check "SVG figure 用 assets 里的 PDF"
         (let ((position (search "\\includegraphics[width=0.8\\linewidth]{assets/" main)))
           (and position
                (search ".pdf}" main :start2 position))))
  (check "PDF figure 带 page=2"
         (search "\\includegraphics[page=2,width=0.8\\linewidth]{assets/" main))
  (check "裸 SVG 图被导出为 includegraphics"
         (search "\\includegraphics[width=100bp]{assets/" main))
  (check "DSL 图被导出并带宽高像素"
         (search "\\includegraphics[width=200bp]{assets/" main))
  (check "assets 目录里有 PDF/PNG 资源"
         (plusp (length (uiop:directory-files assets))))
  (check "导出的 assets 都是非空文件"
         (every (lambda (path) (plusp (with-open-file (in path
                                                        :element-type '(unsigned-byte 8))
                                        (file-length in))))
                (uiop:directory-files assets)))
  ;; 端到端：assets 用相对路径，导出目录里直接编译。
  (when (handler-case
            (progn
              (uiop:run-program '("xelatex" "--version")
                                :output nil :error-output nil
                                :ignore-error-status t)
              t)
          (error () nil))
    (let ((status
            (handler-case
                (progn
                  (uiop:run-program
                   '("xelatex" "-interaction=nonstopmode" "-halt-on-error"
                     "images.tex")
                   :directory (namestring export-dir)
                   :output *standard-output* :error-output *error-output*
                   :ignore-error-status t)
                  t)
              (error () nil))))
      (check "导出目录可直接用 XeLaTeX 编译"
             (and status
                  (probe-file (merge-pathnames "images.pdf" export-dir)))))))

; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
(ignore-errors (uiop:delete-directory-tree *dir* :validate t))

(report-audit :label "image formats 导出检查")
(finish-output)
