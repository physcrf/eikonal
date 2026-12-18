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

(defun read-file (path)
  (uiop:read-file-string path :external-format :utf-8))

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
         (search "fig/bands" (eikonal.document:node-plain-text label-index)))
  (check "list-of-figures 条目带跨目标锚点链接"
         (let* ((children (eikonal.document:node-children lof))
                (linked (find-if (lambda (node)
                                   (and (typep node
                                               'eikonal.document:text-run)
                                        (getf (eikonal.document:node-attributes
                                               node)
                                              :link)))
                                 (coerce children 'list)))
                (link (and linked
                           (getf (eikonal.document:node-attributes linked)
                                 :link))))
           (and linked
                (eikonal.eikon:eikon-anchor-entry
                 document (subseq link 1))
                (eikonal.eikon:eikon-anchor-target-p link))))
  (check "list-of-tables 条目带跨目标锚点链接"
         (let* ((children (eikonal.document:node-children lot))
                (linked (find-if (lambda (node)
                                   (and (typep node
                                               'eikonal.document:text-run)
                                        (getf (eikonal.document:node-attributes
                                               node)
                                              :link)))
                                 (coerce children 'list)))
                (link (and linked
                           (getf (eikonal.document:node-attributes linked)
                                 :link))))
           (and linked
                (eikonal.eikon:eikon-anchor-entry
                 document (subseq link 1))
                (eikonal.eikon:eikon-anchor-target-p link))))
  (check "label-index 条目带跨目标锚点链接"
         (let* ((children (eikonal.document:node-children label-index))
                (linked (find-if (lambda (node)
                                   (and (typep node
                                               'eikonal.document:text-run)
                                        (getf (eikonal.document:node-attributes
                                               node)
                                              :link)))
                                 (coerce children 'list)))
                (link (and linked
                           (getf (eikonal.document:node-attributes linked)
                                 :link))))
           (and linked
                (eikonal.eikon:eikon-anchor-entry
                 document (subseq link 1))
                (eikonal.eikon:eikon-anchor-target-p link)))))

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

;;; ---------------------------------------------------------------------------
;;; 4. 题注统一（DE1.1b）：旧表示迁移、规范写回、富内容
;;; ---------------------------------------------------------------------------

(defun caption-blocks (document)
  (loop for i below (eikonal.document:document-node-count document)
        for node = (eikonal.document:document-node-at document i)
        when (and (typep node 'eikonal.document:block)
                  (member (eikonal.document:node-block-kind node)
                          '(:figure :table :code) :test #'eq))
          append (loop for child in (eikonal.document:node-children node)
                       when (and (typep child 'eikonal.document:block)
                                 (eq (eikonal.document:node-block-kind child)
                                     :caption))
                         collect child)))

(defparameter *canonical-path*
  (merge-pathnames "figures-canonical.eikon" *dir*))

(let* ((document (eikonal.eikon:eikon-document-load *path*))
       (saved-text
         (progn
           (eikonal.eikon:eikon-document-save document *canonical-path*)
           (read-file *canonical-path*)))
       (reloaded (eikonal.eikon:eikon-document-load *canonical-path*))
       (index (eikonal.eikon:eikon-cross-reference-index reloaded))
       (figure-entry
         (eikonal.eikon:cross-reference-entry-by-label index "fig/bands"))
       (table-entry
         (eikonal.eikon:cross-reference-entry-by-label index "tab/p"))
       (code-entry
         (eikonal.eikon:cross-reference-entry-by-label index "code/e")))
  (check "规范保存写 :CAPTION 块，不写旧 :figure-caption"
         (and (search "(block :caption" saved-text)
              (not (search ":figure-caption" saved-text))
              (not (search "(figure " saved-text))))
  (check "规范保存不写 :caption 字符串属性"
         (not (search ":caption \"" saved-text)))
  (check "规范保存保留 old owner labels"
         (and (equal (eikonal.eikon:cross-reference-entry-number table-entry)
                     "表 1")
              (equal (eikonal.eikon:cross-reference-entry-number code-entry)
                     "代码 1")))
  (check "表/代码条目题注只取题注块文字"
         (and (equal (eikonal.eikon:cross-reference-entry-caption table-entry)
                     "Parameters")
              (equal (eikonal.eikon:cross-reference-entry-caption code-entry)
                     "Example"))
         (format nil "table=~s code=~s"
                 (eikonal.eikon:cross-reference-entry-caption table-entry)
                 (eikonal.eikon:cross-reference-entry-caption code-entry)))
  (check "读回后题注块都是规范 :CAPTION"
         (let ((captions (caption-blocks reloaded)))
           (and (= 3 (length captions))
                (every (lambda (caption)
                         (null (eikonal.document:node-attributes caption)))
                       captions))))
  (check "读回后表/代码题注在开头、图题注在末尾"
         (let ((blocks
                 (loop for i below (eikonal.document:document-node-count reloaded)
                       for node = (eikonal.document:document-node-at reloaded i)
                       when (and (typep node 'eikonal.document:block)
                                 (member (eikonal.document:node-block-kind node)
                                         '(:figure :table :code) :test #'eq))
                         collect node)))
           (every
            (lambda (block)
              (let* ((kind (eikonal.document:node-block-kind block))
                     (children (eikonal.document:node-children block))
                     (caption (eikonal.document::block-caption-node block))
                     (index (position caption children :test #'eq)))
                (cond
                  ((eq kind :figure) (= index (1- (length children))))
                  (t (zerop index)))))
            blocks)))
  (check "表/代码题注文字也可寻址"
         (let ((positions '()))
           (loop for i below (eikonal.document:document-node-count reloaded)
                 for node = (eikonal.document:document-node-at reloaded i)
                 when (and (typep node 'eikonal.document:block)
                           (member (eikonal.document:node-block-kind node)
                                   '(:table :code) :test #'eq))
                   do (let* ((children (eikonal.document:node-children node))
                             (caption (eikonal.document::block-caption-node node))
                             (caption-index (position caption children :test #'eq))
                             (text (find-if
                                    (lambda (child)
                                      (eq (eikonal.document:node-kind child)
                                          :text))
                                    (eikonal.document:node-children caption))))
                        (when (and caption-index text)
                          (push (eikonal.document:make-document-position-path
                                 (vector i caption-index 0) 0)
                                positions))))
           (and positions
                (every (lambda (position)
                         (eikonal.document:document-position-valid-p
                          reloaded position))
                       positions))))
  (check "图题注编号读回仍由父块派生"
         (equal (eikonal.eikon:figure-resolved-caption
                 (eikonal.eikon:cross-reference-entry-object figure-entry)
                 :document reloaded)
                "图 1  Bands"))
  (check "规范保存后页面形式往返一致"
         (equal (eikonal.eikon:eikon-document-form document)
                (eikonal.eikon:eikon-document-form reloaded))))

;;; 题注块可以包含行内公式等富内容（page 形式直接构造）。
(defparameter *rich-path*
  (write-file
   (merge-pathnames "figures-rich-caption.eikon" *dir*)
   (page-text
    "generic"
    (heading "Rich" 1)
    (format nil
            "(block :table (list (block :caption (list \"Cap \" (eikonal.math:math (eikonal.math:seq #\\x #\\= 1)))) (block :table-row (list (block :table-cell (list \"H\"))))) :attributes (list :label \"tab/rich\"))"))))

(let* ((document (eikonal.eikon:eikon-document-load *rich-path*))
       (block (eikonal.document:document-node-at document 1))
       (caption (eikonal.document::block-caption-node block))
       (inline (find-if (lambda (child)
                          (eq (eikonal.document:node-kind child) :inline-object))
                        (eikonal.document:node-children caption)))
       (entry (eikonal.eikon:cross-reference-entry-by-label
               (eikonal.eikon:eikon-cross-reference-index document)
               "tab/rich")))
  (check "表题注块可带行内公式"
         (and (typep caption 'eikonal.document:block)
              (eq (eikonal.document:node-block-kind caption) :caption)
              inline
              (typep (eikonal.document:node-object inline)
                     'eikonal.math:formula)))
  (check "富题注 owner 标签仍在表块"
         (and entry
              (equal (eikonal.document:node-attributes block)
                     '(:label "tab/rich"))))
  (check "富题注索引文字含作者文本"
         (and entry
              (search "Cap"
                      (or (eikonal.eikon:cross-reference-entry-caption entry)
                          ""))))
  (let* ((saved (merge-pathnames "figures-rich-caption-canonical.eikon" *dir*))
         (text (progn
                 (eikonal.eikon:eikon-document-save document saved)
                 (read-file saved)))
         (reloaded (eikonal.eikon:eikon-document-load saved))
         (reloaded-block (eikonal.document:document-node-at reloaded 1))
         (reloaded-caption
           (eikonal.document::block-caption-node reloaded-block))
         (reloaded-inline
           (find-if (lambda (child)
                      (eq (eikonal.document:node-kind child) :inline-object))
                    (eikonal.document:node-children reloaded-caption))))
    (check "富题注规范保存保留公式"
           (and (search "(block :caption" text)
                (search "(math " text)
                (not (search ":caption \"" text))))
    (check "富题注读回仍有行内公式"
           (and reloaded-inline
                (typep (eikonal.document:node-object reloaded-inline)
                       'eikonal.math:formula)))))

;;; 题注是普通块内容：编辑/撤销走文档事务，索引题注随之更新。
(let* ((document (eikonal.eikon:eikon-document-load *rich-path*))
       (start (eikonal.document:make-document-position-path #(1 0 0) 0))
       (end (eikonal.document:make-document-position-path
             #(1 0 0) (length "Cap "))))
  (check "题注文字位置有效"
         (and (eikonal.document:document-position-valid-p document start)
              (eikonal.document:document-position-valid-p document end)))
  (eikonal.document:document-replace
   document
   (eikonal.document:make-document-range start end)
   (list (eikonal.document:make-text-run "New ")))
  (let* ((block (eikonal.document:document-node-at document 1))
         (entry (eikonal.eikon:cross-reference-entry-by-label
                 (eikonal.eikon:eikon-cross-reference-index document)
                 "tab/rich")))
    (check "题注编辑后索引题注更新"
           (and entry
                (search "New "
                        (or (eikonal.eikon:cross-reference-entry-caption entry)
                            ""))
                (equal (eikonal.eikon:cross-reference-entry-number entry)
                       "表 1")))
    (check "题注编辑没有改变 owner 标签"
           (equal (eikonal.document:node-attributes block)
                  '(:label "tab/rich"))))
  (check "题注编辑可撤销"
         (and (eikonal.document:document-undo document)
              (let ((block (eikonal.document:document-node-at document 1)))
                (search "Cap "
                        (or (eikonal.document::block-caption-text block) ""))))))

;;; 程序化构造的旧内存表示：保存时也在写端规范化。
(let* ((cell (eikonal.document:make-block
              :table-cell
              (list (eikonal.document:make-text-run "A"))))
       (row (eikonal.document:make-block :table-row (list cell)))
       (table (eikonal.document:make-block
               :table (list row)
               :attributes '(:caption "ProgCap" :label "tab/prog")))
       (document (eikonal.eikon:make-eikon-document
                  :nodes (list table)
                  :style (eikonal.eikon:find-eikon-style "generic")
                  :style-name "generic"))
       (path (merge-pathnames "programmatic-legacy-caption.eikon" *dir*))
       (text (progn
               (eikonal.eikon:eikon-document-save document path)
               (read-file path)))
       (loaded (eikonal.eikon:eikon-document-load path))
       (loaded-table (eikonal.document:document-node-at loaded 0)))
  (check "程序化旧 :caption 属性保存时规范成 :CAPTION 块"
         (and (search "(block :caption" text)
              (not (search ":caption \"" text))))
  (check "程序化旧题注读回后 owner/块都规范"
         (let ((caption (eikonal.document::block-caption-node loaded-table)))
           (and caption
                (eq (eikonal.document:node-block-kind caption) :caption)
                (equal (eikonal.document:node-attributes loaded-table)
                       '(:label "tab/prog"))
                (equal (eikonal.document::block-caption-text loaded-table)
                       "ProgCap")))))

(report-audit :label "figure/题注检查")
