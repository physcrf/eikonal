;;; 后端中立的访问器（DS1 P2）：应用层问「光标在第几行/列」「这一行是什么」，
;;; 不再直接引用 CLUFFER。
;;;
;;; 现在只有一个实现（CLUFFER cursor/buffer）；TEXT-DOCUMENT 的 document cursor
;;; 接进来时加方法即可，调用点不用改。条件也一样：BUFFER-ERROR-P 把后端自己的
;;; 错误类型收成一个是/否判断，命令层不必写 (or cluffer-error ...)。
(cl:in-package #:eikonal.text.editing)

;;; ---------------------------------------------------------------------------
;;; 光标的位置
;;; ---------------------------------------------------------------------------

(defgeneric cursor-line-number (cursor)
  (:documentation
   "CURSOR 所在行号（0 起）。这是应用层唯一该用的「第几行」来源。"))

(defgeneric cursor-column (cursor)
  (:documentation
   "CURSOR 在行内的列（0 起，按 item 计：行内对象一列）。"))

(defgeneric cursor-buffer (cursor)
  (:documentation "CURSOR 所属的缓冲区（后端对象）；应用层只用它问行数/行文本。"))

(defgeneric cursor-at-end-of-buffer-p (cursor)
  (:documentation "CURSOR 是否在缓冲区末尾（最后一个 item 之后）。"))

(defgeneric cursor-before-p (first second)
  (:documentation "FIRST 是否严格在 SECOND 之前（文档顺序）。"))

(defgeneric cursor-same-p (first second)
  (:documentation "两个 cursor 是否指向同一个间隙。"))

(defgeneric (setf cursor-column) (column cursor)
  (:documentation
   "把 CURSOR 移到本行的 COLUMN；列超出本行时贴到行尾。调用方要保证 CURSOR
已经在本行（跨行移动用 MOVE-CURSOR-TO-LINE）。"))

(defmethod cursor-line-number ((cursor c:cursor))
  (c:line-number cursor))

(defmethod cursor-column ((cursor c:cursor))
  (c:cursor-position cursor))

(defmethod cursor-buffer ((cursor c:cursor))
  (c:buffer cursor))

(defmethod cursor-at-end-of-buffer-p ((cursor c:cursor))
  (c:end-of-buffer-p cursor))

(defmethod cursor-before-p ((first c:cursor) (second c:cursor))
  (c:cursor< first second))

(defmethod cursor-same-p ((first c:cursor) (second c:cursor))
  (c:cursor= first second))

(defmethod (setf cursor-column) (column (cursor c:cursor))
  (setf (c:cursor-position cursor) column))

;;; 行/项谓词与移动：光是 line-number/column 不够，文本编辑的原语（注释、词移动）
;;; 还要问「是否行首/行尾」「光标前后是哪个 item」。CLUFFER 与 DOCUMENT-CURSOR
;;; 各给一份，调用方只用这些名字。

(defgeneric cursor-beginning-of-line-p (cursor)
  (:documentation "CURSOR 是否在本行行首。"))

(defgeneric cursor-end-of-line-p (cursor)
  (:documentation "CURSOR 是否在本行行尾（行内 item 之后）。"))

(defgeneric cursor-beginning-of-buffer-p (cursor)
  (:documentation "CURSOR 是否在缓冲区开头。"))

(defgeneric cursor-item-after (cursor)
  (:documentation "CURSOR 之后的 item；行尾给 #\Newline。"))

(defgeneric cursor-item-before (cursor)
  (:documentation "CURSOR 之前的 item；行首给 #\Newline。"))

(defgeneric cursor-forward-item (cursor)
  (:documentation "把 CURSOR 前进一个 item（不出本行）；返回 CURSOR。"))

(defgeneric cursor-backward-item (cursor)
  (:documentation "把 CURSOR 后退一个 item（不出本行）；返回 CURSOR。"))

(defmethod cursor-beginning-of-line-p ((cursor c:cursor))
  (c:beginning-of-line-p cursor))

(defmethod cursor-end-of-line-p ((cursor c:cursor))
  (c:end-of-line-p cursor))

(defmethod cursor-beginning-of-buffer-p ((cursor c:cursor))
  (c:beginning-of-buffer-p cursor))

(defmethod cursor-item-after ((cursor c:cursor))
  (c:item-after-cursor cursor))

(defmethod cursor-item-before ((cursor c:cursor))
  (c:item-before-cursor cursor))

(defmethod cursor-forward-item ((cursor c:cursor))
  (c:forward-item cursor))

(defmethod cursor-backward-item ((cursor c:cursor))
  (c:backward-item cursor))

;;; ---------------------------------------------------------------------------
;;; 造点 / 解绑
;;; ---------------------------------------------------------------------------

(defgeneric make-buffer-point (buffer &key line column)
  (:documentation
   "BUFFER 的一个新 cursor，停在 LINE/COLUMN（默认 0,0）。

后端自己的 cursor 类由这个方法决定：Cluffer 用 right-sticky-cursor，
TEXT-DOCUMENT 用 base 里的 document-cursor。SITE 的初始化不再直接
MAKE-INSTANCE 具体 cursor 类。"))

(defgeneric cursor-attached-p (cursor)
  (:documentation "CURSOR 是否还挂在一个 buffer/位置 上。"))

(defgeneric detach-cursor (cursor)
  (:documentation "把 CURSOR 从 buffer/位置 上解绑；重复解绑是 no-op。"))

(defmethod make-buffer-point ((buffer c:buffer) &key (line 0) (column 0))
  (let ((cursor (make-instance 'eikonal.cluffer.standard-line:right-sticky-cursor)))
    (c:attach-cursor cursor (c:find-line buffer line) column)
    cursor))

(defmethod cursor-attached-p ((cursor c:cursor))
  (c:cursor-attached-p cursor))

(defmethod detach-cursor ((cursor c:cursor))
  (c:detach-cursor cursor))

;;; ---------------------------------------------------------------------------
;;; 缓冲区按行读
;;; ---------------------------------------------------------------------------

(defgeneric buffer-line-count (buffer)
  (:documentation "BUFFER 的行数（空缓冲区是 1 行，与 Cluffer 的行模型一致）。"))

(defgeneric buffer-line-string (buffer line-number)
  (:documentation
   "LINE-NUMBER 的正文；行内有非字符 item（行内公式/图片）时给 NIL。

补全/搜索的候选是字符串，这种行直接不参与，不去猜对象的打印形式。"))

(defmethod buffer-line-count ((buffer c:buffer))
  (c:line-count buffer))

(defgeneric buffer-line-item-at (buffer line-number column)
  (:documentation "LINE-NUMBER 第 COLUMN 列的 item（字符或行内对象）。"))

(defgeneric buffer-line-items (buffer line-number)
  (:documentation
   "LINE-NUMBER 的 item 向量：字符原样，行内对象一个 item。调用方需要按列看对象时用。"))

(defgeneric buffer-line-width (buffer line-number)
  (:documentation
   "LINE-NUMBER 的列数（item 数：字符一个，行内对象一个）。"))

(defmethod buffer-line-item-at ((buffer c:buffer) line-number column)
  (c:item-at-position (c:find-line buffer line-number) column))

(defmethod buffer-line-items ((buffer c:buffer) line-number)
  (c:items (c:find-line buffer line-number)))

(defmethod buffer-line-width ((buffer c:buffer) line-number)
  (c:item-count (c:find-line buffer line-number)))

(defmethod buffer-line-string ((buffer c:buffer) line-number)
  (let ((items (c:items (c:find-line buffer line-number))))
    (when (every #'characterp items)
      (coerce items 'string))))

;;; ---------------------------------------------------------------------------
;;; 后端错误
;;; ---------------------------------------------------------------------------

(defgeneric buffer-error-p (condition)
  (:documentation
   "CONDITION 是不是 buffer 后端自己的错误（不是编辑协议的语义错误）。

命令循环的兜底用它：Cluffer 的错误类型是后端细节，应用层不该写
`(or cluffer-error ...)`；换成 TEXT-DOCUMENT 时只改这个方法。")
  (:method ((condition t))
    (declare (ignore condition))
    nil))

(defmethod buffer-error-p ((condition c:cluffer-error))
  (declare (ignore condition))
  t)

(defgeneric buffer-boundary-error-p (condition)
  (:documentation
   "CONDITION 是不是「移动越过了缓冲区/行的边界」这一类预期失败。

删除命令用它决定「没有可删的」而不是把错误抛给命令循环；后端换成
text-document 时只改这个方法。")
  (:method ((condition t))
    (declare (ignore condition))
    nil))

(defmethod buffer-boundary-error-p ((condition c:end-of-buffer))
  (declare (ignore condition))
  t)

(defmethod buffer-boundary-error-p ((condition c:beginning-of-buffer))
  (declare (ignore condition))
  t)
