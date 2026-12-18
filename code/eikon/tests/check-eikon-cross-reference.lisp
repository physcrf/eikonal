;;; 审计：引用对象、relink 与 label 物化（XR1 X2）。
;;;
;;;   sbcl --non-interactive --load check-eikon-cross-reference.lisp
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))
(load (merge-pathnames "../../../dev/bootstrap.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.eikon.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.math")
  (asdf:load-system "eikonal.image")
  (asdf:load-system "eikonal.eikon.generic"))
(load (merge-pathnames "test-support.lisp" *tests-directory*))

(defparameter *dir* (merge-pathnames "eikonal-cross-reference-test/"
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

(defun page-text (&rest forms)
  (with-output-to-string (out)
    (format out "(preamble :version 1 :requires (\"eikonal.math\" \"eikonal.eikon\") :style :generic)~%")
    (format out "(document~%")
    (dolist (form forms) (format out "  ~a~%" form))
    (format out ")~%")))

(defun heading (text level &optional label)
  (format nil "(block :heading (list ~s) :attributes (list :heading-level ~d~@[ :label ~s~]))"
          text level label))

(defun formula (expression &optional label)
  (format nil "(eikonal.math:math ~s~@[ :label ~s~])"
          expression label))

(defun cross-reference (label)
  (format nil "(xref ~s)" label))

(defun block-of-kind (document kind)
  (find kind (coerce (eikonal.document:document-nodes document) 'list)
        :key (lambda (node)
               (and (typep node 'eikonal.document:block)
                    (eikonal.document:node-block-kind node)))))

(defun object-at (document path)
  (eikonal.document:node-object
   (eikonal.document:document-node-at-path document (coerce path 'vector))))

(defun cross-reference-at (document path)
  (object-at document path))

;;; ---------------------------------------------------------------------------
;;; 1. 页面写法与 make-load-form
;;; ---------------------------------------------------------------------------

(let ((object (eikonal.eikon:cross-reference "eq/one")))
  (check "cross-reference 页面构造器保留 label"
         (equal (eikonal.eikon:cross-reference-label object) "eq/one"))
  (check "make-load-form 写 (xref label)"
         (equal (make-load-form object)
                '(eikonal.eikon:xref "eq/one")))
  (check "label 归一化为小写"
         (equal (eikonal.eikon:cross-reference-label
                 (eikonal.eikon:cross-reference "EQ/One"))
                "eq/one")))

(let ((unlabelled (make-instance 'eikonal.eikon:cross-reference)))
  (check "无 label 的引用保存时明确报错"
         (handler-case (progn (make-load-form unlabelled) nil)
           (error () t))))

;;; ---------------------------------------------------------------------------
;;; 2. 前向引用：加载后 relink 到公式 identity
;;; ---------------------------------------------------------------------------

(defparameter *path*
  (write-file (merge-pathnames "refs.eikon" *dir*)
              (page-text
               (heading "Chapter" 1 "ch/one")
               (formula '(seq #\a #\= 1) "eq/one")
               "(xref \"ch/one\")"
               (cross-reference "eq/one")
               (heading "Section" 2 "sec/a"))))

(let* ((document (eikonal.eikon:eikon-document-load *path*))
       (ref (cross-reference-at document #(3)))
       (formula-object (object-at document #(1))))
  (check "页面加载出 cross-reference"
         (typep ref 'eikonal.eikon:cross-reference))
  (check "页面打开时已自动 relink 前向引用"
         (eql (eikonal.eikon:cross-reference-identity ref)
              (eikonal.document:document-object-identity formula-object)))
  (let ((count (eikonal.eikon:relink-cross-references document)))
    (check "relink 解析 2 条引用"
           (= count 2)
           (format nil "~d" count))
    (check "引用指向公式 identity"
           (eql (eikonal.eikon:cross-reference-identity ref)
                (eikonal.document:document-object-identity formula-object)))
    (check "引用文字由索引派生"
           (equal (eikonal.eikon:cross-reference-display-text
                   ref :document document)
                  "1")))
  (eikonal.eikon:eikon-document-save document)
  (let* ((reloaded (eikonal.eikon:eikon-document-load *path*))
         (reloaded-ref (cross-reference-at reloaded #(3))))
    (eikonal.eikon:relink-cross-references reloaded)
    (check "保存/重开后 label 句柄仍在"
           (equal (eikonal.eikon:cross-reference-label reloaded-ref) "eq/one"))
    (check "保存/重开后 identity 重新解析"
           (eql (eikonal.eikon:cross-reference-identity reloaded-ref)
                (eikonal.document:document-object-identity
                 (object-at reloaded #(1)))))))

;;; ---------------------------------------------------------------------------
;;; 3. 悬空、未加载章、ensure-cross-reference-labels
;;; ---------------------------------------------------------------------------

(let* ((document
         (eikonal.eikon:make-eikon-document
          :nodes (list (eikonal.document:make-inline-object
                        (eikonal.eikon:cross-reference "missing/one")))))
       (ref (cross-reference-at document #(0))))
  (eikonal.eikon:relink-cross-references document)
  (check "缺失 label 显示未定义占位"
         (equal (eikonal.eikon:cross-reference-display-text
                 ref :document document)
                "⟦未定义: missing/one⟧")))

(let* ((document
         (eikonal.eikon:make-eikon-document
          :nodes (list
                  (eikonal.document:make-inline-object
                   (eikonal.eikon:cross-reference "ch/two"))
                  (eikonal.document:make-block
                   :include '()
                   :attributes '(:path "missing.eikon" :include-status :unloaded
                                 :label "ch/two")))))
       (ref (cross-reference-at document #(0))))
  (eikonal.eikon:relink-cross-references document)
  (check "未加载章的引用显示章未加载"
         (equal (eikonal.eikon:cross-reference-display-text
                 ref :document document)
                "⟦章未加载: ch/two⟧")))

(let* ((formula-object (eikonal.math:make-math-formula
                        (eikonal.math:seq (eikonal.math:var "x") #\= 5)))
       (ref (eikonal.eikon:make-cross-reference formula-object))
       (document (eikonal.eikon:make-eikon-document
                  :nodes (list (eikonal.document:make-inline-object formula-object)
                               (eikonal.document:make-inline-object ref)))))
  (check "对象引用初始没有 label"
         (null (eikonal.eikon:cross-reference-label ref)))
  (let ((assigned (eikonal.eikon:ensure-cross-reference-labels document)))
    (check "ensure-cross-reference-labels 物化 1 个 label"
           (= assigned 1)
           (format nil "~d" assigned))
    (check "目标公式得到 auto label"
           (let ((label (eikonal.math:formula-label formula-object)))
             (and label (uiop:string-prefix-p "auto/equation-" label)))
           (format nil "~s" (eikonal.math:formula-label formula-object)))
    (check "引用得到同一个 auto label"
           (equal (eikonal.eikon:cross-reference-label ref)
                  (eikonal.math:formula-label formula-object)))
    (check "auto label 能解析到目标"
           (let* ((index (eikonal.eikon:cross-reference-index document))
                  (entry (eikonal.eikon:cross-reference-entry-by-label
                          index (eikonal.eikon:cross-reference-label ref))))
             (and entry
                  (eql (eikonal.document:document-object-identity
                        (eikonal.eikon:cross-reference-entry-object entry))
                       (eikonal.document:document-object-identity formula-object)))))))

;;; XR1 regression: materialize labels for figures and block targets too.
(let* ((heading (eikonal.document:make-block
                 :heading (list (eikonal.document:make-text-run "Chapter"))
                 :attributes '(:heading-level 1)))
       (figure (eikonal.eikon:make-figure "missing.png" :caption "Cap"))
       (ref1 (eikonal.eikon:make-cross-reference figure))
       (ref2 (eikonal.eikon:make-cross-reference heading))
       (document (eikonal.eikon:make-eikon-document
                  :nodes (list heading
                               (eikonal.document:make-inline-object figure)
                               (eikonal.document:make-inline-object ref1)
                               (eikonal.document:make-inline-object ref2))
                  :style (eikonal.eikon:find-eikon-style "generic")
                  :style-name "generic")))
  (check "ensure-cross-reference-labels 同时物化 figure 与块 label"
         (= (eikonal.eikon:ensure-cross-reference-labels document) 2)
         (format nil "figure=~s ref2=~s"
                 (eikonal.eikon:figure-label figure)
                 (eikonal.eikon:cross-reference-label ref2)))
  (check "figure 得到 auto/figure label"
         (let ((label (eikonal.eikon:figure-label figure)))
           (and label (uiop:string-prefix-p "auto/figure-" label))))
  (check "块得到 auto/section label"
         (let ((label (eikonal.eikon:cross-reference-label ref2)))
           (and label (uiop:string-prefix-p "auto/section-" label))))
  (check "引用保存不再因缺 label 报错"
         (and (make-load-form ref1) (make-load-form ref2)))
  (check "物化后的块引用仍显示编号"
         (equal (eikonal.eikon:cross-reference-display-text
                 ref2 :document document)
                "1")))

(let* ((style-name "theorem-kind-test")
       (page-path (write-file
                   (merge-pathnames "theorem-kind.eikon" *dir*)
                   (format nil "~a~%"
                           "(preamble :version 1 :requires (\"eikonal.eikon\") :style :theorem-kind-test)
(document
  (block :theorem (list \"First\") :attributes (list :label \"thm/a\"))
  (block :theorem (list \"Second\") :attributes (list :label \"thm/b\")))")))
       (document
         (progn
           (eikonal.eikon:define-eikon-style
            style-name
            :extends "generic"
            :cross-references
            '((:theorem :format "Theorem ~d" :caption-format "~a."
                        :scope :document)))
           (unwind-protect
                (eikonal.eikon:eikon-document-load page-path)
             (eikonal.eikon:unregister-eikon-style style-name))))
       (index (eikonal.eikon:eikon-cross-reference-index document))
       (a (eikonal.eikon:cross-reference-entry-by-label index "thm/a"))
       (b (eikonal.eikon:cross-reference-entry-by-label index "thm/b"))
       (style (eikonal.eikon:eikon-document-style document)))
  (declare (ignore page-path))
  (check "自定义 block kind 进入交叉引用索引"
         (and a (eq (eikonal.eikon:cross-reference-entry-kind a) :theorem))
         (format nil "kind=~s" (and a (eikonal.eikon:cross-reference-entry-kind a))))
  (check "自定义 block kind 按 style crossref 编号"
         (and a
              (equal (eikonal.eikon:cross-reference-entry-number a)
                     "Theorem 1")
              b
              (equal (eikonal.eikon:cross-reference-entry-number b)
                     "Theorem 2"))
         (format nil "a=~s b=~s"
                 (and a (eikonal.eikon:cross-reference-entry-number a))
                 (and b (eikonal.eikon:cross-reference-entry-number b))))
  (check "自定义 block kind 的显示与题注前缀使用 style 格式"
         (and a
              (equal (eikonal.eikon::cross-reference-display-label a style)
                     "Theorem 1")
              (equal (eikonal.eikon::cross-reference-caption-label a style)
                     "Theorem 1."))
         (format nil "display=~s caption=~s"
                 (and a (eikonal.eikon::cross-reference-display-label a style))
                 (and a (eikonal.eikon::cross-reference-caption-label a style)))))

(let* ((kind :theorem)
       (page-path (write-file
                   (merge-pathnames "theorem-default-kind.eikon" *dir*)
                   (page-text
                    "(block :theorem (list \"First\") :attributes (list :label \"thm/default-a\"))"
                    "(block :theorem (list \"Second\") :attributes (list :label \"thm/default-b\"))")))
       (document nil))
  (eikonal.eikon:register-eikon-cross-reference-kind
   kind
   :format "Theorem ~d"
   :caption-format "~a."
   :scope :document)
  (unwind-protect
       (progn
         (setf document (eikonal.eikon:eikon-document-load page-path))
         (let* ((index (eikonal.eikon:eikon-cross-reference-index document))
                (a (eikonal.eikon:cross-reference-entry-by-label
                    index "thm/default-a"))
                (b (eikonal.eikon:cross-reference-entry-by-label
                    index "thm/default-b"))
                (style (eikonal.eikon:eikon-document-style document)))
           (check "provider 默认 crossref 规格进入 generic index"
                  (and a
                       (eq (eikonal.eikon:cross-reference-entry-kind a)
                           :theorem)
                       b)
                  (format nil "a=~s b=~s" a b))
           (check "provider 默认 crossref 规格分配编号"
                  (and a b
                       (equal (eikonal.eikon:cross-reference-entry-number a)
                              "Theorem 1")
                       (equal (eikonal.eikon:cross-reference-entry-number b)
                              "Theorem 2"))
                  (format nil "a=~s b=~s"
                          (and a (eikonal.eikon:cross-reference-entry-number a))
                          (and b (eikonal.eikon:cross-reference-entry-number b))))
           (check "provider 默认 crossref 规格供显示/题注使用"
                  (and a
                       (equal (eikonal.eikon::cross-reference-display-label
                               a style)
                              "Theorem 1")
                       (equal (eikonal.eikon::cross-reference-caption-label
                               a style)
                              "Theorem 1.")))))
    (eikonal.eikon:unregister-eikon-cross-reference-kind kind)))

(let* ((page-path (write-file
                   (merge-pathnames "shared-counter.eikon" *dir*)
                   (page-text
                    "(block :theorem (list \"A\") :attributes (list :label \"sh/a\"))"
                    "(block :lemma (list \"B\") :attributes (list :label \"sh/b\"))"
                    "(block :theorem (list \"C\") :attributes (list :label \"sh/c\"))")))
       (document nil))
  (eikonal.eikon:register-eikon-cross-reference-kind
   :theorem :format "Theorem ~d" :caption-format "~a." :counter :shared-theorem)
  (eikonal.eikon:register-eikon-cross-reference-kind
   :lemma :format "Lemma ~d" :caption-format "~a." :counter :shared-theorem)
  (unwind-protect
       (progn
         (setf document (eikonal.eikon:eikon-document-load page-path))
         (let* ((index (eikonal.eikon:eikon-cross-reference-index document))
                (a (eikonal.eikon:cross-reference-entry-by-label index "sh/a"))
                (b (eikonal.eikon:cross-reference-entry-by-label index "sh/b"))
                (c (eikonal.eikon:cross-reference-entry-by-label index "sh/c")))
           (check "provider 共享 crossref 计数器按顺序计数"
                  (and a b c
                       (equal (eikonal.eikon:cross-reference-entry-number a)
                              "Theorem 1")
                       (equal (eikonal.eikon:cross-reference-entry-number b)
                              "Lemma 2")
                       (equal (eikonal.eikon:cross-reference-entry-number c)
                              "Theorem 3"))
                  (format nil "a=~s b=~s c=~s"
                          (and a (eikonal.eikon:cross-reference-entry-number a))
                          (and b (eikonal.eikon:cross-reference-entry-number b))
                          (and c (eikonal.eikon:cross-reference-entry-number c))))))
    (eikonal.eikon:unregister-eikon-cross-reference-kind :theorem)
    (eikonal.eikon:unregister-eikon-cross-reference-kind :lemma)))

(report-audit :label "引用对象/relink 检查")
