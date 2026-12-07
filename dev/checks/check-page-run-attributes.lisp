;;; PF2 探针：`.eikon` 里 text-run 的 :attributes 写→读。
;;;
;;;   sbcl --non-interactive --load dev/checks/check-page-run-attributes.lisp
;;;
;;; 规则：属性没有字符串写法，所以带属性的 run 以节点本身（构造器形式）写进
;;; 页面；读回是同一个 text-run（属性逐项相等），纯字符串 run 的旧页面行为不变。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.file-io" :silent t))
(load (merge-pathnames "support.lisp" *load-truename*))

(defun page-text (document)
  "DOCUMENT 的完整页面文本（preamble + document + pagedata），与 .eikon 写端同形。"
  (let* ((elements (eikonal.page:document-page-elements document))
         (requires (eikonal.page:collect-page-providers elements))
         (namespace (eikonal.page:make-page-namespace requires)))
    (with-output-to-string (out)
      (let ((*package* namespace)
            (*print-readably* nil))
        (eikonal.page:write-page-preamble out :requires requires)
        (eikonal.page:write-page-form (eikonal.page:document-form elements) out)
        (terpri out)
        (eikonal.page:write-page-pagedata out '())))))

(defun read-page (text)
  (with-input-from-string (in text)
    (eikonal.page:document-from-page
       (eikonal.file-io:load-document-from-stream in))))

(defun node-attributes-at (document index)
  (eikonal.document:node-attributes
   (eikonal.document:document-node-at document index)))

;;; --- 1. 根级：带属性的 run 往返 ---------------------------------------------

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "a")
                               (eikonal.document:make-text-run
                                "bc" :attributes (list :text-style :strong
                                                       :ink :red
                                                       :custom "kept"))
                               (eikonal.document:make-text-run "d"))))
       (text (page-text document))
       (roundtrip (read-page text)))
  (check "正文与节点数不变"
         (and (string= "abcd" (eikonal.document:document-plain-text roundtrip))
              (= 3 (eikonal.document:document-node-count roundtrip))))
  (check "带属性的 run 写→读 attributes 逐项相等"
         (equal (list :text-style :strong :ink :red :custom "kept")
                (node-attributes-at roundtrip 1)))
  (check "无属性的邻居仍是普通 run"
         (null (node-attributes-at roundtrip 0)))
  (check "页面读→写两次字节相同"
         (string= text (page-text roundtrip))))

;;; --- 2. 块内 run 的属性也保留 ------------------------------------------------

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-block
                                :paragraph
                                (list (eikonal.document:make-text-run "x")
                                      (eikonal.document:make-text-run
                                       "yz" :attributes (list :text-style :em)))))))
       (roundtrip (read-page (page-text document)))
       (block (eikonal.document:document-node-at roundtrip 0)))
  (check "块内带属性的 run 往返"
         (equal '(:text-style :em)
                (eikonal.document:node-attributes
                 (elt (eikonal.document:node-children block) 1))))
  (check "块内正文不变"
         (string= "xyz" (eikonal.document:document-plain-text roundtrip))))

;;; --- 3. 纯字符串旧页面行为不变 ----------------------------------------------

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "plain"))))
       (roundtrip (read-page (page-text document))))
  (check "纯字符串页面仍读回同样正文"
         (string= "plain" (eikonal.document:document-plain-text roundtrip))))

(report-audit :label "page run attributes")
(unless *check-runner-active*
  (uiop:quit (if (zerop *failures*) 0 1)))
