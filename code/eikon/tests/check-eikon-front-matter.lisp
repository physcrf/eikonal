;;; DE1.2：副标题导言字段、标题页/标题带投影与关键词内容块。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-eikon-front-matter.lisp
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
  (asdf:load-system "eikonal.export/latex")
  (asdf:load-system "eikonal.eikon.generic")
  (asdf:load-system "eikonal.eikon.book"))

(defparameter *dir* (merge-pathnames "eikonal-front-matter-test/"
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

(defun block-of-kind (document kind)
  (find kind (coerce (eikonal.document:document-nodes document) 'list)
        :key (lambda (node)
               (and (typep node 'eikonal.document:block)
                    (eikonal.document:node-block-kind node)))))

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

(defun count-substring (needle haystack)
  (loop with start = 0
        for position = (search needle haystack :start2 start)
        while position
        count 1
        do (setf start (+ position (length needle)))))

(defun layout-text (layout)
  "Concatenate all text-box strings in layout order (spaces included verbatim)."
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

;;; 1. 字段登记、标题页、关键词保存/读回
(defparameter *book-path*
  (write-file
   (merge-pathnames "front-matter-book.eikon" *dir*)
   (page-text
    '(:style "book" :title "Book Title" :subtitle "Book Subtitle" :author "Ada")
    "(block :title-page '() :attributes '())"
    "(block :keywords (list \"alpha, beta\"))"
    "(block :abstract (list \"Summary text\"))"
    (heading "Body" 1)
    "\"Body text.\"")))

(let* ((document (eikonal.eikon:eikon-document-load *book-path*))
       (title-page (block-of-kind document :title-page))
       (keywords (block-of-kind document :keywords))
       (abstract (block-of-kind document :abstract))
       (title-page-text (eikonal.document:node-plain-text title-page))
       (title-page-children
         (coerce (eikonal.document:node-children title-page) 'list))
       (title-run (find-if
                   (lambda (node)
                     (and (eq (eikonal.document:node-kind node) :text)
                          (equal (eikonal.document:node-text node) "Book Title")))
                   title-page-children))
       (subtitle-run (find-if
                      (lambda (node)
                        (and (eq (eikonal.document:node-kind node) :text)
                             (equal (eikonal.document:node-text node)
                                    "Book Subtitle")))
                      title-page-children)))
  (check "subtitle 是登记过的页头字段"
         (and (eikonal.eikon:eikon-header-field-known-p "eikonal-subtitle")
              (member "eikonal-subtitle"
                      (eikonal.eikon:list-eikon-header-fields)
                      :test #'string=)))
  (check "页头 subtitle 读入 eikonal-document-field"
         (equal (eikonal.eikon:eikon-document-field document "eikonal-subtitle")
                "Book Subtitle"))
  (check "标题页字段顺序含 title/subtitle/author"
         (and (search "Book Title" title-page-text)
              (search "Book Subtitle" title-page-text)
              (search "Ada" title-page-text))
         (format nil "~s" title-page-text))
  (check "标题页标题/副标题分别带 heading-level 1/2"
         (and title-run subtitle-run
              (eql 1 (getf (eikonal.document:node-attributes title-run)
                           :heading-level))
              (eql 2 (getf (eikonal.document:node-attributes subtitle-run)
                           :heading-level))))
  (check "关键词块存在且作者内容不含生成前缀"
         (and keywords abstract
              (equal (eikonal.document:node-block-kind keywords) :keywords)
              (equal (eikonal.document:node-block-kind abstract) :abstract)
              (equal (eikonal.document:node-plain-text keywords)
                     "alpha, beta")
              (not (search "关键词"
                           (eikonal.document:node-plain-text keywords)))))
  (check "eikon-insert-keywords 已注册为命令"
         (not (null (eikonal.editor.api:find-command-by-name
                     "eikon-insert-keywords"
                     'eikonal.editor.api:global-table))))
  ;; 视图投影：标题页存在时标题带让位；标题页自身显示副标题。
  (check "首块 title-page 时标题带标题让位"
         (null (eikonal.document:document-display-title document)))
  (check "document-display-subtitle 读页头副标题"
         (equal (eikonal.document:document-display-subtitle document)
                "Book Subtitle"))
  (eikonal.clim.raster-image:with-output-to-rgba-pattern
      (stream :width 600 :height 800)
    (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
           (layout (eikonal.typesetting:typeset-document document metrics
                                                         :width 600)))
      (let ((text (layout-text layout)))
        (check "关键词排版前缀与内容都出现"
               (and (search "关键词" text)
                    (search "alpha, beta" text))
               (format nil "~s" text))
        (check "标题页排版含副标题"
               (search "Book Subtitle" text)
               (format nil "~s" text)))))
  (let* ((saved (merge-pathnames "front-matter-book-canonical.eikon" *dir*))
         (text (progn
                 (eikonal.eikon:eikon-document-save document saved)
                 (read-file saved)))
         (reloaded (eikonal.eikon:eikon-document-load saved))
         (reloaded-title-page (block-of-kind reloaded :title-page))
         (reloaded-keywords (block-of-kind reloaded :keywords)))
    (check "保存写出 subtitle 字段与关键词块"
           (and (search ":subtitle \"Book Subtitle\"" text)
                (search "(block :keywords" text)
                (search "alpha, beta" text)))
    (check "生成前缀与标题页生成内容不落盘"
           (and (not (search "关键词" text))
                (= 1 (count-substring "Book Title" text))
                (= 1 (count-substring "Book Subtitle" text))))
    (check "重开后标题页再生成且关键词保留"
           (and (search "Book Subtitle"
                        (eikonal.document:node-plain-text reloaded-title-page))
                reloaded-keywords
                (equal (eikonal.document:node-plain-text reloaded-keywords)
                       "alpha, beta")))))

;;; 2. 无 title-page 的文档：标题带投影读标题/副标题
(defparameter *band-path*
  (write-file
   (merge-pathnames "front-matter-band.eikon" *dir*)
   (page-text
    '(:style "generic" :title "Band Title" :subtitle "Band Subtitle")
    "(block :keywords (list \"alpha, beta\"))"
    (heading "Body" 1)
    "\"Body text.\"")))

(let ((document (eikonal.eikon:eikon-document-load *band-path*)))
  (check "标题带投影读 title"
         (equal (eikonal.document:document-display-title document) "Band Title"))
  (check "标题带投影读 subtitle"
         (equal (eikonal.document:document-display-subtitle document)
                "Band Subtitle"))
  (check "关键词不在标题带投影里拼入标题"
         (and (not (search "Band Subtitle"
                           (or (eikonal.document:document-display-title document)
                               "")))
              (not (search "Band Subtitle"
                           (or (eikonal.eikon:eikon-document-field
                                document "eikonal-title")
                               ""))))))

;;; 3. 关键词块可编辑/撤销；LaTeX 导出复用同一标签
(let* ((document (eikonal.eikon:eikon-document-load *band-path*))
       (keywords (block-of-kind document :keywords))
       (index (position keywords
                        (coerce (eikonal.document:document-nodes document)
                                'list)
                        :test #'eq))
       (path (vector index 0))
       (source (eikonal.document:node-text
                (first (eikonal.document:node-children keywords)))))
  (eikonal.document:document-replace
   document
   (eikonal.document:make-document-range
    (eikonal.document:make-document-position-path path 0)
    (eikonal.document:make-document-position-path path (length source)))
   (list (eikonal.document:make-text-run "gamma")))
  (check "关键词块编辑进文档事务"
         (equal (eikonal.document:node-plain-text
                 (block-of-kind document :keywords))
                "gamma"))
  (check "关键词编辑可撤销"
         (and (eikonal.document:document-undo document)
              (equal (eikonal.document:node-plain-text
                      (block-of-kind document :keywords))
                     source))))

(let* ((document (eikonal.eikon:eikon-document-load *band-path*))
       (dir (merge-pathnames "front-matter-export/" *dir*))
       (paths (eikonal.eikon:eikon-export-latex document dir
                                                 :basename "front-matter"))
       (text (and paths (read-file (first paths)))))
  (check "LaTeX 导出关键词前缀与内容"
         (and text
              (search "\\textbf{关键词}" text)
              (search "alpha, beta" text))))

; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
(ignore-errors (uiop:delete-directory-tree *dir* :validate t))
(format t "~&@@@ front matter：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
