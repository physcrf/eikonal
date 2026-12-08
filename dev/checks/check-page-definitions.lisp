;;; 检查：PF1.3 `(definitions …)` + `(definition NAME)` 的拷贝语义。
;;;
;;;   sbcl --non-interactive --load dev/checks/check-page-definitions.lisp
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
;;; 1. 定义 + 引用（原子与块）
;;; ---------------------------------------------------------------------------

(let* ((page (load-page-text
              (text "(preamble :version 1 :requires ())"
                    "(definitions"
                    "  (greeting \"hello\")"
                    "  (heading (block-page :heading (list \"T\") :attributes (:level 1))))"
                    "(document (definition heading)"
                    "          (definition heading)"
                    "          (definition greeting))")))
       (elements (eikonal.page:document-elements page)))
  (check "定义页面不是只读"
         (not (eikonal.page:document-read-only-p page)))
  (check "字符串定义按值引用"
         (equal "hello" (third elements))
         (format nil "~s" (third elements)))
  (check "同一块定义引用两次得到两个拷贝（不是 EQ）"
         (and (consp (first elements))
              (consp (second elements))
              (not (eq (first elements) (second elements)))
              (equal (rest (first elements)) (rest (second elements))))
         (format nil "~s ~s" (first elements) (second elements))))

;;; ---------------------------------------------------------------------------
;;; 2. 缺名 / 重名 / 定义求值失败
;;; ---------------------------------------------------------------------------

