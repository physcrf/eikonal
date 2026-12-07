;;; 检查：PF1.2 `(pagedata …)` 与 `(data-ref NAME)`。
;;;
;;;   sbcl --non-interactive --load dev/checks/check-page-pagedata.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon"))

(defun load-page-text (text)
  (eikonal.file-io:load-document-from-stream
   (make-string-input-stream text)))

(defun text (&rest lines)
  (format nil "~{~a~%~}" lines))

;;; ---------------------------------------------------------------------------
;;; 1. base64 与两种编码
;;; ---------------------------------------------------------------------------

(check "base64 解码 aGVsbG8= -> hello"
       (equalp #(104 101 108 108 111)
               (eikonal.page:base64-decode "aGVsbG8="))
       (format nil "~s" (eikonal.page:base64-decode "aGVsbG8=")))

(let* ((page (load-page-text
              (text "(preamble :version 1 :requires ())"
                    "(pagedata"
                    "  (b64 :png \"aGVsbG8=\")"
                    "  (vec :png #(104 101 108 108 111)))"
                    "(document (data-ref b64) (data-ref vec))")))
       (elements (eikonal.page:document-elements page))
       (from-base64 (first elements))
       (from-vector (second elements)))
  (check "pagedata 页面不是只读"
         (not (eikonal.page:document-read-only-p page)))
  (check "两处 data-ref 得到 hello 字节"
         (and (equalp #(104 101 108 108 111) from-base64)
              (equalp #(104 101 108 108 111) from-vector))
         (format nil "~s ~s" from-base64 from-vector))
  (check "data-ref 每次返回拷贝（不是同一向量）"
         (not (eq from-base64 from-vector))))

;;; ---------------------------------------------------------------------------
;;; 2. 引用真实图片对象：两种编码得到同一个 source
;;; ---------------------------------------------------------------------------

(let ((page (load-page-text
             (text "(preamble :version 1 :requires (\"eikonal.image\"))"
                   "(pagedata"
                   "  (a :png \"aGVsbG8=\")"
                   "  (b :png #(104 101 108 108 111)))"
                   "(document"
                   "  (make-inline-object (image (data-ref a)))"
                   "  (make-inline-object (image (data-ref b))))"))))
  (let* ((elements (eikonal.page:document-elements page))
         (first-object (eikonal.document:node-object (first elements)))
         (second-object (eikonal.document:node-object (second elements))))
    (check "两种编码各造出一个 image-object"
           (and (typep first-object 'eikonal.image:image-object)
                (typep second-object 'eikonal.image:image-object))
           (format nil "~s ~s" first-object second-object))
    (check "两种编码的 image source 相同"
           (equalp (eikonal.image:image-object-source first-object)
                   (eikonal.image:image-object-source second-object))
           (format nil "~s" (eikonal.image:image-object-source first-object)))))

;;; ---------------------------------------------------------------------------
;;; 3. 缺名 / 重名
;;; ---------------------------------------------------------------------------

(let* ((page (load-page-text
              (text "(preamble :version 1 :requires ())"
                    "(document (data-ref nope))")))
       (object (first (eikonal.page:document-elements page))))
  (check "缺 payload -> 占位，条件类型 page-data-missing"
         (and (typep object 'eikonal.document:placeholder-object)
              (typep (eikonal.document:placeholder-object-condition object)
                     'eikonal.page:page-data-missing)))
  (check "缺 payload 页面只读"
         (eikonal.page:document-read-only-p page)))

(check "definitions 与 pagedata 重名 -> page-definition-conflict"
       (handler-case
           (progn
             (load-page-text
              (text "(preamble :version 1 :requires ())"
                    "(definitions (x \"v\"))"
                    "(pagedata (x :png \"aGVsbG8=\"))"
                    "(document \"body\")"))
             nil)
         (eikonal.page:page-definition-conflict () t)
         (error () nil)))

(check "pagedata 内部重名 -> page-definition-conflict"
       (handler-case
           (progn
             (load-page-text
              (text "(preamble :version 1 :requires ())"
                    "(pagedata (x :png \"aGVsbG8=\") (x :png \"aGVsbG8=\"))"
                    "(document \"body\")"))
             nil)
         (eikonal.page:page-definition-conflict () t)
         (error () nil)))

(report-audit :label "页面 pagedata")
(unless *check-runner-active*
  (uiop:quit (if (zerop *failures*) 0 1)))
