;;; DE1.3 第一片：脚注对象、注文页面往返、编号、嵌套限制与 LaTeX 导出。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-eikon-footnote.lisp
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
  (asdf:load-system "eikonal.export/latex")
  (asdf:load-system "eikonal.eikon.generic"))

;;; Test-only citation object: the real citation class lives in the optional
;;; eikonal.ebib plugin; a small stub lets us check the index walk through a
;;; footnote body without depending on that plugin.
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

(defparameter *dir* (merge-pathnames "eikonal-footnote-test/"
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

(defun page-text (requires &rest forms)
  (with-output-to-string (out)
    (format out "(preamble :version 1 :requires (")
    (loop for (provider . more) on requires
          do (format out "~s" provider)
             (when more (format out " ")))
    (format out "))~%")
    (format out "(document~%")
    (dolist (form forms) (format out "  ~a~%" form))
    (format out ")~%")))

(defun footnotes-in (document)
  (remove-if-not (lambda (object)
                   (typep object 'eikonal.eikon:footnote-object))
                 (eikonal.document:document-objects document)))

(defun footnote-source (text &optional (name "page.eikon"))
  (let ((path (merge-pathnames name *dir*)))
    (write-file path text)
    *dir*))

(defparameter *page* (merge-pathnames "footnotes.eikon" *dir*))
(defparameter *saved* (merge-pathnames "footnotes-saved.eikon" *dir*))
(defparameter *page-text*
  (page-text '("eikonal.math")
             "(block :paragraph (list \"Alpha \" (footnote (document \"first note \" (block :paragraph (list \"second para\") :attributes nil))) \" one.\") :attributes nil)"
             "(block :paragraph (list \"Beta \" (footnote (document \"formula \" (math (seq \"x\")))) \" two.\") :attributes nil)"))

(write-file *page* *page-text*)

(let* ((document (eikonal.eikon:eikon-document-load *page*))
       (footnotes (footnotes-in document))
       (first (first footnotes))
       (second (second footnotes)))
  (check "页面里的两个脚注被读成 footnote-object" (= (length footnotes) 2))
  (check "脚注对象种类与行内对象判定"
         (and (eq (eikonal.document:document-object-kind first) :footnote)
              (eikonal.editor.api:inline-object-p first)))
  (check "脚注正文是独立文档" (typep (eikonal.eikon:footnote-body first)
                                     'eikonal.document:document))
  (check "脚注正文保留 text 与块子树"
         (and (string= "first note second para"
                       (eikonal.document:document-object-plain-text first))
              (find :block
                    (mapcar #'eikonal.document:node-kind
                            (coerce (eikonal.document:document-nodes
                                     (eikonal.eikon:footnote-body first))
                                    'list)))))
  (check "脚注正文里的公式是公式对象"
         (typep (first (eikonal.document:document-objects
                        (eikonal.eikon:footnote-body second)
                        :type 'eikonal.math:formula))
                'eikonal.math:formula))
  (check "脚注的页面形式不带编号"
         (let ((form (eikonal.page:document-value-form first)))
           (and (consp form)
                (eq (first form) 'eikonal.eikon:footnote)
                (= (length form) 2))))
  (eikonal.document:document-prepare-display document)
  (check "编号按文档顺序派生"
         (and (= (eikonal.eikon:footnote-number first) 1)
              (= (eikonal.eikon:footnote-number second) 2)
              (string= "[1]" (eikonal.document:document-object-display-text first))
              (string= "[2]" (eikonal.document:document-object-display-text second))))
  (check "脚注页操作符是核心操作符"
         (and (eikonal.page:page-operator-p 'eikonal.eikon:footnote)
              (eq (eikonal.page:page-operator-provider 'eikonal.eikon:footnote) :core)))
  (check "命令 eikon-exit-footnote-edit 可被 M-x 找到"
         (not (null (eikonal.editor.api:find-command-by-name
                     "eikon-exit-footnote-edit"
                     'eikonal.editor.api:global-table))))
  (check "C-c C-] 绑定脚注正文退出命令"
         (string= "C-c C-]"
                  (eikonal.editor.api:command-key-string
                   'eikonal.eikon:eikon-exit-footnote-edit
                   'eikonal.editor.api:global-table)))
  (let* ((endnotes (eikonal.document:document-display-endnotes document))
         (endnote-nodes (and endnotes
                             (coerce (eikonal.document:document-nodes endnotes)
                                     'list))))
    (check "文末注文区是独立派生文档"
           (and endnotes
                (not (eq endnotes document))
                (= (eikonal.document:document-node-count document) 2)
                (equal (mapcar (lambda (node)
                                 (and (typep node 'eikonal.document:block)
                                      (eikonal.document:node-block-kind node)))
                               endnote-nodes)
                       '(:rule :footnote-entry :footnote-entry))))
    (check "注文区条目用标记加正文且不递归"
           (and (search "[1] first note second para"
                        (eikonal.document:node-plain-text (second endnote-nodes)))
                (search "[2] formula"
                        (eikonal.document:node-plain-text (third endnote-nodes)))
                (null (eikonal.document:document-display-endnotes endnotes)))))
  (eikonal.eikon:eikon-document-save document *saved*)
  (let* ((saved-text (read-file *saved*))
         (reloaded (eikonal.eikon:eikon-document-load *saved*))
         (reloaded-footnotes (footnotes-in reloaded)))
    (check "保存的页面包含脚注与正文 provider"
           (and (search "(footnote " saved-text)
                (search ":requires (\"eikonal.math\")" saved-text)
                (not (search "eikonal.eikon" saved-text))))
    (check "保存后重新读入仍是同一页面"
           (eikonal.page:document-form-equal
            (eikonal.eikon:eikon-document-form document)
            (eikonal.eikon:eikon-document-form reloaded)))
    (check "重新读入仍得到两个脚注"
           (= (length reloaded-footnotes) 2))
    (check "重新读入后派生编号仍为 1、2"
           (progn
             (eikonal.document:document-prepare-display reloaded)
             (equal (mapcar #'eikonal.eikon:footnote-number reloaded-footnotes)
                    '(1 2)))))
  (let* ((nested-error
           (handler-case
               (progn
                 (eikonal.eikon:make-footnote
                  :body (list "outer " (eikonal.eikon:make-footnote :body (list "inner"))))
                 :no-error)
             (error () :error)))
         (nested-page (merge-pathnames "nested-footnote.eikon" *dir*)))
    (check "构造器拒绝脚注内嵌脚注" (eq nested-error :error))
    (write-file nested-page
                (page-text '("eikonal.math")
                           "(block :paragraph (list (footnote (document \"outer \" (footnote (document \"inner\"))))) :attributes nil)"))
    (let ((nested-document (eikonal.eikon:eikon-document-load nested-page)))
      (check "页面读到嵌套脚注时留占位且没有脚注对象"
             (and (null (footnotes-in nested-document))
                  (some (lambda (object)
                          (typep object 'eikonal.document:placeholder-object))
                        (eikonal.document:document-objects nested-document))))))
  (let ((toc-page (merge-pathnames "footnote-toc.eikon" *dir*)))
    (write-file toc-page
                (page-text '()
                           "(block :toc (list) :attributes nil)"
                           "(block :heading (list \"Heading \" (footnote (document \"note\"))) :attributes (:heading-level 1))"))
    (let* ((toc-document (eikonal.eikon:eikon-document-load toc-page))
           (toc (find :toc (eikonal.document:document-nodes toc-document)
                      :key (lambda (node)
                             (and (typep node 'eikonal.document:block)
                                  (eikonal.document:node-block-kind node))))))
      (check "标题/目录用脚注上标标记而不是注文正文"
             (and toc
                  (search "Heading [1]"
                          (eikonal.document:node-plain-text toc))
                  (not (search "Heading note"
                               (eikonal.document:node-plain-text toc)))))))
  (let* ((export-dir (merge-pathnames "latex/" *dir*))
         (files (eikonal.eikon:eikon-export-latex
                 document export-dir :basename "footnotes"))
         (latex (if files (read-file (first files)) "")))
    (check "LaTeX 导出两个 footnote 且不丢正文"
           (and (= 2 (loop with start = 0
                           for position = (search "\\footnote{" latex :start2 start)
                           while position
                           count 1
                           do (setf start (+ position 10))))
                (search "first note" latex)
                (search "second para" latex)
                (search "formula " latex)
                (search "\\begin{equation*}x\\end{equation*}" latex)))
    (check "脚注正文的公式 provider 写入导出前置"
           (search "\\usepackage{amsmath}" latex))))


;;; ---------------------------------------------------------------------------
;;; 注文内的交叉引用/文献引用进入主文档索引
;;; ---------------------------------------------------------------------------

(let* ((body
         (eikonal.eikon:make-eikon-document
          :nodes (list
                  (eikonal.document:make-block
                   :heading (list (eikonal.document:make-text-run "Note heading"))
                   :attributes '(:heading-level 1 :label "body-heading"))
                  (eikonal.document:make-inline-object
                   (eikonal.eikon:make-cross-reference "target"))
                  (eikonal.document:make-text-run " citation ")
                  (eikonal.document:make-inline-object
                   (make-instance 'probe-citation))
                  (eikonal.document:make-inline-object
                   (eikonal.math:math 'x :label "body-eq")))))
       (footnote (eikonal.eikon:make-footnote :body body))
       (document
         (eikonal.eikon:make-eikon-document
          :nodes (list
                  (eikonal.document:make-block
                   :heading (list (eikonal.document:make-text-run "Target"))
                   :attributes '(:heading-level 1 :label "target"))
                  (eikonal.document:make-block
                   :paragraph (list (eikonal.document:make-text-run "See ")
                                    (eikonal.document:make-inline-object footnote)))
                  (eikonal.document:make-block
                   :paragraph (list (eikonal.document:make-text-run "Eq ")
                                    (eikonal.document:make-inline-object
                                     (eikonal.eikon:make-cross-reference
                                      "body-eq"))
                                    (eikonal.document:make-text-run " Heading ")
                                    (eikonal.document:make-inline-object
                                     (eikonal.eikon:make-cross-reference
                                      "body-heading")))))
          :style (eikonal.eikon:find-eikon-style "generic")
          :style-name "generic")))
  (eikonal.document:document-prepare-display document)
  (eikonal.eikon:relink-cross-references document)
  (let* ((index (eikonal.eikon:eikon-cross-reference-index document))
         (body (eikonal.eikon:footnote-body footnote))
         (crossref (first (eikonal.document:document-objects
                           body :type 'eikonal.eikon:cross-reference)))
         (citation (first (eikonal.document:document-objects
                           body :type 'probe-citation)))
         (body-formula (first (eikonal.document:document-objects
                               body :type 'eikonal.math:formula)))
         (body-entry (eikonal.eikon:cross-reference-entry-by-label
                      index "body-eq"))
         (body-heading (first (remove-if-not
                               (lambda (node)
                                 (and (typep node 'eikonal.document:block)
                                      (equal (getf (eikonal.document:node-attributes node)
                                                   :label)
                                             "body-heading")))
                               (eikonal.document:document-nodes body))))
         (body-heading-entry (eikonal.eikon:cross-reference-entry-by-label
                              index "body-heading"))
         (main-eq-ref (first (remove-if-not
                              (lambda (object)
                                (and (typep object 'eikonal.eikon:cross-reference)
                                     (string= (eikonal.eikon:cross-reference-label object)
                                              "body-eq")))
                              (eikonal.document:document-objects
                               document :type 'eikonal.eikon:cross-reference))))
         (main-heading-ref (first (remove-if-not
                                   (lambda (object)
                                     (and (typep object 'eikonal.eikon:cross-reference)
                                          (string= (eikonal.eikon:cross-reference-label object)
                                                   "body-heading")))
                                   (eikonal.document:document-objects
                                    document :type 'eikonal.eikon:cross-reference))))
         (citation-order (eikonal.eikon:cross-reference-index-citation-order index))
         (citation-sites (eikonal.eikon:cross-reference-index-citation-sites index))
         (crossref-sites (eikonal.eikon:cross-reference-index-cross-reference-sites index))
         (fn-path (eikonal.document:document-object-path document footnote))
         (notes (eikonal.document:document-display-endnotes document)))
    (check "注文内交叉引用被主索引收录并 relink"
           (and (find crossref crossref-sites
                      :key (lambda (site) (getf site :object)))
                (not (null (eikonal.eikon:cross-reference-identity crossref)))
                (not (search "未定义"
                             (eikonal.eikon:cross-reference-display-text
                              crossref :document document))))
           (format nil "identity=~s sites=~s"
                   (eikonal.eikon:cross-reference-identity crossref)
                   (mapcar (lambda (site) (getf site :object)) crossref-sites)))
    (check "注文内文献引用进入主引用索引"
           (and (member "probe-key" citation-order :test #'string=)
                (find "probe-key" citation-sites
                      :key (lambda (site) (getf site :key))
                      :test #'string=))
           (format nil "order=~s sites=~s" citation-order citation-sites))
    (check "注文与注文区文档把索引解析委托给主文档"
           (and (eq (eikonal.eikon:eikon-cross-reference-index body) index)
                (eq (eikonal.eikon:eikon-cross-reference-index notes) index))
           (format nil "body=~s notes=~s index=~s"
                   (eikonal.eikon:eikon-cross-reference-index body)
                   (eikonal.eikon:eikon-cross-reference-index notes)
                   index))
    (check "注文内引用站点路径仍指向主文档脚注位置"
           (let ((crossref-site (find crossref crossref-sites
                                      :key (lambda (site) (getf site :object))))
                 (citation-site (find "probe-key" citation-sites
                                      :key (lambda (site) (getf site :key))
                                      :test #'string=)))
             (and crossref-site citation-site
                  (equalp (getf crossref-site :path) fn-path)
                  (equalp (getf citation-site :path) fn-path)))
           (format nil "fn-path=~s sites=~s" fn-path citation-sites))
    (check "注文内行内公式目标进入主索引"
           (and body-entry
                (eq (eikonal.eikon:cross-reference-entry-kind body-entry)
                    :equation)
                (eq (eikonal.eikon:cross-reference-entry-object body-entry)
                    body-formula)
                (equalp (eikonal.eikon:cross-reference-entry-path body-entry)
                        fn-path))
           (format nil "entry=~s formula=~s" body-entry body-formula))
    (check "主文档引用可解析到注文内公式目标"
           (and main-eq-ref
                (not (null (eikonal.eikon:cross-reference-identity main-eq-ref)))
                (eq (eikonal.eikon:cross-reference-identity main-eq-ref)
                    (eikonal.document:document-object-identity body-formula))
                (not (search "未定义"
                             (eikonal.eikon:cross-reference-display-text
                              main-eq-ref :document document))))
           (format nil "ref=~s entry=~s"
                   main-eq-ref
                   (and main-eq-ref
                        (eikonal.eikon:cross-reference-index-entry
                         main-eq-ref :index index))))
    (check "注文内块级目标进入主索引并解析"
           (and body-heading-entry
                (eq (eikonal.eikon:cross-reference-entry-kind body-heading-entry)
                    :section)
                (eq (eikonal.eikon:cross-reference-entry-node body-heading-entry)
                    body-heading)
                (equalp (eikonal.eikon:cross-reference-entry-path body-heading-entry)
                        fn-path)
                main-heading-ref
                (eq (eikonal.eikon:cross-reference-identity main-heading-ref)
                    (eikonal.document:document-object-identity body-heading))
                (not (search "未定义"
                             (eikonal.eikon:cross-reference-display-text
                              main-heading-ref :document document)))
                (eikonal.eikon::cross-reference-entry-body-target-p
                 body-heading-entry document)
                (not (eikonal.eikon::cross-reference-entry-body-target-p
                      (eikonal.eikon:cross-reference-entry-by-label index "target")
                      document)))
           (format nil "entry=~s ref=~s" body-heading-entry main-heading-ref))))

;;; DE2.6: custom marker is represented by a local \thefootnote redefinition.
(let ((marker-page (merge-pathnames "footnote-marker-page.eikon" *dir*)))
  (write-file
   marker-page
   (with-output-to-string (out)
     (format out "(preamble :version 1 :requires (\"eikonal.eikon\") :style :generic :functions ((:footnote-marker (lambda (ctx) (if (eql (getf ctx :mode) :reference) \"M\" \"[M]\")))))~%")
     (format out "(document (block :paragraph (list \"See \" (footnote (document \"note\")))))~%")))
  (let* ((marker-document (eikonal.eikon:eikon-document-load marker-page))
         (files (eikonal.eikon:eikon-export-latex
                 marker-document
                 (merge-pathnames "latex-marker/" *dir*)
                 :basename "marker"))
         (latex (if files (read-file (first files)) "")))
    (check "LaTeX 导出自定义脚注标记使用局部 thefootnote"
           (and files
                (search "{\\renewcommand{\\thefootnote}{M}" latex)
                (search "\\footnote{" latex)))))

(format t "~&@@@ 脚注检查：~d 项，失败 ~d 项~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
