;;; 审计：文献引用进入引用索引（XR1 X4）。
;;;
;;;   sbcl --non-interactive --load check-citation-reference.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.eikon.generic")
  (asdf:load-system "eikonal.ebib.page"))

(defun fixture (name)
  (merge-pathnames (format nil "../../../eikonal.ebib/tests/fixtures/~a" name)
                   (uiop:pathname-directory-pathname *load-truename*)))

(setf ebib:*default-database*
      (ebib:load-database (list (fixture "simple.bib"))))

(defun numeric-style ()
  (eikonal.eikon:define-eikon-style
      "numeric-test"
    :extends "generic"
    :citation '(:style :numeric :format "[~d]" :separator ", " :sort :cited)))

(defun author-style ()
  (eikonal.eikon:define-eikon-style
      "author-test"
    :extends "generic"
    :citation '(:style :author-year :sort :alphabetical)))

(defun citation-document (style-name &rest nodes)
  (eikonal.eikon:make-eikon-document
   :nodes nodes
   :style (eikonal.eikon:find-eikon-style style-name)
   :style-name style-name))

(defun citation (keys)
  (eikonal.document:make-inline-object
   (eikonal.ebib.page:make-citation :keys keys)))

(numeric-style)
(author-style)

;;; ---------------------------------------------------------------------------
;;; 1. numeric：首次引用编号、重复同号、多 key
;;; ---------------------------------------------------------------------------

(defparameter *numeric-document*
  (citation-document "numeric-test"
                     (citation '("knuth1984"))
                     (citation '("knuth1984" "lamport1994"))
                     (citation '("knuth1984"))))

(let* ((index (eikonal.eikon:eikon-cross-reference-index *numeric-document*))
       (knuth (eikonal.eikon:document-citation-record index "knuth1984"))
       (lamport (eikonal.eikon:document-citation-record index "lamport1994")))
  (check "numeric 首次引用编号 1"
         (equal (getf knuth :number) "1")
         (format nil "~s" knuth))
  (check "重复 key 复用同一号"
         (equal (getf knuth :number) "1"))
  (check "第二个 key 首次出现编号 2"
         (equal (getf lamport :number) "2"))
  (check "citation 计数 = 3"
         (= (getf knuth :count) 3)
         (format nil "~s" (getf knuth :count)))
  (check "cite/<key> 进入 by-label"
         (let ((entry (eikonal.eikon:cross-reference-entry-by-label
                       index "cite/knuth1984")))
           (and entry
                (eq (eikonal.eikon:cross-reference-entry-kind entry) :citation)
                (equal (eikonal.eikon:cross-reference-entry-number entry) "1"))))
  (check "cross-reference 到 cite/key 显示文献号"
         (equal (eikonal.eikon:cross-reference-display-text
                 (eikonal.eikon:cross-reference "cite/knuth1984")
                 :document *numeric-document*)
                "文献 [1]"))
  (check "numeric provider 生成 [1, 2]"
         (equal (funcall (symbol-value
                          (find-symbol "*CITATION-TEXT-PROVIDER*"
                                       "EIKONAL.EBIB.PAGE"))
                         (eikonal.document:node-object
                          (eikonal.document:document-node-at
                           *numeric-document* 1))
                         *numeric-document*)
                "[1, 2]"))
  (check "numeric 正文显示为 [1, 2]，不套圆括号"
         (let* ((object (eikonal.document:node-object
                         (eikonal.document:document-node-at
                          *numeric-document* 1))))
           (eikonal.editor.api:inline-object-typeset-box
            object :document *numeric-document* :stream nil :metrics nil)
           (equal (eikonal.ebib.page:citation-display-text object) "[1, 2]"))
         (format nil "~s" (eikonal.ebib.page:citation-display-text
                           (eikonal.document:node-object
                            (eikonal.document:document-node-at
                             *numeric-document* 1)))))
  (check "numeric 参考文献行使用号"
         (let ((lines (eikonal.eikon:eikon-bibliography-lines
                       *numeric-document*)))
           (and (= (length lines) 2)
                (search "[1]" (first lines))
                (search "[2]" (second lines)))
           (format nil "~s" lines))))

;;; ---------------------------------------------------------------------------
;;; 2. author-year：不编号，沿用 ebib 标签
;;; ---------------------------------------------------------------------------

(defparameter *author-document*
  (citation-document "author-test"
                     (citation '("knuth1984"))
                     (citation '("lamport1994"))))

(let* ((index (eikonal.eikon:eikon-cross-reference-index *author-document*))
       (knuth (eikonal.eikon:document-citation-record index "knuth1984")))
  (check "author-year 没有 numeric 号"
         (null (getf knuth :number)))
  (check "author-year 标签来自 ebib"
         (and (stringp (getf knuth :label))
              (plusp (length (getf knuth :label))))
         (format nil "~s" (getf knuth :label)))
  (check "author-year provider 返回 NIL（回退 ebib 文字）"
         (null (funcall (symbol-value
                         (find-symbol "*CITATION-TEXT-PROVIDER*"
                                      "EIKONAL.EBIB.PAGE"))
                        (eikonal.document:node-object
                         (eikonal.document:document-node-at
                          *author-document* 0))
                        *author-document*)))
  (check "作者年参考文献按标签排序"
         (let ((lines (eikonal.eikon:eikon-bibliography-lines *author-document*)))
           (and (= (length lines) 2)
                (string<= (first lines) (second lines)))
           (format nil "~s" lines))))

;;; ---------------------------------------------------------------------------
;;; 3. 缺库/缺 key：占位 + unresolved 原因
;;; ---------------------------------------------------------------------------

(let* ((document (citation-document "numeric-test"
                                    (citation '("no-such-key"))))
       (index (eikonal.eikon:eikon-cross-reference-index document))
       (unresolved (eikonal.eikon:cross-reference-index-unresolved index)))
  (check "缺 key 进 unresolved :missing-key"
         (some (lambda (entry)
                 (and (equal (getf entry :key) "no-such-key")
                      (eq (getf entry :reason) :missing-key)))
               unresolved)
         (format nil "~s" unresolved))
  (check "缺 key 的 cross-reference 保留 [key?] 占位"
         (let ((text (eikonal.eikon:cross-reference-display-text
                      (eikonal.eikon:cross-reference "cite/no-such-key")
                      :document document)))
           (search "[no-such-key?]" text))
         (format nil "~s" (eikonal.eikon:cross-reference-display-text
                           (eikonal.eikon:cross-reference "cite/no-such-key")
                           :document document)))
  (check "缺 key 不分配 numeric 号"
         (let ((entry (eikonal.eikon:document-citation-record
                       index "no-such-key")))
           (null (getf entry :number)))
         (format nil "~s" (eikonal.eikon:document-citation-record
                           index "no-such-key"))))

;;; ---------------------------------------------------------------------------
;;; 4. :bibliography 生成块
;;; ---------------------------------------------------------------------------

(defparameter *bibliography-document*
  (citation-document "numeric-test"
                     (citation '("knuth1984" "lamport1994"))
                     (eikonal.document:make-block
                      :bibliography '()
                      :attributes '(:title "Cross-references"))))

(eikonal.eikon:eikon-update-generated-blocks *bibliography-document*)

(let ((block (find :bibliography
                   (coerce (eikonal.document:document-nodes
                            *bibliography-document*)
                           'list)
                   :key (lambda (node)
                          (and (typep node 'eikonal.document:block)
                               (eikonal.document:node-block-kind node))))))
  (check "bibliography 块生成两条"
         (and block
              (= (length (remove "" (uiop:split-string
                                     (eikonal.document:node-plain-text block)
                                     :separator '(#\Newline))))
                 2)))
  (check "bibliography 块含 [1]"
         (search "[1]" (eikonal.document:node-plain-text block))))

(report-audit :label "文献引用检查")
