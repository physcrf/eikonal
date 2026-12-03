;;; hyperlink 对象：纯数据。
;;;
;;; HYPERLINK-OBJECT 只有 label / url / title 三个槽；窗口的命中、选中、编辑
;;; 草稿与导航历史都不在这里（见 HYPERLINK-COMMANDS.LISP），所以同一份文档在
;;; 两个窗格里可以各有各的「当前链接」。
;;;
;;; HX1 起序列化写真正的构造名 `(eikonal.hyperlink:hyperlink ...)`（MAKE-HYPERLINK
;;; 的短别名）；旧 `eikonal.link` 包/构造器不再存在，也没有兼容 shim。
(cl:in-package #:eikonal.hyperlink)

(defclass hyperlink-object ()
  ((label :initarg :label :initform "" :reader hyperlink-label
          :documentation "显示文字。")
   (url :initarg :url :initform "" :reader hyperlink-url
        :documentation "目标 URL。")
   (title :initarg :title :initform nil :reader hyperlink-title
          :documentation "可选的标题/提示；NIL 表示没有。"))
  (:documentation
   "A URI hyperlink as a document object: visible LABEL, target URL, optional TITLE."))

(defun make-hyperlink (label url &key title)
  "A HYPERLINK-OBJECT with LABEL pointing at URL."
  (check-type label string)
  (check-type url string)
  (make-instance 'hyperlink-object :label label :url url :title title))

(defun hyperlink (label url &key title)
  "MAKE-HYPERLINK 的短别名：`.eikon` 页面与文档里写链接对象用这个。

`MAKE-HYPERLINK` 仍是 Lisp 构造器，但不再是页面操作符：旧页面写 `make-hyperlink` 会得到占位，
读入时打一次退役告警；迁移脚本见 `tools/migrate-page-dialect.py`。
"
  (make-hyperlink label url :title title))

(defun hyperlink-object-p (object)
  "OBJECT 是超链接对象吗？"
  (typep object 'hyperlink-object))

(defmethod print-object ((object hyperlink-object) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~s -> ~s~@[ (~s)~]"
            (hyperlink-label object)
            (hyperlink-url object)
            (hyperlink-title object))))

(defmethod make-load-form ((object hyperlink-object) &optional environment)
  (declare (ignore environment))
  `(eikonal.hyperlink:hyperlink ,(hyperlink-label object)
                               ,(hyperlink-url object)
                               ,@(when (hyperlink-title object)
                                   `(:title ,(hyperlink-title object)))))

(defun edit-hyperlink (object &key label url (title nil title-p))
  "改 HYPERLINK-OBJECT 的字段；只改给了的（TITLE 给 NIL 也能清空）。返回 OBJECT。"
  (when label (setf (slot-value object 'label) label))
  (when url (setf (slot-value object 'url) url))
  (when title-p (setf (slot-value object 'title) title))
  object)

(defun make-hyperlink-node (label url &key title attributes)
  "An INLINE-OBJECT node holding a HYPERLINK-OBJECT."
  (doc:make-inline-object (make-hyperlink label url :title title)
                          :attributes attributes))

;;; ---------------------------------------------------------------------------
;;; document 协议：kind、纯文本、可打开目标
;;; ---------------------------------------------------------------------------

(defmethod doc:document-object-kind ((object hyperlink-object))
  :link)

(defmethod doc:document-object-link-target ((object hyperlink-object))
  "链接对象的可打开目标就是它的 URL；核心不加载 hyperlink 包也能问。"
  (hyperlink-url object))

(defmethod doc:document-object-plain-text ((object hyperlink-object))
  "链接在纯文本投影里贡献它的 label（复制/搜索都看得见）。"
  (hyperlink-label object))

;;; :LINK 不是核心内置 kind：hyperlink 包（core 组件）加载时登记。
(doc:register-document-object-kind :link :package "eikonal.hyperlink"
                                   :capability :inline.link
                                   :documentation "超链接对象：target 与显示文本，按 :inline.link 能力渲染。")

(defun markdown-link-resolver (payload context)
  "Inline resolver for Markdown links; returns a HYPERLINK-OBJECT."
  (declare (ignore context))
  (make-hyperlink (getf payload :label) (getf payload :url)))

(doc:register-inline-resolver :link #'markdown-link-resolver)

;;; `.eikon` 页面构造器登记（EF1 §3.6）。provider 由符号所在包推导，
;;; 因此写 `eikonal.hyperlink:hyperlink`、requires 写 eikonal.hyperlink。
;;; 旧的 MAKE-HYPERLINK 只是 Lisp 构造器，不再登记为页面操作符。
(eikonal.page:define-page-operator 'hyperlink
                                   :provider :eikonal.hyperlink
                                   :documentation "造一个 URI 超链接对象。")
