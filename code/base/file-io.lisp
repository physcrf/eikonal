;;; 2026-11-02 LF1：本文件是拆分后的入口；页面编解码见 FILE-IO-PAGE.LISP，
;;; 顶层形式扫描与缺包占位见 FILE-IO-SCAN.LISP / FILE-IO-FOREIGN.LISP，
;;; 读与写见 FILE-IO-READ.LISP / FILE-IO-WRITE.LISP。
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

(defgeneric buffer-text (buffer)
  (:documentation
   "BUFFER 的全部正文，一个字符串。行与行之间补上换行 —— cluffer 的一行不含换行符。

行内的对象（公式、富文本）在 Cluffer 路径里是它们 PRINT 出来的样子
（`#<FORMULA …>`），只是给人看的近似；document 路径给的是退化纯文本
（对象不参与）。要原样保住它们，存成 .eik（见 DOCUMENT-OF-BUFFER）。"))

(defmethod buffer-text ((buffer buffer))
  (let ((text (eikonal.cluffer:buffer (edit:point buffer))))
    (with-output-to-string (s)
      (loop for index from 0 below (eikonal.cluffer:line-count text)
            for line = (eikonal.cluffer:find-line text index)
            do (when (plusp index) (write-char #\Newline s))
               (loop for item across (eikonal.cluffer:items line)
                     do (format s "~a" item))))))

(defmethod buffer-text ((document doc:document))
  "document 是存储时的正文：纯文本路径直接取退化 document 的纯文本。"
  (doc:document-plain-text document))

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

