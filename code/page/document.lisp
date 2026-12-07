;;; 页面对象：页面元素序列 + 只读标志（PB1 Phase C，从 file-io.lisp 移出）。
(cl:in-package #:eikonal.page)

(defclass document ()
  ((%elements :initarg :elements :reader document-elements)
   (%read-only-p :initform nil :accessor document-read-only-p)
   (%use :initform nil :accessor document-use)
   (%fields :initform nil :accessor document-fields)
   ;; PF1.3/1.2：导言之外的三个数据段，按文件顺序保留。
   ;; DEFINITIONS 是 ((NAME . VALUE)…)；PAGEDATA 是 ((NAME FORMAT BYTES)…)。
   (%definitions :initform nil :accessor document-definitions)
   (%pagedata :initform nil :accessor document-pagedata))
  (:documentation "一个页面：一串文档对象（字符串、`:LINE`、块页面元素、行内对象）。

`.eikon` 文件跑完给出的就是它（见 LOAD-DOCUMENT-FROM-STREAM），插进缓冲区那一步交给
界面的 INSERT-DOCUMENT（吃的是 DOCUMENT-ELEMENTS）。%USE 记录页头的 eikonal-use
（有序包名表），保存时据此写短名并保留 import 头。"))

(defun make-document-page (&rest elements)
  "`DOCUMENT` 的公共别名：包（eikon）造页面时不必和核心的 DOCUMENT 类同名。"
  (apply #'document elements))

(defun document (&rest elements)
  "造一个页面。

**这是 `.eikon` 文件里那个形式的名字**：文件内容就是 `(eikonal.base:document 元素…)`，
所以载入文件得到的正是这里造出来的对象。类名与方法同名是有意的（CL 里类与函数是两个
命名空间）：写文件时看见的就是这个函数，看到它的名字就知道文件跑完会得到什么。"
  (make-instance 'document :elements elements))

(defmethod print-object ((object document) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~a 个元素" (length (document-elements object)))))

