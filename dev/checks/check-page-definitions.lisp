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

(report-audit :label "页面 definitions")
(unless *check-runner-active*
  (uiop:quit (if (zerop *failures*) 0 1)))
