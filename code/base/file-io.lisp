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

(defparameter +document-file-type+ "eik"
  "eikonal 文档的后缀（.eik）。")

(defparameter +document-format-version+ 2
  "`.eik` 现在写出的格式版本；读侧拒绝比它更新的版本，见 CHECK-DOCUMENT-VERSION。

版本 2 加了块元素（`MAKE-BLOCK-PAGE`）；版本 1 的 flat 页面仍然照读。")

(defvar *file-formats* '(("eik" . :document))
  "后缀（不带点，小写）→ 外部表示。

`:DOCUMENT` 是 `.eik`（页面、可运行形式），`:TEXT` 是 UTF-8 纯文本，没登记的后缀也按
纯文本。扩展可以 `REGISTER-FILE-FORMAT` 一种新的容器/二进制格式；真正的读写在界面层的
FILES.LISP，那里按这里给出的格式分派，不再写死 `(if document ...)`。")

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
  "PATH 是不是一个 eikonal 文档（后缀 .eik，不分大小写）。

只看名字，不碰磁盘 —— 该不该读、该不该写都由它决定，所以打不开文件时也要问得出来。"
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

(defun document-value-form (value)
  "一个值 → 可运行的形式：自求值的普通数据原样，别的普通数据加引号，其余问
MAKE-LOAD-FORM。

富文本的属性值、公式的 :INK 都走这里。没有方法的类报错时点它的名（那样扩展才知道该
给谁写方法）。"
  (cond ((document-self-evaluating-p value) value)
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
    (loop for form = (read stream nil :eof)
          until (eq form :eof)
          do (when (and (consp form) (eq (first form) :eikonal-document))
               (error "这是旧格式的 .eik（头是 :EIKONAL-DOCUMENT）：现在的一份 .eik 是一个~@
                       可运行的页面形式 (eikonal.base:document 元素…)。用这个编辑器打开~@
                       再存一次即可。"))
             (setf value (eval form)
                   any-p t))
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
