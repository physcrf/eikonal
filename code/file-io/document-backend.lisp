;;; 存储后端无关的 document 操作（UD2）：改没改、只读、存盘、格式名。
;;;
;;; 从 DOCUMENT-SESSION.LISP 拆出来，只是为了文件大小棘轮；它和 DOCUMENT-PATHNAME 是
;;; 同一层：命令层只问这些泛函数，不问具体 document 类。tree 一侧的方法在
;;; TREE-DOCUMENT.LISP，buffer 一侧的方法就在本文件末尾。
(cl:in-package #:eikonal.file-io)

;;; ---------------------------------------------------------------------------
;;; 存储后端无关的 document 操作（UD2）
;;; ---------------------------------------------------------------------------
;;;
;;; 命令层不该问「这是不是 tree document」再分两支：同一个动作（改没改、只读、存盘）
;;; 在两个后端上的语义一样。下列泛函数是唯一入口；具体类的方法在各自的文件里给。
;;; 只保留真正属于**边界**的判断（打开哪个窗口、存成哪种格式）在调用方。

(defgeneric document-modified-p (document)
  (:documentation
   "DOCUMENT 有没有未保存的改动；没有「盘上那份」的投影（聊天/帮助）答 NIL。")
  (:method ((document t))
    (declare (ignore document))
    nil))

(defgeneric document-read-only (document)
  (:documentation
   "DOCUMENT 自己的只读标志（不含 session 的只读）；没有这个概念的答 NIL。")
  (:method ((document t))
    (declare (ignore document))
    nil))

(defgeneric (setf document-read-only) (value document)
  (:documentation
   "改 DOCUMENT 自己的只读标志；不支持的后端报错（而不是静默吞掉）。")
  (:method (value (document t))
    (declare (ignore value))
    (error "~a 没有可翻转的只读状态。" (type-of document))))

(defgeneric document-saveable-p (document)
  (:documentation
   "DOCUMENT 这类对象有没有保存操作；具体路径/格式由 DOCUMENT-SAVE 检查。")
  (:method ((document t))
    (declare (ignore document))
    nil))

(defgeneric document-save (document &optional path)
  (:documentation
   "把 DOCUMENT 存到 PATH（缺省用它自己的路径）；没有可保存内容的默认方法报错。")
  (:method ((document t) &optional path)
    (declare (ignore document path))
    (error "这个 document 没有可保存的文件。")))

(defgeneric document-format-label (document)
  (:documentation
   "DOCUMENT 的外部表示名字（info 行、聊天页面描述用）：格式名或 :TEXT/:DOCUMENT。")
  (:method ((document t))
    (declare (ignore document))
    nil))

;;; ---------------------------------------------------------------------------
;;; Buffer 后端的方法（tree 后端的方法在 TREE-DOCUMENT.LISP）
;;; ---------------------------------------------------------------------------

(defmethod document-modified-p ((document buffer))
  (buffer-modified-p document))

(defmethod document-read-only ((document buffer))
  (buffer-read-only-p document))

(defmethod (setf document-read-only) (value (document buffer))
  (setf (buffer-read-only-p document) (and value t)))

(defmethod document-saveable-p ((document buffer))
  t)

(defmethod document-format-label ((document buffer))
  (buffer-file-format document))
