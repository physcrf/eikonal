;;; 文件的读与写：把缓冲区的正文写进流、从流里读回来。两种外部表示 ——
;;;
;;;   * **纯文本**：一行行的字符，写出去就是正文本身（WRITE-BUFFER-TO-STREAM，
;;;     读回来是老早就有的 FILL-BUFFER-FROM-STREAM）；
;;;   * **eikonal 文档**（后缀 `.eik`，见 DOCUMENT-FILE-P）：正文是一串 Lisp 对象，
;;;     写成一个可读的 S 表达式，读回来就插进缓冲区。公式、富文本这样的行内对象
;;;     原样保住 —— 纯文本写不出它们（遇到就报错，让用户存成 .eik）。
;;;
;;; 为什么自己写而不引一个持久化库（cl-store、cl-persistence 那一类）：这份格式要
;;; 人看得懂、能 diff、AI 拿 `cat` 就能读，而外部库是不透明的二进制/自有表示。更要紧
;;; 的是加载状态 —— 本机 quicklisp 里没有这些库，装它们要把整套发行版拉进来，而这个
;;; 仓库的 code/ 现在不依赖任何 quicklisp 系统（全部收编在树内）。对象是 Lisp 对象，
;;; 用 Lisp 自己的读者写就够了。
;;;
;;; 格式（`.eik`）：
;;;
;;;   ;;; eikonal 文档（.eik）：一串 Lisp 对象，读进缓冲区就是正文。
;;;   (:eikonal-document :version 1
;;;    :document ("第一行" (:object :eikonal.math.formula (= x 1)) " 尾巴"
;;;               (:line)
;;;               "第二行"))
;;;
;;; 元素只有三类：字符串（一段文本）、`(:line)`（换行）、`(:object 标签 …)`（一个
;;; 行内对象）。**认得的对象由扩展登记**：给它的类加一个 DOCUMENT-OBJECT-FORM 方法
;;; 写出去，再加一个 DOCUMENT-OBJECT-FROM-FORM 方法认这个标签读回来；没登记过的标签
;;; 报错（要加载对应扩展才读得回来），不认识的元素也报错。
;;;
;;; 读的一侧 `*READ-EVAL*` 绑成 NIL：文件里的 `#.` 不会被执行（会报错），因为这些
;;; 文件是要被打开的、不是被信任的。写读两边都把 `*PACKAGE*` 绑在 CL-USER 上，于是
;;; 没限定包名的符号读回来还是同一个符号。**为什么是 CL-USER**：读的时候那些没限定
;;; 包名的符号是要被 intern 的，intern 到编辑器自己的包里就成了污染（EIKONAL.BASE
;;; 会攒下用户文档里的 frac、x 这些），而 CL-USER 本来就是这类数据的去处。
;;;
;;; 这个文件不认识 CLIM，也不认识任何界面：它只知道缓冲区、cluffer 的行与 item，
;;; 以及「对象怎么变成一个可读的形式」。插进缓冲区那一步（INSERT-DOCUMENT）在界面层。
(cl:in-package #:eikonal.base)

;;; ---------------------------------------------------------------------------
;;; 哪些文件是 eikonal 文档
;;; ---------------------------------------------------------------------------

(defparameter +document-file-type+ "eik"
  "eikonal 文档的后缀（.eik）。")

(defun document-file-p (path)
  "PATH 是不是一个 eikonal 文档（后缀 .eik，不分大小写）。

只看名字，不碰磁盘 —— 该不该读、该不该写都由它决定，所以打不开文件时也要问得出来。"
  (and path
       (string-equal (or (pathname-type path) "") +document-file-type+)))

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

;; 下面两个在文件后半段才定义（文档那两节）：先告诉编译器一声，免得它以为没这函数。
(declaim (ftype (function (t) t) document-of-buffer document-form))

(defun buffer-modified-p (buffer)
  "BUFFER 的正文和它上一次跟盘打交道时的那份是不是不一样。

**不比字符串比文档**（DOCUMENT-OF-BUFFER 的规范形式）：`.eik` 的缓冲区里有对象，
正文按字符串比会把公式印成 `#<FORMULA …>`，改没改看不出来。

从没读过也没写过的缓冲区算「不一样」—— 它的正文一个字都还没落过盘（SAVED-DOCUMENT
还是 NIL）。

**为什么是比出来的、不是每键置位的一个标志**：编辑器里的改动不止命令那一条路（REPL、
扩展、以后的 undo 都会直接动缓冲区），逐个入口去置位一定会漏；比一次是纯函数，好审计，
代价只在问的时候付（一个回合问一次）。"
  (not (equal (document-form (document-of-buffer buffer))
              (buffer-saved-document buffer))))

(defun note-buffer-saved (buffer)
  "把 BUFFER 记成「盘上那份就是现在这份」：快照换成现在的文档形式。

读盘与写盘之后都要叫它（见界面的 READ-PATH-INTO-BUFFER / WRITE-BUFFER-TO-PATH）。
FILepath、写盘时间、NEEDS-SAVING 这些是工具层的事，这里一概不动。"
  (setf (buffer-saved-document buffer)
        (document-form (document-of-buffer buffer)))
  buffer)

;;; ---------------------------------------------------------------------------
;;; 缓冲区 → 文档（一串对象）
;;; ---------------------------------------------------------------------------

(defun document-of-buffer (buffer)
  "BUFFER 的正文，当成一串文档对象：相邻的字符并成一个字符串，行与行之间是
`(:LINE)`，其余 item（公式、富文本、图片）就是对象本身。

这是 INSERT-DOCUMENT 吃的那个序列（界面层），也是写 .eik 的第一步（第二步是
DOCUMENT-FORM，把对象变成可读的形式）。

**规范的**：同一份正文只有一种分法（字符尽量并成一段），所以拿它比改动是可靠的
（见 BUFFER-MODIFIED-P）。"
  (let ((text (eikonal.cluffer:buffer (edit:point buffer)))
        (document '())
        (run '()))
    (flet ((flush-run ()
             (when run
               (push (coerce (nreverse run) 'string) document)
               (setf run '()))))
      (loop for index from 0 below (eikonal.cluffer:line-count text)
            for line = (eikonal.cluffer:find-line text index)
            do (when (plusp index)
                 (flush-run)
                 (push '(:line) document))
               (loop for item across (eikonal.cluffer:items line)
                     do (if (characterp item)
                            (push item run)
                            (progn (flush-run) (push item document)))))
      (flush-run))
    (nreverse document)))

;;; ---------------------------------------------------------------------------
;;; 对象 ↔ 可读形式
;;; ---------------------------------------------------------------------------
;;;
;;; 字符、数字、字符串、符号这些普通数据写出去读回来就是它自己，不用管；**别的对象
;;; 要扩展自己登记**（公式、富文本、图片）。标签（那个关键字）由扩展自己挑 —— 它就是
;;; 写与读两边的那根绳，所以两边的方法最好写在一起。

(defgeneric document-object-form (object)
  (:documentation
   "OBJECT 写进 .eik 的形式：一个 `(:OBJECT 标签 …)` 表。
标签与后面那些东西由这个类的 DOCUMENT-OBJECT-FROM-FORM 方法认。")
  (:method ((object t))
    (error "不知道怎么把 ~s 写进 .eik（~a 类的对象）。给它的类加一个 DOCUMENT-OBJECT-FORM ~
            方法把写出去的形式定下来，再加一个 DOCUMENT-OBJECT-FROM-FORM 方法认这个标签。"
           object (class-name (class-of object)))))

(defgeneric document-object-from-form (tag &rest payload)
  (:documentation
   "TAG 与 PAYLOAD（表里 TAG 后面那些东西）还原成一个对象。
没人认这个标签就报错 —— 一般是因为对应的扩展没加载。")
  (:method (tag &rest payload)
    (declare (ignore payload))
    (error "eikonal 文档里有个认不出来的对象标签：~s。是不是少加载了对应的扩展？" tag)))

(defun document-plain-value-p (value)
  "VALUE 是不是「写出去再读回来还是它自己」的普通数据：数、字符串、字符、符号、
路径名，以及由它们搭起来的表与向量。

属性的值（富文本的 :INK、:TEXT-STYLE 之类）先过这一关：是普通数据就直接写，不是才
交给 DOCUMENT-OBJECT-FORM。"
  (typecase value
    ((or number string character symbol pathname) t)
    (cons (and (document-plain-value-p (car value))
               (document-plain-value-p (cdr value))))
    (vector (every #'document-plain-value-p value))
    (t nil)))

(defun document-value-form (value)
  "属性的值 → 可读形式：普通数据原样，其余走 DOCUMENT-OBJECT-FORM。

**一处要留神**：普通数据里若有个表正好以 `:OBJECT` 开头，读回来会被当成对象（见
DOCUMENT-VALUE-OBJECT）。属性值写成这样是自找麻烦，别这么写。"
  (if (document-plain-value-p value) value (document-object-form value)))

(defun document-value-object (form)
  "DOCUMENT-VALUE-FORM 的逆：`(:OBJECT …)` 交回 DOCUMENT-OBJECT-FROM-FORM，
普通数据原样。"
  (if (and (consp form) (eq (first form) :object))
      (apply #'document-object-from-form (second form) (cddr form))
      form))

;;; ---------------------------------------------------------------------------
;;; 文档 ↔ 可读形式
;;; ---------------------------------------------------------------------------

(defun document-form (document)
  "文档里的每个对象都换成可读形式（DOCUMENT-OF-BUFFER 的逆的一半，见
WRITE-DOCUMENT-TO-STREAM）。字符串与 `(:LINE)` 原样。"
  (mapcar (lambda (element)
            (if (or (stringp element) (equal element '(:line)))
                element
                (document-object-form element)))
          document))

(defun document-from-form (form)
  "把可读的 S 表达式还原成文档（一串文档对象，交给 INSERT-DOCUMENT）。

不认识的元素与没登记过的对象标签都报错 —— 一份读不回来的文档，硬塞进缓冲区只会让人
以为读成功了。"
  (mapcar (lambda (element)
            (cond ((stringp element) element)
                  ((equal element '(:line)) element)
                  ((and (consp element) (eq (first element) :object))
                   (apply #'document-object-from-form (second element) (cddr element)))
                  (t (error "eikonal 文档里不认识的元素：~s" element))))
          form))

;;; ---------------------------------------------------------------------------
;;; 流
;;; ---------------------------------------------------------------------------

(defparameter +document-version+ 1
  "这份编辑器写得出、也读得回来的 .eik 版本。格式变了就加一，读的一侧比它大的都拒收。")

(defparameter +document-package+ '#:cl-user
  "写 .eik 与读 .eik 时绑的 `*PACKAGE*`（理由见文件头那段）。

**两边必须是同一个**：一边写、一边读，靠它把没限定包名的符号拢在同一个地方。")

(defun write-document-to-stream (buffer stream)
  "把 BUFFER 的正文写成 eikonal 文档（.eik）流出去：一个带版本头的 S 表达式。"
  (let ((*package* (find-package +document-package+))
        (*print-readably* t)
        (*print-pretty* t)
        (*print-case* :downcase)
        (*print-circle* t))
    (format stream ";;; eikonal 文档（.eik）：一串 Lisp 对象，读进缓冲区就是正文。~%")
    (write (list :eikonal-document
                 :version +document-version+
                 :document (document-form (document-of-buffer buffer)))
           :stream stream)
    (terpri stream)))

(defun read-document-from-stream (stream)
  "从 STREAM 读一份 eikonal 文档，返回它的文档对象序列（交给 INSERT-DOCUMENT）。

读之前把 `*READ-EVAL*` 绑成 NIL：文件里的 `#.` 不会被执行。文件不是 eikonal 文档、
版本比认识的还新、或者元素/对象标签不认识，都报错（消息里指名道姓）。"
  (let ((*read-eval* nil)
        (*package* (find-package +document-package+)))
    (let ((form (read stream nil :eof)))
      (when (eq form :eof)
        (error "这个文件是空的：里面没有 eikonal 文档。"))
      (unless (and (consp form) (eq (first form) :eikonal-document))
        (error "这不是 eikonal 文档（开头该是 :EIKONAL-DOCUMENT）：~s" form))
      (let ((version (getf (rest form) :version)))
        (unless (integerp version)
          (error "这份 eikonal 文档没写版本号：~s" form))
        (when (> version +document-version+)
          (error "这份 eikonal 文档的版本是 ~a，比这个编辑器认识的（~a）新。"
                 version +document-version+)))
      (let ((document (getf (rest form) :document)))
        (unless (listp document)
          (error "eikonal 文档的 :DOCUMENT 该是一串对象：~s" document))
        (document-from-form document)))))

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