(let* ((page (load-page-text
              (text "(preamble :version 1 :requires ())"
                    "(document (definition nope))")))
       (object (first (eikonal.page:document-elements page))))
  (check "缺名 -> 占位，条件类型 page-definition-missing"
         (and (typep object 'eikonal.document:placeholder-object)
              (typep (eikonal.document:placeholder-object-condition object)
                     'eikonal.page:page-definition-missing))
         (format nil "~s" (and (typep object 'eikonal.document:placeholder-object)
                               (eikonal.document:placeholder-object-condition object))))
  (check "缺名页面只读"
         (eikonal.page:document-read-only-p page)))

(check "重名 -> page-definition-conflict"
       (handler-case
           (progn
             (load-page-text
              (text "(preamble :version 1 :requires ())"
                    "(definitions (a \"x\") (a \"y\"))"
                    "(document (definition a))"))
             nil)
         (eikonal.page:page-definition-conflict () t)
         (error () nil)))

(let* ((page (load-page-text
              (text "(preamble :version 1 :requires ())"
                    "(definitions (broken (no-such-operator 1)))"
                    "(document (definition broken))")))
       (object (first (eikonal.page:document-elements page))))
  (check "定义表达式失败 -> 引用站点占位，页面仍打开"
         (and (typep page 'eikonal.page:document)
              (typep object 'eikonal.document:placeholder-object)
              (eikonal.page:document-read-only-p page))))

;;; ---------------------------------------------------------------------------
;;; 3. 对象拷贝：同一图片定义用在两处 -> 两个 image-object
;;; ---------------------------------------------------------------------------

(let* ((page (load-page-text
              (text "(preamble :version 1 :requires (\"eikonal.image\"))"
                    "(definitions (pic (image \"figs/pic.png\")))"
                    "(document (make-inline-object (definition pic))"
                    "          (make-inline-object (definition pic)))")))
       (first-node (first (eikonal.page:document-elements page)))
       (second-node (second (eikonal.page:document-elements page)))
       (first (eikonal.document:node-object first-node))
       (second (eikonal.document:node-object second-node)))
  (check "图片定义两次引用得到两个对象"
         (and (typep first 'eikonal.image:image-object)
              (typep second 'eikonal.image:image-object)
              (not (eq first second)))
         (format nil "~s ~s" first second))
  (check "两个图片对象 source 相同"
         (equal (eikonal.image:image-object-source first)
                (eikonal.image:image-object-source second))
         (format nil "~s" (eikonal.image:image-object-source first))))

;;; ---------------------------------------------------------------------------
;;; 4. 写回：definitions 段 + 正文 (definition NAME) + pagedata 去重
;;; ---------------------------------------------------------------------------

(defun count-substring (needle haystack)
  (loop with step = (length needle)
        for start = 0 then (+ hit step)
        for hit = (search needle haystack :start2 start)
        while hit count 1))

(let* ((source (text "(preamble :version 1 :requires (\"eikonal.image\"))"
                     "(definitions"
                     "  (pic (image #(104 101 108 108 111) :format :png))"
                     "  (head (block-page :heading (list \"T\") :attributes (:level 1))))"
                     "(document"
                     "  (make-inline-object (definition pic))"
                     "  (make-inline-object (definition pic))"
                     "  (definition head))"))
       (page (load-page-text source))
       (document (eikonal.eikon:eikon-document-from-page page))
       (written (with-output-to-string (stream)
                  (eikonal.eikon:write-eikon-document-to-stream document stream)))
       (back (load-page-text written))
       (back-document (eikonal.eikon:eikon-document-from-page back))
       (written2 (with-output-to-string (stream)
                   (eikonal.eikon:write-eikon-document-to-stream back-document stream))))
  (check "写回 definitions 段"
         (search "(definitions" written)
         written)
  (check "正文两处写 (definition pic)"
         (= 2 (count-substring "(definition pic)" written))
         written)
  (check "正文一处写 (definition head)"
         (= 1 (count-substring "(definition head)" written)))
  (check "pagedata 只写一份 base64"
         (= 1 (count-substring "aGVsbG8=" written)))
  (check "写回再读节点数不变"
         (= (length (eikonal.document:document-nodes back-document))
            (length (eikonal.document:document-nodes document))))
  (check "读→写两次字节相同"
         (string= written written2)))

;;; ---------------------------------------------------------------------------
;;; 5. RF1.5：定义名与 payload 名撞名 / 需要转义的定义名
;;; ---------------------------------------------------------------------------

(let* ((source (text "(preamble :version 1 :requires (\"eikonal.image\"))"
                     "(definitions"
                     "  (payload-1 \"user definition\")"
                     "  (pic (image #(104 101 108 108 111) :format :png)))"
                     "(document (definition payload-1)"
                     "          (make-inline-object (definition pic)))"))
       (document (eikonal.eikon:eikon-document-from-page
                  (load-page-text source)))
       (written (with-output-to-string (stream)
                  (eikonal.eikon:write-eikon-document-to-stream document stream)))
       (back (eikonal.eikon:eikon-document-from-page
              (load-page-text written)))
       (nodes (eikonal.document:document-nodes back))
       (image (eikonal.document:node-object (second nodes)))
       (written2 (with-output-to-string (stream)
                   (eikonal.eikon:write-eikon-document-to-stream back stream))))
  (check "定义名 payload-1 与图片 payload 不撞名（写端让到 payload-2）"
         (and (search "(definition payload-1)" written)
              (search "(data-ref payload-2)" written)
              (not (search "(data-ref payload-1)" written)))
         written)
  (check "撞名页面读回：定义仍是字符串，图片仍是图片"
         (and (string= "user definition"
                       (eikonal.document:document-plain-text back))
              (eq (eikonal.document:node-kind (second nodes)) :inline-object)
              (typep image 'eikonal.image:image-object)
              (equalp #(104 101 108 108 111)
                      (eikonal.image:image-object-source image)))
         (format nil "~s" nodes))
  (check "撞名页面读→写两次字节相同" (string= written written2)))

(let* ((source (text "(preamble :version 1 :requires ())"
                     "(definitions"
                     "  (|my name| \"lower\")"
                     "  (|My Name| \"upper\"))"
                     "(document (definition |my name|) (definition |My Name|))"))
       (document (eikonal.eikon:eikon-document-from-page
                  (load-page-text source)))
       (written (with-output-to-string (stream)
                  (eikonal.eikon:write-eikon-document-to-stream document stream)))
       (back (eikonal.eikon:eikon-document-from-page
              (load-page-text written)))
       (names (mapcar #'car (eikonal.eikon::eikon-document-definitions back)))
       (written2 (with-output-to-string (stream)
                   (eikonal.eikon:write-eikon-document-to-stream back stream))))
  (check "需要转义的定义名原样写出（|my name| / |My Name| 不压成小写）"
         (and (search "|my name|" written)
              (search "|My Name|" written))
         written)
  (check "转义名读回保留大小写"
         (equal (mapcar #'symbol-name names) '("my name" "My Name"))
         (format nil "~s" (mapcar #'symbol-name names)))
  (check "转义名页面读回两个值"
         (equal (mapcar (lambda (node) (eikonal.document:node-text node))
                        (remove-if-not (lambda (node)
                                         (eq (eikonal.document:node-kind node)
                                             :text))
                                       (eikonal.document:document-nodes back)))
                '("lower" "upper")))
  (check "转义名页面读→写两次字节相同" (string= written written2)))

;;; ---------------------------------------------------------------------------
;;; 6. RF1.5：eikon 页面写端保留 :title / :style（通用 buffer 写端不负责）
;;; ---------------------------------------------------------------------------

(let* ((source (text "(preamble :version 1 :requires () :style generic"
                     "          :title \"T\")"
                     "(document \"body\")"))
       (document (eikonal.eikon:eikon-document-from-page
                  (load-page-text source)))
       (written (with-output-to-string (stream)
                  (eikonal.eikon:write-eikon-document-to-stream document stream)))
       (back (load-page-text written))
       (written2 (with-output-to-string (stream)
                   (eikonal.eikon:write-eikon-document-to-stream
                    (eikonal.eikon:eikon-document-from-page back) stream))))
  (check "页面写端保留 :style generic"
         (search ":style :generic" written)
         written)
  (check "页面写端保留 :title"
         (search ":title \"T\"" written)
         (format nil "~a" written))
  (check "字段读回仍是 document-fields"
         (let ((fields (eikonal.page:document-fields back)))
           (and (equal "generic" (cdr (assoc "style" fields :test #'string=)))
                (equal "T" (cdr (assoc "title" fields :test #'string=))))))
  (check "带字段页面读→写两次字节相同" (string= written written2)))

;;; ---------------------------------------------------------------------------
;;; 7. RF1.5：插入片段用的 provider 表从 preamble 读（原实现读已删的 `;;;` 头）
;;; ---------------------------------------------------------------------------

(let* ((path (merge-pathnames "page-requires-check.eikon"
                              (uiop:temporary-directory)))
       (_ (ensure-directories-exist
           (merge-pathnames "x" (uiop:temporary-directory))))
       (_ (with-open-file (out path :direction :output :if-exists :supersede
                                    :if-does-not-exist :create
                                    :external-format :utf-8)
            (write-string
             (format nil "(preamble :version 1 :requires (\"eikonal.math\"
                                    \"eikonal.eikon\"))~%(document \"x\")~%")
             out)))
       (document (eikonal.eikon:eikon-document-load path)))
  (check "document-page-requires 读 preamble 的 :requires"
         (equal '("eikonal.math" "eikonal.eikon")
                (eikonal.editor.surface:document-page-requires document))
         (format nil "~s"
                 (eikonal.editor.surface:document-page-requires document)))
  (ignore-errors (delete-file path)))

(report-audit :label "页面 definitions")
(unless *check-runner-active*
  (uiop:quit (if (zerop *failures*) 0 1)))
