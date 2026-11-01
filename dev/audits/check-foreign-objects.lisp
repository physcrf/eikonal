;;; 审计：缺包占位对象（FOREIGN-OBJECT）的读取、保存与边界。
;;;
;;; 回答五个问题：
;;;   1. 包不存在时 `.eik` 仍能打开，缺包形式落成 :FOREIGN 占位、页面其余部分正常；
;;;   2. 占位对象保存时逐字写回原始形式（多行/缩进/行尾注释/块注释/参数顺序）；
;;;   3. 嵌套缺包、值位置、旧 eikonal.document:make-link 形式都走同一套；
;;;   4. 非「包不存在」的错误照常报，不临时创建同名包；
;;;   5. `+document-file-type+` 仍是 eik，没有额外文档后缀。
;;;
;;; 这个审计**不加载** link/image/math 任何一个包：缺包就是被测条件。
;;; 「装上 link 后重开同一文件构造真实对象」在 eikonal.link 仓的
;;; tests/check-foreign-link.lisp 里（那里可以先缺包、后加载）。
;;;
;;;   sbcl --non-interactive --load check-foreign-objects.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defparameter *directory*
  (merge-pathnames (format nil "eikonal-foreign-~d/" (get-universal-time))
                   (uiop:temporary-directory)))
(ensure-directories-exist *directory*)

(defun write-text (path text)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (write-string text out))
  path)

(defun read-text (path)
  (uiop:read-file-string path :external-format :utf-8))

(defun load-text (text)
  (with-input-from-string (in text)
    (eikonal.base:load-document-from-stream in)))

(defun load-path (path)
  (eikonal.base:load-document path))

(defun save-page-text (page)
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (eikonal.editor.base:insert-document
     buffer (eikonal.base:document-elements page))
    (with-output-to-string (stream)
      (eikonal.base:write-document-to-stream buffer stream))))

