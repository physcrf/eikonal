;;; Document 编辑记录：把 Cluffer 的四个原始编辑记进打开的 document 事务。
;;;
;;; 目标 A（见 documentation/document-contract.md）：document 是唯一编辑契约；
;;; Cluffer 只是文本后端的私有存储。这个文件保留**唯一的**记录路径 —— 原始编辑
;;; 进 document 事务，由 DOCUMENT-UNDO/REDO 重放；不再维护第二套 Cluffer 撤销栈。
;;;
;;; 四个原语上的 :AROUND 仍然是必要的：命令层不需要各自申报「怎么撤销」，document
;;; 适配器也不需要知道每个命令用了哪个原语。它们只读、只记，不改编辑行为。
(cl:in-package #:eikonal.base)

(defstruct (primitive-edit
            (:constructor %make-primitive-edit (kind &key line position item)))
  "一条原始编辑，记在 document 事务里（命令级撤销用）。

KIND 是 :INSERT / :DELETE / :SPLIT / :JOIN；方向是「把它倒回去」。"
  (kind     nil :read-only t)
  (line     0   :read-only t)
  (position 0   :read-only t)
  (item     nil :read-only t))

(defvar *document-command-context-p* nil
  "True while EXECUTE-FRAME-COMMAND runs a command: primitive edits go into the
command's document transaction instead of Cluffer's history.")

(defvar *undo-recording* nil
  "为真时原始编辑才进 document 事务的撤销记录。命令边界（界面层）绑真。")

(defmacro with-undo-suppressed (&body body)
  "在 BODY 里关掉撤销记录。

派生刷新、只读镜像重画这类**不是用户编辑**的改动用它包住，避免一次 C-_ 撤出
一堆用户没做过的编辑。"
  `(let ((*undo-recording* nil))
     ,@body))

;;; ---------------------------------------------------------------------------
;;; Decorations 的入口
;;; ---------------------------------------------------------------------------

(defun decoration-list-min-line (list-1 list-2)
  "两张装饰表里最靠上的一行的行号；两张都空给 0。"
  (let ((line most-positive-fixnum))
    (dolist (decorations (list list-1 list-2)
                         (if (= line most-positive-fixnum) 0 line))
      (dolist (decoration decorations)
        (setf line (min line (decoration-start-line decoration)))))))

(defmethod (setf decorations) :around (new (buffer decorated-buffer-mixin))
  ;; 装饰是视图缓存/annotation 存储，事务里由快照恢复；这里只负责让布局失效，
  ;; 不再记第二套撤销条目。
  (let ((old (decorations buffer)))
    (multiple-value-prog1 (call-next-method)
      (unless (eq old new)
        (note-decoration-change buffer (decoration-list-min-line old new))))))

;;; ---------------------------------------------------------------------------
;;; 四个原始编辑
;;; ---------------------------------------------------------------------------

(defun line-buffer (line)
  "LINE 所属的缓冲区；不属于任何缓冲区时给 NIL（还没挂上去，或者已经被并掉）。"
  (let ((dock (ignore-errors (eikonal.cluffer.internal:dock line))))
    (and dock (ignore-errors (eikonal.cluffer.internal:buffer dock)))))

(defun %record-primitive-edit (buffer primitive)
  "把 PRIMITIVE 记进 BUFFER 打开的 document 事务；没有事务就不记。

命令上下文里 *UNDO-RECORDING* 为 NIL 表示这条命令的重画/派生刷新，不记；显式
事务（测试、脚本）不受这个开关影响，仍然记，否则事务就没有编辑可提交/通知。"
  (let ((transaction (doc:current-document-transaction buffer)))
    (when (and transaction
               (not (and *document-command-context-p*
                         (not *undo-recording*))))
      (doc:document-note-edit buffer primitive)))
  buffer)

(defmethod eikonal.cluffer:insert-item-at-position :around
    ((line eikonal.cluffer:line) item position)
  (multiple-value-prog1 (call-next-method)
    (let ((buffer (line-buffer line)))
      (when buffer
        (incf (buffer-document-revision buffer))
        (%record-primitive-edit
         buffer
         (%make-primitive-edit :insert
                               :line (eikonal.cluffer:line-number line)
                               :position position
                               :item item))))))

(defmethod eikonal.cluffer:delete-item-at-position :around
    ((line eikonal.cluffer:line) position)
  ;; 删掉的那个 item 得在删之前读出来（删完就没了）。读不到（位置不合法）就不记：
  ;; 真调用里的前置检查会自己报出正确的错误类型。
  (let* ((buffer (line-buffer line))
         (item (and buffer
                    (handler-case (eikonal.cluffer:item-at-position line position)
                      (error () nil)))))
    (multiple-value-prog1 (call-next-method)
      (when buffer
        (incf (buffer-document-revision buffer))
        (when item
          (%record-primitive-edit
           buffer
           (%make-primitive-edit :delete
                                 :line (eikonal.cluffer:line-number line)
                                 :position position
                                 :item item)))))))

(defmethod eikonal.cluffer:split-line-at-position :around
    ((line eikonal.cluffer:line) position)
  (multiple-value-prog1 (call-next-method)
    (let ((buffer (line-buffer line)))
      (when buffer
        (incf (buffer-document-revision buffer))
        (%record-primitive-edit
         buffer
         (%make-primitive-edit :split
                               :line (eikonal.cluffer:line-number line)
                               :position position))))))

(defmethod eikonal.cluffer:join-line :around ((line eikonal.cluffer:line))
  ;; 并之前先量这一行有多长 —— 那就是撤销时要拆开的位置。
  (let ((buffer (line-buffer line))
        (length (and (line-buffer line) (eikonal.cluffer:item-count line))))
    (multiple-value-prog1 (call-next-method)
      (when buffer
        (incf (buffer-document-revision buffer))
        (%record-primitive-edit
         buffer
         (%make-primitive-edit :join
                               :line (eikonal.cluffer:line-number line)
                               :position length))))))

;;; ---------------------------------------------------------------------------
;;; 兼容入口（旧调用点只做转发；不再有 Cluffer 撤销栈）
;;; ---------------------------------------------------------------------------

(defun undo-once (buffer)
  "兼容入口：等价于 DOCUMENT-UNDO。"
  (eikonal.document:document-undo buffer))

(defun redo-once (buffer)
  "兼容入口：等价于 DOCUMENT-REDO。"
  (eikonal.document:document-redo buffer))

(defun clear-undo-history (buffer)
  "兼容入口：等价于 DOCUMENT-CLEAR-UNDO-HISTORY。"
  (eikonal.document:document-clear-undo-history buffer))

(defun seal-undo-group (buffer)
  "兼容入口：关掉 BUFFER 的合并窗口。"
  (when (typep buffer 'standard-buffer)
    (setf (buffer-document-undo-open-p buffer) nil))
  buffer)

(defmacro with-undo-group (&body body)
  "兼容入口：绑定记录开关；分组请用 CALL-WITH-DOCUMENT-COMMAND-TRANSACTION。"
  `(let ((*undo-recording* t))
     ,@body))
