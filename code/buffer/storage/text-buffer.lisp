;;; TEXT-BUFFER：正文存在 TEXT-DOCUMENT 里的缓冲区（DS1 P4 后的生产实现）。
;;;
;;; standard-buffer 已删；text-buffer 就是缓冲区本身（document 存储）。
;;; 目标形态：document 是唯一存储，buffer 只带会话需要的元数据（只读、改动标记、
;;; 文件格式、懒布局、properties）与模式。
;;;
;;; 继承关系：
;;;
;;;   TEXT-DOCUMENT  节点、位置、事务、撤销、通知、注解（document 协议）
;;;   BUFFER         只读/改动/文件格式/lazy-layout/properties（base 的元数据）
;;;   MODE-MIXIN     每缓冲区模式（会话要它）
;;;
;;; 现在是 GUI/文件 IO 的生产缓冲区：建缓冲区、填/写文本、session-edit、undo/redo、
;;; 只读拒绝、改动标记、文档形式都走它；P3 的迁移叙述已结束（standard-buffer 已删）。
(cl:in-package #:eikonal.buffer)

(defclass text-buffer (text-document
                       ;; MODE-MIXIN 必须在 BUFFER 前面：BUFFER 上有一组
                       ;; `buffer-mode` 等默认方法返回 NIL，排在后面会盖掉
                       ;; eikonal.mode:mode-mixin 的 slot accessor（实测 setf 之后读回 NIL）。
                       eikonal.mode:mode-mixin
                       buffer
                       decorated-buffer-mixin)
  ((%site :initform nil :accessor %text-buffer-site))
  (:documentation
   "A buffer whose storage is a TEXT-DOCUMENT (DS1 target D).

EDIT:POINT / MARK / INSERT-ITEMS / MOVE-CURSOR-TO-LINE 直接可用；point 是
DOCUMENT-CURSOR（见 DOCUMENT-CURSOR.LISP）。site 懒建：TEXT-DOCUMENT 的
`initialize-instance :after` 要把 :nodes 变成向量，site 太早建会在节点还是 list 时
去算行索引（实测 TYPE-ERROR）。decorations 是正文属性的存储（继承自
DECORATED-BUFFER-MIXIN）；document 的 annotations 是它上面的协议投影，见
TEXT-BUFFER-DECORATIONS.LISP。"))

(defun text-buffer-site (buffer)
  "BUFFER 的 SITE；第一次访问时建（此时 document 已初始化完）。"
  (or (%text-buffer-site buffer)
      (setf (%text-buffer-site buffer)
            (make-instance 'edit:site :buffer buffer))))

(defmethod edit:site ((buffer text-buffer))
  (text-buffer-site buffer))

(defmethod edit:point ((buffer text-buffer))
  (edit:point (text-buffer-site buffer)))

(defmethod edit:mark ((buffer text-buffer))
  (edit:mark (text-buffer-site buffer)))

(defun make-empty-text-buffer (&key mode)
  (let ((buffer (make-instance 'text-buffer :nodes '())))
    (setf (eikonal.mode:buffer-mode buffer) mode)
    buffer))

(defun make-text-buffer-from-string (text &key mode)
  "A TEXT-BUFFER holding TEXT (one text run per non-empty line)."
  (let ((buffer (make-instance 'text-buffer :nodes (%text-nodes text))))
    (setf (eikonal.mode:buffer-mode buffer) mode)
    buffer))

(defun make-scratch-buffer (&key mode)
  "一块空的临时缓冲区（默认的 *scratch*）。

**外部表示记成 `:DOCUMENT`（eikon 页面）**：临时缓冲区盘上没有后缀可问，但它装的就是
document 节点树 —— 存成 `.eikon` 时行内对象原样带走，AI/平台查询问 `:format` 时也按
页面读它，而不是当成纯文本。没写过盘的缓冲区本来就没有别的格式可记（见 BUFFER 的
`%file-format`）；真存成 `.txt` 时 WRITE-BUFFER-TO-PATH 会按后缀把它改回 `:TEXT`。

MODE 是主模式（写进 BUFFER-MODE，底部 info 行读的就是它）。调用方给
`DEFAULT-SCRATCH-MODE` 的结果 —— 这边不认识 eikon 包，只收一个模式对象；不给就是
原来的「没有模式」（info 行会显示 fundamental 这个回落名）。

不是所有空缓冲区都走这里：聊天输入框、帮助、transcript 各有自己的造法与格式。
"
  (let ((buffer (make-text-buffer-from-string "" :mode mode)))
    (setf (buffer-file-format buffer) :document)
    buffer))

(defun fill-text-buffer-from-stream (buffer stream)
  "Replace BUFFER's contents with the characters of STREAM.

This is the P3 replacement for FILL-BUFFER-FROM-STREAM: the whole document is
replaced in one transaction, then the undo history is cleared (loading a file is
not an edit the user should undo)."
  (let ((text (with-output-to-string (out)
                (let ((chunk (make-string 8192)))
                  (loop for count = (read-sequence chunk stream)
                        while (plusp count)
                        do (write-string chunk out :end count))))))
    (let ((count (doc:document-node-count buffer)))
      (doc:with-document-transaction (buffer)
        (doc:document-replace
         buffer
         (doc:make-document-range (doc:make-document-position 0 0)
                                  (doc:make-document-position count 0))
         (%text-nodes text))))
    (doc:document-clear-undo-history buffer)
    buffer))

(defun text-buffer-from-stream (stream &key mode)
  "A TEXT-BUFFER with the contents of STREAM."
  (fill-text-buffer-from-stream (make-empty-text-buffer :mode mode) stream))

;;; ---------------------------------------------------------------------------
;;; 兼容名：MAKE-EMPTY-STANDARD-BUFFER
;;; ---------------------------------------------------------------------------

(defun make-empty-standard-buffer ()
  "空缓冲区；DS1 P4 起就是 MAKE-EMPTY-TEXT-BUFFER。

名字保留给现有调用方（审计/基准/外部扩展）；新代码请直接用
MAKE-EMPTY-TEXT-BUFFER。"
  (make-empty-text-buffer))
