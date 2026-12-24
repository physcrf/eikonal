;;; 页面对象：页面元素序列 + 只读标志（PB1 Phase C，从 file-io.lisp 移出）。
(cl:in-package #:eikonal.page)

(defclass document ()
  ((%elements :initarg :elements :reader document-elements)
   (%read-only-p :initform nil :accessor document-read-only-p)
   ;; Preamble/header fields (e.g. :functions/:helpers) may contain symbols from
   ;; placeholder packages when a provider is missing; such a page opens read-only.
   (%field-placeholders-p :initform nil :accessor document-field-placeholders-p)
   (%fields :initform nil :accessor document-fields)
   ;; PF1.3/1.2：导言之外的三个数据段，按文件顺序保留。
   ;; DEFINITIONS 是 ((NAME . VALUE)…)；PAGEDATA 是 ((NAME FORMAT BYTES)…)。
   (%definitions :initform nil :accessor document-definitions)
   (%pagedata :initform nil :accessor document-pagedata)
   ;; PF2 G2: the optional (annotations …) section, in document order (newest
   ;; first, the order DOCUMENT-ANNOTATIONS uses).
   (%annotations :initform nil :accessor document-annotations))
  (:documentation "一个页面：一串文档对象（字符串、`:LINE`、块页面元素、行内对象）。

`.eikon` 文件跑完给出的就是它（见 LOAD-DOCUMENT-FROM-STREAM），插进缓冲区那一步交给
界面的 INSERT-DOCUMENT（吃的是 DOCUMENT-ELEMENTS）。
（PF1.5 起 eikonal-use 退役，正文命名空间由 preamble 的 :requires 推导。）"))

(defun document (&rest elements)
  "造一个页面。

**这是 `.eikon` 文件里那个形式的名字**：文件内容就是 `(document 元素…)`，
所以载入文件得到的正是这里造出来的对象。类名与方法同名是有意的（CL 里类与函数是两个
命名空间）：写文件时看见的就是这个函数，看到它的名字就知道文件跑完会得到什么。"
  (make-instance 'document
                 :elements (normalize-page-elements elements)))

(defvar *page-element-normalizers* '()
  "Page-element normalizers, run by `DOCUMENT` before the page is built.

Each normalizer is a function taking the top-level page elements and returning
the elements to keep (possibly with missing identity attributes filled in).
Signalling an error aborts the page form: `EVAL-PAGE-FORM` turns that into a
placeholder, which is how an invalid .eikon page opens read-only instead of
silently repairing itself.
")

(defun register-page-element-normalizer (normalizer)
  "Register NORMALIZER (a function designator) for every `DOCUMENT` page.

Registering the same designator twice is a no-op; this matters because packages
may be reloaded in a live image."
  (check-type normalizer (or symbol function))
  (pushnew normalizer *page-element-normalizers* :test #'eq)
  normalizer)

(defun unregister-page-element-normalizer (normalizer)
  "Remove NORMALIZER; answer true when it was registered."
  (let ((present (member normalizer *page-element-normalizers* :test #'eq)))
    (setf *page-element-normalizers*
          (remove normalizer *page-element-normalizers* :test #'eq))
    (not (null present))))

(defun normalize-page-elements (elements)
  "Run all registered page-element normalizers, in registration order.

Normalizers may return a new element list (for example to fill missing
code-cell ids).  They may signal an error; the page operator catches it and the
whole page form becomes a placeholder."
  (let ((elements elements))
    (dolist (normalizer (reverse *page-element-normalizers*) elements)
      (setf elements (funcall normalizer elements)))))

(defmethod print-object ((object document) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~a 个元素" (length (document-elements object)))))
