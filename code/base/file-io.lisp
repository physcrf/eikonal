;;; 文件的读与写：把缓冲区的正文写进流、从流里读回来。两种外部表示 ——
;;;
;;;   * **纯文本**：一行行的字符，写出去就是正文本身（WRITE-BUFFER-TO-STREAM，
;;;     读回来是老早就有的 FILL-BUFFER-FROM-STREAM）；
;;;   * **eikonal 文档**（后缀 `.eik`，见 DOCUMENT-FILE-P）：一个**页面**，写成一个
;;;     **可以直接运行的 Lisp 形式** —— 载入它就是跑它，跑完得到一个页面对象。
;;;
;;; 格式（`.eik`）：
;;;
;;;   (eikonal.base:document
;;;     "第一行"
;;;     :line
;;;     (eikonal.math:make-math-formula '(= x 1)))
;;;
;;; 元素只有三类：字符串（文本）、`:LINE`（换行）、对象。对象的写法由**它的类的
;;; MAKE-LOAD-FORM** 给出 —— 那是 CL 标准的「这个对象写下来该用什么形式造回来」机制
;;; （`compile-file` 也用同一个方法），所以扩展只要给公式、富文本写一个方法，文件里
;;; 就是 `(eikonal.math:make-math-formula '(= x 1))` 这个样子：**真正的构造函数名
;;; （带包名）、真正的参数**。没写过方法的类写不出去，报错时说得出是哪一个类。
;;;
;;; **这是可执行文件。** 读的一侧就是求值（LOAD-DOCUMENT-FROM-STREAM 读一个形式、
;;; 求值一个形式，与 LOAD 一样把 `*PACKAGE*` 绑在 CL-USER 上，返回**最后一个**形式的
;;; 值），所以里面的 `#.`、任何函数调用都会跑 —— 和打开一个 `.lisp` 文件是一个道理，
;;; 只该打开信得过的文件。相应地，文件里也可以有别的形式（`(in-package …)` 之类），
;;; 只要**最后一个**形式给出页面。写出去的这一份只有一个形式，就不必操这个心。
;;;
;;; 这个文件不认识 CLIM，也不认识任何界面：它只知道缓冲区、cluffer 的行与 item、
;;; 一个页面长什么样，以及「对象怎么写成一个构造形式」。插进缓冲区那一步
;;; （INSERT-DOCUMENT）在界面层；CLIM 的几个对象（文本样式、颜色）**CLIM 自己就有
;;; MAKE-LOAD-FORM**，一句都不用我们写。
(cl:in-package #:eikonal.base)

;;; ---------------------------------------------------------------------------
;;; 哪些文件是 eikonal 文档
;;; ---------------------------------------------------------------------------

(defparameter +document-file-type+ "eikon"
  "默认文档后缀的建议名；真正的后缀 → 格式映射在 `*DOCUMENT-FORMATS*`。

核心不注册任何具体后缀：`.eikon` / `.eik` 由 `eikonal.eikon` 包登记。这个变量只给
「新文件建议什么名字」用，不参与分派。")

(defparameter +document-format-version+ 3
  "页面 codec 现在写出的格式版本；读侧拒绝比它更新的版本，见 CHECK-DOCUMENT-VERSION。

版本 2 加了块元素（`MAKE-BLOCK-PAGE`）；版本 3 是 `.eikon` 的页面语义（嵌入文档等），
v1/v2 旧页面仍然照读。")

(defvar *file-formats* '()
  "后缀（不带点，小写）→ 外部表示。

`:DOCUMENT` 是注册的页面格式（由 `REGISTER-DOCUMENT-FORMAT` 自动登记），`:TEXT` 是
UTF-8 纯文本，没登记的后缀也按纯文本。扩展可以 `REGISTER-FILE-FORMAT` 一种新的容器/
二进制格式；真正的读写在界面层的 FILES.LISP，那里按这里给出的格式分派，不再写死
`(if document ...)`。核心自己不再登记 `.eik` / `.eikon`。")

(defun register-file-format (types format)
  "把后缀 TYPES（字符串或列表）登记成 FORMAT，返回 FORMAT。

登记是**覆盖**的：同一个后缀后登记的赢。格式本身怎么读写由界面层按 FORMAT 分派。"
  (dolist (type (if (listp types) types (list types)) format)
    (let ((key (string-downcase (string-left-trim "." (string type)))))
      (setf *file-formats*
            (acons key format (remove key *file-formats* :key #'car :test #'equal)))))
  format)

(defun unregister-file-format (types)
  "摘掉后缀 TYPES 的格式关联，返回摘掉的条数。"
  (let ((keys (mapcar (lambda (type)
                        (string-downcase (string-left-trim "." (string type))))
                      (if (listp types) types (list types))))
        (before (length *file-formats*)))
    (setf *file-formats*
          (remove-if (lambda (pair) (member (car pair) keys :test #'equal))
                     *file-formats*))
    (- before (length *file-formats*))))

(defun file-format-for-path (path)
  "PATH 按后缀该用哪种外部表示；没登记就是 `:TEXT`。

最长后缀先赢（`x.tar.gz` 不会被 `gz` 反压），规则与文件类型关联一致。"
  (let* ((name (if path (string-downcase (file-namestring path)) ""))
         (best nil)
         (best-length -1))
    (when (plusp (length name))
      (dolist (pair *file-formats* (or best :text))
        (let ((suffix (concatenate 'string "." (car pair))))
          (when (and (> (length suffix) best-length)
                     (<= (length suffix) (length name))
                     (string= name suffix
                              :start1 (- (length name) (length suffix))))
            (setf best (cdr pair)
                  best-length (length suffix))))))))

(defun document-file-p (path)
  "PATH 是不是一个已注册的页面文档（后缀不分大小写）。

只看名字，不碰磁盘 —— 该不该读、该不该写都由它决定，所以打不开文件时也要问得出来。
核心不注册具体后缀；`.eikon` / `.eik` 是否算页面由 `eikonal.eikon` 包决定。"
  (eq (file-format-for-path path) :document))

;;; ---------------------------------------------------------------------------
;;; 页面
;;; ---------------------------------------------------------------------------

(defclass document ()
  ((%elements :initarg :elements :reader document-elements)
   (%read-only-p :initform nil :accessor document-read-only-p))
  (:documentation "一个页面：一串文档对象（字符串、`:LINE`、行内对象）。

`.eik` 文件跑完给出的就是它（见 LOAD-DOCUMENT-FROM-STREAM），插进缓冲区那一步交给
界面的 INSERT-DOCUMENT（吃的是 DOCUMENT-ELEMENTS）。"))

(defun make-document-page (&rest elements)
  "`DOCUMENT` 的公共别名：包（eikon）造页面时不必和核心的 DOCUMENT 类同名。"
  (apply #'document elements))

(defun document (&rest elements)
  "造一个页面。

**这是 `.eik` 文件里那个形式的名字**：文件内容就是 `(eikonal.base:document 元素…)`，
所以载入文件得到的正是这里造出来的对象。类名与方法同名是有意的（CL 里类与函数是两个
命名空间）：写文件时看见的就是这个函数，看到它的名字就知道文件跑完会得到什么。"
  (make-instance 'document :elements elements))

(defmethod print-object ((object document) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~a 个元素" (length (document-elements object)))))

;;; ---------------------------------------------------------------------------
;;; 缓冲区：正文、改动
;;; ---------------------------------------------------------------------------

(defun buffer-text (buffer)
  "BUFFER 的全部正文，一个字符串。行与行之间补上换行 —— cluffer 的一行不含换行符。

行内的对象（公式、富文本）在这里是它们 PRINT 出来的样子（`#<FORMULA …>`），只是给人
看的近似；要原样保住它们，存成 .eik（见 DOCUMENT-OF-BUFFER）。"
  (let ((text (eikonal.cluffer:buffer (edit:point buffer))))
    (with-output-to-string (s)
      (loop for index from 0 below (eikonal.cluffer:line-count text)
            for line = (eikonal.cluffer:find-line text index)
            do (when (plusp index) (write-char #\Newline s))
               (loop for item across (eikonal.cluffer:items line)
                     do (format s "~a" item))))))

;; 下面两个在文件后半段才定义（页面那两节）：先告诉编译器一声，免得它以为没这函数。
(declaim (ftype (function (t) t) document-of-buffer document-form))

(defun buffer-modified-p (buffer)
  "BUFFER 的正文和它上一次跟盘打交道时的那份是不是不一样。

**比的不是字符串，是页面形式**（DOCUMENT-FORM 的规范形式）：`.eik` 的缓冲区里有对象，
按字符串比会把公式印成 `#<FORMULA …>`，改没改看不出来。

从没读过也没写过的缓冲区算「不一样」—— 它的正文一个字都还没落过盘（SAVED-DOCUMENT
还是 NIL）。

**为什么是比出来的、不是每键置位的一个标志**：编辑器里的改动不止命令那一条路（REPL、
扩展、以后的 undo 都会直接动缓冲区），逐个入口去置位一定会漏；比一次是纯函数，好审计，
代价只在问的时候付（一个回合问一次）。"
  (not (equal (document-form (document-of-buffer buffer))
              (buffer-saved-document buffer))))

(defun note-buffer-saved (buffer)
  "把 BUFFER 记成「盘上那份就是现在这份」：快照换成现在的页面形式。

读盘与写盘之后都要叫它（见界面的 READ-PATH-INTO-BUFFER / WRITE-BUFFER-TO-PATH）。
FILEPATH、写盘时间、NEEDS-SAVING 这些是工具层的事，这里一概不动。"
  (setf (buffer-saved-document buffer)
        (document-form (document-of-buffer buffer)))
  buffer)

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

默认不参与：只有明确实现这个泛函数的扩展（富文本）才会让 `.eik` 保住它的属性。")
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
    (labels ((annotation-at (offset)
               (%presentation-annotation-at annotations index offset))
             (emit (element)
               (push element elements)))
      (loop with start = 0
            with length = (length text)
            while (< start length)
            do (let ((annotation (annotation-at start)))
                 (if (null annotation)
                     (let ((end start))
                       (loop while (and (< end length) (null (annotation-at end)))
                             do (incf end))
                       (emit (subseq text start end))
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
                                 (subseq text start end)))
                       (setf start end)))))
      (nreverse elements))))

(defun fragment-document-elements (fragment)
  "FRAGMENT 作为 `.eik` 写的页面元素序列：字符串、`:LINE` 与对象。

这是 **document 层**的序列化，不是 Cluffer 的：节点给出文本与行内对象，扩展认领
（:PRESENTATION）的注解合回扩展自己的对象。纯文本缓冲区没有这种注解，于是就是退化的
document —— 只有文本 run 与它们之间的 `:LINE`。扩展不认领的注解（语法颜色、诊断）
是视图状态，不写出去。"
  (let ((elements '())
        (annotations (doc:document-fragment-annotations fragment)))
    (labels ((emit (element)
               (push element elements)))
      (loop for node in (doc:document-fragment-nodes fragment)
            for index from 0
            do (case (doc:node-kind node)
                 (:text
                  ;; %TEXT-RUN-ELEMENTS already answers in document order; ELEMENTS
                  ;; is the reversed accumulator NREVERSE turns around at the end,
                  ;; so push them in that same order.
                  (dolist (element (%text-run-elements node index annotations))
                    (emit element)))
                 (:line-break (emit :line))
                 (:inline-object (emit (doc:node-object node)))
                 (t (error "写不进 .eik 的节点类型：~s。"
                           (doc:node-kind node))))))
    (nreverse elements)))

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
—— 文本 run 加 `:LINE`。这样 `.eik` 写的是 document 的规范序列，而不是 Cluffer
的行/装饰细节。

这是 INSERT-DOCUMENT 吃的那个序列（界面层），也是写 `.eik` 的第一步（第二步是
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

;;; 占位对象的保存形式：把原始区间文本**原样**写进 `.eik`。它不是可读对象，
;;; 只是一个「打印时照抄 SOURCE」的包装；所以装不装包，文件里的形式都不变。

(defclass literal-form ()
  ((%source :initarg :source :reader literal-form-source))
  (:documentation
   "A form written exactly as SOURCE.  DOCUMENT-VALUE-FORM answers one for a
FOREIGN-OBJECT; PRINT-OBJECT writes the original bytes, not a constructor."))

(defmethod print-object ((form literal-form) stream)
  ;; 直接写原文：空白、换行、注释、参数顺序都保持载入时那样。
  (write-string (literal-form-source form) stream))

(defun make-literal-form (source)
  (make-instance 'literal-form :source source))

(defun document-value-form (value)
  "一个值 → 可运行的形式：自求值的普通数据原样，别的普通数据加引号，缺包占位原样
写回，其余问 MAKE-LOAD-FORM。

富文本的属性值、公式的 :INK 都走这里。没有方法的类报错时点它的名（那样扩展才知道该
给谁写方法）。"
  (cond ((typep value 'eikonal.document:foreign-object)
         ;; 缺包对象保存时逐字写回原始形式（见 MISSING-OBJECT-PLACEHOLDER.md）。
         (make-literal-form (eikonal.document:foreign-object-source value)))
        ((document-self-evaluating-p value) value)
        ((document-plain-value-p value) `(quote ,value))
        (t
         (multiple-value-bind (form initialization)
             (handler-case (make-load-form value)
               (error (condition)
                 (error "不知道怎么把 ~s 写进 .eik（~a 类的对象）：~a"
                        value (class-name (class-of value)) condition)))
           (when initialization
             (error "写不了 ~s：它是一个循环结构里的对象（MAKE-LOAD-FORM 给了两个形式，~@
                     一个 .eik 形式写不下）。"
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

(defun element-form (element)
  "一个文档元素 → 可运行的形式：字符串与 `:LINE` 原样（它们是自求值的），块由
MAKE-BLOCK-PAGE 构造，其余是对象，交给 DOCUMENT-VALUE-FORM。"
  (cond ((stringp element) element)
        ((eq element :line) element)
        ((block-page-element-p element)
         `(eikonal.base:make-block-page
           ,(getf (rest element) :kind)
           (list ,@(mapcar #'element-form (getf (rest element) :children)))
           :attributes ,(document-value-form (getf (rest element) :attributes))))
        (t (document-value-form element))))

(defun document-form (document)
  "**页面**的可运行形式：`(DOCUMENT 元素…)`。

DOCUMENT 是一串文档元素（DOCUMENT-OF-BUFFER 的返回值）。写进文件的是它，比「改没改」
用的也是它 —— 所以「同一份正文 → 同一个形式」这件事由它保证。"
  (cons 'document (mapcar #'element-form document)))

;;; ---------------------------------------------------------------------------
;;; 流
;;; ---------------------------------------------------------------------------

(defparameter +document-read-only-header+ ";;; eikonal-read-only: t"
  "Optional .eik header marking the file read-only when opened.")

(defun write-document-to-stream (buffer stream)
  "把 BUFFER 的正文写成一个页面形式（`.eik`）：一个可运行的形式 + 一行说明。

`*PACKAGE*` 绑在 CL-USER 上，于是构造函数名统统带上包名（`eikonal.math:make-math-formula`）
—— 文件里写的就是真名字，一眼看得出它怎么造出来，读回来也不会落到别的包上。"
  (let ((*package* (find-package '#:cl-user))
        (*print-readably* t)
        (*print-pretty* t)
        (*print-case* :downcase)
        (*print-circle* t))
    (format stream ";;; eikonal-version: ~d~%" +document-format-version+)
    (when (buffer-read-only-p buffer)
      (format stream "~a~%" +document-read-only-header+))
    (format stream ";;; eikonal 文档（.eik）：一个页面。~%")
    (format stream ";;; 载入它就是跑它 —— (load \"…\") 或 load-document-from-stream ~
                    拿到 (eikonal.base:document …) 那个对象。~%")
    (write (document-form (document-of-buffer buffer)) :stream stream)
    (terpri stream)))

(defun check-document-version (stream)
  "看 STREAM 第一行有没有 `;;; eikonal-version: N`，版本比本程序新就报错。

老文件没有这一行：当作版本 1（它本来就是版本 1 的形状），不打扰。读之前先记下文件位置，
看完把流复位 —— 检查不能吃掉文件里的第一个形式。字符串流与文件流都支持 FILE-POSITION；
不支持的流（管道之类）跳过检查。
"
  (let ((position (ignore-errors (file-position stream)))
        (read-only-p nil))
    (when position
      (unwind-protect
           (loop for line = (read-line stream nil nil)
                 while (and line (plusp (length line)) (char= (char line 0) #\;))
                 do (cond
                      ((search "eikonal-version:" line)
                       (let* ((start (search "eikonal-version:" line))
                              (rest (subseq line (+ start (length "eikonal-version:"))))
                              (end (position-if-not
                                    (lambda (char)
                                      (or (digit-char-p char)
                                          (member char '(#\Space #\Tab))))
                                    rest))
                              (text (string-trim '(#\Space #\Tab)
                                                 (subseq rest 0 end)))
                              (version (ignore-errors (parse-integer text))))
                         (cond ((null version)
                                (warn "~a 的 eikonal-version 读不懂（~s），按版本 1 读。"
                                      line text))
                               ((> version +document-format-version+)
                                (error "这个 .eik 的格式版本是 ~d，本编辑器只认到 ~d。"
                                       version +document-format-version+)))))
                      ((search "eikonal-read-only:" line)
                       (setf read-only-p t))))
        (ignore-errors (file-position stream position))))
    read-only-p))

;;; ---------------------------------------------------------------------------
;;; 缺包占位：读一个形式
;;; ---------------------------------------------------------------------------
;;;
;;; `.eik` 是可执行 Lisp：`(eikonal.image:make-image ...)` 在 image 包缺失时，`read`
;;; 就报 package-not-exist，`eval` 的 handler 根本轮不到。所以读的一侧先按**顶层
;;; 形式**把原文截下来，再看这一形式里有没有「包不存在的限定符号」或「搬走了的旧
;;; 构造名」：
;;;
;;;   * 没有 —— 照旧 read + eval，行为与 LOAD 完全一样；
;;;   * 有   —— 只把缺包的 token 换成 eikonal.foreign::|ph-<id>|，读改写后的形式，
;;;            求值时把每个占位符号绑定成 FOREIGN-OBJECT（调用位置）或它的值
;;;            （值位置）。缺包符号所在列表的原文就是 FOREIGN-OBJECT 的 SOURCE。
;;;
;;; 扫描器认得字符串、`;` 行注释、`#| |#` 块注释（可嵌套）、`#;` 抑制、`#\` 字符
;;; 字面量与 `|...|`，所以括号计数不会被这些内容带偏；改写只换 token，参数、空白、
;;; 注释一律不动。见 documentation/archive/missing-object-placeholder.md。

(defparameter +form-whitespace+ '(#\Space #\Tab #\Newline #\Return #\Page)
  "顶层形式之间的空白字符。")

(defun %form-terminator-p (character)
  "CHARACTER 会不会结束一个顶层原子（空白或终止宏字符）。"
  (or (member character +form-whitespace+)
      (member character '(#\( #\) #\" #\' #\` #\, #\; #\|))))

;;; --- 原文扫描：把一个顶层形式的源文本抄下来 -------------------------------

(defun %scan-string-token (stream out)
  "开引号已经写进 OUT；把字符串（含结尾引号）抄进 OUT。"
  (loop for character = (read-char stream nil nil)
        while character
        do (write-char character out)
        do (cond ((char= character #\\)
                  (let ((next (read-char stream nil nil)))
                    (when next (write-char next out))))
                 ((char= character #\") (return)))))

(defun %scan-bar-token (stream out)
  "开竖线已经写进 OUT；把 |...| 符号的剩余部分抄进 OUT。"
  (loop for character = (read-char stream nil nil)
        while character
        do (write-char character out)
        do (cond ((char= character #\\)
                  (let ((next (read-char stream nil nil)))
                    (when next (write-char next out))))
                 ((char= character #\|) (return)))))

(defun %scan-line-comment (stream out)
  "分号已经写进 OUT；把这一行的剩余字符抄进 OUT（不包含换行）。"
  (loop for character = (peek-char nil stream nil nil)
        while (and character (not (member character '(#\Newline #\Return))))
        do (write-char (read-char stream) out)))

(defun %scan-block-comment (stream out)
  "`#|` 已经写进 OUT；把块注释（可嵌套）抄进 OUT。"
  (loop with depth = 1
        for character = (read-char stream nil nil)
        while character
        do (write-char character out)
        do (let ((next (peek-char nil stream nil nil)))
             (cond ((and (char= character #\|) (eql next #\#))
                    (write-char (read-char stream) out)
                    (decf depth)
                    (when (zerop depth) (return)))
                   ((and (char= character #\#) (eql next #\|))
                    (write-char (read-char stream) out)
                    (incf depth))))))

(defun %scan-character-literal (stream out)
  "`#\\` 已经写进 OUT；把字符字面量的字符（与命名字符的剩余名字）抄进 OUT。

`#\\(` 必须当成字符，不能当成开括号 —— 这是括号计数最容易错的地方。"
  (let ((character (read-char stream nil nil)))
    (when character
      (write-char character out)
      (when (alphanumericp character)
        (loop for next = (peek-char nil stream nil nil)
              while (and next (or (alphanumericp next)
                                  (member next '(#\+ #\-))))
              do (write-char (read-char stream) out))))))

(defun %scan-dispatch (stream out)
  "已经读了 `#` 并写进 OUT；处理派发字符。返回 `:complete`（这个 datum 已完整）或
`:push`（`#(`，调用者压一个右括号）或 NIL（继续扫）。"
  (let ((next (peek-char nil stream nil nil)))
    (cond
      ((null next) nil)
      ((char= next #\\)
       (write-char (read-char stream) out)
       (%scan-character-literal stream out)
       :complete)
      ((char= next #\|)
       (write-char (read-char stream) out)
       (%scan-block-comment stream out)
       nil)
      ((char= next #\()
       (write-char (read-char stream) out)
       :push)
      ((char= next #\;)
       ;; #; 抑制下一个 datum：原文照样抄下来，读的时候由 read 自己忽略。
       (write-char (read-char stream) out)
       (%scan-datum stream out)
       nil)
      ((member next '(#\+ #\-))
       ;; #+/#- 条件：feature 表达式 + 一个 datum，两个都抄下来。
       (write-char (read-char stream) out)
       (%scan-datum stream out)
       (%scan-datum stream out)
       :complete)
      ((member next '(#\' #\.))
       ;; #' / #. 是前缀，后面那个 datum 才是这个形式。
       (write-char (read-char stream) out)
       :prefix)
      (t nil))))

(declaim (ftype (function (t t) t) %scan-datum))

(defun %scan-datum (stream out)
  "把一个 datum 的源文本从 STREAM 抄进 OUT；读到 datum 时返回真。

顶层原子遇到空白/终止宏字符就停下（不消费那个字符），这样两个紧挨着的形式不会被
并成一个。列表/向量内部不看终止符，只数括号。"
  (let ((seen nil)
        (stack '())
        (done nil)
        (prefix-pending nil))
    (loop until done
          for character = (peek-char nil stream nil nil)
          do (cond
               ((null character) (return))
               ((and (null stack) seen (not prefix-pending)
                     (%form-terminator-p character))
                (return))
               (t
                (let ((character (read-char stream)))
                  (write-char character out)
                  (setf seen t)
                  (cond
                    ;; 'x / `x / ,x / ,@x / #'x：前缀只是 datum 的引子，
                    ;; 不能在它和后面的 datum 之间把一个形式切断。
                    ((member character '(#\' #\` #\,))
                     (setf prefix-pending t)
                     (when (and (char= character #\,)
                                (eql (peek-char nil stream nil nil) #\@))
                       (write-char (read-char stream) out)))
                    ((member character +form-whitespace+))
                    (t
                     (setf prefix-pending nil)
                     (case character
                       (#\" (%scan-string-token stream out))
                       (#\| (%scan-bar-token stream out))
                       (#\\
                        (let ((next (read-char stream nil nil)))
                          (when next (write-char next out))))
                       (#\; (%scan-line-comment stream out))
                       (#\( (push #\) stack))
                       (#\) (if (and stack (char= #\) (first stack)))
                                (progn (pop stack)
                                       (unless stack (setf done t)))
                                (unless stack (setf done t))))
                       (#\#
                        (let ((what (%scan-dispatch stream out)))
                          (cond ((eq what :push) (push #\) stack))
                                ((eq what :prefix) (setf prefix-pending t))
                                ((eq what :complete)
                                 (unless stack (setf done t))))))
                       (t nil))))))))
    seen))

;;; --- 跳过形式之前的空白/注释 ----------------------------------------------

(defun %skip-source-string (stream)
  (loop for character = (read-char stream nil nil)
        while character
        do (cond ((char= character #\\)
                  (read-char stream nil nil))
                 ((char= character #\") (return)))))

(defun %skip-source-bar (stream)
  (loop for character = (read-char stream nil nil)
        while character
        do (cond ((char= character #\\)
                  (read-char stream nil nil))
                 ((char= character #\|) (return)))))

(defun %skip-source-line-comment (stream)
  (loop for character = (peek-char nil stream nil nil)
        while (and character (not (member character '(#\Newline #\Return))))
        do (read-char stream)))

(defun %skip-source-block-comment (stream)
  "`#|` 已经读掉；跳到匹配的 `|#`。"
  (loop with depth = 1
        for character = (read-char stream nil nil)
        while character
        do (let ((next (peek-char nil stream nil nil)))
             (cond ((and (char= character #\|) (eql next #\#))
                    (read-char stream)
                    (decf depth)
                    (when (zerop depth) (return)))
                   ((and (char= character #\#) (eql next #\|))
                    (read-char stream)
                    (incf depth))))))

(defun %skip-source-character-literal (stream)
  "`#\\` 已经读掉；跳过字符名。"
  (let ((character (read-char stream nil nil)))
    (when (and character (alphanumericp character))
      (loop for next = (peek-char nil stream nil nil)
            while (and next (or (alphanumericp next)
                                (member next '(#\+ #\-))))
            do (read-char stream)))))

(defun %skip-form-noise (stream)
  "跳过顶层形式之间的空白、行注释、块注释与 `#;` 抑制的形式。"
  (loop
    (let ((character (peek-char nil stream nil nil)))
      (cond
        ((null character) (return))
        ((member character +form-whitespace+) (read-char stream))
        ((char= character #\;)
         (read-char stream)
         (%skip-source-line-comment stream))
        ((char= character #\#)
         (read-char stream)
         (let ((next (peek-char nil stream nil nil)))
           (cond
             ((eql next #\|)
              (read-char stream)
              (%skip-source-block-comment stream))
             ((eql next #\;)
              (read-char stream)
              (%scan-datum stream (make-broadcast-stream)))
             (t
              (unread-char character stream)
              (return)))))
        (t (return))))))

(defun %scan-form (stream)
  "STREAM 里下一个顶层形式的源文本。返回 (values 文本 eof-p)。"
  (%skip-form-noise stream)
  (let ((out (make-string-output-stream)))
    (if (null (peek-char nil stream nil nil))
        (values nil t)
        (if (%scan-datum stream out)
            (values (get-output-stream-string out) nil)
            (values nil t)))))

;;; --- 找缺包的限定符号 ------------------------------------------------------
;;;
;;; 词法扫描只做一件事：在「该求值的位置」找出包不存在的限定符号，以及旧的
;;; eikonal.document:make-link 构造名。它同时记下每个符号是不是它所在列表的头
;;; （调用位置）、外层列表的原文区间，以及是不是处于 quote 数据里。

(defstruct (%source-frame (:constructor %make-source-frame))
  open close (head-seen nil) (data-p nil))

(defstruct (%source-token (:constructor %make-source-token))
  start end text package name (call-p nil) (data-p nil) (missing-p nil) frame)

(defun %read-source-atom (stream)
  "读一个符号/数字 token 的字符，返回字符串（含 `\\` 转义）。"
  (let ((out (make-string-output-stream)))
    (loop for character = (peek-char nil stream nil nil)
          while (and character
                     (not (member character +form-whitespace+))
                     (not (member character '(#\( #\) #\" #\' #\` #\, #\; #\| #\#))))
          do (let ((character (read-char stream)))
               (if (char= character #\\)
                   (let ((next (read-char stream nil nil)))
                     (write-char character out)
                     (when next (write-char next out)))
                   (write-char character out))))
    (get-output-stream-string out)))

(defun %split-qualified-symbol (text)
  "TEXT 是 `pkg:name` / `pkg::name` 时返回 (values 包名 名字)，否则 NIL。"
  (when (plusp (length text))
    (let ((colon (position #\: text)))
      (cond
        ((null colon) nil)
        ((zerop colon) nil)             ; 关键字 :FOO
        ((and (< (1+ colon) (length text))
              (char= (char text (1+ colon)) #\:))
         (values (subseq text 0 colon) (subseq text (+ colon 2))))
        (t
         (values (subseq text 0 colon) (subseq text (1+ colon))))))))

;;; Legacy constructor names: old `.eik` pages say (eikonal.document:make-link ...)
;;; while the implementation now lives in eikonal.link.  The migration table is
;;; data, not a branch in FILE-IO; a package may add its own row when loaded.
(defparameter *legacy-constructors*
  '(("eikonal.document" "MAKE-LINK" "eikonal.link")
    ("eikonal.document" "MAKE-LINK-NODE" "eikonal.link"))
  "List of (OLD-PACKAGE OLD-NAME TARGET-PACKAGE), all strings.")

(defun register-legacy-constructor (package name target-package)
  "Register OLD-PACKAGE:OLD-NAME as moved to TARGET-PACKAGE; returns the entry."
  (let ((entry (list (string-upcase package)
                     (string-upcase name)
                     (string-upcase target-package))))
    (setf *legacy-constructors*
          (cons entry
                (remove entry *legacy-constructors*
                        :test (lambda (a b)
                                (and (string-equal (first a) (first b))
                                     (string-equal (second a) (second b)))))))
    entry))

(defun legacy-constructor-target (package name)
  "TARGET-PACKAGE for OLD-PACKAGE:OLD-NAME, or NIL."
  (third (find-if (lambda (entry)
                    (and (string-equal (first entry) package)
                         (string-equal (second entry) name)))
                  *legacy-constructors*)))

(defun %legacy-constructor-missing-p (package name)
  "PACKAGE:NAME is a moved constructor whose target package is not loaded?"
  (let ((target (legacy-constructor-target package name)))
    (and target (null (find-package (string-upcase target))))))

(defun %source-symbol-tokens (text)
  "TEXT（一个顶层形式的源文本）里所有「包不存在的限定符号/旧构造名」。
返回按出现顺序排列的 %SOURCE-TOKEN 表。"
  (with-input-from-string (stream text)
    (let ((frames '())
          (tokens '())
          (quote-pending nil))
      (labels ((frame () (first frames))
               (data-context-p ()
                 (or quote-pending
                     (loop for frame in frames thereis (%source-frame-data-p frame))))
               (note-head ()
                 (let ((frame (frame)))
                   (when (and frame (not (%source-frame-head-seen frame)))
                     (setf (%source-frame-head-seen frame) t))))
               (done-datum ()
                 (setf quote-pending nil)))
        (loop
          for character = (peek-char nil stream nil nil)
          while character
          do (cond
               ((member character +form-whitespace+)
                (read-char stream))
               ((char= character #\;)
                (read-char stream)
                (%skip-source-line-comment stream))
               ((char= character #\")
                (read-char stream)
                (%skip-source-string stream)
                (note-head)
                (done-datum))
               ((char= character #\|)
                (read-char stream)
                (%skip-source-bar stream)
                (note-head)
                (done-datum))
               ((char= character #\\)
                (read-char stream)
                (read-char stream)
                (note-head)
                (done-datum))
               ((char= character #\()
                (read-char stream)
                (let ((frame (%make-source-frame
                              :open (1- (file-position stream))
                              :data-p (data-context-p))))
                  (note-head)
                  (push frame frames))
                (done-datum))
               ((char= character #\))
                (read-char stream)
                (let ((frame (pop frames)))
                  (when frame
                    (setf (%source-frame-close frame) (file-position stream)))))
               ((member character '(#\' #\` #\,))
                (read-char stream)
                (when (and (char= character #\,)
                           (eql (peek-char nil stream nil nil) #\@))
                  (read-char stream))
                (setf quote-pending t))
               ((char= character #\#)
                (read-char stream)
                (let ((next (peek-char nil stream nil nil)))
                  (cond
                    ((eql next #\\)
                     (read-char stream)
                     (%skip-source-character-literal stream)
                     (note-head)
                     (done-datum))
                    ((eql next #\|)
                     (read-char stream)
                     (%skip-source-block-comment stream))
                    ((eql next #\;)
                     (read-char stream)
                     (%scan-datum stream (make-broadcast-stream)))
                    ((eql next #\()
                     (read-char stream)
                     (let ((frame (%make-source-frame
                                   :open (- (file-position stream) 2)
                                   :data-p (data-context-p))))
                       (note-head)
                       (push frame frames))
                     (done-datum))
                    ((eql next #\')
                     (read-char stream)
                     (setf quote-pending t))
                    (t (note-head)))))
               (t
                (let* ((start (file-position stream))
                       (text (%read-source-atom stream))
                       (end (file-position stream))
                       (data-p (data-context-p))
                       (frame (frame))
                       (call-p (and (not data-p) frame
                                    (not (%source-frame-head-seen frame)))))
                  (note-head)
                  (setf quote-pending nil)
                  ;; (quote ...) / (function ...) 的其余元素是数据，不是调用。
                  (when (and call-p frame
                             (member (string-upcase text)
                                     '("QUOTE" "FUNCTION" "QUASIQUOTE")
                                     :test #'string=))
                    (setf (%source-frame-data-p frame) t))
                  (multiple-value-bind (package name)
                      (%split-qualified-symbol text)
                    (when (and package name
                               (plusp (length package)) (plusp (length name))
                               (or (null (find-package (string-upcase package)))
                                   ;; 搬走的旧构造名只在**代码位置**才走占位；
                                   ;; quote 数据里的同名符号仍是普通数据，不能改写。
                                   (and (not data-p)
                                        (%legacy-constructor-missing-p package name))))
                      (push (%make-source-token
                             :start start :end end :text text
                             :package package :name name
                             :call-p call-p :data-p data-p
                             :missing-p t :frame frame)
                            tokens))))))))
        (nreverse tokens))))

(defun %form-needs-foreign-fallback-p (text)
  "TEXT 这个形式里有没有缺包符号，需要走占位读取？"
  (not (null (%source-symbol-tokens text))))

;;; --- 改写 token / 绑定占位符号 -------------------------------------------

(defstruct (%foreign-substitution (:constructor %make-foreign-substitution))
  id start end call-p source arguments object)

(defun %call-argument-texts (source)
  "调用形式的各参数原文（不含开头的构造名）；SOURCE 从 `(` 到匹配的 `)`。"
  (with-input-from-string (stream source)
    (read-char stream)                  ; (
    (let ((texts '()))
      ;; 先丢掉构造名本身。
      (%skip-form-noise stream)
      (unless (member (peek-char nil stream nil nil) '(nil #\)))
        (%scan-datum stream (make-broadcast-stream)))
      (loop
        (%skip-form-noise stream)
        (let ((next (peek-char nil stream nil nil)))
          (when (or (null next) (char= next #\))) (return)))
        (let ((out (make-string-output-stream)))
          (unless (%scan-datum stream out) (return))
          (push (string-trim +form-whitespace+ (get-output-stream-string out))
                texts)))
      (nreverse texts))))

(defun %foreign-substitutions (text)
  "为 TEXT 里的每个缺包符号造一条替换记录（各自唯一 id）。"
  (let ((id 0))
    (loop for token in (%source-symbol-tokens text)
          collect (let* ((id (incf id))
                         (call-p (%source-token-call-p token))
                         (frame (%source-token-frame token))
                         (source (if (and call-p frame
                                          (%source-frame-close frame))
                                     (subseq text (%source-frame-open frame)
                                             (%source-frame-close frame))
                                     (%source-token-text token)))
                         (arguments (and call-p (%call-argument-texts source)))
                         (object (eikonal.document:make-foreign-object
                                  (%source-token-text token) source
                                  :arguments arguments)))
                    (%make-foreign-substitution
                     :id id
                     :start (%source-token-start token)
                     :end (%source-token-end token)
                     :call-p call-p
                     :source source
                     :arguments arguments
                     :object object)))))

(defun %rewrite-source (text substitutions)
  "把每个缺包 token 换成 `eikonal.foreign::|ph-<id>|`；别的一律不动。"
  (with-output-to-string (out)
    (let ((position 0))
      (dolist (substitution substitutions)
        (write-string text out :start position
                             :end (%foreign-substitution-start substitution))
        (format out "eikonal.foreign::|ph-~d|"
                (%foreign-substitution-id substitution))
        (setf position (%foreign-substitution-end substitution)))
      (write-string text out :start position))))

(defun %eval-foreign-form (text)
  "把 TEXT 里的缺包 token 换成占位符号，绑定成 FOREIGN-OBJECT，再求值改写后的形式。

占位符号与绑定只在这一次读取期间存在；读完就摘掉，不污染 EIKONAL.FOREIGN。
绑定在读之前完成：`#.` 会在读阶段调用符号，那时也得有绑定。"
  (let* ((substitutions (%foreign-substitutions text))
         (rewritten (%rewrite-source text substitutions))
         (symbols '()))
    (unless substitutions
      (error "内部错误：~s 里没有缺包符号却按占位读取。" text))
    (unwind-protect
         (progn
           (dolist (substitution substitutions)
             (let* ((id (%foreign-substitution-id substitution))
                    (symbol (intern (format nil "ph-~d" id) '#:eikonal.foreign))
                    (object (%foreign-substitution-object substitution)))
               (push symbol symbols)
               (if (%foreign-substitution-call-p substitution)
                   ;; 调用位置：参数照常求值，但缺包的函数不执行，直接给占位对象。
                   (setf (symbol-function symbol)
                         (lambda (&rest arguments)
                           (declare (ignore arguments))
                           object))
                   ;; 值位置：符号的值就是占位对象。
                   (setf (symbol-value symbol) object))))
           (eval (read-from-string rewritten)))
      (dolist (symbol symbols)
        (when (fboundp symbol) (fmakunbound symbol))
        (when (boundp symbol) (makunbound symbol))))))

(defun load-document-from-stream (stream)
  "从 STREAM 载入一个页面：把流里的形式**一个个求值**，返回最后一个形式的值 ——
它必须是一个页面（DOCUMENT 的实例）。

与 LOAD 一样：`*PACKAGE*` 绑在 CL-USER 上（所以文件里没限定包名的符号落在 CL-USER），
`#.` 与任何函数调用都会执行。与 LOAD 的两点不同：不去找同名编译文件，也不打印载入日志。

文件跑完给出的不是一个页面就报错 —— 硬塞进缓冲区只会让人以为读成功了。旧格式（头是
`:EIKONAL-DOCUMENT` 的那一份）在这里点名说出来，免得它被当代码跑出一个看不懂的错。"
  (let ((read-only-p (check-document-version stream))
        (*package* (find-package '#:cl-user))
        (value nil)
        (any-p nil))
    ;; 按**顶层形式**读：先截原文，再决定照常 read+eval 还是走缺包占位。这样
    ;; `.eik` 开头若先 (asdf:load-system "eikonal.link")，后面的形式就能看到真包。
    (loop
      (multiple-value-bind (text eof-p) (%scan-form stream)
        (when eof-p (return))
        (if (%form-needs-foreign-fallback-p text)
            ;; 缺包：只改写 token，原文保存在 FOREIGN-OBJECT 里。
            (setf value (%eval-foreign-form text)
                  any-p t)
            (let ((form (read-from-string text)))
              (when (and (consp form) (eq (first form) :eikonal-document))
                (error "这是旧格式的 .eik（头是 :EIKONAL-DOCUMENT）：现在的一份 .eik 是一个~@
                        可运行的页面形式 (eikonal.base:document 元素…)。用这个编辑器打开~@
                        再存一次即可。"))
              (setf value (eval form)
                    any-p t)))))
    (unless any-p
      (error "这个文件是空的：里面没有页面。"))
    (unless (typep value 'document)
      (error "这个文件跑完给出的是 ~s，不是一个页面。~@
              一个 .eik 的最后那个形式该是 (eikonal.base:document 元素…)。"
             value))
    (when read-only-p
      (setf (document-read-only-p value) t))
    value))

(defun load-document (path)
  "载入 PATH 上的那个页面：**跑它**，返回页面本身。

`.eik` 是可执行文件，所以这里与 LOAD 一样会执行文件里的代码（`*PACKAGE*` 绑在 CL-USER
上、`#.` 与函数调用都照跑）。与 LOAD 的两点不同：不去找同名编译文件、不打印载入日志 ——
最要紧的是**返回页面本身**（CL 的 LOAD 按标准只回报「加载成功」，SBCL 给的是 T，拿不到
形式的值；要那个值就得自己读一个形式、求值一个形式，那正是这里做的事）。"
  ;; 相对引用（图片路径之类）按文档所在目录解析，而不是按进程 cwd。
  (let ((*load-pathname* path)
        (*default-pathname-defaults* (uiop:pathname-directory-pathname path)))
    (with-open-file (in path :direction :input :external-format :utf-8)
      (load-document-from-stream in))))

(defun write-buffer-to-stream (buffer stream)
  "把 BUFFER 的正文按**纯文本**写进 STREAM：一行行字符。

行里有不是字符的对象（公式、富文本、图片）就报错 —— 纯文本装不下它们，那种缓冲区该
存成 .eik（后缀决定，见 DOCUMENT-FILE-P）。"
  (let ((text (eikonal.cluffer:buffer (edit:point buffer))))
    (loop for index from 0 below (eikonal.cluffer:line-count text)
          for line = (eikonal.cluffer:find-line text index)
          do (when (plusp index) (write-char #\Newline stream))
             (loop for item across (eikonal.cluffer:items line)
                   do (unless (characterp item)
                        (error "缓冲区里有不是字符的对象（~s），纯文本写不出来。存成 .eik 吧。"
                               item))
                      (write-char item stream)))))

;;; ---------------------------------------------------------------------------
;;; 原子写文件
;;; ---------------------------------------------------------------------------
;;;
;;; 保存 = 同目录临时文件 + rename：中途失败（编码错误、MAKE-LOAD-FORM 报错、磁盘满）
;;; 只删临时文件，旧文件一个字节不动。但临时文件是新造的，直接 rename 会**丢掉原文件的
;;; 权限位**（0600 的秘密文件存完变 0644），也会把符号链接替换成普通文件。这两件事都在
;;; 这里一次处理掉：
;;;
;;;   * 目标已存在 → 先解析 truename（PROBE-FILE 跟随符号链接），写**链接指向的那份**；
;;;   * 记下原 mode，临时文件关流之后 chmod 再 rename；
;;;   * owner/ACL/xattr 不处理（改 owner 需要权限；同用户保存时 owner 本来就不变）。

(defun call-with-atomic-output-file (path function &key (external-format :utf-8))
  "Call FUNCTION with an output stream that atomically replaces PATH.

Writes a same-directory temporary file, then renames it over PATH.  When PATH
already exists its permission bits are copied onto the temporary file first, and
an existing symlink is resolved so the linked file (not the link) is replaced.
On error the temporary file is deleted and the condition re-signalled; PATH is
untouched."
  (let* ((target (or (ignore-errors (probe-file path)) (pathname path)))
         (directory (uiop:pathname-directory-pathname target))
         (temporary (merge-pathnames
                     (format nil ".~a.save-~d-~d.tmp"
                             (or (pathname-name target) "buffer")
                             (get-universal-time)
                             (random 1000000))
                     directory))
         (mode (ignore-errors
                 (logand #o7777
                         (sb-posix:stat-mode
                          (sb-posix:stat (namestring target)))))))
    (ensure-directories-exist temporary)
    (handler-case
        (progn
          (with-open-file (out temporary :direction :output :if-exists :supersede
                                          :if-does-not-exist :create
                                          :external-format external-format)
            (funcall function out))
          (when mode
            (ignore-errors (sb-posix:chmod (namestring temporary) mode)))
          (uiop:rename-file-overwriting-target temporary target)
          target)
      (error (condition)
        (ignore-errors (delete-file temporary))
        (error condition)))))
