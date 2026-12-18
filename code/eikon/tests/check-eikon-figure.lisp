;;; 审计：figure 对象与表/代码题注（XR1 X3）。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))
(load (merge-pathnames "../../../dev/bootstrap.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.eikon.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.math")
  (asdf:load-system "eikonal.image")
  (asdf:load-system "eikonal.eikon.generic")
  (asdf:load-system "eikonal.eikon.book"))
(load (merge-pathnames "test-support.lisp" *tests-directory*))

(defparameter *dir* (merge-pathnames "eikonal-figure-test/"
                                     (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defun write-file (path text)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create
                            :external-format :utf-8)
    (write-string text out))
  path)

(defun page-text (style &rest forms)
  (with-output-to-string (out)
    (format out "(preamble :version 1 :requires (\"eikonal.math\" \"eikonal.eikon\") :style :~(~a~))~%"
            style)
    (format out "(document~%")
    (dolist (form forms) (format out "  ~a~%" form))
    (format out ")~%")))

(defun heading (text level &optional label)
  (format nil "(block :heading (list ~s) :attributes (list :heading-level ~d~@[ :label ~s~]))"
          text level label))

(defun block-form (kind text caption &optional label)
  (format nil "(block ~s (list ~s) :attributes (list :caption ~s~@[ :label ~s~]))"
          kind text caption label))

(defun figure (caption label)
  (format nil "(figure \"missing.png\" :caption ~s :label ~s)" caption label))

