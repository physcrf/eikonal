;;; 页面编解码：缓冲区 → 页面元素 → 可运行形式（.eikon 的写法一侧）。
;;; 文件格式表、DOCUMENT 类与缓冲区正文见 FILE-IO.LISP。
(cl:in-package #:eikonal.page)

;;; ---------------------------------------------------------------------------
;;; 缓冲区 → 页面元素
;;; ---------------------------------------------------------------------------

(defgeneric document-decoration-object (presentation text)
  (:documentation
   "把一个装饰上的 PRESENTATION 对象与它现在覆盖的 TEXT 合回一个文档元素。

富文本在缓冲区里是「字符 + 装饰」，装饰的 `:PRESENTATION` 属性挂着当初插入的那个
RICH-TEXT 对象。保存时不能把这个对象原样写出去：用户可能在它中间打过字、删过字，对象
自己的 TEXT 已经旧了。这一层让扩展用**当前的 TEXT** 造一个新的文档元素；返回 NIL 表示
这个装饰不参与文档（例如语法高亮的 `:INK` 只是显示属性，不是文档内容）。

默认不参与：只有明确实现这个泛函数的扩展（富文本）才会让 `.eikon` 保住它的属性。")
  (:method ((presentation t) text)
    (declare (ignore presentation text))
    nil))

(defgeneric document-decoration-presentation-p (presentation)
  (:documentation
   "PRESENTATION 这个装饰值能不能变成文档元素；见 DOCUMENT-DECORATION-OBJECT。

分开一个谓词是为了让扫描装饰时不必为每个字符先造一个临时对象。")
  (:method ((presentation t))
    (declare (ignore presentation))
    nil))

(defun %presentation-annotation-at (annotations index offset)
  "ANNOTATIONS（最新的在前）里覆盖 (INDEX, OFFSET)、且 :PRESENTATION 是文档内容的那一条。

  最新的在前，所以第一个命中的就是叠在最上面的；这与旧实现
  （%LINE-PRESENTATION-DECORATION 把一行上的装饰反过来找）挑的是同一条。"
  (let ((position (doc:make-document-position index offset)))
    (loop for annotation in annotations
          for presentation = (getf (doc:annotation-attributes annotation)
                                   :presentation)
          when (and presentation
                    (document-decoration-presentation-p presentation)
                    (doc:annotation-covers-p annotation position))
            return annotation)))

(defun %text-run-elements (node index annotations)
  "一个文本 run 的页面元素：普通子串，加上被文档性 presentation 覆盖的 span
合回的那个扩展对象。

对象用**当前正文**重建（DOCUMENT-DECORATION-OBJECT），不是用注解创建时那份；
在富文本 run 中间打过字，存出去的必须是现在这段字。"
  (let ((text (doc:node-text node))
        (elements '()))
    ;; Fast path: a plain text run has no annotations, so walking it character by
    ;; character only to answer "no annotation here" 4M times was the 19s cost of
    ;; opening a 5MB text file (DOCUMENT-OF-BUFFER -> NOTE-BUFFER-SAVED).
    (when (null annotations)
      (return-from %text-run-elements
        (cond ((zerop (length text)) '())
              ;; PF2: a run's :attributes have no string spelling, so a styled run
              ;; is written as the node itself and ELEMENT-FORM turns it into
              ;; (make-text-run "…" :attributes …).
              ((doc:node-attributes node) (list node))
              (t (list text)))))
    (labels ((annotation-at (offset)
               (%presentation-annotation-at annotations index offset))
             (emit (element)
               (push element elements))
             (plain-slice (start end)
               "The slice, as a string, or as a text-run when the run is styled."
               (if (doc:node-attributes node)
                   (doc:make-text-run (subseq text start end)
                                      :attributes (doc:node-attributes node))
                   (subseq text start end))))
      (loop with start = 0
            with length = (length text)
            while (< start length)
            do (let ((annotation (annotation-at start)))
                 (if (null annotation)
                     (let ((end start))
                       (loop while (and (< end length) (null (annotation-at end)))
                             do (incf end))
                       (emit (plain-slice start end))
                       (setf start end))
                     (let ((end start))
                       ;; 同一个注解覆盖的连续字符算一个对象；行内对象本来就会
                       ;; 把文本 run 截断。
                       (loop while (and (< end length) (eq (annotation-at end) annotation))
                             do (incf end))
                       (emit (or (document-decoration-object
                                  (getf (doc:annotation-attributes annotation)
                                        :presentation)
                                  (subseq text start end))
                                 ;; 扩展说这条装饰不是文档内容：字符按普通文本留下。
                                 (plain-slice start end)))
                       (setf start end)))))
      (nreverse elements))))

(defun fragment-document-elements (fragment)
  "FRAGMENT 作为 `.eikon` 写的页面元素序列：字符串、`:LINE` 与对象。

这是 **document 层**的序列化，不是某个存储后端的：节点给出文本与行内对象，扩展认领
（:PRESENTATION）的注解合回扩展自己的对象。纯文本缓冲区没有这种注解，于是就是退化的
document —— 只有文本 run 与它们之间的 `:LINE`。扩展不认领的注解（语法颜色、诊断）
是视图状态，不写出去。

块节点也走同一条投影（见 DOCUMENT-NODE-PAGE-ELEMENTS）：块内没有注解位置，文本直接
成字符串。所以片段里有块时不再报错。"
  (let ((annotations (doc:document-fragment-annotations fragment)))
    (loop for node in (doc:document-fragment-nodes fragment)
          for index from 0
          append (document-node-page-elements node index annotations))))

(defun text-run-elements (node index annotations)
  "一个 text-run 顶层节点的页面元素；富文本把 :PRESENTATION 合回对象。

公开包装：`eikonal.eikon` 的页面 codec 用它，和核心自己写页面时一致。"
  (%text-run-elements node index annotations))

(defun document-of-buffer (buffer)
  "BUFFER 的正文，当成一串文档对象：相邻的字符并成一个字符串，行与行之间是 `:LINE`，
其余 item（公式、图片）就是对象本身，富文本注解则合回一个富文本对象。

**从 document 层投影**：先取整块缓冲区的 `document-fragment`（节点 + 注解），
再把注解里能变成文档内容的 `:PRESENTATION` 合回对象（见
DOCUMENT-DECORATION-OBJECT）。纯文本缓冲区没有这种注解，于是就是退化的 document
—— 文本 run 加 `:LINE`。这样 `.eikon` 写的是 document 的规范序列，而不是某个
存储后端的行/装饰细节。

这是 INSERT-DOCUMENT 吃的那个序列（界面层），也是写 `.eikon` 的第一步（第二步是
DOCUMENT-FORM，把对象变成可运行的形式）。同一份正文只有一种分法（字符尽量并成一段），
所以拿它比改动是可靠的（见 BUFFER-MODIFIED-P）。"
  (fragment-document-elements (doc:document-fragment buffer)))

;;; ---------------------------------------------------------------------------
;;; 元素 → 可运行的形式
;;; ---------------------------------------------------------------------------
;;;
;;; 字符串与 `:LINE` 是**自求值的**，原样写出去即可；对象要有人说出「用什么形式造回来」，
;;; 那就是 MAKE-LOAD-FORM（CL 标准的那一个，`compile-file` 也问它）。于是文件里写的是
;;; 真构造函数名，读回来是 Lisp 自己求值 —— 这一侧不需要任何登记表。

(defun document-plain-value-p (value)
  "VALUE 是不是「写出去再读回来还是它自己」的普通数据：数、字符串、字符、符号、
路径名，以及由它们搭起来的表与向量。

属性的值（富文本的 :INK、:TEXT-STYLE 之类）先过这一关：是普通数据就直接写，不是才
交给 MAKE-LOAD-FORM。"
  (typecase value
    ((or number string character symbol pathname) t)
    (cons (and (document-plain-value-p (car value))
               (document-plain-value-p (cdr value))))
    (vector (every #'document-plain-value-p value))
    (t nil)))

(defun document-self-evaluating-p (value)
  "VALUE 是不是「写出去、读回来还是它自己」的**自求值**普通数据：数、字符、字符串、
路径名、关键字、T 与 NIL，以及由它们搭起来的向量。

普通数据不都自求值：一个 cons 或一个非关键字符号也是普通数据，但写成裸形式读回来时会被
**求值**（表当函数调用、符号当变量）。所以 DOCUMENT-VALUE-FORM 要给那两类加引号 ——
少了它，带一个 list 值或符号值属性的富文本写出去就载不回来。"
  (typecase value
    ((or number character string pathname) t)
    (symbol (or (eq value t) (eq value nil) (keywordp value)))
    (vector (every #'document-self-evaluating-p value))
    (t nil)))

;;; 占位对象的保存形式：把原始区间文本**原样**写进 `.eikon`。它不是可读对象，
;;; 只是一个「打印时照抄 SOURCE」的包装；所以装不装包，文件里的形式都不变。

(defclass literal-form ()
  ((%source :initarg :source :reader literal-form-source))
  (:documentation
   "A form written exactly as SOURCE.  DOCUMENT-VALUE-FORM answers one for a
PLACEHOLDER-OBJECT; PRINT-OBJECT writes the original bytes, not a constructor."))

(defmethod print-object ((form literal-form) stream)
  ;; 直接写原文：空白、换行、注释、参数顺序都保持载入时那样。
  (write-string (literal-form-source form) stream))

(defun make-literal-form (source)
  (make-instance 'literal-form :source source))

(defun document-form-equal (left right)
  "比较两个页面形式；LITERAL-FORM（占位源码）按 SOURCE 字符串比较。

普通 `EQUAL` 对 LITERAL-FORM 是 EQ，于是同一页保存两次会被当成「改过」。这个比较只
用在「改没改」与测试上；写盘仍然逐字写 SOURCE。"
  (cond
    ((and (typep left 'literal-form) (typep right 'literal-form))
     (string= (literal-form-source left) (literal-form-source right)))
    ((or (typep left 'literal-form) (typep right 'literal-form))
     nil)
    ((and (consp left) (consp right))
     (and (document-form-equal (car left) (car right))
          (document-form-equal (cdr left) (cdr right))))
    ((and (vectorp left) (vectorp right))
     (and (= (length left) (length right))
          (loop for a across left
                for b across right
                always (document-form-equal a b))))
    (t (equal left right))))

(defun document-value-form (value)
  "一个值 → 可运行的形式：自求值的普通数据原样，别的普通数据加引号，缺包占位原样
写回，其余问 MAKE-LOAD-FORM。

富文本的属性值、公式的 :INK 都走这里。没有方法的类报错时点它的名（那样扩展才知道该
给谁写方法）。"
  (cond ((typep value 'eikonal.document:placeholder-object)
         ;; 占位对象保存时逐字写回原始形式（EF1 §3.5）。
         (make-literal-form (eikonal.document:placeholder-object-source value)))
        ((document-self-evaluating-p value) value)
        ((document-plain-value-p value) `(quote ,value))
        (t
         (multiple-value-bind (form initialization)
             (handler-case (make-load-form value)
               (error (condition)
                 (error "不知道怎么把 ~s 写进 .eikon（~a 类的对象）：~a"
                        value (class-name (class-of value)) condition)))
           (when initialization
             (error "写不了 ~s：它是一个循环结构里的对象（MAKE-LOAD-FORM 给了两个形式，~@
                     一个 .eikon 形式写不下）。"
                    value))
           form))))

;;; 块页面元素（v2）：`(:block :kind KIND :children (元素…) :attributes PLIST)`。
;;; 它是普通表，所以 `EQUAL` 能直接比较两份页面形式；写进文件时走
;;; `MAKE-BLOCK-PAGE` 构造函数，子元素里的对象仍各自经过 MAKE-LOAD-FORM。

(defun block-page-element-p (element)
  "ELEMENT 是不是 v2 的块页面元素。"
  (and (consp element)
       (eq (first element) :block)
       (getf (rest element) :kind)
       (listp (getf (rest element) :children))))

(defun make-block-page (kind children &key attributes)
  "造一个块页面元素：KIND 是块种类，CHILDREN 是页面元素表。"
  (list :block :kind kind :children children :attributes attributes))

(defun block (kind children &key attributes)
  "`.eikon` 页面写块元素用这个页面短名：`(block :heading (list \"T\") …)`。

`MAKE-BLOCK-PAGE` 仍是 Lisp 构造器，但不再是页面操作符。"
  (make-block-page kind children :attributes attributes))

(defvar *block-page-form-writers* (make-hash-table :test #'eq)
  "Map a block kind to a provider function that returns its page form.")

(defun %block-page-form-key (kind)
  (if (keywordp kind)
      kind
      (intern (string-upcase (string kind)) :keyword)))

(defun %block-page-form-callable (function)
  (cond
    ((functionp function) function)
    ((and (symbolp function) (fboundp function))
     (symbol-function function))
    (t (error "Block page-form writer is not callable: ~s" function))))

(defun register-block-page-form-writer (kind function)
  "Register FUNCTION as the page-form writer for block KIND.

FUNCTION receives a block-page element and returns a page form; the element's
children can be converted with ELEMENT-FORM.  Backends/readers use the returned
operator to discover its provider for :REQUIRES."
  (let ((callable (%block-page-form-callable function)))
    (setf (gethash (%block-page-form-key kind)
                   *block-page-form-writers*)
          callable)
    callable))

(defun unregister-block-page-form-writer (kind)
  "Remove KIND's page-form writer; return true when one existed."
  (let ((key (%block-page-form-key kind)))
    (prog1 (not (null (gethash key *block-page-form-writers*)))
      (remhash key *block-page-form-writers*))))

(defun find-block-page-form-writer (kind)
  "The page-form writer for KIND, or NIL."
  (gethash (%block-page-form-key kind) *block-page-form-writers*))

(defun element-form (element)
  "一个文档元素 → 可运行的形式：字符串与 `:LINE` 原样（它们是自求值的），块由
BLOCK 构造，其余是对象，交给 DOCUMENT-VALUE-FORM。"
  (cond ((stringp element) element)
        ((eq element :line) element)
        ((typep element 'doc:text-run)
         (list (find-symbol "MAKE-TEXT-RUN" "EIKONAL.DOCUMENT")
               (doc:node-text element)
               :attributes (document-value-form (doc:node-attributes element))))
        ((block-page-element-p element)
         (let ((writer (find-block-page-form-writer
                        (getf (rest element) :kind))))
           (if writer
               (funcall writer element)
               `(block
                 ,(getf (rest element) :kind)
                 (list ,@(mapcar #'element-form (getf (rest element) :children)))
                 :attributes ,(document-value-form (getf (rest element) :attributes))))))
        (t (document-value-form element))))

(defun write-page-form (form stream)
  "把一个页面形式写进 STREAM：字符写成 `#\\∑`，其余交给标准打印器。

SBCL 对有 Unicode 名字的字符一律印名字（`#\\N-ARY_SUMMATION` 18 字节、
`#\\GREEK_SMALL_LETTER_EPSILON` 30 字节），页面里那是纯噪声；方言要的是 `#\\∑`、`#\\ε`。
空白/控制字符仍写名字（`#\\Space`），否则读不回来。

`(quote …)` 照旧写 `(quote …)`：页面读者认它，和标准打印器的输出一致。"
  (cond
    ((characterp form)
     (write-char #\# stream)
     (write-char #\\ stream)
     ;; `#\` 前缀已经写了：这里只补名字本身（`#\Space`）。WRITE 会连前缀一起印，
     ;; 得到 `#\#\Space`，读不回来。
     (if (or (not (graphic-char-p form))
             (member form '(#\Space #\Newline #\Tab #\Return)))
         (let ((name (char-name form)))
           (if name
               (write-string name stream)
               (write form :stream stream :escape t)))
         (write-char form stream)))
    ((and (consp form) (eq (first form) 'quote)
          (consp (rest form)) (null (cddr form)))
     (write-string "(quote " stream)
     (write-page-form (second form) stream)
     (write-char #\) stream))
    ((consp form)
     (write-char #\( stream)
     (loop for (item . rest) on form
           do (write-page-form item stream)
              (when rest (write-char #\Space stream)))
     (write-char #\) stream))
    ((stringp form)
     ;; 字符串也是 VECTORP：先挡住，否则标题会被写成 #(#\T #\h …)。
     (write form :stream stream))
    ((vectorp form)
     (write-string "#(" stream)
     (loop for index below (length form)
           do (when (plusp index) (write-char #\Space stream))
              (write-page-form (aref form index) stream))
     (write-char #\) stream))
    (t (write form :stream stream :case :downcase))))

(defun document-annotation-form (annotation)
  "One annotation as a data plist: two nested paths, offsets and attributes.

Attributes are the document's own plist; they are written literally, so every
value must already be page data (see DOCUMENT-PLAIN-VALUE-P).  View-state
annotations (syntax colours, diagnostics) are the caller's decision: this writer
writes whatever list it is given."
  (labels ((position-form (position)
             (list :path (doc:document-position-path position)
                   :offset (doc:document-position-offset position))))
    (list :start (position-form (doc:annotation-start annotation))
          :end (position-form (doc:annotation-end annotation))
          :attributes (copy-list (doc:annotation-attributes annotation)))))

(defun write-page-annotations (stream annotations)
  "Write the optional `(annotations …)` section for ANNOTATIONS, or nothing.

No annotations means no section: a page that never had any stays byte-identical
to the four-section format, so old files need no migration and version 1 keeps
its meaning (the section is additive)."
  (when annotations
    (format stream "(annotations~%")
    (dolist (annotation annotations)
      (format stream "  ")
      (write-page-form (document-annotation-form annotation) stream)
      (terpri stream))
    (format stream ")~%")))

(defun read-page-annotations (form)
  "Parse the `(annotations …)` section FORM into DOCUMENT-ANNOTATION objects.

The section is data, not code: nothing is evaluated, so an attribute value can
never run.  The file was written from the same shape (DOCUMENT-ANNOTATION-FORM)."
  (loop for plist in (rest form)
        collect (let ((start (getf plist :start))
                      (end (getf plist :end)))
                  (unless (and start end)
                    (error 'eikonal.page:page-form-error :form form))
                  (doc:make-annotation
                   (doc:make-document-position-path
                    (coerce (getf start :path) 'vector)
                    (getf start :offset))
                   (doc:make-document-position-path
                    (coerce (getf end :path) 'vector)
                    (getf end :offset))
                   (copy-list (getf plist :attributes))))))

(defun document-form (document)
  "**页面**的可运行形式：`(DOCUMENT 元素…)`。

DOCUMENT 是一串文档元素（DOCUMENT-OF-BUFFER 的返回值）。写进文件的是它，比「改没改」
用的也是它 —— 所以「同一份正文 → 同一个形式」这件事由它保证。"
  ;; PF1.4：新格式正文写短名，`*PACKAGE*` 绑在页面命名空间时 `document` 可见。
  (cons (or (find-symbol "DOCUMENT" "EIKONAL.PAGE") 'document)
          (mapcar #'element-form document)))

;;; ---------------------------------------------------------------------------
;;; Core page operators (EF1 §3.6)
;;; ---------------------------------------------------------------------------
;;;
;;; 核心构造器登记成页面操作符；扩展包（rich-text / math / link / image /
;;; eikon）在各自加载时登记自己的构造器。登记发生在加载期，缺注册时读页面走占位，
;;; 不会把未登记的函数执行掉。

(eval-when (:load-toplevel :execute)
  (eikonal.page:define-page-operator 'document :provider :core
                                     :documentation "造一个页面。")
  (eikonal.page:define-page-operator 'block :provider :core
                                     :documentation "造一个块页面元素。")
  (eikonal.page:define-page-operator 'eikonal.document:make-text-run :provider :core
                                     :documentation "造一段文本 run。")
  (eikonal.page:define-page-operator 'eikonal.document:make-line-break :provider :core
                                     :documentation "造一个换行。")
  (eikonal.page:define-page-operator 'eikonal.document:make-inline-object :provider :core
                                     :documentation "把一个对象包成行内对象。")
  (eikonal.page:define-page-operator 'eikonal.document:make-block :provider :core
                                     :documentation "造一个块节点。"))
