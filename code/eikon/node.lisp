;;; 页面元素 ↔ 节点，以及 `.eikon` 的嵌入文档对象。
;;;
;;; 页面 codec 原本在核心的 `code/base/eik-document.lisp`；P2.6 把它搬到这里：
;;; 核心只留通用的 tree document 基类与格式注册表，具体元素语义属于 eikon 包。
;;; 嵌入文档第一版按**引用**保存 path/title：不内联页面，不在保存时同步内容。
(cl:in-package #:eikonal.eikon)

;;; ---------------------------------------------------------------------------
;;; 嵌入文档对象
;;; ---------------------------------------------------------------------------

(defclass embedded-document-object ()
  ((%path :initarg :path :reader embedded-document-path
          :documentation "相对/绝对路径；保存时原样写回，不改成绝对路径。")
   (%title :initarg :title :initform nil :accessor embedded-document-title
           :documentation "显示用的标题；没有就用文件名。")
   (%read-only-p :initarg :read-only :initform t
                 :reader embedded-document-read-only-p
                 :documentation "第一版嵌入文档只读预览。")
   (%resolved :initform nil :reader embedded-document-resolved-path
              :documentation "创建时按 *DEFAULT-PATHNAME-DEFAULTS* 解出的路径。"))
  (:documentation
   "一个嵌入文档引用：页面里保存 path/title，显示只读预览，C-c C-o 打开。

它不是整页快照：保存只写引用；M-x eikon-import-document 才把内容铺平插入。"))

(defun embedded-document-object-p (object)
  (typep object 'embedded-document-object))

(defun make-embedded-document (&key path title (read-only t))
  "造一个嵌入文档引用；PATH 相对于当前文档目录（载入时绑定）。"
  (unless path
    (error "嵌入文档需要 :path。"))
  (let ((instance (make-instance 'embedded-document-object
                                 :path path :title title
                                 :read-only read-only)))
    (setf (slot-value instance '%resolved)
          (merge-pathnames (pathname path) *default-pathname-defaults*))
    instance))

(defun embedded-document (&key path title (read-only t))
  "MAKE-EMBEDDED-DOCUMENT 的短别名：`.eikon` 页面与文档里写嵌入文档用这个。

`MAKE-EMBEDDED-DOCUMENT` 仍是 Lisp 构造器，但不再是页面操作符：旧页面写 `make-embedded-document` 会得到占位，
读入时打一次退役告警；迁移脚本见 `tools/migrate-page-dialect.py`。
"
  (make-embedded-document :path path :title title :read-only read-only))

(defun embedded-document-label (object)
  (or (embedded-document-title object)
      (file-namestring (embedded-document-path object))))

(defun embedded-document-missing-p (object)
  (not (probe-file (embedded-document-resolved-path object))))

(defmethod print-object ((object embedded-document-object) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~s~@[ (~a)~]"
            (embedded-document-path object)
            (embedded-document-title object))))

;;; ---------------------------------------------------------------------------
;;; 行内对象协议
;;; ---------------------------------------------------------------------------

(defmethod api:document-object-kind ((object embedded-document-object))
  :embedded-document)

(defmethod api:document-object-plain-text ((object embedded-document-object))
  (format nil "[document: ~a]" (embedded-document-label object)))

(defmethod api:inline-object-p ((object embedded-document-object))
  t)

(defmethod api:inline-object-metrics ((object embedded-document-object) stream)
  (declare (ignore object stream))
  (values 220 16 4))

(defun embedded-document-ink ()
  (or (ignore-errors (api:theme-face-ink :link :foreground nil))
      (clim:make-rgb-color 0.20 0.35 0.75)))

(defmethod api:draw-inline-object ((object embedded-document-object)
                                   stream x y ascent)
  "画一个只读引用框：文件名/标题、路径与缺失提示。"
  (declare (ignore ascent))
  (let* ((style (clim:medium-text-style stream))
         (label (format nil "▶ ~a" (embedded-document-label object)))
         (path (namestring (embedded-document-path object)))
         (missing (embedded-document-missing-p object))
         (ink (if missing
                  (clim:make-rgb-color 0.75 0.25 0.20)
                  (embedded-document-ink))))
    (clim:draw-rectangle* stream (- x 2) (- y 13) (+ x 218) (+ y 6)
                          :filled nil :ink ink)
    (clim:with-drawing-options (stream :ink ink :text-style style)
      (clim:draw-text* stream label (+ x 4) (- y 8))
      (clim:draw-text* stream path (+ x 12) (+ y 2)
                       :ink (clim:make-rgb-color 0.45 0.45 0.45)))
    (when missing
      (clim:draw-text* stream "（缺文件）" (+ x 150) (- y 8) :ink ink))))

(defmethod api:insert-document-object (buffer cursor
                                       (object embedded-document-object))
  "嵌入文档是一个 buffer item；插入/复制/删除时按一个整体移动。"
  (api:insert-nodes-at-cursor buffer cursor (list (api:make-inline-object object)))
  :object)

(defmethod make-load-form ((object embedded-document-object) &optional environment)
  (declare (ignore environment))
  `(embedded-document
    :path ,(api:document-value-form (embedded-document-path object))
    :title ,(api:document-value-form (embedded-document-title object))
    :read-only ,(api:document-value-form (embedded-document-read-only-p object))))

;;; 核心的对象种类表是数据；eikon 包加载时登记自己的 kind。
(api:register-document-object-kind :embedded-document
                                       :package (find-package :eikonal.eikon)
                                       :documentation "内嵌文档：另一个 document 作为节点，eikon 序列化保存它。")

;;; ---------------------------------------------------------------------------
;;; 页面元素 ↔ 节点（UD2：唯一实现在 EIKONAL.BASE 的页面 codec）
;;; ---------------------------------------------------------------------------
;;;
;;; 这里曾经有一份自己的桥（EIKON-NODE-FROM-ELEMENT / EIKON-NODE-ELEMENTS），比核心
;;; 多认块；tree 与 buffer 两条读页面路径因此可以给出不同的节点序列。UD2 起只有一套：
;;; 读页面走 `BASE:DOCUMENT-NODES-FROM-PAGE-ELEMENTS`，写页面走
;;; `BASE:DOCUMENT-PAGE-ELEMENTS`。本包只保留自己的 document 子类与页面版本头。

(defun eikon-node-from-element (element)
  "页面元素 → 节点；转发到核心的唯一映射（保留旧名给本包的老调用）。"
  (base:document-node-from-page-element element))

(defun eikon-document-elements (document)
  "DOCUMENT 的页面元素序列；转发到核心的规范投影。"
  (base:document-page-elements document))

(defun eikon-document-form (document)
  "DOCUMENT 的页面形式 `(eikonal.base:document 元素…)`；比较/写盘都用它。"
  (base:document-page-form document))

;;; 嵌入文档是页面构造器：写盘时 make-load-form 产出 (EMBEDDED-DOCUMENT …)，
;;; 读取时只有登记过才会执行（EF1 §3.6）。旧的 MAKE-EMBEDDED-DOCUMENT 不再登记。
(eval-when (:load-toplevel :execute)
  (eikonal.page:define-page-operator 'embedded-document
                                     :provider :eikonal.eikon
                                     :documentation "造一个嵌入文档引用。"))
