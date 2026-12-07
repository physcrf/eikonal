;;; PF2 G2 探针：`.eikon` 里 document 注解写→读。
;;;
;;;   sbcl --non-interactive --load dev/checks/check-page-annotations.lisp
;;;
;;; 规则：注解是**可选第五段** `(annotations …)`，按文档顺序（newest first）写；
;;; 没有注解不写段，旧四段页面字节不变。位置用嵌套 path，属性是页面数据。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.file-io" :silent t))
(load (merge-pathnames "support.lisp" *load-truename*))

(defun page-text (document)
  (let* ((elements (eikonal.page:document-page-elements document))
         (requires (eikonal.page:collect-page-providers elements))
         (namespace (eikonal.page:make-page-namespace requires)))
    (with-output-to-string (out)
      (let ((*package* namespace)
            (*print-readably* nil))
        (eikonal.page:write-page-preamble out :requires requires)
        (eikonal.page:write-page-form (eikonal.page:document-form elements) out)
        (terpri out)
        (eikonal.page:write-page-annotations
         out (eikonal.document:document-annotations document))
        (eikonal.page:write-page-pagedata out '())))))

(defun read-page (text)
  (with-input-from-string (in text)
    (eikonal.page:document-from-page
     (eikonal.file-io:load-document-from-stream in))))

(defun position-key (position)
  (list (coerce (eikonal.document:document-position-path position) 'list)
        (eikonal.document:document-position-offset position)))

;;; --- 1. 根级注解往返 -------------------------------------------------------

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "a")
                               (eikonal.document:make-text-run "bc")
                               (eikonal.document:make-text-run "d"))))
       (annotation (eikonal.document:make-annotation
                    (eikonal.document:make-document-position 1 0)
                    (eikonal.document:make-document-position 1 2)
                    (list :text-style :strong :custom "kept")))
       (text nil))
  (eikonal.document:document-add-annotation document annotation)
  (setf text (page-text document))
  (let ((roundtrip (read-page text)))
    (check "文本与节点数不变"
           (and (string= "abcd" (eikonal.document:document-plain-text roundtrip))
                (= 3 (eikonal.document:document-node-count roundtrip))))
    (check "注解数与字段往返"
           (let ((restored (first (eikonal.document:document-annotations roundtrip))))
             (and (= 1 (length (eikonal.document:document-annotations roundtrip)))
                  (equal (position-key (eikonal.document:annotation-start restored))
                         '((1) 0))
                  (equal (position-key (eikonal.document:annotation-end restored))
                         '((1) 2))
                  (equal (list :text-style :strong :custom "kept")
                         (eikonal.document:annotation-attributes restored)))))
    (check "页面读→写两次字节相同"
           (string= text (page-text roundtrip)))))

;;; --- 2. 没有注解的页面不写段（旧四段格式不变） ------------------------------

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "plain"))))
       (text (page-text document)))
  (check "无注解页面没有 (annotations 段"
         (null (search "(annotations" text)))
  (check "无注解页面读回正文不变"
         (string= "plain"
                  (eikonal.document:document-plain-text (read-page text)))))

;;; --- 3. 块内嵌套 path ------------------------------------------------------

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-block
                                :paragraph
                                (list (eikonal.document:make-text-run "abc"))))))
       (annotation (eikonal.document:make-annotation
                    (eikonal.document:make-document-position-path #(0 0) 0)
                    (eikonal.document:make-document-position-path #(0 0) 2)
                    (list :ink :red))))
  (eikonal.document:document-add-annotation document annotation)
  (let* ((text (page-text document))
         (restored (first (eikonal.document:document-annotations (read-page text)))))
    (check "嵌套 path 注解往返"
           (and (equal '((0 0) 0) (position-key (eikonal.document:annotation-start restored)))
                (equal '((0 0) 2) (position-key (eikonal.document:annotation-end restored)))
                (equal '(:ink :red)
                       (eikonal.document:annotation-attributes restored))))))

(report-audit :label "page annotations")
(unless *check-runner-active*
  (uiop:quit (if (zerop *failures*) 0 1)))
