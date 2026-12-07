;;; 检查：PF1.2 `(pagedata …)` 与 `(data-ref NAME)`。
;;;
;;;   sbcl --non-interactive --load dev/checks/check-page-pagedata.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon"))

(defun count-substring (needle haystack)
  (loop with step = (length needle)
        for start = 0 then (+ hit step)
        for hit = (search needle haystack :start2 start)
        while hit count 1))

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

;;; ---------------------------------------------------------------------------
;;; 4. 写端：base64 + 去重 + 正文 (data-ref NAME)
;;; ---------------------------------------------------------------------------

(defun read-file-text (path)
  (with-open-file (in path :external-format :utf-8)
    (let ((text (make-string (file-length in))))
      (subseq text 0 (read-sequence text in)))))

(let* ((dir (merge-pathnames "eikonal-pagedata-check/"
                             (uiop:temporary-directory)))
       (_ (ensure-directories-exist (merge-pathnames "x" dir)))
       (bytes (map '(vector (unsigned-byte 8)) #'char-code "hello"))
       (first-image (eikonal.image:make-image-from-bytes bytes :format :png))
       (second-image (eikonal.image:make-image-from-bytes bytes :format :png))
       (document (eikonal.eikon:make-eikon-document
                  :nodes (list (eikonal.document:make-inline-object first-image)
                               (eikonal.document:make-inline-object second-image))))
       (path (merge-pathnames "two.eikon" dir))
       (path2 (merge-pathnames "two-again.eikon" dir)))
  (eikonal.eikon:eikon-document-save document path)
  (let ((written (read-file-text path)))
    (check "写端产 (pagedata …) 且同一 payload 只写一次"
           (and (search "(pagedata" written)
                (= 1 (count-substring "\"aGVsbG8=\"" written)))
           written)
    (check "正文两处都写 (data-ref payload-1)"
           (= 2 (count-substring "(data-ref payload-1)" written))
           written)
    (check "写端仍产 (preamble …) + (document …)"
           (and (search "(preamble :version 1" written)
                (search "(document" written)
                (not (search ";;; eikonal-version" written)))))
  (let* ((reloaded (eikonal.eikon:eikon-document-load path))
         (nodes (eikonal.document:document-nodes reloaded))
         (object1 (eikonal.document:node-object (first nodes)))
         (object2 (eikonal.document:node-object (second nodes))))
    (check "写出的 pagedata 读回两个 image-object"
           (and (typep object1 'eikonal.image:image-object)
                (typep object2 'eikonal.image:image-object)
                (equalp #(104 101 108 108 111)
                        (eikonal.image:image-object-source object1))
                (equalp (eikonal.image:image-object-source object1)
                        (eikonal.image:image-object-source object2))))
    (eikonal.eikon:eikon-document-save reloaded path2)
    (check "读→写两次字节相同"
           (string= (read-file-text path) (read-file-text path2)))))

(report-audit :label "页面 pagedata")
(unless *check-runner-active*
  (uiop:quit (if (zerop *failures*) 0 1)))
