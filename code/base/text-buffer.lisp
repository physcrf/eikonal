;;; TEXT-BUFFER：正文存在 TEXT-DOCUMENT 里的缓冲区（DS1 P3 的第一步）。
;;;
;;; 它不是 standard-buffer（那个类目前还继承 Cluffer 的行存储）；它是 P3 要切过去的
;;; 目标形态：document 是唯一存储，buffer 只带会话需要的元数据（只读、改动标记、
;;; 文件格式、懒布局、properties）与模式。
;;;
;;; 继承关系：
;;;
;;;   TEXT-DOCUMENT  节点、位置、事务、撤销、通知、注解（document 协议）
;;;   BUFFER         只读/改动/文件格式/lazy-layout/properties（base 的元数据）
;;;   MODE-MIXIN     每缓冲区模式（会话要它）
;;;
;;; 本步只保证 headless 可用：建缓冲区、填/写文本、session-edit、undo/redo、
;;; 只读拒绝、改动标记、文档形式。**没有**接进界面（GUI 仍用 standard-buffer）；
;;; 切换在 P3 后续完成，届时按审计结果补 buffer/光标层的缺口。
(cl:in-package #:eikonal.base)

(defclass text-buffer (text-document
                       ;; MODE-MIXIN 必须在 BUFFER 前面：BUFFER 上有一组
                       ;; `buffer-mode` 等默认方法返回 NIL，排在后面会盖掉
                       ;; mode-mixin 的 slot accessor（实测 setf 之后读回 NIL）。
                       mode-mixin
                       buffer
                       decorated-buffer-mixin)
  ((%site :initform nil :accessor %text-buffer-site))
  (:documentation
   "A buffer whose storage is a TEXT-DOCUMENT (DS1 target D).

EDIT:POINT / MARK / INSERT-ITEMS / MOVE-CURSOR-TO-LINE 直接可用；point 是
DOCUMENT-CURSOR（见 DOCUMENT-CURSOR.LISP）。site 懒建：TEXT-DOCUMENT 的
`initialize-instance :after` 要把 :nodes 变成向量，site 太早建会在节点还是 list 时
去算行索引（实测 TYPE-ERROR）。decorations 不在这里：document 的 annotations 才是
正文属性，view cache 走 document 协议。"))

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
    (setf (buffer-mode buffer) mode)
    buffer))

(defun make-text-buffer-from-string (text &key mode)
  "A TEXT-BUFFER holding TEXT (one text run per non-empty line)."
  (let ((buffer (make-instance 'text-buffer :nodes (%text-nodes text))))
    (setf (buffer-mode buffer) mode)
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
;;; P4：默认空缓冲区的公共入口
;;; ---------------------------------------------------------------------------

(defun make-empty-standard-buffer ()
  "空缓冲区（P4 起是 text-buffer / document 存储）。

名字保留给现有调用方；要 Cluffer 对照请显式用 MAKE-CLUBBER-BUFFER。
"
  (make-text-buffer-from-string ""))
