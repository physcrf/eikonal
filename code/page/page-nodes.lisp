;;; 页面 codec 的节点侧（UD2）：页面元素 ↔ 节点的规范映射。
;;;
;;; 这一节从 FILE-IO-PAGE.LISP 拆出来，只是为了文件大小棘轮；语义与那里同属页面
;;; codec。CL 里函数调用在运行时解析，所以 FRAGMENT-DOCUMENT-ELEMENTS 在另一个文件里
;;; 引用这里的 DOCUMENT-NODE-PAGE-ELEMENTS 没有问题。
(cl:in-package #:eikonal.page)

;;; ---------------------------------------------------------------------------
;;; UD2：页面元素 ↔ 节点的规范映射
;;; ---------------------------------------------------------------------------
;;;
;;; 以前这条映射有两个入口：核心的 `DOC:MAKE-NODE-FROM-ELEMENT`（字符串 / :LINE /
;;; 对象）和 eikon 包的 `EIKON-NODE-FROM-ELEMENT`（多认块）。于是「读页面」在 tree
;;; 后端和 buffer 后端可以给出不同的节点序列。现在的规范路径是下面这一套：
;;;
;;;   页面元素 --DOCUMENT-NODE-FROM-PAGE-ELEMENT--> 节点
;;;   节点     --DOCUMENT-NODE-PAGE-ELEMENTS------> 页面元素
;;;
;;; `eikonal.eikon` 的 codec 直接调它们；`.eikon` 的 reader/writer、scratch 的存盘、
;;; 页面形状审计都走同一条路。核心仍保留 `DOC:MAKE-NODE-FROM-ELEMENT` 作为
;;; **不认块的兼容入口**（`document-from-elements` 还在用）；新代码不要用它。

(define-condition document-page-incompatible (eikonal.error)
  ((document :initarg :document :initform nil
             :reader document-page-incompatible-document)
   (elements :initarg :elements :initform nil
             :reader document-page-incompatible-elements))
  (:report
   (lambda (condition stream)
     (format stream
             "这一页有块元素（:BLOCK），~a 这种存储装不下；请用 tree 页面（C-x C-f 打开 .eikon）~@
              或先把块摊平。"
             (type-of (document-page-incompatible-document condition)))))
  (:documentation
   "页面里有块，而目标存储只支持文本 run / 换行（text-buffer、text-document）。"))

(defgeneric document-block-capable-p (document)
  (:documentation
   "DOCUMENT 这种存储能不能放块节点。

  * `tree-document` / `simple-document`：能，块就是一等的节点；
  * `text-document`（含 `text-buffer`）：不能 —— 它的行索引只认识文本 run 与换行，
    块进去会让行/列定位失准。

这是**能力**，不是「这个 document 现在有没有块」。页面 codec 用它明确拒绝一种后端
装不下的页面，而不是让界面在插入时才报一句没有恢复项的错。")
  (:method ((document t))
    (declare (ignore document))
    t))

(defun page-elements-with-blocks-p (elements)
  "ELEMENTS 里有块页面元素吗？（只看顶层；嵌套块由外层的块带着。）"
  (some #'block-page-element-p elements))

(defun document-accepts-page-elements-p (document elements)
  "DOCUMENT 能不能装下 elements？只有「存储不支持块 + 页面有块」这一条会答 NIL。"
  (or (document-block-capable-p document)
      (not (page-elements-with-blocks-p elements))))

(defun ensure-document-accepts-page-elements (document elements)
  "装不下时发出 DOCUMENT-PAGE-INCOMPATIBLE；装得下原样返回 ELEMENTS。"
  (unless (document-accepts-page-elements-p document elements)
    (error 'document-page-incompatible :document document :elements elements))
  elements)

(defun document-node-from-page-element (element)
  "一个页面元素 → 节点；读 `.eikon` 的唯一入口。

  字符串     → text-run（空串不成节点）
  :LINE      → line-break
  块页面元素 → block（children 递归）
  其余       → inline-object"
  (cond
    ;; PF2: a styled run is written as its node constructor; eval answers the
    ;; node, which is already the page element's most specific form.
    ((typep element 'doc:text-run) element)
    ((typep element 'doc:line-break) element)
    ((stringp element)
     (unless (zerop (length element))
       (doc:make-text-run element)))
    ((eq element :line)
     (doc:make-line-break))
    ((block-page-element-p element)
     (doc:make-block (getf (rest element) :kind)
                     (document-nodes-from-page-elements
                      (getf (rest element) :children))
                     :attributes (getf (rest element) :attributes)))
    (t
     (doc:make-inline-object element))))

(defun document-nodes-from-page-elements (elements)
  "页面元素序列 → 节点序列（去掉空串产生的 NIL）。"
  (remove nil (mapcar #'document-node-from-page-element elements)))

(defun document-from-page (page)
  "一个页面（`EIKONAL.BASE:DOCUMENT`）→ 节点即存储的 SIMPLE-DOCUMENT。

页面没有注解（属性在扩展对象里），所以这里只给节点；具体格式包在自己的 document
子类上补路径/只读/格式，见 `eikonal.eikon`。"
  (let ((document
          (doc:make-simple-document
           :nodes (document-nodes-from-page-elements (document-elements page)))))
    (dolist (annotation (document-annotations page))
      (doc:document-add-annotation document annotation))
    document))

(defun document-block-child-elements (node)
  "块内部节点的页面元素：没有注解位置，文本直接成字符串。"
  (case (doc:node-kind node)
    (:text
     (let ((text (doc:node-text node)))
       (cond ((zerop (length text)) '())
             ((doc:node-attributes node) (list node))
             (t (list text)))))
    (:line-break '(:line))
    (:inline-object (list (doc:node-object node)))
    (:block
     (list (make-block-page
            (doc:node-block-kind node)
            (loop for child in (doc:node-children node)
                  append (document-block-child-elements child))
            :attributes (doc:node-attributes node))))
    (t (error "写不进 .eikon 的节点类型：~s。" (doc:node-kind node)))))

(defun document-node-page-elements (node index annotations)
  "顶层节点 NODE 的页面元素；INDEX 是它在 document 里的下标（注解按它寻址）。

这是**唯一**的节点 → 页面元素分派：`.eikon` 存盘、scratch 存盘、形状投影都用它。
块内部不再有注解位置（注解按顶层节点寻址），所以块的孩子交给
DOCUMENT-BLOCK-CHILD-ELEMENTS。"
  (case (doc:node-kind node)
    (:text (text-run-elements node index annotations))
    (:line-break '(:line))
    (:inline-object (list (doc:node-object node)))
    (:block
     (list (make-block-page
            (doc:node-block-kind node)
            (loop for child in (doc:node-children node)
                  append (document-block-child-elements child))
            :attributes (doc:node-attributes node))))
    (t (error "写不进 .eikon 的节点类型：~s。" (doc:node-kind node)))))

(defun document-page-elements (document)
  "DOCUMENT 的页面元素序列（存储无关的规范投影）。

与 `FRAGMENT-DOCUMENT-ELEMENTS` 同一条分派，只是吃整个 document；tree 的块与
buffer 的纯文本因此写出同一种形状。"
  (let ((annotations (doc:document-annotations document)))
    (loop for node in (coerce (doc:document-nodes document) 'list)
          for index from 0
          append (document-node-page-elements node index annotations))))

(defun document-page-form (document)
  "DOCUMENT 的页面形式 `(DOCUMENT 元素…)`（写盘与「改没改」比较用）。"
  (document-form (document-page-elements document)))
