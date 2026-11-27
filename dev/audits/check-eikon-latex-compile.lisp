;;; 审计：LaTeX 导出可编译回归（EX4.5）。
;;;
;;;   sbcl --non-interactive --load check-eikon-latex-compile.lisp
;;;
;;; 仓库内最小样例（6 个一级 + 24 个二级标题、希腊字母/关系符、引用）→
;;; 导出 :pdflatex/:cite → 两遍 pdflatex → 断言 0 error、页数 > 0、层级计数、
;;; 非 ASCII 只剩正文标点、thebibliography 与 \\cite 一致。
;;; 没有 pdflatex 时显式打印 `@@@ 跳过` 并退出 0，不伪装成绿。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.eikon.generic")
  (asdf:load-system "eikonal.eikon.book")
  (unless (asdf:find-system "eikonal.ebib.page" nil)
    (asdf:load-asd (merge-pathnames "../../eikonal.ebib/eikonal.ebib.page.asd"
                                    (uiop:pathname-directory-pathname *load-truename*))))
  (asdf:load-system "eikonal.ebib.page"))

(defparameter *audit-directory*
  (merge-pathnames "eikon-latex-compile/" (uiop:temporary-directory)))

(defparameter *audits-directory*
  (uiop:pathname-directory-pathname *load-truename*))

(defparameter *simple-bib*
  (merge-pathnames "../../eikonal.ebib/tests/fixtures/simple.bib"
                   *audits-directory*))

(defun program-available-p (program)
  (handler-case
      (progn (uiop:run-program (list program "--version")
                               :output nil :error-output nil
                               :ignore-error-status t)
             t)
    (error () nil)))

(defun count-substring (needle text)
  (loop with start = 0
        for position = (search needle text :start2 start)
        while position
        count 1
        do (setf start (+ position (length needle)))))

(defun non-ascii-body-chars (text)
  "非 ASCII 且不属于正文合法标点的字符。"
  (loop for character across text
        when (and (> (char-code character) 127)
                  (not (member character '(#\— #\– #\’ #\“ #\” #\…) :test #'char=)))
          collect character))

(defun write-latex-fixture (path)
  "写一个最小 .eikon 样例：6 章 × 4 节，含公式/引用/文献表。"
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create
                            :external-format :utf-8)
    (format out ";;; eikonal-version: 1~%")
    (format out ";;; eikonal-requires: eikonal.ebib.page eikonal.math~%")
    (format out ";;; eikonal-use: eikonal.page eikonal.math~%")
    (format out ";;; eikonal-style: generic~%")
    (format out ";;; eikonal-title: LaTeX export compile fixture~%")
    (format out ";;; eikonal-bibliography: ~a~%" (namestring *simple-bib*))
    (format out "(eikonal.base:document~%")
    (format out "  ~s~%" "An em dash — and an en dash – exercise inputenc.")
    (loop for chapter from 1 to 6
          do (format out "  (make-block-page :heading (list ~s) :attributes (quote (:level 1)))~%"
                     (format nil "Chapter ~d" chapter))
             (loop for section from 1 to 4
                   do (format out "  (make-block-page :heading (list ~s) :attributes (quote (:level 2)))~%"
                              (format nil "Section ~d.~d" chapter section))
                      (format out "  ~s~%"
                              (format nil "Body ~d.~d with an inline formula "
                                      chapter section))
                      (format out "  (make-math-formula (seq (var \"Δ\") #\\= (var \"β\") #\\+ (var \"≳\") #\\MATHEMATICAL_LEFT_ANGLE_BRACKET (var \"†\") (var \"∞\") #\\MATHEMATICAL_RIGHT_ANGLE_BRACKET) :version 1)~%")
                      (format out "  ~s~%" " and a citation ")
                      (format out "  (eikonal.ebib.page:make-citation :keys (list \"knuth1984\" \"lamport1994\") :form :parenthetical)~%")
                      (format out "  ~s~%" " ends the paragraph.")))
    (format out "  (make-block-page :bibliography '() :attributes '())~%")
    (format out ")~%")
    path))

