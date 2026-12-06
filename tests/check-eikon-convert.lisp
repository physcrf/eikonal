;;; 审计：Markdown → `.eikon` 页面正文（Q1）。
;;;
;;;   sbcl --non-interactive --load tests/check-eikon-convert.lisp
;;;
;;; 覆盖：结构块、表格、代码、列表；四个公式定界符；坏公式保留原文 + diagnostic；
;;; 行内代码/转义 $ 不解析；输出包成 document 读回后公式是对象。
(cl:in-package #:cl-user)

(load (merge-pathnames "../../eikonal/dev/bootstrap.lisp" *load-truename*))

(defparameter *repo-directory*
  (uiop:pathname-parent-directory-pathname
   (uiop:pathname-directory-pathname *load-truename*)))
(defparameter *workspace*
  (uiop:pathname-parent-directory-pathname *repo-directory*))

(asdf:load-asd (merge-pathnames "eikonal.markdown.asd" *repo-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math/eikonal.math.asd" *workspace*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.markdown" :silent t)
  (asdf:load-system "eikonal.math"))

(load (merge-pathnames "test-support.lisp"
                       (uiop:pathname-directory-pathname *load-truename*)))

(defun convert (markdown &rest args)
  (apply #'eikonal.markdown:markdown->eikon markdown
         :math-formatter #'eikonal.math:latex-string->node
         args))

(defun contains (needle string)
  (and (search needle string) t))

;;; ---------------------------------------------------------------------------
;;; 结构块
;;; ---------------------------------------------------------------------------

(let ((body (convert (format nil "# Title~%~%- one~%- [x] two~%~%> quote~%~%```lisp~%(+ 1 2)~%```"))))
  (check "标题块"
         (contains ":heading (list \"Title\")" body)
         body)
  (check "标题锚点 + 级别"
         (and (contains ":heading-level 1" body)
              (contains ":id \"title\"" body))
         body)
  (check "无序列表"
         (contains ":list-item (list \"one\")" body)
         body)
  (check "任务列表用 :checked / marker"
         (and (contains ":checked t" body)
              (contains "[x] " body)
              (not (contains "\"[x] two\"" body)))
         body)
  (check "引用块"
         (contains ":quote (list \"quote\")" body)
         body)
  (check "代码块保留语言与原文"
         (and (contains ":code (list \"(+ 1 2)\")" body)
              (contains ":language \"lisp\"" body))
         body))

(let* ((body (convert (format nil "| a | b |~%|---|---|~%| 1 | 2 |")))
       (wrapped (format nil "(eikonal.base:document ~a)" body))
       (form (read-from-string wrapped)))
  (check "表格 → table/row/cell 嵌套"
         (and (contains ":table" body)
              (contains ":table-row" body)
              (contains ":table-cell (list \"a\")" body)
              (contains ":aligns (:left :left)" (string-downcase body)))
         body)
  (check "输出是可读的页面形式"
         (and (consp form)
              (eq (first form) 'eikonal.base:document))
         (format nil "~s" (first form))))

;;; ---------------------------------------------------------------------------
;;; 公式
;;; ---------------------------------------------------------------------------

(let ((body (convert (format nil "A $x^2$ B $$\\frac{a}{b}$$ C \\(\\alpha\\) D \\[\\beta\\] E"))))
  (check "行内 $...$ → 公式对象"
         (and (contains "math-formula" body)
              (contains ":style :inline" body))
         body)
  (check "展示 $$...$$ → :display"
         (contains ":style :display" body)
         body)
  (check "\\(...\\) / \\[...\\] 两个定界符"
         (and (contains "#\\α" body)
              (contains "#\\β" body))
         body))

(let ((body (convert (format nil "Code `$x$` and \\$5 and $x$"))))
  (check "行内 code 里的 $ 不解析"
         (and (contains "\"Code `$x$` and $5 and \"" body)
              (contains "math-formula" body))
         body))

(multiple-value-bind (body diagnostics)
    (convert (format nil "Bad $\\frac{a$ end"))
  (check "坏公式保留原文"
         (contains "\\frac{a" body)
         body)
  (check "坏公式记 :formula-error diagnostic"
         (and (= 1 (length diagnostics))
              (eq :formula-error
                  (eikonal.markdown:eikon-diagnostic-kind (first diagnostics))))
         (format nil "~s" diagnostics)))

;;; 没有 formatter 时公式保留原文并记 diagnostic。
(multiple-value-bind (body diagnostics)
    (eikonal.markdown:markdown->eikon (format nil "A $x$ B"))
  (check "无 math-formatter 时保留原文"
         (contains "$x$" body)
         body)
  (check "无 math-formatter 记 diagnostic"
         (= 1 (length diagnostics))
         (format nil "~s" diagnostics)))

;;; ---------------------------------------------------------------------------
;;; 读回：公式必须是对象，不是文本
;;; ---------------------------------------------------------------------------

(let* ((body (convert (format nil "A $x^2$ B")))
       (form (read-from-string (format nil "(eikonal.base:document ~a)" body)))
       (page (eval form))
       (document (eikonal.page:document-from-page page))
       (objects (eikonal.document:document-objects document)))
  (check "读回后找到公式对象"
         (= 1 (length objects))
         (format nil "~s" objects))
  (check "公式对象 kind 是 :math-formula"
         (eq :math-formula
             (eikonal.document:document-object-kind (first objects)))
         (format nil "~s" (and objects
                              (eikonal.document:document-object-kind
                               (first objects))))))

;;; ---------------------------------------------------------------------------
;;; 报告
;;; ---------------------------------------------------------------------------

(format t "~&@@@ Markdown→eikon 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ EIKON-CONVERT ~d 项，失败 ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