(defun entry-by-kind (index kind)
  (find kind (eikonal.eikon:cross-reference-index-entries index)
        :key #'eikonal.eikon:cross-reference-entry-kind))

(defun layout-has-text-p (layout needle)
  (labels ((walk (box)
             (cond
               ((typep box 'eikonal.typesetting:text-box)
                (and (search needle (eikonal.typesetting:text-box-string box)) t))
               ((typep box 'eikonal.typesetting:block-box)
                (some #'walk (eikonal.typesetting:vbox-children box)))
               ((typep box 'eikonal.typesetting:line-box)
                (some #'walk (eikonal.typesetting:line-box-boxes box)))
               ((typep box 'eikonal.typesetting:hbox)
                (some #'walk (eikonal.typesetting:hbox-children box)))
               (t nil))))
    (some (lambda (line) (walk line))
          (coerce (eikonal.typesetting:layout-lines layout) 'list))))

;;; ---------------------------------------------------------------------------
;;; 1. generic：全文连续编号 + 图/表/代码题注
;;; ---------------------------------------------------------------------------

(defparameter *path*
  (write-file (merge-pathnames "figures.eikon" *dir*)
              (page-text
               "generic"
               (heading "Chapter" 1)
               (figure "Bands" "fig/bands")
               (block-form :table "rows" "Parameters" "tab/p")
               (block-form :code "code" "Example" "code/e"))))

(let* ((document (eikonal.eikon:eikon-document-load *path*))
       (index (eikonal.eikon:eikon-cross-reference-index document))
       (figure-entry (eikonal.eikon:cross-reference-entry-by-label index "fig/bands"))
       (table-entry (eikonal.eikon:cross-reference-entry-by-label index "tab/p"))
       (code-entry (eikonal.eikon:cross-reference-entry-by-label index "code/e"))
       (figure (eikonal.eikon:cross-reference-entry-object figure-entry)))
  (check "figure 块进索引且 kind 是 :figure"
         (and figure-entry (eq (eikonal.eikon:cross-reference-entry-kind figure-entry) :figure)))
  (check "figure 索引目标是 :figure 块"
         (eikonal.eikon::figure-block-p figure))
  (check "generic 图编号是 图 1"
         (equal (eikonal.eikon:cross-reference-entry-number figure-entry) "图 1")
         (format nil "~s" (eikonal.eikon:cross-reference-entry-number figure-entry)))
  (check "generic 表编号是 表 1"
         (equal (eikonal.eikon:cross-reference-entry-number table-entry) "表 1"))
  (check "generic 代码编号是 代码 1"
         (equal (eikonal.eikon:cross-reference-entry-number code-entry) "代码 1"))
  (check "图题注由编号派生"
         (equal (eikonal.eikon:figure-resolved-caption figure :document document)
                "图 1  Bands")
         (format nil "~s" (eikonal.eikon:figure-resolved-caption
                           figure :document document)))
  (let* ((nodes (coerce (eikonal.document:document-nodes document) 'list))
         (figure-index (position figure nodes :test #'eq))
         (caption (eikonal.eikon::figure-block-caption-node figure))
         (caption-children (and caption
                                (coerce (eikonal.document:node-children caption) 'list)))
         (caption-index (and caption figure-index
                             (position caption
                                       (coerce (eikonal.document:node-children figure)
                                               'list)
                                       :test #'eq)))
         (text-index (and caption-children
                          (position-if
                           (lambda (node)
                             (eq (eikonal.document:node-kind node) :text))
                           caption-children))))
    (check "题注块里的文字是可寻址文本"
           (and figure-index caption-index text-index
                (eikonal.document:document-position-valid-p
                 document
                 (eikonal.document:make-document-position-path
                  (vector figure-index caption-index text-index) 0)))
           (list :figure-index figure-index :caption-index caption-index
                 :text-index text-index))
    (eikonal.clim.raster-image:with-output-to-rgba-pattern
        (stream :width 500 :height 300)
      (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
             (layout (eikonal.typesetting:typeset-document document metrics
                                                           :width 500)))
        (check "figure 版面含题注文字" (layout-has-text-p layout "Bands"))
        (check "figure 版面含生成图号" (layout-has-text-p layout "图 1")))))
  (let ((cross-reference (eikonal.eikon:cross-reference "fig/bands")))
    (check "引用图显示图号"
           (equal (eikonal.eikon:cross-reference-display-text
                   cross-reference :document document)
                  "图 1")
           (format nil "~s" (eikonal.eikon:cross-reference-display-text
                             cross-reference :document document)))))

;;; XR1 regression: a figure is a display object but must not consume an
;;; equation number; the next display formula stays (1).
(let* ((figure (eikonal.eikon:make-figure "missing.png" :caption "Cap" :label "fig/x"))
       (formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "a") #\= 1) :label "eq/x"))
       (document (eikonal.eikon:make-eikon-document
                  :nodes (list (eikonal.document:make-inline-object figure)
                               (eikonal.document:make-inline-object formula))
                  :style (eikonal.eikon:find-eikon-style "generic")
                  :style-name "generic"))
       (index (eikonal.eikon:eikon-cross-reference-index document)))
  (check "图不消耗公式号（公式仍是 1）"
         (equal (eikonal.eikon:cross-reference-entry-number
                 (eikonal.eikon:cross-reference-entry-by-label index "eq/x"))
                "1"))
  (check "图编号独立（图 1）"
         (equal (eikonal.eikon:cross-reference-entry-number
                 (eikonal.eikon:cross-reference-entry-by-label index "fig/x"))
                "图 1")))

;;; ---------------------------------------------------------------------------
;;; 2. book：章内重置 + 表/代码题注进入版面
;;; ---------------------------------------------------------------------------

(defparameter *book-path*
  (write-file (merge-pathnames "figures-book.eikon" *dir*)
              (page-text
               "book"
               (heading "Chapter One" 1)
               (figure "Bands A" "fig/a")
               (figure "Bands B" "fig/b")
               (heading "Chapter Two" 1)
               (figure "Bands C" "fig/c"))))

(let* ((document (eikonal.eikon:eikon-document-load *book-path*))
       (index (eikonal.eikon:eikon-cross-reference-index document)))
  (check "book 第一章图号是 图 1.1"
         (equal (eikonal.eikon:cross-reference-entry-number
                 (eikonal.eikon:cross-reference-entry-by-label index "fig/a"))
                "图 1.1"))
  (check "book 第一章第二张图是 图 1.2"
         (equal (eikonal.eikon:cross-reference-entry-number
                 (eikonal.eikon:cross-reference-entry-by-label index "fig/b"))
                "图 1.2"))
  (check "book 第二章重新计数为 图 2.1"
         (equal (eikonal.eikon:cross-reference-entry-number
                 (eikonal.eikon:cross-reference-entry-by-label index "fig/c"))
                "图 2.1")))

;;; XR1 regression: book code is :scope :document; a chapter heading must not
;;; reset its counter.
(defparameter *book-code-path*
  (write-file (merge-pathnames "codes-book.eikon" *dir*)
              (page-text
               "book"
               (heading "Chapter One" 1)
               (block-form :code "a" "First" "code/a")
               (heading "Chapter Two" 1)
               (block-form :code "b" "Second" "code/b"))))

(let* ((document (eikonal.eikon:eikon-document-load *book-code-path*))
       (index (eikonal.eikon:eikon-cross-reference-index document)))
  (check "book 代码跨章累加：第一章 代码 1"
         (equal (eikonal.eikon:cross-reference-entry-number
                 (eikonal.eikon:cross-reference-entry-by-label index "code/a"))
                "代码 1"))
  (check "book 代码跨章累加：第二章 代码 2"
         (equal (eikonal.eikon:cross-reference-entry-number
                 (eikonal.eikon:cross-reference-entry-by-label index "code/b"))
                "代码 2")
         (format nil "~s" (eikonal.eikon:cross-reference-entry-number
                           (eikonal.eikon:cross-reference-entry-by-label index "code/b")))))

(let* ((document (eikonal.eikon:eikon-document-load *path*))
       (layout nil))
  (eikonal.clim.raster-image:with-output-to-rgba-pattern
      (stream :width 500 :height 400)
    (let ((metrics (eikonal.editor.base:make-clim-metrics stream)))
      (setf layout (eikonal.typesetting:typeset-document document metrics :width 500))))
  (labels ((box-has-text-p (box needle)
             (cond
               ((typep box 'eikonal.typesetting:text-box)
                (search needle (eikonal.typesetting:text-box-string box)))
               ((typep box 'eikonal.typesetting:block-box)
                (some (lambda (child) (box-has-text-p child needle))
                      (eikonal.typesetting:vbox-children box)))
               ((typep box 'eikonal.typesetting:line-box)
                (some (lambda (child) (box-has-text-p child needle))
                      (eikonal.typesetting:line-box-boxes box)))
               (t nil))))
    (check "typeset 版面包含表格题注行"
           (some (lambda (line) (box-has-text-p line "表 1"))
                 (coerce (eikonal.typesetting:layout-lines layout) 'list)))
    (check "typeset 版面包含代码题注行"
           (some (lambda (line) (box-has-text-p line "代码 1"))
                 (coerce (eikonal.typesetting:layout-lines layout) 'list)))))

;;; ---------------------------------------------------------------------------
;;; 3. 生成块：list-of-figures / list-of-tables / label-index
;;; ---------------------------------------------------------------------------

(defparameter *lists-path*
  (write-file (merge-pathnames "lists.eikon" *dir*)
              (page-text
               "generic"
               (heading "Lists" 1)
               (figure "Bands" "fig/bands")
               (block-form :table "rows" "Parameters" "tab/p")
               "(block :list-of-figures '() :attributes '())"
               "(block :list-of-tables '() :attributes '())"
               "(block :label-index '() :attributes '())")))

(let* ((document (eikonal.eikon:eikon-document-load *lists-path*))
       (blocks (coerce (eikonal.document:document-nodes document) 'list))
       (lof (find :list-of-figures blocks
                  :key (lambda (node)
                         (and (typep node 'eikonal.document:block)
                              (eikonal.document:node-block-kind node)))))
       (lot (find :list-of-tables blocks
                  :key (lambda (node)
                         (and (typep node 'eikonal.document:block)
                              (eikonal.document:node-block-kind node)))))
       (label-index (find :label-index blocks
                          :key (lambda (node)
                                 (and (typep node 'eikonal.document:block)
                                      (eikonal.document:node-block-kind node))))))
  (check "list-of-figures 生成图条目"
         (search "Bands" (eikonal.document:node-plain-text lof)))
  (check "list-of-tables 生成表条目"
         (search "Parameters" (eikonal.document:node-plain-text lot)))
  (check "label-index 列出 label"
         (search "fig/bands" (eikonal.document:node-plain-text label-index))))

;;; ---------------------------------------------------------------------------
;;; 4. numeric（APS/PRB）：图号是裸数字，题注前缀 FIG. 1.
;;; ---------------------------------------------------------------------------

(defparameter *numeric-path*
  (write-file (merge-pathnames "figures-numeric.eikon" *dir*)
              (page-text
               "numeric"
               (heading "Introduction" 1)
               (figure "Spacetime network" "fig/bands")
               "(xref \"fig/bands\")")))

(let* ((document (eikonal.eikon:eikon-document-load *numeric-path*))
       (index (eikonal.eikon:eikon-cross-reference-index document))
       (figure-entry (eikonal.eikon:cross-reference-entry-by-label index "fig/bands"))
       (figure (eikonal.eikon:cross-reference-entry-object figure-entry)))
  (check "numeric 图号是裸数字 1"
         (equal (eikonal.eikon:cross-reference-entry-number figure-entry) "1")
         (format nil "~s" (eikonal.eikon:cross-reference-entry-number figure-entry)))
  (check "numeric 正文 xref 显示 1（页面自己写 Fig. ）"
         (equal (eikonal.eikon:cross-reference-display-text
                 (eikonal.eikon:cross-reference "fig/bands") :document document)
                "1")
         (format nil "~s" (eikonal.eikon:cross-reference-display-text
                           (eikonal.eikon:cross-reference "fig/bands")
                           :document document)))
  (check "numeric 题注前缀是 FIG. 1."
         (equal (eikonal.eikon:figure-resolved-caption figure :document document)
                "FIG. 1.  Spacetime network")
         (format nil "~s" (eikonal.eikon:figure-resolved-caption
                           figure :document document))))

(report-audit :label "figure/题注检查")