(defun write-include-book-fixture (directory)
  "写一个 book：一个外置章里带引用和 :bibliography，用来验证 :cite 的文献表回归主文件。"
  (let ((chapter (merge-pathnames "chapter.eikon" directory))
        (main (merge-pathnames "book.eikon" directory)))
    (with-open-file (out chapter :direction :output :if-exists :supersede
                                 :if-does-not-exist :create
                                 :external-format :utf-8)
      (format out ";;; eikonal-version: 1~%")
      (format out ";;; eikonal-requires: eikonal.ebib.page eikonal.math~%")
      (format out ";;; eikonal-use: eikonal.page eikonal.math~%")
      (format out ";;; eikonal-style: book~%")
      (format out "(eikonal.base:document~%")
      (format out "  (make-block-page :heading (list \"Included Chapter\") :attributes (quote (:level 1)))~%")
      (format out "  ~s~%" "Body with a citation ")
      (format out "  (eikonal.ebib.page:make-citation :keys (list \"knuth1984\") :form :parenthetical)~%")
      (format out "  (make-block-page :bibliography '() :attributes '())~%")
      (format out ")~%"))
    (with-open-file (out main :direction :output :if-exists :supersede
                              :if-does-not-exist :create
                              :external-format :utf-8)
      (format out ";;; eikonal-version: 1~%")
      (format out ";;; eikonal-requires: eikonal.ebib.page eikonal.math~%")
      (format out ";;; eikonal-use: eikonal.page eikonal.math~%")
      (format out ";;; eikonal-style: book~%")
      (format out ";;; eikonal-title: Include fixture~%")
      (format out ";;; eikonal-bibliography: ~a~%" (namestring *simple-bib*))
      (format out "(eikonal.base:document~%")
      (format out "  (eikonal.base:make-block-page :include '() :attributes (list :path \"chapter.eikon\"))~%")
      (format out ")~%"))
    main))

