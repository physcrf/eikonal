;;; eik-document / eik-mode：`.eik` 页面以 document tree 为内容真相。
;;;
;;; Phase D 的 tree backend：`EIK-DOCUMENT` 包 `SIMPLE-DOCUMENT`，保存路径、只读 header
;;; 与「落盘那份」的页面形式。打开 `.eik` 是 `LOAD-DOCUMENT`（跑页面）→ 页面元素 →
;;; 节点；保存是节点 → 页面元素 → `.eik`。Cluffer 不再参与 `.eik` 的内容。
;;;
;;; 页面 v2 的块元素是 `(:block :kind KIND :children (元素…) :attributes PLIST)`，由
;;; `MAKE-BLOCK-PAGE` 写进文件；v1 的 flat 页面照读。
(cl:in-package #:eikonal.base)

;;; ---------------------------------------------------------------------------
;;; 页面元素 ↔ 节点
;;; ---------------------------------------------------------------------------

(defun eik-node-from-element (element)
  "一个 `.eik` 页面元素 → document 节点。

字符串成 text-run，`:LINE` 成 line-break，块页面元素成 block（递归），其余是行内对象。
空字符串不产生节点（没有内容、也没有内部缝隙）。"
  (cond
    ((stringp element)
     (unless (zerop (length element))
       (doc:make-text-run element)))
    ((eq element :line)
     (doc:make-line-break))
    ((block-page-element-p element)
     (doc:make-block
      (getf (rest element) :kind)
      (remove nil
              (mapcar #'eik-node-from-element
                      (getf (rest element) :children)))
      :attributes (getf (rest element) :attributes)))
    (t
     (doc:make-inline-object element))))

(defun eik-block-child-elements (node)
  "块内部子节点的页面元素。块内部没有注解位置（注解按顶层节点寻址），所以文本直接
写成字符串；行内对象仍走对象形式。"
  (case (doc:node-kind node)
    (:text
     (let ((text (doc:node-text node)))
       (if (zerop (length text)) '() (list text))))
    (:line-break '(:line))
    (:inline-object (list (doc:node-object node)))
    (:block
     (list (make-block-page
            (doc:node-block-kind node)
            (loop for child in (doc:node-children node)
                  append (eik-block-child-elements child))
            :attributes (doc:node-attributes node))))
    (t (error "写不进 .eik 的节点类型：~s。" (doc:node-kind node)))))

(defun eik-node-elements (node index annotations)
  "顶层节点 NODE 的页面元素；INDEX 是它在 document 里的下标（注解按它寻址）。"
  (case (doc:node-kind node)
    (:text (%text-run-elements node index annotations))
    (:line-break '(:line))
    (:inline-object (list (doc:node-object node)))
    (:block
     (list (make-block-page
            (doc:node-block-kind node)
            (loop for child in (doc:node-children node)
                  append (eik-block-child-elements child))
            :attributes (doc:node-attributes node))))
    (t (error "写不进 .eik 的节点类型：~s。" (doc:node-kind node)))))

(defun eik-document-elements (document)
  "DOCUMENT 作为 `.eik` 页面元素序列。

没有块时走 `FRAGMENT-DOCUMENT-ELEMENTS`，保留富文本 :PRESENTATION 合回对象的逻辑；
有块时按顶层节点递归，块内部文本没有注解位置，直接成字符串。"
  (let ((nodes (doc:document-nodes document)))
    (if (some (lambda (node) (eq (doc:node-kind node) :block)) nodes)
        (let ((annotations (doc:document-annotations document)))
          (loop for node in nodes
                for index from 0
                append (eik-node-elements node index annotations)))
        (fragment-document-elements (doc:document-fragment document)))))

(defun eik-document-form (document)
  "DOCUMENT 的页面形式 `(eikonal.base:document 元素…)`；比较/写盘都用它。"
  (document-form (eik-document-elements document)))

;;; ---------------------------------------------------------------------------
;;; EIK-DOCUMENT
;;; ---------------------------------------------------------------------------

(defclass eik-document (doc:simple-document)
  ((%path :initarg :path :initform nil :accessor eik-document-path)
   (%read-only-p :initarg :read-only :initform nil
                 :accessor eik-document-read-only-p)
   ;; 落盘时的页面形式；EQUAL 比较它来判断「改没改」。
   (%saved-form :initform nil :accessor eik-document-saved-form))
  (:documentation
   "`.eik` 的内容真相：SIMPLE-DOCUMENT 的节点/事务/撤销，加上文件路径、只读 header 和
落盘快照。"))

(defun make-eik-document (&key nodes annotations path read-only)
  "造一个 EIK-DOCUMENT；NODES 已经按 document 节点序列给好。"
  (make-instance 'eik-document
                 :nodes (coerce nodes 'vector)
                 :annotations annotations
                 :path path
                 :read-only read-only))

(defun eik-document-from-page (page &key path)
  "页面 → EIK-DOCUMENT；保留页面的只读 header。"
  (let ((document (make-eik-document
                   :nodes (remove nil
                                  (mapcar #'eik-node-from-element
                                          (document-elements page)))
                   :path path
                   :read-only (document-read-only-p page))))
    (setf (eik-document-saved-form document) (eik-document-form document))
    document))

(defun eik-document-load (path)
  "载入 PATH 上的 `.eik` 页面，返回 EIK-DOCUMENT（页面里的对象原样保留）。"
  (eik-document-from-page (load-document path) :path path))

(defun eik-document-modified-p (document)
  "DOCUMENT 的页面形式是否与落盘那份不同。"
  (not (equal (eik-document-form document)
              (eik-document-saved-form document))))

;;; ---------------------------------------------------------------------------
;;; 写盘
;;; ---------------------------------------------------------------------------

(defun write-eik-document-to-stream (document stream)
  "把 DOCUMENT 写成一个 `.eik` 页面（版本 2；只读 header 跟着走）。"
  (let ((*package* (find-package '#:cl-user))
        (*print-readably* t)
        (*print-pretty* t)
        (*print-case* :downcase)
        (*print-circle* t))
    (format stream ";;; eikonal-version: ~d~%" +document-format-version+)
    (when (and (typep document 'eik-document)
               (eik-document-read-only-p document))
      (format stream "~a~%" +document-read-only-header+))
    (format stream ";;; eikonal 文档（.eik）：一个页面。~%")
    (format stream ";;; 载入它就是跑它 —— (load \"…\") 或 load-document-from-stream ~
                    拿到 (eikonal.base:document …) 那个对象。~%")
    (write (eik-document-form document) :stream stream)
    (terpri stream)
    document))

(defun %eik-temporary-path (path)
  (merge-pathnames
   (format nil ".~a.save-~d-~d.tmp"
           (or (pathname-name path) "eik-document")
           (get-universal-time)
           (random 1000000))
   (uiop:pathname-directory-pathname path)))

(defun eik-document-save (document &optional path)
  "把 DOCUMENT 原子地写回 PATH（缺省用它自己的路径），更新路径与落盘快照。"
  (let* ((path (or path (and (typep document 'eik-document)
                            (eik-document-path document))))
         (temporary (and path (%eik-temporary-path path))))
    (unless path
      (error "这个 eik document 没有保存路径。"))
    (handler-case
        (progn
          (with-open-file (out temporary :direction :output
                                          :if-exists :supersede
                                          :if-does-not-exist :create
                                          :external-format :utf-8)
            (write-eik-document-to-stream document out))
          (uiop:rename-file-overwriting-target temporary path))
      (error (condition)
        (ignore-errors (delete-file temporary))
        (error condition)))
    (setf (eik-document-path document) (pathname path)
          (eik-document-saved-form document) (eik-document-form document))
    path))

;;; ---------------------------------------------------------------------------
;;; eik-mode
;;; ---------------------------------------------------------------------------

(define-mode eik-mode
    (:description "eikonal document"
     :lighter "EIK")
  nil)

(defmethod mode-document-capabilities ((mode eik-mode))
  (declare (ignore mode))
  '(:text.edit
    :inline.link
    :inline.image
    :inline.object
    :object.edit
    :block.heading
    :block.list
    :block.quote
    :block.code
    :block.table
    :block.edit
    :selection
    :copy))

(defmethod mode-parse-document ((mode eik-mode) source &key path)
  (declare (ignore mode))
  (let ((*load-pathname* path)
        (*default-pathname-defaults*
          (if path
              (uiop:pathname-directory-pathname path)
              *default-pathname-defaults*)))
    (with-input-from-string (stream source)
      (eik-document-from-page (load-document-from-stream stream) :path path))))

(defmethod mode-serialize-document ((mode eik-mode) document &key path)
  (declare (ignore mode path))
  (with-output-to-string (stream)
    (write-eik-document-to-stream document stream)))

(define-file-type ("eik") eik-mode)
