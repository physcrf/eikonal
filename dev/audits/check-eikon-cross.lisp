;;; P6 跨包联调：六包 + latex/ebib/pdf 的 `.eikon` 往返。
;;;
;;; 由 make packages 在包测试后调用（显式加载所有包仓库，不进核心 --full）。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.latex" :silent t)
  (ql:quickload "eikonal.ebib.ui" :silent t)
  (ql:quickload "eikonal.pdf" :silent t))

(defparameter *dir* (merge-pathnames "eikonal-eikon-cross/"
                                     (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defun file-text (path)
  (uiop:read-file-string path :external-format :utf-8))

;;; ---------------------------------------------------------------------------
;;; 1. latex 导入 → .eikon v3 → 导出
;;; ---------------------------------------------------------------------------

(defparameter *tex* (merge-pathnames "intro.tex" *dir*))
(with-open-file (out *tex* :direction :output :if-exists :supersede
                              :external-format :utf-8)
  (write-string "\\section{Intro}\\nA formula $x^2$ and text.\\n" out))
(defparameter *eikon* (merge-pathnames "intro.eikon" *dir*))
(eikonal.latex:latex-import-file *tex* *eikon*)
(check "latex 导入生成 .eikon" (probe-file *eikon*))
(check "latex 导入写 v1 头"
       (search ";;; eikonal-version: 1" (file-text *eikon*)))
(check "latex 导入的页面能被 eikon 读回（含 tex-block）"
       (let ((document (eikonal.eikon:eikon-document-load *eikon*)))
         (some (lambda (node)
                 (and (eq (eikonal.document:node-kind node) :inline-object)
                      (typep (eikonal.document:node-object node)
                             'eikonal.latex::tex-block)))
               (eikonal.document:document-nodes document))))
(let ((back (merge-pathnames "back.tex" *dir*)))
  (eikonal.latex:latex-export-file *eikon* back)
  (check "latex 从 .eikon 导出 .tex"
         (and (probe-file back)
              (search "\\section{Intro}" (file-text back)))))

;;; ---------------------------------------------------------------------------
;;; 2. 六包对象 + pdf-image 同页往返
;;; ---------------------------------------------------------------------------

(defparameter *pdf-image*
  (pdf:make-pdf-image "manual.pdf" :page 2 :dpi 120))
(defparameter *page*
  (eikonal.base:make-document-page
   "cross "
   (eikonal.math:make-math-formula (eikonal.math:seq 'x #\= 2))
   :line
   (eikonal.hyperlink:make-hyperlink "site" "https://example.com")
   (eikonal.image:make-image "picture.png" :alt "pic")
   (eikonal.eikon:make-embedded-document :path "chapter.eikon" :title "Ch")
   *pdf-image*))
(defparameter *document*
  (eikonal.eikon:eikon-document-from-page *page*))
(defparameter *cross* (merge-pathnames "cross.eikon" *dir*))
(eikonal.eikon:eikon-document-save *document* *cross*)
(let ((back (eikonal.eikon:eikon-document-load *cross*)))
  (check "六包页面节点数一致"
         (= (eikonal.document:document-node-count back)
            (eikonal.document:document-node-count *document*)))
  (check "latex/math/hyperlink/image/嵌入文档/pdfs 都能读回"
         (let ((kinds (loop for index from 0
                            below (eikonal.document:document-node-count back)
                            for node = (eikonal.document:document-node-at back index)
                            when (eq (eikonal.document:node-kind node) :inline-object)
                              collect (eikonal.document:document-object-kind
                                       (eikonal.document:node-object node)))))
           (and (member :math-formula kinds)
                (member :link kinds)
                (member :image kinds)
                (member :embedded-document kinds)
                (member :pdf-image kinds))))
  (let ((pdf (find-if (lambda (node)
                        (and (eq (eikonal.document:node-kind node) :inline-object)
                             (eq (eikonal.document:document-object-kind
                                  (eikonal.document:node-object node))
                                 :pdf-image)))
                      (eikonal.document:document-nodes back))))
    (check "pdf-image 保存引用参数"
           (and pdf
                (string= "manual.pdf"
                         (pdf:pdf-image-path
                          (eikonal.document:node-object pdf)))
                (= 2 (pdf:pdf-image-page
                      (eikonal.document:node-object pdf)))
                (= 120 (pdf:pdf-image-dpi
                        (eikonal.document:node-object pdf)))))))

;;; ---------------------------------------------------------------------------
;;; 3. 可选依赖不互拖：缺后端时 pdf-image 只是占位，不阻止页面读
;;; ---------------------------------------------------------------------------

(let ((missing (pdf:make-pdf-image "missing.pdf")))
  (check "缺 PDF 文件仍是 pdf-image 对象"
         (typep missing 'pdf:pdf-image))
  (check "缺 PDF 文件有占位尺寸"
         (multiple-value-bind (width height)
             (eikonal.editor.api:inline-object-metrics missing nil)
           (and (plusp width) (plusp height)))))

(check "ebib 已加载"
       (not (null (find-package "EBIB"))))
(check "ebib UI 已加载"
       (not (null (find-package "EIKONAL.EBIB.UI"))))

(format t "~&@@@ 检查 ~d 项，失败 ~d 项~%" *checks* *failures*)
(format t "~&@@@ ~:[EIKON-CROSS-FAILED~;EIKON-CROSS-OK~]~%" (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