(defun export-fixture (document name &key engine citations)
  (let ((directory (merge-pathnames (format nil "~a/" name) *audit-directory*)))
    (ensure-directories-exist directory)
    (handler-bind ((warning #'muffle-warning))
      (eikonal.eikon:eikon-export-latex document directory
                                        :basename "fixture"
                                        :engine (or engine :xelatex)
                                        :citations (or citations :hyperlink)))
    directory))

(defun run-pdflatex (directory)
  "跑两遍 pdflatex；返回 (values 最后退出码 合并日志)。"
  (let ((log "") (code 1))
    (loop repeat 2
          do (multiple-value-bind (output error output-code)
                 (uiop:run-program (list "pdflatex" "-interaction=nonstopmode"
                                         "-halt-on-error" "fixture.tex")
                                   :directory (namestring directory)
                                   :output :string
                                   :error-output :string
                                   :ignore-error-status t)
               (setf log (format nil "~a~a~a" log output error)
                     code output-code)))
    (values code log)))

(defun pdf-page-count (path)
  (when (program-available-p "pdfinfo")
    (let ((output (uiop:run-program (list "pdfinfo" (namestring path))
                                    :output :string :error-output nil
                                    :ignore-error-status t)))
      (let ((position (search "Pages:" output)))
        (when position
          (parse-integer output :start (+ position (length "Pages:"))
                                :junk-allowed t))))))

(when (uiop:directory-exists-p *audit-directory*)
  (uiop:delete-directory-tree *audit-directory* :validate t))
(ensure-directories-exist *audit-directory*)

(if (not (program-available-p "pdflatex"))
    (progn
      (format t "~&@@@ 跳过 eikon-latex-compile：没有 pdflatex（不把跳过算成绿）~%")
      (uiop:quit 0))
    (let* ((fixture (write-latex-fixture
                     (merge-pathnames "fixture.eikon" *audit-directory*)))
           (document (eikonal.eikon:eikon-document-load fixture)))

      ;; 1. :pdflatex + :cite
      (let* ((directory (export-fixture document "pdflatex-cite"
                                        :engine :pdflatex :citations :cite))
             (tex-path (merge-pathnames "fixture.tex" directory))
             (text (uiop:read-file-string tex-path :external-format :utf-8))
             (body-chars (non-ascii-body-chars text)))
        (check "导出文件存在" (probe-file tex-path))
        (check "6 个 \\section" (= 6 (count-substring "\\section{" text))
               (format nil "~d" (count-substring "\\section{" text)))
        (check "24 个 \\subsection" (= 24 (count-substring "\\subsection{" text))
               (format nil "~d" (count-substring "\\subsection{" text)))
        (check "pdflatex 前导有 fontenc/inputenc"
               (and (search "\\usepackage[T1]{fontenc}" text)
                    (search "\\usepackage[utf8]{inputenc}" text)))
        (check "pdflatex 前导不加载 ctex" (not (search "ctex" text)))
        (check "非 ASCII 只剩正文标点"
               (null body-chars)
               (format nil "~s" body-chars))
        (check "\\cite 键序 = 首次引用序"
               (search "\\cite{knuth1984,lamport1994}" text))
        (check ":cite 模式没有 \\hyperlink{bib:}"
               (zerop (count-substring "\\hyperlink{bib:" text)))
        (check "thebibliography 恰好一处"
               (= 1 (count-substring "\\begin{thebibliography}" text)))
        (check "\\cite 的 key 都在文献表里"
               (and (search "{knuth1984}" text)
                    (search "{lamport1994}" text)))
        (multiple-value-bind (code log) (run-pdflatex directory)
          (check "两遍 pdflatex 退出码 0" (zerop code)
                 (format nil "~d" code))
          (check "pdflatex 日志无 ! 错误"
                 (not (search (format nil "~%! ") log)))
          (check "pdflatex 无 Unicode character 错误"
                 (not (search "Unicode character" log)))
          (let ((pages (pdf-page-count (merge-pathnames "fixture.pdf" directory))))
            (check "PDF 页数 > 0" (and pages (plusp pages))
                   (format nil "~s" pages)))))

      ;; 2. :xelatex + :hyperlink（默认路径）
      (let* ((directory (export-fixture document "xelatex-hyperlink"
                                        :engine :xelatex :citations :hyperlink))
             (text (uiop:read-file-string (merge-pathnames "fixture.tex" directory)
                                          :external-format :utf-8)))
        (check "xelatex 前导加载 ctex" (search "\\usepackage{ctex}" text))
        (check ":hyperlink 模式有 \\hyperlink{bib:}"
               (plusp (count-substring "\\hyperlink{bib:" text)))
        (check ":hyperlink 模式没有 \\cite{" (zerop (count-substring "\\cite{" text))))

      ;; 2b. :cite + \include：文献表必须回到主文件
      (let* ((book (eikonal.eikon:eikon-document-load
                    (write-include-book-fixture *audit-directory*)))
             (directory (export-fixture book "book-cite" :engine :pdflatex
                                                   :citations :cite))
             (main-text (uiop:read-file-string
                         (merge-pathnames "fixture.tex" directory)
                         :external-format :utf-8))
             (chapter-path (or (first (directory (merge-pathnames "fixture-ch*.tex"
                                                                  directory)))
                               (error "没有生成章文件")))
             (chapter-text (uiop:read-file-string chapter-path
                                                  :external-format :utf-8)))
        (check ":cite + \\include 的章文件不含 thebibliography"
               (zerop (count-substring "thebibliography" chapter-text)))
        (check ":cite + \\include 的文献表回到主文件"
               (= 1 (count-substring "\\begin{thebibliography}" main-text)))
        (check "章内引用写成 \\cite{knuth1984}"
               (search "\\cite{knuth1984}" chapter-text))
        (multiple-value-bind (code log) (run-pdflatex directory)
          (let ((bang (search (format nil "~%! ") log)))
            (check ":cite + \\include 两遍 pdflatex 0 error" (zerop code)
                   (format nil "~d" code))
            (check ":cite + \\include 无 ! 错误" (null bang)))))

      ;; 3. pdflatex 遇到中文必须拒绝
      (let ((chinese (eikonal.eikon:make-eikon-document
                      :nodes (list (eikonal.document:make-block
                                    :heading
                                    (list (eikonal.document:make-text-run "中文标题"))
                                    :attributes (list :level 1))))))
        (let ((outcome (handler-case
                           (progn
                             (export-fixture chinese "pdflatex-chinese"
                                             :engine :pdflatex)
                             :no-error)
                         (error (condition)
                           (format nil "~a" condition)))))
          (check "中文标题在 :pdflatex 下明确拒绝"
                 (and (stringp outcome)
                      (search "pdflatex" outcome))
                 (format nil "~s" outcome))))

      ;; 4. :citations 的非法值直接报错
      (check "非法 :citations 值报错"
             (handler-case
                 (progn (export-fixture document "bad-citations"
                                        :citations :nonsense)
                        nil)
               (error () t)))

      (unless (report-audit :label "LaTeX 导出编译检查")
        (uiop:quit 1))))
