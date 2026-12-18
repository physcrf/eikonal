;;;; eikonal.export/latex 审计：语义投影经导出 API 走通，不跑 TeX。
(cl:in-package #:common-lisp-user)

(defpackage #:eikonal.export.latex.tests
  (:use #:common-lisp)
  (:local-nicknames
   (#:exp #:eikonal.export))
  (:export
   #:run-latex-export-tests
   #:check
   #:*checks*
   #:*failures*))

(in-package #:eikonal.export.latex.tests)

(defparameter *checks* 0)
(defparameter *failures* 0)

(defparameter *directory*
  (merge-pathnames "eikonal-export-latex-tests/" (uiop:temporary-directory)))

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun check-equal (name actual expected)
  (check name (equal actual expected)
         (unless (equal actual expected)
           (format nil "得到 ~s，期望 ~s" actual expected))))

(defun write-page (name text)
  (ensure-directories-exist *directory*)
  (let ((pathname (merge-pathnames name *directory*)))
    (with-open-file (stream pathname :direction :output :if-exists :supersede
                                      :if-does-not-exist :create
                                      :external-format :utf-8)
      (write-string text stream))
    pathname))

(defun read-text (pathname)
  (uiop:read-file-string pathname :external-format :utf-8))

(defun run-latex-export-tests ()
  (setf *checks* 0 *failures* 0)
  (format t "~&=== eikonal.export/latex tests ===~%")
  (let* ((page (write-page
                "chapter.eikon"
                (with-output-to-string (out)
                  (format out "(preamble :version 1 :requires ())~%")
                  (format out "(document~%")
                  (format out "  (block :heading (list ~s) :attributes (list :heading-level 1))~%"
                          "EX1 LaTeX")
                  (format out "  (block :paragraph (list ~s))~%"
                          "A & B 100% #1")
                  (format out ")~%"))))
         (document (eikonal.eikon:eikon-document-load page))
         (paths (exp:export-document document *directory*
                                     :format :latex :basename "api")))
    (check "LaTeX 导出返回 .tex 路径" (and paths (plusp (length paths))))
    (let* ((main (merge-pathnames "api.tex" *directory*))
           (text (and (probe-file main) (read-text main))))
      (check "主文件存在" (probe-file main))
      (check "有 documentclass" (and text (search "\\documentclass{" text)))
      (check "有 document 环境"
             (and text (search "\\begin{document}" text)
                  (search "\\end{document}" text)))
      (check "标题进入 .tex" (and text (search "EX1 LaTeX" text)))
      (check "LaTeX 特殊字符被转义"
             (and text (search "A \\& B 100\\% \\#1" text)))
      (check "没有 Lisp 注释泄漏（;;;）"
             (null (search ";;;" text)))
      (check "不运行 TeX：没有 .pdf/.aux/.log"
             (not (some (lambda (type)
                          (probe-file (merge-pathnames (format nil "api.~a" type)
                                                       *directory*)))
                        '("pdf" "aux" "log"))))
      (check "源码不含孤立的分号（页面文本里的分号照常保留）"
             (or (null text)
                 (= 0 (count #\; (remove-lisp-comments text)))))))
  ;; 单页 API 明确拒绝 LaTeX：它是整文档格式
  (check "backend-page 拒绝 LaTeX"
         (handler-case
             (progn (exp:backend-page
                     (exp:find-export-backend :latex)
                     (exp:make-page)
                     (merge-pathnames "nope.tex" *directory*))
                    nil)
           (exp:export-latex-error () t)))
  ;; 正文上下标：核心 model 的 :SCRIPT 属性导出成文本模式命令。
  (check "正文上标导出 \\textsuperscript"
         (string= "\\textsuperscript{2}"
                  (eikonal.eikon::eikon-latex-inline-text
                   (eikonal.document:make-text-run
                    "2" :attributes '(:script :super)))))
  (check "正文下标导出 \\textsubscript"
         (string= "\\textsubscript{i}"
                  (eikonal.eikon::eikon-latex-inline-text
                   (eikonal.document:make-text-run
                    "i" :attributes '(:script :sub)))))
  ;; DE1.4/EX1: provider-owned block export hook.
  (let* ((page (write-page
                "custom-block.eikon"
                (with-output-to-string (out)
                  (format out "(preamble :version 1 :requires ())~%")
                  (format out "(document~%")
                  (format out "  (block :theorem (list ~s) :attributes '())~%"
                          "Statement")
                  (format out ")~%"))))
         (document (eikonal.eikon:eikon-document-load page)))
    (eikonal.eikon:register-eikon-block-exporter
     :latex :theorem
     (lambda (out node book-p)
       (format out "\\begin{customtheorem}~%")
       (write-string
        (eikonal.eikon:eikon-latex-blocks
         (coerce (eikonal.document:node-children node) 'list)
         book-p)
        out)
       (format out "~%\\end{customtheorem}~%")))
    (unwind-protect
         (let ((text (progn
                       (exp:export-document document *directory*
                                            :format :latex
                                            :basename "customblock")
                       (read-text (merge-pathnames "customblock.tex"
                                                   *directory*)))))
           (check "自定义 block kind 调用登记的 LaTeX 导出器"
                  (and (search "\\begin{customtheorem}" text)
                       (search "Statement" text)
                       (search "\\end{customtheorem}" text))))
      (eikonal.eikon:unregister-eikon-block-exporter :latex :theorem))
    (check "注销导出器后没有残留登记"
           (null (eikonal.eikon:find-eikon-block-exporter
                  :latex :theorem)))
    (let ((text (progn
                  (exp:export-document document *directory*
                                       :format :latex
                                       :basename "customblock-fallback")
                  (read-text (merge-pathnames "customblock-fallback.tex"
                                              *directory*)))))
      (check "未登记的自定义 block kind 仍走占位导出"
             (search "%% [block THEOREM]" text))))

  (format t "~&@@@ 检查 ~d 项，失败 ~d 项~%" *checks* *failures*)
  (when (zerop *failures*)
    (format t "~&@@@ LATEX-EXPORT-OK~%"))
  (zerop *failures*))

(defun remove-lisp-comments (text)
  "去掉以 `;` 开头的注释行，只留正文。"
  (with-output-to-string (out)
    (with-input-from-string (in text)
      (loop for line = (read-line in nil)
            while line
            do (unless (and (plusp (length line))
                            (char= #\; (char line 0)))
                 (write-line line out))))))
