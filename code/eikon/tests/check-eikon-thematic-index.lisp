;;; eikonal.thematic-index provider checks: invisible inline markers, generated
;;; sorted index block, page round-trip and LaTeX export.
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))
(load (merge-pathnames "../../../dev/bootstrap.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.eikon.asd" *root*))
(asdf:load-asd (merge-pathnames "eikonal.thematic-index.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.eikon.generic")
  (asdf:load-system "eikonal.thematic-index")
  (ql:quickload "eikonal.export/latex" :silent t))

(defparameter *dir* (merge-pathnames "eikonal-thematic-index-test/"
                                     (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun write-file (path text)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create
                            :external-format :utf-8)
    (write-string text out))
  path)

(defparameter *page-path*
  (write-file
   (merge-pathnames "thematic-index.eikon" *dir*)
   "(preamble :version 1 :requires (\"eikonal.thematic-index\") :style :generic)
(document
  (block :paragraph (list \"Alpha \" (index-term \"Beta\") \" and \"
                          (index-term \"Alpha\") \" and \" (index-term \"Beta\")))
  (thematic-index))"))

(let* ((document (eikonal.eikon:eikon-document-load *page-path*))
       (nodes (coerce (eikonal.document:document-nodes document) 'list))
       (generated (second nodes))
       (children (coerce (eikonal.document:node-children generated) 'list))
       (entries (remove-if-not
                 (lambda (object)
                   (typep object 'eikonal.thematic-index:index-entry))
                 (eikonal.document:document-objects document))))
  (check "index-term 页面操作符构造 3 个不可见标记"
         (and (= (length entries) 3)
              (= (length nodes) 2)
              (eq (eikonal.document:node-block-kind generated)
                  :thematic-index))
         (format nil "entries=~s nodes=~s" (length entries) (length nodes)))
  (check "thematic-index 生成排序去重后的条目"
         (equal (mapcar #'eikonal.document:node-plain-text children)
                '("Alpha" "Beta"))
         (format nil "children=~s"
                 (mapcar #'eikonal.document:node-plain-text children)))
  (check "index-entry 纯文本投影为空"
         (equal (eikonal.document:document-object-plain-text (first entries)) ""))
  (eikonal.eikon:eikon-document-save document *page-path*)
  (let* ((saved (uiop:read-file-string *page-path* :external-format :utf-8))
         (reloaded (eikonal.eikon:eikon-document-load *page-path*))
         (generated2 (eikonal.document:document-node-at reloaded 1))
         (children2 (coerce (eikonal.document:node-children generated2)
                            'list)))
    (check "thematic-index 页面保存保留 provider 形式/requires"
           (and (search "eikonal.thematic-index" saved)
                (search "thematic-index" (string-downcase saved))
                (search "index-term" (string-downcase saved)))
           saved)
    (check "thematic-index 重新载入后再次生成"
           (equal (mapcar #'eikonal.document:node-plain-text children2)
                  '("Alpha" "Beta"))
           (format nil "children=~s"
                   (mapcar #'eikonal.document:node-plain-text children2))))
  (let ((other (eikonal.eikon:make-eikon-document
                :nodes (list (eikonal.document:make-text-run "other"))))
        (loaded nil))
    (eikonal.document:with-document-transaction (other)
      (setf loaded (eikonal.eikon:eikon-document-load *page-path*)))
    (let* ((generated3 (eikonal.document:document-node-at loaded 1))
           (children3 (coerce (eikonal.document:node-children generated3)
                              'list)))
      (check "另一个文档事务中加载生成块页面不触发跨文档事务错误"
             (and loaded
                  (= (eikonal.document:document-node-count loaded) 2)
                  (equal (mapcar #'eikonal.document:node-plain-text children3)
                         '("Alpha" "Beta")))
             (format nil "children=~s"
                     (and loaded
                          (mapcar #'eikonal.document:node-plain-text children3))))))
  (let* ((out-dir (merge-pathnames "latex/" *dir*))
         (paths (progn
                  (ensure-directories-exist out-dir)
                  (eikonal.export:export-document document out-dir
                                                  :format :latex
                                                  :basename "thematic-index"))))
    (declare (ignore paths))
    (let ((text (uiop:read-file-string
                 (merge-pathnames "thematic-index.tex" out-dir)
                 :external-format :utf-8)))
      (check "thematic-index 导出列表且隐藏 index-entry 标记"
             (and (search "\\begin{itemize}" text)
                  (search "Alpha" text)
                  (search "Beta" text)
                  (not (search "%% [object :index-entry]" text)))
             text))))

(format t "~&@@@ THEMATIC-INDEX-PROVIDER：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
