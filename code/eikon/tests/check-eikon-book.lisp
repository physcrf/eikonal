;;; BK1 P3 第一片：book style、生成块（TOC/标题页）、style 切换。
;;;
;;;   sbcl --non-interactive --load check-eikon-book.lisp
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
  (asdf:load-system "eikonal.export/latex")
  (asdf:load-system "eikonal.eikon.generic")
  (asdf:load-system "eikonal.eikon.book"))

(load (merge-pathnames "test-support.lisp" *tests-directory*))

(defparameter *dir* (merge-pathnames "eikonal-eikon-book/"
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

(defun page-text (fields &rest forms)
  (with-output-to-string (out)
    (format out "(preamble :version 1 :requires ()")
    (loop for (key value) on fields by #'cddr
          do (format out " ~s ~s" key
                     (if (eq key :style)
                         (intern (string-upcase
                                  (if (symbolp value) (symbol-name value) value))
                                 :keyword)
                         value)))
    (format out ")~%")
    (format out "(document~%")
    (dolist (form forms) (format out "  ~a~%" form))
    (format out ")~%")))

(defun heading (text level)
  (format nil "(block :heading (list ~s) :attributes (list :heading-level ~d))"
          text level))

(defun count-substring (needle haystack)
  (loop with start = 0
        for position = (search needle haystack :start2 start)
        while position
        count 1
        do (setf start (+ position (length needle)))))

(defun block-of-kind (document kind)
  (find kind (coerce (eikonal.document:document-nodes document) 'list)
        :key (lambda (node)
               (and (typep node 'eikonal.document:block)
                    (eikonal.document:node-block-kind node)))))

;;; ---------------------------------------------------------------------------
;;; 1. style 注册与契约
;;; ---------------------------------------------------------------------------

(check "book style 已登记"
       (not (null (eikonal.eikon:find-eikon-style "book"))))
(check "book 继承 generic"
       (string= "generic"
                (eikonal.eikon:eikon-style-extends
                 (eikonal.eikon:find-eikon-style "book"))))
(check "book 只有 1–3 级"
       (= 3 (length (eikonal.eikon:eikon-style-levels
                     (eikonal.eikon:find-eikon-style "book")))))
(check "book 契约自检通过"
       (null (eikonal.eikon:check-style-conformance "book"))
       (format nil "~s" (eikonal.eikon:check-style-conformance "book")))

;;; ---------------------------------------------------------------------------
;;; 2. 生成块：加载时算、保存不落盘、重开再算
;;; ---------------------------------------------------------------------------

(defparameter *book-path*
  (write-file (merge-pathnames "book.eikon" *dir*)
              (page-text
               '(:style "book" :title "My Book" :author "Ada")
               "(block :title-page '() :attributes '())"
               "(block :toc '() :attributes (list :depth 2))"
               (heading "Chapter One" 1)
               (heading "Section A" 2)
               (heading "Sub A" 3))))

(let* ((document (eikonal.eikon:eikon-document-load *book-path*))
       (toc (block-of-kind document :toc))
       (title-page (block-of-kind document :title-page))
       (toc-text (eikonal.document:node-plain-text toc))
       (title-text (eikonal.document:node-plain-text title-page)))
  (check "book 页按 style 解释"
         (string= "book" (eikonal.eikon:eikon-document-style-name document)))
  (check "TOC 生成章/节条目"
         (and (search "第 1 章" toc-text)
              (search "Chapter One" toc-text)
              (search "1.1" toc-text)
              (search "Section A" toc-text))
         (format nil "~s" toc-text))
  (check "TOC 节条目缩进两格" (search "  1.1  Section A" toc-text)
         (format nil "~s" toc-text))
  (check "TOC 深度 2：小节不进 TOC" (not (search "Sub A" toc-text)))
  (check "标题页用页头字段"
         (and (search "My Book" title-text)
              (search "Ada" title-text))
         (format nil "~s" title-text))
  (check "TOC 条目带 #锚点链接"
         (let* ((children (coerce (eikonal.document:node-children toc) 'list))
                (entry (find "Chapter One" children
                             :key (lambda (node)
                                    (and (eq (eikonal.document:node-kind node) :text)
                                         (eikonal.document:node-text node)))
                             :test (lambda (needle text)
                                     (and text (search needle text)))))
                (link (and entry
                           (getf (eikonal.document:node-attributes entry) :link))))
           (and link (string= "#chapter-one" link)))
         (format nil "~s" (mapcar (lambda (node)
                                    (getf (eikonal.document:node-attributes node)
                                          :link))
                                  (coerce (eikonal.document:node-children toc)
                                          'list))))
  (check "生成内容不算改动"
         (not (eikonal.base:tree-document-modified-p document)))
  (eikonal.eikon:eikon-document-save document *book-path*)
  (let ((text (read-file *book-path*)))
    (check "TOC/标题页内容不落盘"
           (and (not (search "第 1 章" text))
                (= 1 (count-substring "My Book" text))))
    (check "生成块声明保留"
           (and (search ":title-page" text)
                (search ":toc" text))))
  (let* ((reopened (eikonal.eikon:eikon-document-load *book-path*))
         (toc2 (block-of-kind reopened :toc)))
    (check "重开后 TOC 再生成"
           (search "Chapter One" (eikonal.document:node-plain-text toc2)))))

;;; 标题页块不再保存第二份元数据：页头字段是唯一来源。
(let* ((path (write-file (merge-pathnames "title-page-metadata.eikon" *dir*)
                         (page-text
                          '(:style "book" :title "Header Title" :author "Header Author")
                          "(block :title-page '() :attributes (list :title \"Block Title\" :author \"Block Author\"))")))
       (document (eikonal.eikon:eikon-document-load path))
       (title-page (block-of-kind document :title-page))
       (text (eikonal.document:node-plain-text title-page)))
  (check "标题页元数据以页头为准，块属性不能覆盖"
         (and (search "Header Title" text)
              (search "Header Author" text)
              (not (search "Block Title" text))
              (not (search "Block Author" text)))
         (format nil "~s" text)))

;;; 新建书入口也把标题/作者写进页头字段，而不是标题页块属性。
(let* ((document (eikonal.eikon::eikon-new-book-document
                  (merge-pathnames "new-book-meta.eikon" *dir*)
                  "New Book" "Ada" "refs.bib"))
       (title-page (block-of-kind document :title-page)))
  (check "新建书把 title/author 写进页头字段"
         (and (string= "New Book"
                       (eikonal.eikon:eikon-document-field document
                                                         "eikonal-title"))
              (string= "Ada"
                       (eikonal.eikon:eikon-document-field document
                                                         "eikonal-author"))))
  (check "新建书的标题页块不带 title/author 属性"
         (null (eikonal.document:node-attributes title-page))))

;;; ---------------------------------------------------------------------------
;;; 2b. 普通文档插入 TOC：放顶部、去重、条目带链接
;;; ---------------------------------------------------------------------------

(flet ((heading-block (text level)
         (eikonal.document:make-block
          :heading (list (eikonal.document:make-text-run text))
          :attributes (list :heading-level level))))
  (let* ((document (eikonal.eikon:make-eikon-document
                    :nodes (list (heading-block "One" 1)
                                 (heading-block "Two" 2)
                                 (eikonal.document:make-text-run "body"))
                  :style (eikonal.eikon:find-eikon-style "generic")
                  :style-name "generic"))
       (session (eikonal.editor.api:make-document-session
                 document :backend :tree
                 :mode (eikonal.editor.api:find-mode
                        'eikonal.eikon:eikon-mode))))
  (multiple-value-bind (block inserted)
      (eikonal.eikon::eikon-insert-toc-block document session)
    (check "插入 TOC：报告 inserted"
           (and inserted
                (typep block 'eikonal.document:block)
                (eq (eikonal.document:node-block-kind block) :toc)))
    (check "插入 TOC：放在文档最前"
           (eq (eikonal.document:node-block-kind
                (eikonal.document:document-node-at document 0))
               :toc))
    (eikonal.eikon:eikon-update-generated-blocks document)
    (let* ((toc (eikonal.document:document-node-at document 0))
           (text (eikonal.document:node-plain-text toc))
           (children (coerce (eikonal.document:node-children toc) 'list)))
      (check "TOC 条目有编号和标题"
             (and (search "1  One" text)
                  (search "  1.1  Two" text))
             (format nil "~s" text))
      (check "TOC 条目带 #锚点链接"
             (and (find "#one" children
                        :key (lambda (node)
                               (getf (eikonal.document:node-attributes node)
                                     :link))
                        :test #'equal)
                  (find "#two" children
                        :key (lambda (node)
                               (getf (eikonal.document:node-attributes node)
                                     :link))
                        :test #'equal))))
    (multiple-value-bind (again inserted-again)
        (eikonal.eikon::eikon-insert-toc-block document session)
      (declare (ignore again))
      (check "重复插入不生成第二个 TOC"
             (and (null inserted-again)
                  (= 1 (count :toc
                              (coerce (eikonal.document:document-nodes document)
                                      'list)
                              :key (lambda (node)
                                     (and (typep node 'eikonal.document:block)
                                          (eikonal.document:node-block-kind node)))))))))))

;;; ---------------------------------------------------------------------------
;;; 3. 切 style：只换解释、不重写树
;;; ---------------------------------------------------------------------------

(defparameter *generic-path*
  (write-file (merge-pathnames "generic.eikon" *dir*)
              (page-text '()
                         (heading "One" 1)
                         (heading "Two" 2))))

(let ((document (eikonal.eikon:eikon-document-load *generic-path*)))
  (check "无 style 页按 generic 解释"
         (string= "generic" (eikonal.eikon:eikon-document-style-name document)))
  (eikonal.eikon:eikon-document-set-style document "book")
  (check "切到 book 改 style 名"
         (string= "book" (eikonal.eikon:eikon-document-style-name document)))
  (check "切 style 标成有改动"
         (eikonal.base:tree-document-modified-p document))
  (check "切 style 不改树（标题数不变）"
         (= 2 (count :heading (eikonal.document:document-nodes document)
                     :key (lambda (node)
                            (and (typep node 'eikonal.document:block)
                                 (eikonal.document:node-block-kind node))))))
  (eikonal.eikon:eikon-document-save document *generic-path*)
  (check "保存把 style 写进导言（PF1.4）"
         (search ":style :book" (read-file *generic-path*)))
  (let ((reopened (eikonal.eikon:eikon-document-load *generic-path*)))
    (check "重开后仍是 book"
           (string= "book" (eikonal.eikon:eikon-document-style-name reopened)))))

;; 目标 style 表达不了 level 4：报错且不改文档。
(defparameter *deep-path*
  (write-file (merge-pathnames "deep.eikon" *dir*)
              (page-text '() (heading "Deep" 4))))
(let ((document (eikonal.eikon:eikon-document-load *deep-path*)))
  (handler-case
      (progn (eikonal.eikon:eikon-document-set-style document "book")
             (check "book 表达不了 level 4 时报错" nil))
    (error (condition)
      (check "book 表达不了 level 4 时报错"
             (search "表达不了" (princ-to-string condition)))))
  (check "报错后 style 没改"
         (not (string= "book" (eikonal.eikon:eikon-document-style-name document))))
  (check "报错后不算改动"
         (not (eikonal.base:tree-document-modified-p document))))

;;; ---------------------------------------------------------------------------
;;; 3.1 30 章 include 书：打开 + TOC <1s（P3 出口的规模样本）
;;; ---------------------------------------------------------------------------

(defparameter *many-dir* (merge-pathnames "many/" *dir*))
(ensure-directories-exist *many-dir*)
(dotimes (chapter 30)
  (write-file (merge-pathnames (format nil "ch~2,'0d.eikon" (1+ chapter)) *many-dir*)
              (page-text '()
                         (heading (format nil "Chapter ~d" (1+ chapter)) 1)
                         (format nil "~s" (make-string 100000 :initial-element #\x))
                         (format nil "~s" (format nil "ENDCHAPTER~2,'0d" (1+ chapter))))))
(defparameter *many-path*
  (write-file (merge-pathnames "many-book.eikon" *dir*)
              (page-text
               '(:style "book" :title "Many")
               (let ((forms '("(block :toc '() :attributes (list :depth 2))")))
                (dotimes (chapter 30)
                  (push (format nil "(block :include '() :attributes (list :path ~s))"
                                (format nil "many/ch~2,'0d.eikon" (1+ chapter)))
                        forms))
                (format nil "~{~a~%~}" (nreverse forms))))))

(let ((start (get-internal-real-time)))
  (let* ((document (eikonal.eikon:eikon-document-load *many-path*))
         (toc (block-of-kind document :toc))
         (toc-text (and toc (eikonal.document:node-plain-text toc)))
         (elapsed (/ (* 1000.0 (- (get-internal-real-time) start))
                     internal-time-units-per-second)))
    (check "30 章 include 书打开 + TOC <1s" (< elapsed 1000.0)
           (format nil "~,1fms" elapsed))
    (check "30 章都进了 TOC" (= 30 (count-substring "Chapter" (or toc-text "")))
           (format nil "~d 条" (count-substring "Chapter" (or toc-text ""))))
    (check "30 章 include 的 TOC 章号递增"
           (and (search "第 1 章" (or toc-text ""))
                (search "第 30 章" (or toc-text "")))
           (format nil "~s" toc-text))
    (check "30 章书加载后不算改动"
           (not (eikonal.base:tree-document-modified-p document)))
    ;; P4 全书搜索样本：搜最后一章的标记，走 EL1 P3 的窗口搜索（含 include 子章）。
    (let* ((start (get-internal-real-time))
           (hit (eikonal.editor.base::isearch-tree-search-forward
                 document "ENDCHAPTER30" 0))
           (elapsed (/ (* 1000.0 (- (get-internal-real-time) start))
                       internal-time-units-per-second)))
      (check "30 章全书搜索 <2s" (and hit (< elapsed 2000.0))
             (format nil "hit=~s ~,1fms" hit elapsed))
      (let* ((position (eikonal.editor.base:document-surface-position-from-flat
                        document hit))
             (chapter (eikonal.eikon:eikon-chapter-at-position document position)))
        (check "全书搜索命中落在第 30 章"
               (and chapter (search "ch30" (getf chapter :title)))
               (format nil "~s" chapter))))
    (let* ((chapters (eikonal.eikon:eikon-chapters document))
           (first (first chapters))
           (position (eikonal.eikon:eikon-chapter-position first)))
      (check "章列表 30 条" (= 30 (length chapters)))
      (check "章位置能回到原章"
             (let ((round-trip
                     (eikonal.eikon:eikon-chapter-at-position document position)))
               (and round-trip
                    (= (getf first :index) (getf round-trip :index))
                    (string= (getf first :title) (getf round-trip :title)))))
      (check "下一章存在、末章没有下一章"
             (and (eikonal.eikon:eikon-next-chapter-position
                   document position :forward)
                  (null (eikonal.eikon:eikon-next-chapter-position
                         document
                         (eikonal.eikon:eikon-chapter-position (car (last chapters)))
                         :forward))))
      (let ((start (get-internal-real-time)))
        (dotimes (i 100)
          (eikonal.eikon:eikon-next-chapter-position document position :forward))
        (check "上/下一章定位 <100ms/次"
               (< (/ (* 1000.0 (- (get-internal-real-time) start))
                     (* 100 internal-time-units-per-second))
                  100.0)
               (format nil "~,2fms/次"
                       (/ (* 1000.0 (- (get-internal-real-time) start))
                          (* 100 internal-time-units-per-second))))))))

;;; ---------------------------------------------------------------------------
;;; 3.2 标题锚点与跨章链接目标
;;; ---------------------------------------------------------------------------

(defparameter *anchor-path*
  (write-file (merge-pathnames "anchors.eikon" *dir*)
              (page-text '()
                         (heading "Intro" 1)
                         (heading "Section A" 2)
                         (heading "Intro" 1)
                         "(block :heading (list \"Custom\") :attributes (list :id \"my-anchor\"))")))

(let* ((document (eikonal.eikon:eikon-document-load *anchor-path*))
       (ids (mapcar (lambda (entry) (getf entry :id))
                    (remove-if-not (lambda (entry)
                                     (eq (getf entry :kind) :heading))
                                   (eikonal.eikon:eikon-heading-skeleton document)))))
  (check "标题 id 按文字 slug，重复加 -2"
         (equal ids '("intro" "section-a" "intro-2" "my-anchor"))
         (format nil "~s" ids))
  (let* ((entry (eikonal.eikon:eikon-anchor-entry document "intro-2"))
         (position (and entry (eikonal.eikon:eikon-anchor-position entry))))
    (check "锚点能找到并给出块位置"
           (and entry position (= 2 (eikonal.document:document-position-index position)))))
  (multiple-value-bind (path anchor)
      (eikonal.eikon:eikon-anchor-target-parts "#intro")
    (check "同页锚点解析" (and (null path) (string= "intro" anchor))))
  (multiple-value-bind (path anchor)
      (eikonal.eikon:eikon-anchor-target-parts "ch1.eikon#section-a")
    (check "跨页锚点解析" (and (string= "ch1.eikon" path)
                               (string= "section-a" anchor))))
  (check "URL 片段不当成文档锚点"
         (not (eikonal.eikon:eikon-anchor-target-p "https://example.com/#x")))
  (let ((targets (eikonal.eikon:eikon-heading-targets document)))
    (check "大纲选择器列出全部标题"
           (= 4 (length targets))
           (format nil "~d" (length targets)))
    (check "大纲选择器标签带层级缩进"
           (let ((label (eikonal.eikon:eikon-heading-target-label
                         (second targets))))
             (and label (search "  2" label)))
           (format nil "~s" (and targets
                                 (eikonal.eikon:eikon-heading-target-label
                                  (second targets))))))
  (let* ((session (eikonal.editor.api:make-document-session
                  document :backend :tree
                  :mode (eikonal.editor.api:find-mode 'eikonal.eikon:eikon-mode))))
    (check "同页锚点能把 caret 放到目标标题"
           (and (eikonal.eikon:eikon-goto-anchor-in-document
                 document session "intro-2")
                (= 2 (eikonal.document:document-position-index
                      (eikonal.editor.api:view-state-caret
                       (eikonal.editor.api:session-view-state session)))))))
  (check "相对锚点路径按当前页目录解析"
         (let ((resolved (namestring
                          (eikonal.eikon:eikon-resolve-anchor-path
                           document "ch1.eikon"))))
           (search "ch1.eikon" resolved))))

;;; ---------------------------------------------------------------------------
;;; 3.3 LaTeX 结构导出：book 类 + 每章 \include
;;; ---------------------------------------------------------------------------

(defparameter *export-dir* (merge-pathnames "export/" *dir*))
(let* ((document (eikonal.eikon:eikon-document-load *many-path*))
       (paths (eikonal.eikon:eikon-export-latex document *export-dir*
                                                :basename "many"))
       (main (merge-pathnames "many.tex" *export-dir*))
       (main-text (and (probe-file main) (read-file main)))
       (chapter-text (let ((path (merge-pathnames "many-ch31.tex" *export-dir*)))
                       (and (probe-file path) (read-file path)))))
  (check "导出返回主文件 + 每章文件" (= 31 (length paths))
         (format nil "~d" (length paths)))
  (check "主文件是 book 类"
         (and main-text (search "\\documentclass{book}" main-text)))
  (check "30 章各一条 \include"
         (and main-text (= 30 (count-substring "\\include{" main-text))))
  (check "章文件有 \chapter"
         (and chapter-text (search "\\chapter{" chapter-text)
              (search "Chapter 30" chapter-text)))
  (check "导出不改文档"
         (not (eikonal.base:tree-document-modified-p document))))

;;; XR1 regression: the first heading of an external chapter is skipped when
;;; writing the body, so its \label must be put on the manual \chapter.
(let* ((chapter-path (write-file
                      (merge-pathnames "labeled-ch.eikon" *dir*)
                      (page-text
                       '()
                       (format nil "(block :heading (list ~s) :attributes (list :heading-level 1 :label ~s))"
                               "Labeled Chapter" "ch/x"))))
       (book-path (write-file
                   (merge-pathnames "labeled-book.eikon" *dir*)
                   (format nil "(preamble :version 1 :requires (\"eikonal.eikon\") :style :book)~%(document~%  ~a~%  ~a~%)~%"
                           (format nil "(block :include '() :attributes (list :path ~s))"
                                   (file-namestring chapter-path))
                           "(xref \"ch/x\")")))
       (document (eikonal.eikon:eikon-document-load book-path))
       (export-dir (merge-pathnames "labeled-export/" *dir*))
       (paths (eikonal.eikon:eikon-export-latex document export-dir
                                                :basename "labeled"))
       (chapter-text (read-file (merge-pathnames "labeled-ch01.tex" export-dir)))
       (main-text (read-file (merge-pathnames "labeled.tex" export-dir))))
  (check "外置章手写 \chapter 带标题 label"
         (and chapter-text
              (search "\\chapter{Labeled Chapter}" chapter-text)
              (search "\\label{xr:section-ch/x}" chapter-text))
         (format nil "~s" chapter-text))
  (check "主文件引用章标题使用同一 label"
         (and main-text (search "\\hyperref[xr:section-ch/x]" main-text))
         (format nil "~s" main-text)))

(let* ((path (write-file (merge-pathnames "escape.eikon" *dir*)
                         (page-text '()
                                    (heading "A & B" 1)
                                    "\"100% & 50 # x\"")))
       (document (eikonal.eikon:eikon-document-load path))
       (dir (merge-pathnames "escape-export/" *dir*))
       (paths (eikonal.eikon:eikon-export-latex document dir :basename "escape"))
       (text (and paths (read-file (first paths)))))
  (check "LaTeX 特殊字符被转义"
         (and text (search "A \\& B" text)
              (search "100\\% \\& 50 \\# x" text))
         (and text (format nil "~s" (subseq text 0 (min 240 (length text)))))))

;;; ---------------------------------------------------------------------------
;;; 3.3b EX4：引擎前导 / ASCII 数学 / 中文边界
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.eikon:eikon-document-load *many-path*))
       (xelatex-dir (merge-pathnames "engine-xelatex/" *dir*))
       (pdflatex-dir (merge-pathnames "engine-pdflatex/" *dir*))
       (xelatex-main (progn
                       (eikonal.eikon:eikon-export-latex
                        document xelatex-dir :basename "many")
                       (read-file (merge-pathnames "many.tex" xelatex-dir))))
       (pdflatex-main (progn
                        (eikonal.eikon:eikon-export-latex
                         document pdflatex-dir :basename "many"
                         :engine :pdflatex)
                        (read-file (merge-pathnames "many.tex" pdflatex-dir)))))
  (check "默认引擎（xelatex）前导加载 ctex"
         (and (search "\\usepackage{ctex}" xelatex-main)
              (not (search "fontenc" xelatex-main))))
  (check ":pdflatex 前导有 fontenc/inputenc 且不加载 ctex"
         (and (search "\\usepackage[T1]{fontenc}" pdflatex-main)
              (search "\\usepackage[utf8]{inputenc}" pdflatex-main)
              (not (search "ctex" pdflatex-main)))))

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "β") #\=
                                   (eikonal.math:var "≳")
                                   (eikonal.math:var "∞"))))
       (document (eikonal.eikon:make-eikon-document
                  :nodes (list (eikonal.document:make-block
                                :paragraph
                                (list (eikonal.document:make-text-run "formula ")
                                      (eikonal.document:make-inline-object formula))))))
       (xelatex-text (read-file
                      (first (eikonal.eikon:eikon-export-latex
                              document (merge-pathnames "math-xelatex/" *dir*)
                              :basename "math"))))
       (pdflatex-text (read-file
                       (first (eikonal.eikon:eikon-export-latex
                               document (merge-pathnames "math-pdflatex/" *dir*)
                               :basename "math" :engine :pdflatex)))))
  (check ":xelatex 数学保持 Unicode（β）" (search "β" xelatex-text))
  (check ":pdflatex 数学走 ASCII 命令（\\beta/\\gtrsim/\\infty）"
         (and (search "\\beta" pdflatex-text)
              (search "\\gtrsim" pdflatex-text)
              (search "\\infty" pdflatex-text)
              (not (search "β" pdflatex-text))))
  (check "pdflatex 数学产物无其它非 ASCII 数学字符"
         (null (loop for character across pdflatex-text
                     when (and (> (char-code character) 127)
                               (not (member character '(#\— #\– #\’ #\“ #\” #\…) :test #'char=)))
                       collect character))))

(let ((chinese (eikonal.eikon:make-eikon-document
                :nodes (list (eikonal.document:make-block
                              :heading
                              (list (eikonal.document:make-text-run "中文标题"))
                              :attributes (list :level 1))))))
  (check "pdflatex 遇到中文标题明确拒绝"
         (handler-case
             (progn
               (eikonal.eikon:eikon-export-latex
                chinese (merge-pathnames "chinese-pdflatex/" *dir*)
                :basename "zh" :engine :pdflatex)
               nil)
           (error (condition)
             (search "pdflatex" (format nil "~a" condition))))))

;;; ---------------------------------------------------------------------------
;;; 3.4 表格导出 tabular
;;; ---------------------------------------------------------------------------

(let* ((cell (lambda (text)
               (eikonal.editor.api:make-block
                :table-cell (list (eikonal.editor.api:make-text-run text)))))
       (row (lambda (left right)
              (eikonal.editor.api:make-block
               :table-row (list (funcall cell left) (funcall cell right)))))
       (document (eikonal.eikon:make-eikon-document
                  :nodes (list (eikonal.editor.api:make-block
                                :table (list (funcall row "A" "B")
                                             (funcall row "C" "D"))))))
       (dir (merge-pathnames "table-export/" *dir*))
       (paths (eikonal.eikon:eikon-export-latex document dir :basename "table"))
       (text (and paths (read-file (first paths)))))
  (check "表格导出 tabular 环境"
         (and text (search "\\begin{tabular}{ll}" text)
              (search "A & B \\\\" text)
              (search "C & D \\\\" text)
              (search "\\end{tabular}" text))
         (and text (format nil "~s" (subseq text 0 (min 300 (length text)))))))

;;; AT1.5：:aligns / :rules / :header 进 tabular 列规格与横线
(let* ((cell (lambda (text)
               (eikonal.editor.api:make-block
                :table-cell (list (eikonal.editor.api:make-text-run text)))))
       (row (lambda (a b c)
              (eikonal.editor.api:make-block
               :table-row (list (funcall cell a) (funcall cell b)
                                (funcall cell c)))))
       (table (eikonal.editor.api:make-block
               :table
               (list (funcall row "A" "B" "C")
                     (funcall row "D" "E" "F"))
               :attributes (list :aligns '(:right :center :left)
                                 :rules :all
                                 :header t)))
       (document (eikonal.eikon:make-eikon-document :nodes (list table)))
       (dir (merge-pathnames "table-export-rules/" *dir*))
       (paths (eikonal.eikon:eikon-export-latex document dir :basename "tablerules"))
       (text (and paths (read-file (first paths)))))
  (check "表格导出列规格按 :aligns + :rules 生成 {|r|c|l|}"
         (and text (search "\\begin{tabular}{|r|c|l|}" text))
         (and text (format nil "~s" (subseq text 0 (min 300 (length text))))))
  (check "表格导出 :header/:all 写出 \\hline"
         (and text (>= (count-substring "\\hline" text) 3))))

;;; DE1.1：:HEADER-ROWS 是表头语义的唯一真源，导出横线也由它派生。
(flet ((export-table (attributes basename)
         (let* ((cell (lambda (text)
                        (eikonal.editor.api:make-block
                         :table-cell
                         (list (eikonal.editor.api:make-text-run text)))))
                (row (lambda (text)
                       (eikonal.editor.api:make-block
                        :table-row (list (funcall cell text)))))
                (table (eikonal.editor.api:make-block
                        :table
                        (list (funcall row "h1")
                              (funcall row "h2")
                              (funcall row "data"))
                        :attributes attributes))
                (document (eikonal.eikon:make-eikon-document :nodes (list table)))
                (dir (merge-pathnames (concatenate 'string "header-rows-" basename "/")
                                      *dir*))
                (paths (eikonal.eikon:eikon-export-latex
                        document dir :basename basename)))
           (and paths (read-file (first paths))))))
  (let ((two (export-table '(:rules :none :header-rows 2) "two"))
        (one (export-table '(:rules :none :header-rows 1) "one"))
        (zero (export-table '(:rules :none :header-rows 0) "zero"))
        (default (export-table nil "default")))
    (check "表格导出 :header-rows 2 在表头块后写一条 \\hline"
           (and two (= 1 (count-substring "\\hline" two))))
    (check "表格导出 :header-rows 1 在表头行后写一条 \\hline"
           (and one (= 1 (count-substring "\\hline" one))))
    (check "表格导出 :header-rows 0 不写表头横线"
           (and zero (zerop (count-substring "\\hline" zero))))
    (check "表格导出缺省 :header-rows=1 仍写表头横线"
           (and default (= 1 (count-substring "\\hline" default))))))

;;; DE1.1b：表/代码题注共用的 :CAPTION 块进入导出；代码 verbatim 不含题注。
(let* ((page-path (write-file
                   (merge-pathnames "caption-blocks.eikon" *dir*)
                   (page-text
                    '(:style :generic)
                    "(block :table (list (block :caption (list \"Cap\")) (block :table-row (list (block :table-cell (list \"A\"))))) :attributes (list :label \"tab/cap\"))"
                    "(block :code (list (block :caption (list \"CodeCap\")) \"line1\") :attributes (list :label \"code/cap\"))")))
       (document (eikonal.eikon:eikon-document-load page-path))
       (dir (merge-pathnames "caption-blocks/" *dir*))
       (paths (eikonal.eikon:eikon-export-latex document dir :basename "caption-blocks"))
       (text (and paths (read-file (first paths)))))
  (check "表题注从 :CAPTION 块导出并带表号"
         (and text (search "\\caption*{表 1  Cap}" text))
         (and text (format nil "~s" (subseq text 0 (min 400 (length text))))))
  (check "代码题注从 :CAPTION 块导出（注释）"
         (and text (search "%% CodeCap" text)))
  (check "代码 verbatim 不含题注块文字"
         (let* ((start (and text (search "\\begin{verbatim}" text)))
                (end (and start (search "\\end{verbatim}" text :start2 start))))
           (and start end (< start end)
                (let ((body (subseq text start end)))
                  (and (search "line1" body)
                       (not (search "CodeCap" body))))))))

;;; ---------------------------------------------------------------------------
;;; 4. 命令登记
;;; ---------------------------------------------------------------------------

(dolist (name '("eikon-switch-style" "eikon-new-book"
                "eikon-refresh-generated-blocks"))
  (check (format nil "命令 ~a 可被 M-x 找到" name)
         (not (null (eikonal.editor.api:find-command-by-name
                     name 'eikonal.editor.api:global-table)))))

(unless (report-audit :label "book 检查")
  (uiop:quit 1))
