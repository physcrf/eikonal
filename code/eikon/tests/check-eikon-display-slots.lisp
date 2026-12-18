;;; DE2.3: raw heading counters, style display slots, page :functions/:helpers.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-eikon-display-slots.lisp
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
  (asdf:load-system "eikonal.eikon.generic")
  (asdf:load-system "eikonal.eikon.book")
  (asdf:load-system "eikonal.math")
  (asdf:load-system "eikonal.export/latex"))

;;; Test-only citation object and ebib-page contract stubs.
(defclass probe-citation () ())
(defmethod eikonal.document:document-object-kind ((object probe-citation))
  (declare (ignore object))
  :citation)

(unless (find-package "EIKONAL.EBIB.PAGE")
  (defpackage #:eikonal.ebib.page
    (:use #:cl)
    (:export #:citation-keys #:citation-entry-label)))
(let ((package (find-package "EIKONAL.EBIB.PAGE")))
  (let ((keys (find-symbol "CITATION-KEYS" package))
        (label (find-symbol "CITATION-ENTRY-LABEL" package)))
    (unless (fboundp keys)
      (setf (symbol-function keys)
            (lambda (object)
              (declare (ignore object))
              '("probe-key"))))
    (unless (fboundp label)
      (setf (symbol-function label)
            (lambda (key &optional database)
              (declare (ignore database))
              (format nil "Label(~a)" key))))))

(defun bibliography-document (&optional functions)
  (let* ((citation (eikonal.document:make-inline-object
                    (make-instance 'probe-citation)))
         (bibliography (eikonal.document:make-block
                        :bibliography '() :attributes nil))
         (document (eikonal.eikon:make-eikon-document
                    :nodes (list citation bibliography)
                    :fields (when functions
                              (list (cons "functions" functions)))
                    :style (eikonal.eikon:find-eikon-style "numeric")
                    :style-name "numeric")))
    (eikonal.eikon:eikon-update-generated-blocks document)
    document))

(defun citation-document (&optional functions)
  (let ((object (make-instance 'probe-citation)))
    (values
     (eikonal.eikon:make-eikon-document
      :nodes (list (eikonal.document:make-inline-object object))
      :fields (when functions
                (list (cons "functions" functions)))
      :style (eikonal.eikon:find-eikon-style "numeric")
      :style-name "numeric")
     object)))

(defparameter *dir* (merge-pathnames "eikonal-display-slots-test/"
                                     (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defun write-file (path text)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create
                            :external-format :utf-8)
    (write-string text out))
  path)

(defun read-file (path)
  (uiop:read-file-string path :external-format :utf-8))

(defun page-source (style &key helpers functions forms fields
                                  (requires '("eikonal.eikon")))
  (with-output-to-string (out)
    (format out "(preamble :version 1 :requires (")
    (loop for provider in requires
          for more = (rest (member provider requires))
          do (format out "~s" provider)
             (when more (format out " ")))
    (format out ") :style ~s" style)
    (when helpers (format out " :helpers ~s" helpers))
    (when functions (format out " :functions ~s" functions))
    (loop for (key value) on fields by #'cddr
          do (format out " ~s ~s" key value))
    (format out ")~%")
    (format out "(document~%")
    (dolist (form forms) (format out "  ~a~%" form))
    (format out ")~%")))

(defun paragraph (text)
  (format nil "(block :paragraph (list ~s))" text))

(defun heading (text level &key label appendix)
  (format nil "(block :heading (list ~s) :attributes (list :heading-level ~d~@[ :label ~s~]~@[ :appendix t~]))"
          text level label appendix))

(defun headings-of (document)
  (remove-if-not
   (lambda (node)
     (and (typep node 'eikonal.document:block)
          (eq (eikonal.document:node-block-kind node) :heading)))
   (coerce (eikonal.document:document-nodes document) 'list)))

(defun footnotes-of (document)
  (remove-if-not
   (lambda (object)
     (typep object 'eikonal.eikon:footnote-object))
   (eikonal.document:document-objects document)))

(defun list-items-of (document)
  (remove-if-not
   (lambda (node)
     (and (typep node 'eikonal.document:block)
          (eq (eikonal.document:node-block-kind node) :list-item)))
   (coerce (eikonal.document:document-nodes document) 'list)))

(defun equation-node-of (document)
  (let ((entry (first (eikonal.typesetting:document-numbering-equation-order
                       (eikonal.typesetting:document-numbering
                        document :sections nil :equations t)))))
    (and entry (car entry))))

(defun cross-references-of (document)
  (remove-if-not
   (lambda (object)
     (typep object 'eikonal.eikon:cross-reference))
   (eikonal.document:document-objects document)))

(defun object-entry-of (document node)
  (eikonal.eikon:cross-reference-entry-by-node
   (eikonal.eikon:eikon-cross-reference-index document)
   node))

(defun block-of-kind (document kind)
  (find kind (coerce (eikonal.document:document-nodes document) 'list)
        :key (lambda (node)
               (and (typep node 'eikonal.document:block)
                    (eikonal.document:node-block-kind node)))))

(defun layout-text (layout)
  (let ((pieces '()))
    (labels ((walk (box)
               (cond
                 ((typep box 'eikonal.typesetting:text-box)
                  (push (eikonal.typesetting:text-box-string box) pieces))
                 ((typep box 'eikonal.typesetting:block-box)
                  (dolist (child (eikonal.typesetting:vbox-children box))
                    (walk child)))
                 ((typep box 'eikonal.typesetting:line-box)
                  (dolist (child (eikonal.typesetting:line-box-boxes box))
                    (walk child)))
                 ((typep box 'eikonal.typesetting:hbox)
                  (dolist (child (eikonal.typesetting:hbox-children box))
                    (walk child)))
                 (t nil))))
      (loop for line across (eikonal.typesetting:layout-lines layout)
            do (walk line)))
    (apply #'concatenate 'string (nreverse pieces))))

(defvar *cache-probe-calls* 0)
(defun cache-probe (value)
  (incf *cache-probe-calls*)
  (format nil "C~a" value))

(defun layout-text-boxes (layout)
  (let ((boxes '()))
    (labels ((walk (box)
               (cond
                 ((typep box 'eikonal.typesetting:text-box)
                  (push box boxes))
                 ((typep box 'eikonal.typesetting:block-box)
                  (dolist (child (eikonal.typesetting:vbox-children box))
                    (walk child)))
                 ((typep box 'eikonal.typesetting:line-box)
                  (dolist (child (eikonal.typesetting:line-box-boxes box))
                    (walk child)))
                 ((typep box 'eikonal.typesetting:hbox)
                  (dolist (child (eikonal.typesetting:hbox-children box))
                    (walk child)))
                 (t nil))))
      (loop for line across (eikonal.typesetting:layout-lines layout)
            do (walk line)))
    (nreverse boxes)))

;;; ---------------------------------------------------------------------------
;;; Style defaults and raw counters
;;; ---------------------------------------------------------------------------

(let* ((document
         (eikonal.eikon:make-eikon-document
          :nodes
          (list
           (eikonal.document:make-block
            :heading (list (eikonal.document:make-text-run "One"))
            :attributes '(:heading-level 1))
           (eikonal.document:make-block
            :heading (list (eikonal.document:make-text-run "One.One"))
            :attributes '(:heading-level 2))
           (eikonal.document:make-block
            :heading (list (eikonal.document:make-text-run "Appendix"))
            :attributes '(:heading-level 1 :appendix t)))
          :style (eikonal.eikon:find-eikon-style "generic")
          :style-name "generic"))
       (headings (headings-of document))
       (numbering (eikonal.typesetting:document-numbering document)))
  (check "generic 默认三槽"
         (and (equal (eikonal.eikon:eikon-heading-number-for-node
                      document (first headings)) "1")
              (equal (eikonal.eikon:eikon-heading-name-for-node
                      document (first headings)) "Heading 1")
              (equal (eikonal.eikon:eikon-heading-label-for-node
                      document (first headings)) "1 ")
              (equal (eikonal.eikon:eikon-heading-label-for-node
                      document (third headings)) "A "))
         nil)
  (check "原始标题计数器与附录状态"
         (and (equal (gethash (first headings)
                              (eikonal.typesetting:document-numbering-heading-counters
                               numbering))
                     '(1))
              (equal (gethash (second headings)
                              (eikonal.typesetting:document-numbering-heading-counters
                               numbering))
                     '(1 1))
              (null (gethash (first headings)
                             (eikonal.typesetting:document-numbering-heading-appendix-levels
                              numbering)))
              (= 1 (gethash (third headings)
                            (eikonal.typesetting:document-numbering-heading-appendix-levels
                             numbering))))
         nil))

(let* ((document
         (eikonal.eikon:make-eikon-document
          :nodes (list (eikonal.document:make-block
                        :heading (list (eikonal.document:make-text-run "Chapter One"))
                        :attributes '(:heading-level 1)))
          :style (eikonal.eikon:find-eikon-style "book")
          :style-name "book"))
       (node (first (headings-of document))))
  (check "book 继承并覆盖标题槽默认"
         (and (equal (eikonal.eikon:eikon-heading-name-for-node document node)
                     "Chapter")
              (equal (eikonal.eikon:eikon-heading-label-for-node document node)
                     "第 1 章 ")
              (not (null (eikonal.eikon:eikon-style-display-slots
                          (eikonal.eikon:find-eikon-style "generic"))))
              (not (null (eikonal.eikon:eikon-style-display-slots
                          (eikonal.eikon:find-eikon-style "book")))))))

;;; ---------------------------------------------------------------------------
;;; Page :helpers/:functions, TOC, xref, layout, save/reopen
;;; ---------------------------------------------------------------------------

(let* ((helpers '((roman (lambda (n) (format "~@r" n)))))
       (functions
         '((:heading-number
            (lambda (ctx) (roman (first (getf ctx :counters)))))
           (:heading-name
            (lambda (ctx) (format "Part ~a" (getf ctx :level))))
           (:heading-label
            (lambda (ctx)
              (format "~a: ~a "
                      (getf ctx :number) (getf ctx :name))))))
       (path (write-file
              (merge-pathnames "display-page.eikon" *dir*)
              (page-source
               :generic
               :helpers helpers :functions functions
               :forms (list
                       "(block :toc '() :attributes (list :depth 2))"
                       (heading "One" 1 :label "sec-one")
                       (heading "One.One" 2)
                       (format nil
                               "(block :paragraph (list \"See \" (xref ~s)))"
                               "sec-one")))))
       (document (eikonal.eikon:eikon-document-load path))
       (headings (headings-of document))
       (xref (first (remove-if-not
                     (lambda (object)
                       (typep object 'eikonal.eikon:cross-reference))
                     (eikonal.document:document-objects document))))
       (toc (block-of-kind document :toc))
       (saved-path (merge-pathnames "display-page-saved.eikon" *dir*)))
  (check "页头 :functions/:helpers 被保留"
         (and (eikonal.eikon:eikon-document-display-functions document)
              (eikonal.eikon:eikon-document-display-helpers document)
              (eikonal.eikon:eikon-document-field document "functions")
              (eikonal.eikon:eikon-document-field document "helpers"))
         nil)
  (check "导言标题槽覆盖与局部 helper"
         (and (equal (eikonal.eikon:eikon-heading-number-for-node
                      document (first headings)) "I")
              (equal (eikonal.eikon:eikon-heading-name-for-node
                      document (first headings)) "Part 1")
              (equal (eikonal.eikon:eikon-heading-label-for-node
                      document (first headings)) "I: Part 1 "))
         nil)
  (check "TOC 使用同一标题槽"
         (and toc
              (search "I: Part 1" (eikonal.document:node-plain-text toc))
              (search "I: Part 2" (eikonal.document:node-plain-text toc))))
  (check "交叉引用使用同一标题槽"
         (and xref
              (equal "I: Part 1"
                     (eikonal.eikon:cross-reference-display-text
                      xref :document document))))
  (check "版面标题前缀使用同一标题槽"
         (eikonal.clim.raster-image:with-output-to-rgba-pattern
             (stream :width 600 :height 800)
           (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
                  (layout (let ((eikonal.typesetting:*typeset-section-numbers-p* t))
                            (eikonal.typesetting:typeset-document
                             document metrics :width 600)))
                  (text (layout-text layout)))
             (search "I: Part 1" text))))
  (eikonal.eikon:eikon-document-save document saved-path)
  (let* ((reopened (eikonal.eikon:eikon-document-load saved-path))
         (reopened-headings (headings-of reopened)))
    (check "保存重开后函数/helper 源码保留且效果一致"
           (and (eikonal.eikon:eikon-document-display-functions reopened)
                (eikonal.eikon:eikon-document-display-helpers reopened)
                (equal (eikonal.eikon:eikon-heading-label-for-node
                        reopened (first reopened-headings))
                       "I: Part 1 "))
           (format nil "~s" (eikonal.eikon:eikon-document-field
                             reopened "functions")))))

(check "list-of-entry 槽页面覆盖进入 LOF/LOT"
       (let* ((path (write-file
                     (merge-pathnames "display-list-of-entry.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              "(block :list-of-tables '() :attributes '())"
                              "(block :table (list (block :caption (list \"Cap\")) (block :table-row (list (block :table-cell (list \"H\"))))) :attributes nil)")
                      :functions
                      '((:list-of-entry
                         (lambda (ctx)
                           (format "E<~a/~a>"
                                   (getf ctx :kind)
                                   (getf ctx :caption))))))))
              (document (eikonal.eikon:eikon-document-load path))
              (lot (block-of-kind document :list-of-tables)))
         (and lot
              (search "E<TABLE/Cap>" (eikonal.document:node-plain-text lot))))
       nil)

(check "list-of-entry 槽输出类型被校验"
       (let* ((path (write-file
                     (merge-pathnames "display-list-of-entry-bad.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              "(block :list-of-tables '() :attributes '())"
                              "(block :table (list (block :caption (list \"Cap\")) (block :table-row (list (block :table-cell (list \"H\"))))) :attributes nil)")
                      :functions
                      '((:list-of-entry (lambda (ctx) 42)))))))
         (handler-case
             (progn (eikonal.eikon:eikon-document-load path) nil)
           (eikonal.display:display-type-error () t)))
       nil)

(check "toc-entry 槽页面覆盖进入 TOC 并保留链接"
       (let* ((path (write-file
                     (merge-pathnames "display-toc-entry.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              "(block :toc '() :attributes (list :depth 2))"
                              (heading "One" 1))
                      :functions
                      '((:toc-entry
                         (lambda (ctx)
                           (format "T<~a/~a>"
                                   (getf ctx :title)
                                   (getf ctx :number))))))))
              (document (eikonal.eikon:eikon-document-load path))
              (toc (block-of-kind document :toc))
              (children (and toc (coerce (eikonal.document:node-children toc)
                                         'list)))
              (entry (find "T<One/1>" children
                           :key (lambda (node)
                                  (and (eq (eikonal.document:node-kind node) :text)
                                       (eikonal.document:node-text node)))
                           :test #'string=)))
         (and toc
              entry
              (equal "#one" (getf (eikonal.document:node-attributes entry)
                                  :link))
              (search "T<One/1>" (eikonal.document:node-plain-text toc))))
       nil)

(check "toc-entry 槽输出类型被校验"
       (let* ((path (write-file
                     (merge-pathnames "display-toc-entry-bad.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              "(block :toc '() :attributes (list :depth 2))"
                              (heading "One" 1))
                      :functions
                      '((:toc-entry (lambda (ctx) 42)))))))
         (handler-case
             (progn (eikonal.eikon:eikon-document-load path) nil)
           (eikonal.display:display-type-error () t)))
       nil)

(check "TOC 保留 inline 标签样式与链接"
       (let* ((path (write-file
                     (merge-pathnames "display-styled-toc.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              "(block :toc '() :attributes (list :depth 2))"
                              (heading "One" 1 :label "sec-one"))
                      :functions
                      '((:heading-label
                         (lambda (ctx)
                           (list (make-text-run "B" :attributes (list :bold t))
                                 (make-text-run "1 "))))))))
              (document (eikonal.eikon:eikon-document-load path))
              (toc (block-of-kind document :toc))
              (children (and toc (coerce (eikonal.document:node-children toc)
                                         'list)))
              (bold (find "B" children
                          :key (lambda (node)
                                 (and (eq (eikonal.document:node-kind node) :text)
                                      (eikonal.document:node-text node)))
                          :test #'string=))
              (title (find "One" children
                           :key (lambda (node)
                                  (and (eq (eikonal.document:node-kind node) :text)
                                       (eikonal.document:node-text node)))
                           :test #'string=)))
         (and toc
              bold
              title
              (eq t (getf (eikonal.document:node-attributes bold) :bold))
              (equal "#one" (getf (eikonal.document:node-attributes bold)
                                   :link))
              (equal "#one" (getf (eikonal.document:node-attributes title)
                                   :link))
              (search "B1  One" (eikonal.document:node-plain-text toc))))
       nil)

(check "带样式 inline 标题标签在版面保留样式"
       (let* ((path (write-file
                     (merge-pathnames "display-styled-label.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list (heading "One" 1))
                      :functions
                      '((:heading-label
                         (lambda (ctx)
                           (list (make-text-run "B" :attributes (list :bold t))
                                 (make-text-run "1 "))))))))
              (document (eikonal.eikon:eikon-document-load path))
              (node (first (headings-of document)))
              (label (eikonal.eikon:eikon-heading-label-for-node document node)))
         (and (listp label)
              (eikonal.typesetting:make-fixed-metrics)
              (let*
                  ((layout
                     (let ((eikonal.typesetting:*typeset-section-numbers-p* t))
                       (eikonal.typesetting:typeset-document
                        document (eikonal.typesetting:make-fixed-metrics)
                        :width 600
                        :style-context
                        (lambda (node start end attributes)
                          (declare (ignore node start end))
                          (list* :text-style
                                 (if (getf attributes :bold)
                                     :bold-sentinel
                                     :regular-sentinel)
                                 attributes)))))
                   (boxes (layout-text-boxes layout))
                   (bold (find "B" boxes
                               :key #'eikonal.typesetting:text-box-string
                               :test #'string=))
                   (plain (find "1 " boxes
                                :key #'eikonal.typesetting:text-box-string
                                :test #'string=)))
                (and bold plain
                     (eq (eikonal.typesetting:text-box-style bold) :bold-sentinel)
                     (eq (eikonal.typesetting:text-box-style plain)
                         :regular-sentinel)
                     (search "B1 One" (layout-text layout))))))
       nil)

(check "修改函数标记文档并清缓存"
       (let* ((path (write-file
                     (merge-pathnames "display-setter.eikon" *dir*)
                     (page-source :generic
                                  :forms (list (heading "One" 1 :label "sec-one")))))
              (document (eikonal.eikon:eikon-document-load path))
              (node (first (headings-of document)))
              (before-modified
                (eikonal.base:tree-document-modified-p document))
              (before-label
                (eikonal.eikon:eikon-heading-label-for-node document node)))
         (check "载入后未修改且使用默认标签"
                (and (not before-modified) (equal before-label "1 "))
                (format nil "modified=~s label=~s" before-modified before-label))
         (eikonal.eikon:eikon-document-set-display-functions
          document
          '((:heading-label (lambda (ctx) "X "))))
         (check "修改后标记文档并立即生效"
                (and (eikonal.base:tree-document-modified-p document)
                     (equal (eikonal.eikon:eikon-heading-label-for-node
                             document node)
                            "X ")))
         (eikonal.clim.raster-image:with-output-to-rgba-pattern
             (stream :width 600 :height 800)
           (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
                  (before-layout
                    (let ((eikonal.typesetting:*typeset-section-numbers-p* t))
                      (eikonal.typesetting:typeset-document
                       document metrics :width 600)))
                  (before-text (layout-text before-layout)))
             (eikonal.eikon:eikon-document-set-display-functions
              document '((:heading-label (lambda (ctx) "Y "))))
             (let* ((after-layout
                      (let ((eikonal.typesetting:*typeset-section-numbers-p* t))
                        (eikonal.typesetting:typeset-document
                         document metrics :width 600)))
                    (after-text (layout-text after-layout)))
               (check "改函数后旧版面缓存失效"
                      (and (search "X " before-text)
                           (search "Y " after-text))
                      (format nil "before=~s after=~s"
                              (and (search "X " before-text) t)
                              (and (search "Y " after-text) t))))))
         (let ((old-functions (eikonal.eikon:eikon-document-display-functions
                               document)))
           (check "非法函数集合拒绝并回滚"
                  (handler-case
                      (progn
                        (eikonal.eikon:eikon-document-set-display-functions
                         document '((:no-such-slot (lambda (ctx) "x"))))
                        nil)
                    (eikonal.display:display-slot-error ()
                      (equal old-functions
                             (eikonal.eikon:eikon-document-display-functions
                              document))))))
         t)
       nil)

(check "标题槽结果缓存与改函数失效"
       (let* ((helper-name 'de23-cache-probe)
              (path (write-file
                     (merge-pathnames "display-cache.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list (heading "One" 1))
                      :functions
                      '((:heading-label
                         (lambda (ctx) (de23-cache-probe (getf ctx :number))))))))
              (before *cache-probe-calls*))
         (unwind-protect
              (progn
                (eikonal.display:register-display-helper helper-name #'cache-probe)
                (let* ((document (eikonal.eikon:eikon-document-load path))
                       (node (first (headings-of document))))
                  (eikonal.eikon:eikon-heading-label-for-node document node)
                  (eikonal.eikon:eikon-heading-label-for-node document node)
                  (check "重复解析命中缓存"
                         (= 1 (- *cache-probe-calls* before))
                         (format nil "calls=~d" (- *cache-probe-calls* before)))
                  (eikonal.eikon:eikon-document-set-display-functions
                   document
                   '((:heading-label
                      (lambda (ctx) (de23-cache-probe (getf ctx :number))))))
                  (eikonal.eikon:eikon-heading-label-for-node document node)
                  (check "改函数后缓存失效"
                         (= 2 (- *cache-probe-calls* before))
                         (format nil "calls=~d" (- *cache-probe-calls* before)))))
           (eikonal.display:unregister-display-helper helper-name)))
       nil)

(check "style 切换默认槽与页面覆盖保留"
       (let* ((plain-path (write-file
                           (merge-pathnames "display-style-plain.eikon" *dir*)
                           (page-source :generic
                                        :forms (list (heading "One" 1)))))
              (override-path (write-file
                              (merge-pathnames "display-style-override.eikon" *dir*)
                              (page-source
                               :generic
                               :forms (list (heading "One" 1))
                               :functions
                               '((:heading-label (lambda (ctx) "X "))))))
              (plain (eikonal.eikon:eikon-document-load plain-path))
              (override (eikonal.eikon:eikon-document-load override-path))
              (plain-node (first (headings-of plain)))
              (override-node (first (headings-of override))))
         (and (equal (eikonal.eikon:eikon-heading-label-for-node plain plain-node)
                     "1 ")
              (equal (eikonal.eikon:eikon-heading-label-for-node override override-node)
                     "X ")
              (progn
                (eikonal.eikon:eikon-document-set-style plain "book")
                (eikonal.eikon:eikon-document-set-style override "book")
                (and (equal (eikonal.eikon:eikon-heading-label-for-node
                             plain plain-node)
                            "第 1 章 ")
                     (equal (eikonal.eikon:eikon-heading-label-for-node
                             override override-node)
                            "X ")))))
       nil)

(check "列表 marker 默认槽与上下文"
       (let* ((bullet (eikonal.document:make-block
                       :list-item (list (eikonal.document:make-text-run "One"))
                       :attributes '(:marker "-")))
              (ordered (eikonal.document:make-block
                        :list-item (list (eikonal.document:make-text-run "Two"))
                        :attributes '(:marker "1.")))
              (checked (eikonal.document:make-block
                        :list-item (list (eikonal.document:make-text-run "Done"))
                        :attributes '(:checked t)))
              (unchecked (eikonal.document:make-block
                          :list-item (list (eikonal.document:make-text-run "Todo"))
                          :attributes '(:checked nil)))
              (document (eikonal.eikon:make-eikon-document
                         :nodes (list bullet ordered checked unchecked)
                         :style (eikonal.eikon:find-eikon-style "generic")
                         :style-name "generic"))
              (bullet-context (eikonal.eikon::eikon-list-marker-context
                               document bullet))
              (ordered-context (eikonal.eikon::eikon-list-marker-context
                                document ordered)))
         (and (equal (eikonal.eikon:eikon-list-marker-value document bullet)
                     "• ")
              (equal (eikonal.eikon:eikon-list-marker-value document ordered)
                     "1. ")
              (equal (eikonal.eikon:eikon-list-marker-value document checked)
                     "☑ ")
              (equal (eikonal.eikon:eikon-list-marker-value document unchecked)
                     "☐ ")
              (eq (getf bullet-context :kind) :unordered)
              (eq (getf ordered-context :kind) :ordered)
              (equal (getf ordered-context :marker) "1.")
              (eq (getf ordered-context :checked) nil)))
       nil)

(check "列表 marker 槽页面覆盖进入版面"
       (let* ((path (write-file
                     (merge-pathnames "display-list-marker.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              "(block :list-item (list \"Item\") :attributes (list :marker \"1.\"))")
                      :functions
                      '((:list-marker
                         (lambda (ctx) (format "[~a] " (getf ctx :kind))))))))
              (document (eikonal.eikon:eikon-document-load path))
              (item (first (list-items-of document)))
              (resolved (and item
                             (eikonal.eikon:eikon-list-marker-value
                              document item)))
              (layout (and item
                           (eikonal.typesetting:typeset-document
                            document (eikonal.typesetting:make-fixed-metrics)
                            :width 400))))
         (and item
              (equal resolved "[ORDERED] ")
              (search "[ORDERED] Item" (layout-text layout))))
       nil)

(defparameter *list-marker-style-functions*
  '((:list-marker
     (lambda (ctx)
       (list (make-text-run "M" :attributes '(:bold t))
             (make-text-run " "))))))

(check "列表 marker inline 样式进入版面"
       (let* ((path (write-file
                     (merge-pathnames "display-list-marker-style.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              "(block :list-item (list \"Item\") :attributes (list :marker \"1.\"))")
                      :functions *list-marker-style-functions*)))
              (document (eikonal.eikon:eikon-document-load path))
              (layout
                (eikonal.typesetting:typeset-document
                 document (eikonal.typesetting:make-fixed-metrics)
                 :width 400
                 :style-context
                 (lambda (node start end attributes)
                   (declare (ignore node start end))
                   (list* :text-style
                          (if (getf attributes :bold)
                              :bold-sentinel
                              :regular-sentinel)
                          attributes))))
              (boxes (layout-text-boxes layout))
              (bold (find "M" boxes
                          :key #'eikonal.typesetting:text-box-string
                          :test #'string=)))
         (and bold
              (eq (eikonal.typesetting:text-box-style bold) :bold-sentinel)
              (search "M Item" (layout-text layout))))
       nil)

(check "列表 marker 槽输出类型被校验"
       (let* ((path (write-file
                     (merge-pathnames "display-list-marker-bad.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              "(block :list-item (list \"Item\") :attributes (list :marker \"1.\"))")
                      :functions
                      '((:list-marker (lambda (ctx) 42)))))))
         (handler-case
             (let ((document (eikonal.eikon:eikon-document-load path)))
               (eikonal.eikon:eikon-list-marker-value
                document (first (list-items-of document)))
               nil)
           (eikonal.display:display-type-error () t)))
       nil)

(check "LaTeX 导出自定义列表标记使用 description"
       (let* ((path (write-file
                     (merge-pathnames "display-list-marker-export.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              "(block :list-item (list \"Item\") :attributes (list :marker \"1.\"))")
                      :functions
                      '((:list-marker (lambda (ctx) "X "))))))
              (document (eikonal.eikon:eikon-document-load path))
              (files (eikonal.eikon:eikon-export-latex
                      document
                      (merge-pathnames "latex-list-marker/" *dir*)
                      :basename "list-marker"))
              (latex (if files (read-file (first files)) "")))
         (and files
              (search "\\begin{description}" latex)
              (search "\\item[X]" latex)))
       nil)

(check "对象 name/number/caption-prefix 默认槽（generic）"
       (let* ((path (write-file
                     (merge-pathnames "display-object-generic.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              "(block :code (list (block :caption (list \"Cap\")) \"line\") :attributes nil)"))))
              (document (eikonal.eikon:eikon-document-load path))
              (node (block-of-kind document :code))
              (entry (and node (object-entry-of document node))))
         (and entry
              (equal (eikonal.eikon:eikon-object-slot-value
                      document entry :object-name)
                     "代码")
              (equal (eikonal.eikon:eikon-object-slot-value
                      document entry :object-number)
                     "1")
              (equal (eikonal.eikon:eikon-object-slot-value
                      document entry :caption-prefix)
                     "代码 1")))
       nil)

(check "对象 name/number/caption-prefix 默认槽（numeric 表）"
       (let* ((path (write-file
                     (merge-pathnames "display-object-numeric.eikon" *dir*)
                     (page-source
                      :numeric
                      :forms (list
                              "(block :table (list (block :caption (list \"Cap\")) (block :table-row (list (block :table-cell (list \"H\"))))) :attributes nil)"))))
              (document (eikonal.eikon:eikon-document-load path))
              (node (block-of-kind document :table))
              (entry (and node (object-entry-of document node))))
         (and entry
              (equal (eikonal.eikon:eikon-object-slot-value
                      document entry :object-name)
                     "TABLE")
              (equal (eikonal.eikon:eikon-object-slot-value
                      document entry :object-number)
                     "I")
              (equal (eikonal.eikon:eikon-object-slot-value
                      document entry :caption-prefix)
                     "TABLE I.")))
       nil)

(check "对象 object-number/caption-prefix 页面覆盖进入版面与导出"
       (let* ((path (write-file
                     (merge-pathnames "display-object-override.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              "(block :table (list (block :caption (list \"Cap\")) (block :table-row (list (block :table-cell (list \"H\"))))) :attributes nil)")
                      :functions
                      '((:object-number (lambda (ctx) "N7"))
                        (:caption-prefix
                         (lambda (ctx)
                           (format "P<~a/~a>"
                                   (getf ctx :number)
                                   (getf ctx :name))))))))
              (document (eikonal.eikon:eikon-document-load path))
              (node (block-of-kind document :table))
              (entry (and node (object-entry-of document node)))
              (layout (and node
                           (eikonal.typesetting:typeset-document
                            document (eikonal.typesetting:make-fixed-metrics)
                            :width 400)))
              (files (and node
                          (eikonal.eikon:eikon-export-latex
                           document
                           (merge-pathnames "latex-object/" *dir*)
                           :basename "object")))
              (latex (if files (read-file (first files)) "")))
         (and entry
              (equal (eikonal.eikon:eikon-object-slot-value
                      document entry :object-number)
                     "N7")
              (equal (eikonal.eikon:eikon-object-slot-value
                      document entry :caption-prefix)
                     "P<N7/表>")
              (search "P<N7/表>" (layout-text layout))
              (search "P<N7/表>" latex)))
       nil)

(check "旧 caption 字符串属性前缀 inline 样式进入版面"
       (let* ((block (eikonal.document:make-block
                      :code
                      (list (eikonal.document:make-text-run "line"))
                      :attributes (list :caption "Cap"
                                        :label "code/legacy")))
              (document
                (eikonal.eikon:make-eikon-document
                 :nodes (list block)
                 :fields (list (cons "functions"
                                     '((:caption-prefix
                                        (lambda (ctx)
                                          (list (make-text-run
                                                 "P" :attributes '(:bold t))))))))
                 :style (eikonal.eikon:find-eikon-style "generic")
                 :style-name "generic"))
              (layout
                (eikonal.typesetting:typeset-document
                 document (eikonal.typesetting:make-fixed-metrics)
                 :width 400
                 :style-context
                 (lambda (node start end attributes)
                   (declare (ignore node start end))
                   (list* :text-style
                          (if (getf attributes :bold)
                              :bold-sentinel
                              :regular-sentinel)
                          attributes))))
              (boxes (layout-text-boxes layout))
              (bold (find "P" boxes
                          :key #'eikonal.typesetting:text-box-string
                          :test #'string=)))
         (and bold
              (eq (eikonal.typesetting:text-box-style bold) :bold-sentinel)
              (search "P  Cap" (layout-text layout))))
       nil)

(check "对象 caption-prefix inline 样式进入版面"
       (let* ((path (write-file
                     (merge-pathnames "display-object-prefix-style.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              "(block :table (list (block :caption (list \"Cap\")) (block :table-row (list (block :table-cell (list \"H\"))))) :attributes nil)")
                      :functions
                      '((:caption-prefix
                         (lambda (ctx)
                           (list (make-text-run
                                  "P" :attributes '(:bold t)))))))))
              (document (eikonal.eikon:eikon-document-load path))
              (layout
                (eikonal.typesetting:typeset-document
                 document (eikonal.typesetting:make-fixed-metrics)
                 :width 400
                 :style-context
                 (lambda (node start end attributes)
                   (declare (ignore node start end))
                   (list* :text-style
                          (if (getf attributes :bold)
                              :bold-sentinel
                              :regular-sentinel)
                          attributes))))
              (boxes (layout-text-boxes layout))
              (bold (find "P" boxes
                          :key #'eikonal.typesetting:text-box-string
                          :test #'string=)))
         (and bold
              (eq (eikonal.typesetting:text-box-style bold) :bold-sentinel)
              (search "P  Cap" (layout-text layout))))
       nil)

(check "对象 caption-prefix 槽输出类型被校验"
       (let* ((path (write-file
                     (merge-pathnames "display-object-bad.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              "(block :code (list (block :caption (list \"Cap\")) \"line\") :attributes nil)")
                      :functions
                      '((:caption-prefix (lambda (ctx) 42))))))
              (document (eikonal.eikon:eikon-document-load path))
              (node (block-of-kind document :code))
              (entry (and node (object-entry-of document node))))
         (handler-case
             (progn
               (eikonal.eikon:eikon-object-slot-value
                document entry :caption-prefix)
               nil)
           (eikonal.display:display-type-error () t)))
       nil)

(check "交叉引用 reference-label 槽页面覆盖并刷新"
       (let* ((path (write-file
                     (merge-pathnames "display-reference-label.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              (heading "Target" 1 :label "target")
                              "(block :paragraph (list (xref \"target\")))")
                      :functions
                      '((:reference-label
                         (lambda (ctx) (format "REF~a" (getf ctx :number))))))))
              (document (eikonal.eikon:eikon-document-load path))
              (reference (first (cross-references-of document)))
              (initial (and reference
                            (eikonal.eikon:cross-reference-display-text
                             reference :document document))))
         (eikonal.eikon:eikon-document-set-display-functions
          document
          '((:reference-label
             (lambda (ctx) (format "X~a" (getf ctx :number))))))
         (and reference
              (equal initial "REF1")
              (equal (eikonal.eikon:cross-reference-display-text
                      reference :document document)
                     "X1")))
       nil)

(defparameter *reference-run-functions*
  '((:reference-label
     (lambda (ctx)
       (list (make-text-run "B" :attributes '(:bold t))
             (make-text-run "1")
             (make-text-run "2"
                            :attributes '(:script :super
                                          :strikethrough t)))))))

(defparameter *reference-width-functions*
  '((:reference-label
     (lambda (ctx)
       (list (make-text-run "B" :attributes '(:bold t))
             (make-text-run "1"))))))

(check "交叉引用 run 宽度使用真实字体度量"
       (let* ((path (write-file
                     (merge-pathnames "display-reference-width.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              (heading "Target" 1 :label "target")
                              "(block :paragraph (list (xref \"target\")))")
                      :functions *reference-width-functions*)))
              (document (eikonal.eikon:eikon-document-load path))
              (reference (first (cross-references-of document))))
         (eikonal.clim.raster-image:with-output-to-rgba-pattern
             (stream :width 400 :height 200)
           (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
                  (base (eikonal.clim:medium-text-style stream))
                  (size (eikonal.clim:text-style-size base))
                  (bold-style (eikonal.clim:make-text-style
                               (eikonal.clim:text-style-family base)
                               :bold size)))
             (eikonal.typesetting:typeset-document
              document metrics :width 400)
             (let* ((runs (eikonal.eikon::cross-reference-cached-display-runs
                           reference))
                    (bold (find "B" runs :key #'first :test #'string=))
                    (plain (find "1" runs :key #'first :test #'string=))
                    (expected-bold
                      (nth-value 0 (eikonal.typesetting:measure-run
                                    metrics bold-style "B")))
                    (expected-plain
                      (nth-value 0 (eikonal.typesetting:measure-run
                                    metrics base "1"))))
               (and bold plain
                    (= (third bold) expected-bold)
                    (= (third plain) expected-plain))))))
       nil)

(check "交叉引用 reference-label inline 样式进入绘制 runs"
       (let* ((path (write-file
                     (merge-pathnames "display-reference-runs.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              (heading "Target" 1 :label "target")
                              "(block :paragraph (list (xref \"target\")))")
                      :functions *reference-run-functions*)))
              (document (eikonal.eikon:eikon-document-load path))
              (reference (first (cross-references-of document))))
         (eikonal.typesetting:typeset-document
          document (eikonal.typesetting:make-fixed-metrics) :width 400)
         (let ((runs (and reference
                          (eikonal.eikon::cross-reference-cached-display-runs
                           reference))))
           (and runs
                (equal (apply #'concatenate 'string (mapcar #'first runs))
                       "B12")
                (let ((bold (find "B" runs :key #'first :test #'string=)))
                  (and bold (eq t (getf (second bold) :bold))))
                (let ((plain (find "1" runs :key #'first :test #'string=)))
                  (and plain (null (getf (second plain) :bold))))
                (let ((script (find "2" runs :key #'first :test #'string=)))
                  (and script
                       (eq :super (getf (second script) :script))
                       (eq t (getf (second script) :strikethrough)))))))
       nil)

(check "带样式交叉引用与脚注标记在 CLIM stream 上绘制"
       (let* ((path (write-file
                     (merge-pathnames "display-inline-objects-draw.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              (heading "Target" 1 :label "target")
                              "(block :paragraph (list \"See \" (xref \"target\") \" and \" (footnote (document \"note\")) \".\"))")
                      :functions
                      '((:reference-label
                         (lambda (ctx)
                           (list (make-text-run "R" :attributes '(:bold t))
                                 (make-text-run "1"))))
                        (:footnote-marker
                         (lambda (ctx)
                           (if (eql (getf ctx :mode) :reference)
                               (list (make-text-run "M" :attributes '(:bold t)))
                               (list (make-text-run "[M]" :attributes '(:bold t))))))))))
              (document (eikonal.eikon:eikon-document-load path))
              (reference (first (cross-references-of document)))
              (footnote (first (footnotes-of document))))
         (and reference footnote
              (eikonal.clim.raster-image:with-output-to-rgba-pattern
                  (stream :width 400 :height 200)
                (let* ((metrics (eikonal.editor.base:make-clim-metrics stream)))
                  (eikonal.typesetting:typeset-document
                   document metrics :width 400)
                  (eikonal.clim:with-drawing-options
                      (stream :text-style
                              (eikonal.clim:make-text-style :fix :roman 10))
                    (eikonal.editor.api:draw-inline-object
                     reference stream 10 50 10)
                    (eikonal.editor.api:draw-inline-object
                     footnote stream 40 50 10))
                  t))))
       nil)

(check "交叉引用 reference-label 槽输出类型被校验"
       (let* ((path (write-file
                     (merge-pathnames "display-reference-bad.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              (heading "Target" 1 :label "target")
                              "(block :paragraph (list (xref \"target\")))")
                      :functions
                      '((:reference-label (lambda (ctx) 42))))))
              (document (eikonal.eikon:eikon-document-load path))
              (reference (first (cross-references-of document))))
         (handler-case
             (progn
               (eikonal.eikon:cross-reference-display-text
                reference :document document)
               nil)
           (eikonal.display:display-type-error () t)))
       nil)

(check "公式编号/label 默认槽与上下文"
       (let* ((formula (eikonal.math:math (eikonal.math:seq "x")))
              (node (eikonal.document:make-inline-object formula))
              (document (eikonal.eikon:make-eikon-document
                         :nodes (list node)
                         :style (eikonal.eikon:find-eikon-style "generic")
                         :style-name "generic"))
              (context (eikonal.eikon::eikon-equation-display-context
                        document node)))
         (and (equal (eikonal.eikon:eikon-equation-slot-value
                      document node :equation-number)
                     "1")
              (equal (eikonal.eikon:eikon-equation-slot-value
                      document node :equation-label)
                     "(1)")
              (= 1 (getf context :counter))
              (equal (getf context :default-label) "(1)")))
       nil)

(check "公式编号/label 槽页面覆盖进入版面"
       (let* ((path (write-file
                     (merge-pathnames "display-equation.eikon" *dir*)
                     (page-source
                      :generic
                      :requires '("eikonal.eikon" "eikonal.math")
                      :forms (list "(math (seq \"x\"))")
                      :functions
                      '((:equation-number
                         (lambda (ctx) (format "E~a" (getf ctx :number))))
                        (:equation-label
                         (lambda (ctx) (format "<~a>" (getf ctx :number))))))))
              (document (eikonal.eikon:eikon-document-load path))
              (node (equation-node-of document))
              (number (and node
                           (eikonal.eikon:eikon-equation-slot-value
                            document node :equation-number)))
              (label (and node
                          (eikonal.eikon:eikon-equation-slot-value
                           document node :equation-label)))
              (layout (and node
                           (eikonal.typesetting:typeset-document
                            document (eikonal.typesetting:make-fixed-metrics)
                            :width 400 :equation-numbers t))))
         (and node
              (equal number "E1")
              (equal label "<E1>")
              (search "<E1>" (layout-text layout))))
       nil)

(check "公式 label inline 样式进入版面"
       (let* ((path (write-file
                     (merge-pathnames "display-equation-label-style.eikon" *dir*)
                     (page-source
                      :generic
                      :requires '("eikonal.eikon" "eikonal.math")
                      :forms (list "(math (seq \"x\"))")
                      :functions
                      '((:equation-label
                         (lambda (ctx)
                           (list (make-text-run
                                  "E" :attributes '(:bold t)))))))))
              (document (eikonal.eikon:eikon-document-load path))
              (layout
                (eikonal.typesetting:typeset-document
                 document (eikonal.typesetting:make-fixed-metrics)
                 :width 400 :equation-numbers t
                 :style-context
                 (lambda (node start end attributes)
                   (declare (ignore node start end))
                   (list* :text-style
                          (if (getf attributes :bold)
                              :bold-sentinel
                              :regular-sentinel)
                          attributes))))
              (boxes (layout-text-boxes layout))
              (bold (find "E" boxes
                          :key #'eikonal.typesetting:text-box-string
                          :test #'string=)))
         (and bold
              (eq (eikonal.typesetting:text-box-style bold) :bold-sentinel)
              (search "E" (layout-text layout))))
       nil)

(check "公式编号槽输出类型被校验"
       (let* ((path (write-file
                     (merge-pathnames "display-equation-bad.eikon" *dir*)
                     (page-source
                      :generic
                      :requires '("eikonal.eikon" "eikonal.math")
                      :forms (list "(math (seq \"x\"))")
                      :functions
                      '((:equation-number (lambda (ctx) 42)))))))
         (handler-case
             (let ((document (eikonal.eikon:eikon-document-load path)))
               (eikonal.eikon:eikon-equation-slot-value
                document (equation-node-of document) :equation-number)
               nil)
           (eikonal.display:display-type-error () t)))
       nil)

(check "LaTeX 导出自定义公式标号使用 tag*"
       (let* ((path (write-file
                     (merge-pathnames "display-equation-export.eikon" *dir*)
                     (page-source
                      :generic
                      :requires '("eikonal.eikon" "eikonal.math")
                      :forms (list "(math (seq \"x\"))")
                      :functions
                      '((:equation-label (lambda (ctx) "custom"))))))
              (document (eikonal.eikon:eikon-document-load path))
              (files (eikonal.eikon:eikon-export-latex
                      document
                      (merge-pathnames "latex-equation/" *dir*)
                      :basename "equation"))
              (latex (if files (read-file (first files)) "")))
         (and files (search "\\tag*{custom}" latex)))
       nil)

(check "front-matter label 槽页面覆盖进入版面"
       (let* ((path (write-file
                     (merge-pathnames "display-front-matter-label.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              "(block :keywords (list \"alpha\"))"
                              "(block :abstract (list \"Summary\"))")
                      :functions
                      '((:front-matter-label
                         (lambda (ctx)
                           (if (eql (getf ctx :kind) :keywords)
                               "KW"
                               "ABS")))))))
              (document (eikonal.eikon:eikon-document-load path))
              (layout (eikonal.typesetting:typeset-document
                       document (eikonal.typesetting:make-fixed-metrics)
                       :width 400)))
         (and (equal (eikonal.eikon:eikon-front-matter-label-value
                      document :keywords)
                     "KW")
              (equal (eikonal.eikon:eikon-front-matter-label-value
                      document :abstract)
                     "ABS")
              (search "KW  alpha" (layout-text layout))
              (search "ABS  Summary" (layout-text layout))))
       nil)

(check "front-matter label inline 样式进入版面"
       (let* ((path (write-file
                     (merge-pathnames "display-front-matter-style.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              "(block :keywords (list \"alpha\"))")
                      :functions
                      '((:front-matter-label
                         (lambda (ctx)
                           (list (make-text-run
                                  "KW" :attributes '(:bold t)))))))))
              (document (eikonal.eikon:eikon-document-load path))
              (layout
                (eikonal.typesetting:typeset-document
                 document (eikonal.typesetting:make-fixed-metrics)
                 :width 400
                 :style-context
                 (lambda (node start end attributes)
                   (declare (ignore node start end))
                   (list* :text-style
                          (if (getf attributes :bold)
                              :bold-sentinel
                              :regular-sentinel)
                          attributes))))
              (boxes (layout-text-boxes layout))
              (bold (find "KW" boxes
                          :key #'eikonal.typesetting:text-box-string
                          :test #'string=)))
         (and bold
              (eq (eikonal.typesetting:text-box-style bold) :bold-sentinel)
              (search "KW  alpha" (layout-text layout))))
       nil)

(check "metadata label 进入标题页"
       (let* ((path (write-file
                     (merge-pathnames "display-metadata-label.eikon" *dir*)
                     (page-source
                      :generic
                      :fields '(:title "Book Title" :author "Ada" :date "2026")
                      :forms (list "(block :title-page '() :attributes '())")
                      :functions
                      '((:metadata-label
                         (lambda (ctx)
                           (if (eql (getf ctx :field) :author)
                               "A: "
                               (if (eql (getf ctx :field) :title)
                                   "T: "
                                   ""))))))))
              (document (eikonal.eikon:eikon-document-load path))
              (title-page (block-of-kind document :title-page))
              (text (and title-page
                         (eikonal.document:node-plain-text title-page))))
         (and title-page
              (search "T: Book Title" text)
              (search "A: Ada" text)
              (search "2026" text)
              (not (search "A: 2026" text))))
       nil)

(check "metadata label inline 样式进入标题页"
       (let* ((path (write-file
                     (merge-pathnames "display-metadata-label-style.eikon" *dir*)
                     (page-source
                      :generic
                      :fields '(:title "Book Title" :author "Ada")
                      :forms (list "(block :title-page '() :attributes '())")
                      :functions
                      '((:metadata-label
                         (lambda (ctx)
                           (if (eql (getf ctx :field) :title)
                               (list (make-text-run
                                      "T: " :attributes '(:bold t)))
                               (list (make-text-run "A: ")))))))))
              (document (eikonal.eikon:eikon-document-load path))
              (title-page (block-of-kind document :title-page))
              (children (and title-page
                             (coerce (eikonal.document:node-children title-page)
                                     'list)))
              (title-label (find "T: " children
                                 :key (lambda (node)
                                        (and (typep node 'eikonal.document:text-run)
                                             (eikonal.document:node-text node)))
                                 :test #'string=))
              (title (find "Book Title" children
                           :key (lambda (node)
                                  (and (typep node 'eikonal.document:text-run)
                                       (eikonal.document:node-text node)))
                           :test #'string=)))
         (and title-page
              title-label
              title
              (search "T: Book Title"
                      (eikonal.document:node-plain-text title-page))
              (eq t (getf (eikonal.document:node-attributes title-label) :bold))
              (eql 1 (getf (eikonal.document:node-attributes title-label)
                           :heading-level))
              (eql 1 (getf (eikonal.document:node-attributes title) :heading-level))))
       nil)

(check "title-page-content 槽覆盖整体标题页"
       (let* ((path (write-file
                     (merge-pathnames "display-title-page-content.eikon" *dir*)
                     (page-source
                      :generic
                      :fields '(:title "Book Title" :author "Ada")
                      :forms (list "(block :title-page '() :attributes '())")
                      :functions
                      '((:title-page-content
                         (lambda (ctx)
                           (list (make-text-run "CUSTOM ")
                                 (make-text-run (getf ctx :title))
                                 (make-line-break)
                                 (make-text-run "by ")
                                 (make-text-run (getf ctx :author)))))))))
              (document (eikonal.eikon:eikon-document-load path))
              (title-page (block-of-kind document :title-page))
              (text (and title-page
                         (eikonal.document:node-plain-text title-page))))
         (and title-page
              (search "CUSTOM Book Title" text)
              (search "by Ada" text)))
       nil)

(check "title-page-content 缓存按节点修订复用"
       (let* ((path (write-file
                     (merge-pathnames "display-title-page-cache.eikon" *dir*)
                     (page-source
                      :generic
                      :fields '(:title "Book Title")
                      :forms (list "(block :title-page '() :attributes '())"))))
              (document (eikonal.eikon:eikon-document-load path))
              (title-page (block-of-kind document :title-page))
              (cache (eikonal.eikon::eikon-document-display-slot-cache
                      document)))
         (eikonal.eikon::eikon-title-page-content-value
          document title-page)
         (let ((before (hash-table-count cache)))
           (eikonal.eikon::eikon-title-page-content-value
            document title-page)
           (= before (hash-table-count cache))))
       nil)

(check "generated-block-content 覆盖 TOC"
       (let* ((path (write-file
                     (merge-pathnames "display-generated-content.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              (heading "One" 1 :label "one")
                              "(block :toc '() :attributes (list :depth 2))")
                      :functions
                      '((:generated-block-content
                         (lambda (ctx)
                           (list (make-text-run "CUSTOM TOC"))))))))
              (document (eikonal.eikon:eikon-document-load path))
              (toc (block-of-kind document :toc)))
         (and toc
              (equal (eikonal.document:node-plain-text toc) "CUSTOM TOC")))
       nil)

(check "bibliography-content 槽覆盖整体文献块"
       (let* ((document
                (bibliography-document
                 '((:bibliography-content
                    (lambda (ctx)
                      (list (make-block
                             :paragraph
                             (list (make-text-run "CUSTOM BIB")))))))))
              (bibliography (block-of-kind document :bibliography)))
         (and bibliography
              (equal (eikonal.document:node-plain-text bibliography)
                     "CUSTOM BIB")))
       nil)

(check "上下文快照与 revision token"
       (let* ((slot (eikonal.display:find-display-slot :title-page-content))
              (context-a (list :title "T"
                               :default-nodes
                               (list (eikonal.document:make-text-run "X"))))
              (context-b (list :title "T"
                               :default-nodes
                               (list (eikonal.document:make-text-run "X"))))
              (context-c (list :title "T"
                               :default-nodes
                               (list (eikonal.document:make-text-run "Y"))))
              (snapshot (eikonal.eikon:eikon-display-context-snapshot
                         context-a)))
         (and (equal (eikonal.eikon:eikon-display-context-revision-token
                      slot context-a)
                     (eikonal.eikon:eikon-display-context-revision-token
                      slot context-b))
              (not (equal
                    (eikonal.eikon:eikon-display-context-revision-token
                     slot context-a)
                    (eikonal.eikon:eikon-display-context-revision-token
                     slot context-c)))
              (eikonal.display:display-snapshot-p snapshot)
              (equal (getf (eikonal.display:display-snapshot-plist snapshot)
                           :title)
                     "T")
              (not (eq (getf (eikonal.display:display-snapshot-plist snapshot)
                             :default-nodes)
                       (getf context-a :default-nodes)))))
       nil)

(check "bibliography-entry 默认槽生成块内容"
       (let* ((document (bibliography-document))
              (bibliography (block-of-kind document :bibliography)))
         (and bibliography
              (search "[1]  probe-key"
                      (eikonal.document:node-plain-text bibliography))
              (every (lambda (child)
                       (eq (eikonal.document:node-kind child) :block))
                     (coerce (eikonal.document:node-children bibliography)
                             'list))))
       nil)

(check "bibliography-entry 槽页面覆盖块内容"
       (let* ((document
                (bibliography-document
                 '((:bibliography-entry
                    (lambda (ctx)
                      (list (make-block
                             :paragraph
                             (list (make-text-run
                                    (format "BIB<~a>"
                                            (getf ctx :key)))))))))))
              (bibliography (block-of-kind document :bibliography)))
         (and bibliography
              (search "BIB<probe-key>"
                      (eikonal.document:node-plain-text bibliography))))
       nil)

(check "LaTeX 导出使用自定义 bibliography-entry"
       (let* ((document
                (bibliography-document
                 '((:bibliography-entry
                    (lambda (ctx)
                      (list (make-block
                             :paragraph
                             (list (make-text-run
                                    (format "BIB<~a>"
                                            (getf ctx :key)))))))))))
              (files (eikonal.eikon:eikon-export-latex
                      document
                      (merge-pathnames "latex-bib-entry/" *dir*)
                      :basename "bib-entry"))
              (latex (if files (read-file (first files)) "")))
         (and files
              (search "BIB<probe-key>" latex)))
       nil)

(check "bibliography-entry 槽输出类型被校验"
       (handler-case
           (progn
             (bibliography-document
              '((:bibliography-entry (lambda (ctx) 42))))
             nil)
         (eikonal.display:display-type-error () t))
       nil)

(check "citation-label 默认 numeric 槽"
       (multiple-value-bind (document object) (citation-document)
         (and (equal (eikonal.eikon:eikon-citation-display-body
                      object document)
                     "[1]")
              (equal (eikonal.eikon:eikon-citation-label-value
                      document object)
                     "[1]")))
       nil)

(check "citation-label 槽页面覆盖 numeric 引用显示"
       (multiple-value-bind (document object) (citation-document
                                               '((:citation-label
                                                  (lambda (ctx)
                                                    (format "C~a"
                                                            (first
                                                             (getf ctx :numbers))))))) 
         (equal (eikonal.eikon:eikon-citation-display-body
                 object document)
                "C1"))
       nil)

(check "citation-label inline 样式返回 provider runs"
       (multiple-value-bind (document object)
           (citation-document
            '((:citation-label
               (lambda (ctx)
                 (list (make-text-run
                        "C" :attributes '(:bold t))
                       (make-text-run "1"))))))
         (multiple-value-bind (body numeric runs)
             (eikonal.eikon:eikon-citation-display-body object document)
           (and (equal body "C1")
                (eq numeric t)
                runs
                (equal (apply #'concatenate 'string
                              (mapcar #'first runs))
                       "C1")
                (eq t (getf (second (first runs)) :bold)))))
       nil)

(check "citation-label 作者年槽页面覆盖返回非数字正文"
       (let* ((object (make-instance 'probe-citation))
              (document
                (eikonal.eikon:make-eikon-document
                 :nodes (list (eikonal.document:make-inline-object object))
                 :fields (list (cons "functions"
                                     '((:citation-label
                                        (lambda (ctx) "CUSTOM AY")))))
                 :style (eikonal.eikon:find-eikon-style "generic")
                 :style-name "generic")))
         (multiple-value-bind (body numeric)
             (eikonal.eikon:eikon-citation-display-body object document)
           (and (equal body "CUSTOM AY") (null numeric))))
       nil)

(check "citation-label 槽输出类型被校验"
       (multiple-value-bind (document object) (citation-document
                                               '((:citation-label
                                                  (lambda (ctx) 42))))
         (handler-case
             (progn
               (eikonal.eikon:eikon-citation-display-body object document)
               nil)
           (eikonal.display:display-type-error () t)))
       nil)

(check "脚注 marker 默认槽（reference/text 两面）"
       (let* ((path (write-file
                     (merge-pathnames "display-footnote-default.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              "(block :paragraph (list \"See \" (footnote (document \"note\"))))"))))
              (document (eikonal.eikon:eikon-document-load path))
              (footnote (first (footnotes-of document))))
         (eikonal.document:document-prepare-display document)
         (and footnote
              (string= "[1]" (eikonal.eikon:footnote-marker-text footnote))
              (string= "1"
                       (eikonal.eikon::%footnote-marker-render-text footnote))
              (string= "[1]"
                       (eikonal.document:document-object-display-text footnote))))
       nil)

(check "脚注 marker inline 样式进入绘制 runs"
       (let* ((path (write-file
                     (merge-pathnames "display-footnote-marker-style.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              "(block :paragraph (list \"See \" (footnote (document \"note\"))))")
                      :functions
                      '((:footnote-marker
                         (lambda (ctx)
                           (if (eql (getf ctx :mode) :reference)
                               (list (make-text-run
                                      "M" :attributes '(:bold t)))
                               "[M]")))))))
              (document (eikonal.eikon:eikon-document-load path))
              (footnote (first (footnotes-of document))))
         (eikonal.document:document-prepare-display document)
         (eikonal.typesetting:typeset-document
          document (eikonal.typesetting:make-fixed-metrics) :width 400)
         (let ((runs (and footnote
                          (eikonal.eikon::footnote-cached-display-runs
                           footnote))))
           (and runs
                (equal (apply #'concatenate 'string (mapcar #'first runs))
                       "M")
                (eq t (getf (second (first runs)) :bold)))))
       nil)

(check "脚注 text marker inline 样式进入注文区"
       (let* ((path (write-file
                     (merge-pathnames "display-footnote-text-style.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              "(block :paragraph (list \"See \" (footnote (document \"note\"))))")
                      :functions
                      '((:footnote-marker
                         (lambda (ctx)
                           (if (eql (getf ctx :mode) :text)
                               (list (make-text-run
                                      "[M]" :attributes '(:bold t)))
                               "M")))))))
              (document (eikonal.eikon:eikon-document-load path))
              (footnote (first (footnotes-of document))))
         (eikonal.eikon::eikon-update-footnotes document)
         (let* ((area (eikonal.eikon::eikon-endnote-area-document
                       document (list footnote)))
                (entry (find :footnote-entry
                             (coerce (eikonal.document:document-nodes area)
                                     'list)
                             :key (lambda (node)
                                    (and (typep node 'eikonal.document:block)
                                         (eikonal.document:node-block-kind
                                          node)))))
                (marker (and entry
                             (find "[M]" (coerce (eikonal.document:node-children
                                                  entry)
                                                 'list)
                                   :key (lambda (node)
                                          (if (typep node
                                                     'eikonal.document:text-run)
                                              (eikonal.document:node-text node)
                                              ""))
                                   :test #'string=))))
           (and marker
                (eq t (getf (eikonal.document:node-attributes marker)
                            :bold)))))
       nil)

(check "脚注 marker 槽由页面函数覆盖并随改函数刷新"
       (let* ((path (write-file
                     (merge-pathnames "display-footnote-override.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              "(block :paragraph (list \"See \" (footnote (document \"note\"))))")
                      :functions
                      '((:footnote-marker
                         (lambda (ctx)
                           (if (eql (getf ctx :mode) :reference)
                               "D"
                               "[D]")))))))
              (document (eikonal.eikon:eikon-document-load path))
              (footnote (first (footnotes-of document))))
         (eikonal.document:document-prepare-display document)
         (let ((initial
                 (and (string= "[D]" (eikonal.eikon:footnote-marker-text footnote))
                      (string= "D"
                               (eikonal.eikon::%footnote-marker-render-text
                                footnote)))))
           (eikonal.eikon:eikon-document-set-display-functions
            document
            '((:footnote-marker
               (lambda (ctx)
                 (if (eql (getf ctx :mode) :reference)
                     "E"
                     "[E]")))))
           (and initial
                (string= "[E]" (eikonal.eikon:footnote-marker-text footnote))
                (string= "E"
                         (eikonal.eikon::%footnote-marker-render-text
                          footnote)))))
       nil)

(check "脚注 marker 槽输出类型被校验"
       (let* ((path (write-file
                     (merge-pathnames "display-footnote-bad.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list
                              "(block :paragraph (list \"See \" (footnote (document \"note\"))))")
                      :functions
                      '((:footnote-marker (lambda (ctx) 42)))))))
         (handler-case
             (progn (eikonal.eikon:eikon-document-load path) nil)
           (eikonal.display:display-type-error () t)))
       nil)

(check "显示函数/helper 编辑辅助、保存重开与命令注册"
       (let* ((path (write-file
                     (merge-pathnames "display-edit-function.eikon" *dir*)
                     (page-source
                      :generic
                      :helpers '((mark (lambda () "A")))
                      :functions
                      '((:heading-label (lambda (ctx) (mark))))
                      :forms (list (heading "One" 1)))))
              (saved (merge-pathnames "display-edit-function-saved.eikon" *dir*))
              (document (eikonal.eikon:eikon-document-load path))
              (node (first (headings-of document))))
         (eikonal.eikon:eikon-document-set-display-functions
          document
          (eikonal.eikon::eikon-display-functions-updated
           (eikonal.eikon:eikon-document-display-functions document)
           :heading-label '(lambda (ctx) "F ")))
         (eikonal.eikon:eikon-document-set-display-helpers
          document
          (eikonal.eikon::eikon-display-helpers-updated
           (eikonal.eikon:eikon-document-display-helpers document)
           "mark" '(lambda () "B ")))
         (eikonal.eikon:eikon-document-set-display-functions
          document
          (eikonal.eikon::eikon-display-functions-updated
           (eikonal.eikon:eikon-document-display-functions document)
           :heading-label '(lambda (ctx) (mark))))
         (eikonal.eikon:eikon-document-save document saved)
         (let ((reloaded (eikonal.eikon:eikon-document-load saved)))
           (and (equal (eikonal.eikon:eikon-heading-label-for-node
                        document node)
                       "B ")
                (equal (eikonal.eikon:eikon-heading-label-for-node
                        reloaded (first (headings-of reloaded)))
                       "B ")
                (not (null (eikonal.editor.api:find-command-by-name
                            "eikon-set-display-function"
                            'eikonal.editor.api:global-table)))
                (not (null (eikonal.editor.api:find-command-by-name
                            "eikon-set-display-helper"
                            'eikonal.editor.api:global-table))))))
       nil)

(check "展示函数/provider helper 进入 requires 推导"
       (let ((name 'provider-helper))
         (unwind-protect
              (progn
                (eikonal.display:register-display-helper
                 name (lambda (value) value) :owner :test-provider)
                (let* ((path (write-file
                              (merge-pathnames "display-provider-requires.eikon"
                                               *dir*)
                              (page-source
                               :generic
                               :forms (list (heading "One" 1))
                               :functions
                               '((:heading-label
                                  (lambda (ctx)
                                    (provider-helper
                                     (getf ctx :number))))))))
                       (saved (merge-pathnames
                               "display-provider-requires-saved.eikon" *dir*))
                       (document (eikonal.eikon:eikon-document-load path))
                       (providers
                         (eikonal.eikon:eikon-display-required-providers
                          document)))
                  (eikonal.eikon:eikon-document-save document saved)
                  (and (member "test-provider" providers :test #'string-equal)
                       (search "test-provider" (read-file saved)))))
           (eikonal.display:unregister-display-helper name)))
       nil)

(check "LaTeX 导出对 style 标题显示覆盖显式报不支持"
       (let ((name "display-heading-export"))
         (eikonal.eikon:define-eikon-style
          name
          :extends "generic"
          :display-slots '((:heading-label . (lambda (ctx) "S "))))
         (unwind-protect
              (let* ((path (write-file
                            (merge-pathnames
                             "display-heading-style-export.eikon" *dir*)
                            (page-source
                             :display-heading-export
                             :forms (list (heading "One" 1)))))
                     (document (eikonal.eikon:eikon-document-load path)))
                (handler-case
                    (progn
                      (eikonal.eikon:eikon-export-latex
                       document
                       (merge-pathnames "latex-heading-style/" *dir*)
                       :basename "heading-style")
                      nil)
                  (error (condition)
                    (search "标题显示" (princ-to-string condition)))))
           (eikonal.eikon:unregister-eikon-style name)))
       nil)

(check "LaTeX 导出对 style 层级标签覆盖显式报不支持"
       (let ((name "display-levels-export"))
         (eikonal.eikon:define-eikon-style
          name
          :extends "generic"
          :levels '((1 :name "Part" :label "Part ~d" :toc t)))
         (unwind-protect
              (let* ((path (write-file
                            (merge-pathnames
                             "display-heading-levels-export.eikon" *dir*)
                            (page-source
                             :display-levels-export
                             :forms (list (heading "One" 1)))))
                     (document (eikonal.eikon:eikon-document-load path)))
                (handler-case
                    (progn
                      (eikonal.eikon:eikon-export-latex
                       document
                       (merge-pathnames "latex-heading-levels/" *dir*)
                       :basename "heading-levels")
                      nil)
                  (error (condition)
                    (search "标题显示" (princ-to-string condition)))))
           (eikonal.eikon:unregister-eikon-style name)))
       nil)

(check "LaTeX 导出对页面标题显示覆盖显式报不支持"
       (let* ((path (write-file
                     (merge-pathnames "display-heading-export.eikon" *dir*)
                     (page-source
                      :generic
                      :forms (list (heading "One" 1))
                      :functions
                      '((:heading-label (lambda (ctx) "Custom "))))))
              (document (eikonal.eikon:eikon-document-load path)))
         (handler-case
             (progn
               (eikonal.eikon:eikon-export-latex
                document
                (merge-pathnames "latex-heading/" *dir*)
                :basename "heading")
               nil)
           (error (condition)
             (search "标题显示" (princ-to-string condition)))))
       nil)

(check "展示函数缺 provider 的页面只读打开"
       (let* ((path (write-file
                     (merge-pathnames "display-missing-provider.eikon" *dir*)
                     (format nil "(preamble :version 1 :requires (\"eikonal.eikon\" \"eikonal.nosuch\") :style :generic :functions ((:heading-label (lambda (ctx) (eikonal.nosuch:helper ctx)))))~%(document~%  (block :toc '() :attributes (list :depth 2))~%  (block :heading (list \"One\") :attributes (list :heading-level 1)))~%")))
              (document (eikonal.eikon:eikon-document-load path)))
         (and document
              (eikonal.editor.api:tree-document-read-only-p document)
              (null (find-package "EIKONAL.NOSUCH"))))
       nil)

(check "显示函数表单读取器拒绝尾随内容"
       (let ((original (symbol-function 'eikonal.eikon::eikon-read-line)))
         (unwind-protect
              (progn
                (setf (symbol-function 'eikonal.eikon::eikon-read-line)
                      (lambda (&rest arguments)
                        (declare (ignore arguments))
                        "(lambda (ctx) \"X\")"))
                (let ((form (eikonal.eikon::eikon-read-display-form
                             "Function form")))
                  (and (consp form)
                       (eq (first form) 'lambda)
                       (handler-case
                           (progn
                             (setf (symbol-function
                                    'eikonal.eikon::eikon-read-line)
                                   (lambda (&rest arguments)
                                     (declare (ignore arguments))
                                     "(lambda (ctx) \"X\") trailing"))
                             (eikonal.eikon::eikon-read-display-form
                              "Function form")
                             nil)
                         (error () t)))))
           (setf (symbol-function 'eikonal.eikon::eikon-read-line) original)))
       nil)

;;; ---------------------------------------------------------------------------
;;; Explicit errors
;;; ---------------------------------------------------------------------------

(defun load-page-with (functions helpers)
  (let ((path (write-file (merge-pathnames "display-bad.eikon" *dir*)
                          (page-source :generic
                                       :functions functions
                                       :helpers helpers
                                       :forms (list (heading "One" 1))))))
    (eikonal.eikon:eikon-document-load path)))

(check "未知标题槽在解析时报错"
       (let ((document (load-page-with
                        '((:unknown-display-slot (lambda (ctx) "x"))) nil)))
         (handler-case
             (progn (eikonal.eikon:eikon-heading-number-for-node
                     document (first (headings-of document)))
                    nil)
           (eikonal.display:display-slot-error () t)))
       nil)

(check "局部 helper 不能覆盖内建"
       (let ((document (load-page-with
                        nil
                        '((+ (lambda (a b) (+ a b)))))))
         (handler-case
             (progn (eikonal.eikon:eikon-heading-number-for-node
                     document (first (headings-of document)))
                    nil)
           (eikonal.display:display-helper-error () t)))
       nil)

(check "标题槽输出类型被校验"
       (let ((document
               (load-page-with
                '((:heading-number (lambda (ctx) 42))) nil)))
         (handler-case
             (progn (eikonal.eikon:eikon-heading-number-for-node
                     document (first (headings-of document)))
                    nil)
           (eikonal.display:display-type-error () t)))
       nil)

(format t "~&@@@ EIKON-DISPLAY-SLOTS：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