(defun foreign-objects (page)
  (remove-if-not (lambda (element)
                   (typep element 'eikonal.document:foreign-object))
                 (eikonal.base:document-elements page)))

(defun source-of (page name)
  (let ((object (find name (foreign-objects page)
                      :key #'eikonal.document:foreign-object-name
                      :test #'string=)))
    (and object (eikonal.document:foreign-object-source object))))

;;; 原文里故意放：内部换行、缩进、行尾注释、块注释、参数顺序、字符串里的括号、
;;; 字符字面量 #\( 与 |...| 符号 —— 扫描器不能被它们带偏。
(defun join-lines (&rest lines)
  (format nil "~{~a~^~%~}" lines))

(defparameter *old-object-text*
  (join-lines
   "(eikonal.document:make-link"
   "     \"old\"   ; 行尾注释"
   "     \"https://example.com\""
   "     #| 块注释 |# :title \"旧\")"))

(defparameter *new-object-text*
  (join-lines
   "(eikonal.link:make-link"
   "  \"new (not a paren)\""
   "  \"https://new\" ; c"
   "  )"))

(defparameter *image-object-text*
  "(eikonal.image:make-image \"pic.png\" :alt \"alt\")")

(defparameter *math-object-text*
  "(eikonal.math:make-math-formula '(= x 1) :style :inline)")

(defparameter *fixture*
  (join-lines
   ";;; eikonal-version: 2"
   "(eikonal.base:document"
   "  \"before (still text)\""
   "  #| 顶部块注释 |#"
   "  :line"
   (format nil "  ~a" *old-object-text*)
   "  :line"
   (format nil "  ~a" *new-object-text*)
   (format nil "  :line ~a" *image-object-text*)
   (format nil "  :line ~a" *math-object-text*)
   "  :line \"after\")"))

;;; 扫描器本身：字符串里的括号、字符字面量 #\(、|...| 符号都不能让括号计数跑偏。
(dolist (text (list
               "(eikonal.base:document #\\( \"x\" (eikonal.math:make-math-formula '(= x 1)))"
               "(eikonal.base:document \"a (b) ; |c|\" :line (eikonal.image:make-image \"x\"))"
               "(eikonal.base:document #| block #\\( |# \"x\" (eikonal.math:make-math-formula '(= x 1)))"))
  (check (format nil "扫描器截取的顶层形式与原文一致：~a" (subseq text 0 (min 28 (length text))))
         (with-input-from-string (in text)
           (multiple-value-bind (scanned eof)
               (eikonal.base::%scan-form in)
             (and (not eof) (string= text scanned))))
         (format nil "~s" text)))

;;; ---------------------------------------------------------------------------
;;; 1. 缺包读取
;;; ---------------------------------------------------------------------------

(check "link / image / math 包都没有加载"
       (and (null (find-package "EIKONAL.LINK"))
            (null (find-package "EIKONAL.IMAGE"))
            (null (find-package "EIKONAL.MATH"))))

(let* ((path (merge-pathnames "fixture.eik" *directory*))
       (_ (write-text path *fixture*))
       (page (load-path path))
       (foreign (foreign-objects page)))
  (declare (ignore _))
  (check "缺包形式落成 :FOREIGN 占位（4 个）"
         (= 4 (length foreign))
         (format nil "~s" (mapcar #'eikonal.document:foreign-object-name foreign)))
  (check "旧 eikonal.document:make-link 的原文逐字保留"
         (string= *old-object-text* (source-of page "eikonal.document:make-link")))
  (check "新 eikonal.link:make-link 的原文逐字保留"
         (string= *new-object-text* (source-of page "eikonal.link:make-link")))
  (check "缺 image 的原文逐字保留"
         (string= *image-object-text* (source-of page "eikonal.image:make-image")))
  (check "缺 math 的原文逐字保留"
         (string= *math-object-text*
                  (source-of page "eikonal.math:make-math-formula")))
  (check "参数原文按顺序保存（不重排、丢注释）"
         (let ((object (find "eikonal.document:make-link" foreign
                             :key #'eikonal.document:foreign-object-name
                             :test #'string=)))
           (equal '("\"old\"" "\"https://example.com\"" ":title" "\"旧\"")
                  (eikonal.document:foreign-object-arguments object))))
  (check "页面其余内容正常：字符串/换行都在"
         (let ((elements (eikonal.base:document-elements page)))
           (and (string= "before (still text)" (first elements))
                (eq (second elements) :line)
                (string= "after" (car (last elements)))
                (= 11 (length elements)))))
  (check "占位对象的 kind 是 :FOREIGN，纯文本带 [missing: ...]"
         (let* ((object (first foreign))
                (node (eikonal.document:make-inline-object object)))
           (and (eq (eikonal.document:document-object-kind object) :foreign)
                (search "[missing:"
                        (eikonal.document:node-plain-text node)))))
  (check "document-value-form 对占位对象给 literal-form"
         (let ((form (eikonal.base:document-value-form (first foreign))))
           (and (typep form 'eikonal.base::literal-form)
                (string= (eikonal.document:foreign-object-source (first foreign))
                         (princ-to-string form)))))

  ;; 2. 保存：不编辑直接写，逐字相等
  (let ((saved (save-page-text page)))
    (check "保存后旧 make-link 形式逐字写回"
           (search *old-object-text* saved)
           (format nil "~s" saved))
    (check "保存后新 make-link 形式逐字写回"
           (search *new-object-text* saved))
    (check "保存后缺 image 形式逐字写回"
           (search *image-object-text* saved))
    (check "保存后缺 math 形式逐字写回"
           (search *math-object-text* saved))
    (check "保存后再读：source 完全一致"
           (let ((back (load-text saved)))
             (and (string= *old-object-text*
                           (source-of back "eikonal.document:make-link"))
                  (string= *new-object-text*
                           (source-of back "eikonal.link:make-link")))))
    ;; `.eik` 保存回原路径；后缀与分派不变。
    (write-text path saved)
    (check ".eik 保存回原路径"
           (search *old-object-text* (read-text path)))))

;;; ---------------------------------------------------------------------------
;;; 3. 嵌套缺包 / 值位置 / 旧构造名
;;; ---------------------------------------------------------------------------

(let* ((nested (join-lines
                "(eikonal.base:document \"n\" :line"
                " (eikonal.link:make-link \"a\" (eikonal.image:make-image \"x.png\")))"))
       (page (load-text nested))
       (object (first (foreign-objects page))))
  (check "嵌套缺包：外层 source 是整段原文"
         (and object
              (string= "(eikonal.link:make-link \"a\" (eikonal.image:make-image \"x.png\"))"
                       (eikonal.document:foreign-object-source object))))
  (check "嵌套缺包：参数里保留内层原文"
         (equal '("\"a\"" "(eikonal.image:make-image \"x.png\")")
                (eikonal.document:foreign-object-arguments object))))

(let* ((value "(eikonal.base:document \"v\" :line eikonal.link:constant)")
       (page (load-text value))
       (object (first (foreign-objects page))))
  (check "值位置：source 是符号本身，没有参数"
         (and object
              (string= "eikonal.link:constant"
                       (eikonal.document:foreign-object-source object))
              (null (eikonal.document:foreign-object-arguments object)))))

(let* ((page (load-text "(eikonal.base:document \"o\" :line (eikonal.document:make-link \"a\" \"b\"))"))
       (object (first (foreign-objects page))))
  (check "没有 link 包时旧构造名也走占位（不调用兼容入口）"
         (and object
              (string= "eikonal.document:make-link"
                       (eikonal.document:foreign-object-name object)))))

(let* ((text "(eikonal.base:document \"q\" :line '(eikonal.document:make-link \"a\" \"b\"))")
       (page (load-text text))
       (elements (eikonal.base:document-elements page)))
  (check "quote 数据里的旧构造名不改写，也不是占位"
         (and (null (foreign-objects page))
              (equal (list 'eikonal.document:make-link "a" "b")
                     (third elements)))
         (format nil "~s" elements))
  ;; 这种 cons 元素进不了缓冲区投影（INSERT-DOCUMENT 把它当组），页面形式的
  ;; DOCUMENT-VALUE-FORM 仍要原样保留引号数据。
  (let ((printed
          (with-output-to-string (stream)
            (let ((*package* (find-package '#:cl-user))
                  (*print-readably* t)
                  (*print-pretty* t)
                  (*print-case* :downcase))
              (write (eikonal.base:document-value-form (third elements))
                     :stream stream)))))
    (check "quote 数据保存后仍是原符号，不出现 eikonal.foreign"
           (and (search "eikonal.document:make-link" printed)
                (not (search "eikonal.foreign" printed)))
           (format nil "~s" printed))))

;;; ---------------------------------------------------------------------------
;;; 4. 边界：只接住「包不存在」，不吞真实错误，不建包
;;; ---------------------------------------------------------------------------

(check "非缺包错误照常报"
       (handler-case
           (progn (load-text "(eikonal.base:document \"x\" (error \"boom\"))") nil)
         (error (condition)
           (search "boom" (princ-to-string condition)))))
(check "读缺包形式不会临时创建同名包"
       (and (null (find-package "EIKONAL.LINK"))
            (null (find-package "EIKONAL.IMAGE"))
            (null (find-package "EIKONAL.MATH"))))
(check "核心不把 :LINK/:IMAGE/:MATH-FORMULA 当内置 kind"
       (and (not (member :link
                         eikonal.document:*builtin-document-object-kinds*))
            (not (member :image
                         eikonal.document:*builtin-document-object-kinds*))
            (not (member :math-formula
                         eikonal.document:*builtin-document-object-kinds*))
            (member :foreign
                    eikonal.document:*builtin-document-object-kinds*)))

;;; ---------------------------------------------------------------------------
;;; 5. 后缀：核心不注册具体文档后缀
;;; ---------------------------------------------------------------------------

(check "+document-file-type+ 只是新文件建议名"
       (string= "eikon" eikonal.base::+document-file-type+))
(check "核心不把 .eik/.eikon 认成文档（由 eikon 包注册）"
       (and (not (eikonal.base:document-file-p #p"/tmp/x.eik"))
            (not (eikonal.base:document-file-p #p"/tmp/x.eikon"))))
(check "未知后缀仍走纯文本"
       (and (not (eikonal.base:document-file-p #p"/tmp/x.unknown"))
            (eq :text (eikonal.base:file-format-for-path #p"/tmp/x.unknown"))))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
(report-audit :label "缺包占位检查")
(if (zerop *failures*)
    (progn (format t "~&@@@ FOREIGN-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FOREIGN-FAILED~%") (uiop:quit 1)))
