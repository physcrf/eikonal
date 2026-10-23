;;; 撤销/重做（UNDO）：把每一次原始编辑记成「怎么把它倒回去」，按命令分组。
;;;
;;; 设计（为什么是这样）：
;;;
;;;   * **记在原始编辑那一层，不记命令**。缓冲区的一切改动最终都走 Cluffer 的四个
;;;     原语：INSERT-ITEM-AT-POSITION / DELETE-ITEM-AT-POSITION /
;;;     SPLIT-LINE-AT-POSITION / JOIN-LINE —— 打字、C-d、Backspace、C-k、粘贴、大小写
;;;     变换，TEXT.EDITING 的 PERFORM 只是在这些之上换单位（item/word/region/…），
;;;     再往上一层才是命令。在这四个上挂 :AROUND，新命令不必各自申报自己怎么撤销。
;;;
;;;   * **记行号，不记行对象**。合行会销毁其中一行（CLUFFER 的 LINE-JOIN-LINE 把后
;;;     一行的内容并进前一行，后一行从此不在缓冲区里）。若记的是行对象，一组里更早
;;;     那条「插入」的逆操作就会落在一个已经不在缓冲区里的对象上，撤销静默失效。
;;;     撤销是按时间倒着放：放到第 i 条时，缓冲区恰好回到「第 i 条刚做完」的那一刻，
;;;     所以那一刻的**行号**是有效的。见 DEV/AUDITS/CHECK-UNDO.LISP 里那条回归。
;;;
;;;   * **装饰（decorations）也记，入口是 (SETF DECORATIONS)**。装饰是缓冲区之外的
;;;     属性表，而写它的路只有这一条（ADD-DECORATION / CLEAR-DECORATIONS /
;;;     ADJUST-DECORATIONS-* 最后都走它）。表本身不可变，旧表存引用即可。
;;;
;;;   * **分组 = 一次命令**。命令的边界由界面层给（GUI.LISP 的 execute-frame-command
;;;     在命令结束时封口）。连续打字（COM-INSERT-ITEM 的普通字符）**不**封口，于是
;;;     「打一个词再 C-_」把整个词撤掉（Emacs 的 amalgamation），上限见
;;;     +UNDO-AMALGAMATION-LIMIT+。C-_ 自己先封口，所以打字打到一半按 C-_ 先撤这段。
;;;
;;;   * **重做就是再倒一次**。撤销期间执行的原始编辑照样被记录，只是记进另一个方向
;;;     的组里，于是重做不需要单独的实现：一种记录格式 + 一个 INVERT-UNDO-ENTRY。
;;;
;;; 和「改没改」的关系：BUFFER-MODIFIED-P 是拿当前正文跟落盘那份比出来的（见
;;; FILE-IO.LISP），所以撤销回到落盘那一份时缓冲区自然又变回「没改」，不需要谁去置位。
;;;
;;; 记录范围：只有 **\*UNDO-RECORDING\*** 为真时的编辑才进历史 —— 命令边界、以及
;;; WITH-UNDO-GROUP 里。读文件、重画期间分析器/扩展改装饰都不进历史（读进来的是
;;; 「盘上那份」，重画改的是派生状态）。
(cl:in-package #:eikonal.base)

;;; ---------------------------------------------------------------------------
;;; 记录什么
;;; ---------------------------------------------------------------------------

(defstruct (undo-entry
            (:constructor %make-undo-entry (kind &key line position item
                                                       decorations)))
  "一条原始编辑，方向是「把它倒回去」。

KIND 是 :INSERT / :DELETE / :SPLIT / :JOIN / :DECORATIONS。LINE 是行**号**（不是行
对象，见文件头）：:SPLIT 记的是被拆的那一行，:JOIN 记的是被并进去的那一行。"
  (kind        nil :read-only t)
  (line        0   :read-only t)
  (position    0   :read-only t)
  (item        nil :read-only t)
  ;; :DECORATIONS 用：这次写之前的那张表（不可变，存引用即可）。
  (decorations '() :read-only t))

(defstruct (primitive-edit
            (:constructor %make-primitive-edit (kind &key line position item)))
  "一条原始编辑，记在 document 事务里（命令级撤销用）。

KIND 与 UNDO-ENTRY 一样是 :INSERT / :DELETE / :SPLIT / :JOIN；方向是「把它倒回去」。
和 UNDO-ENTRY 的区别只是存在哪儿：这个进 document 事务，命令结束后由
DOCUMENT-UNDO/REDO 重放。"
  (kind     nil :read-only t)
  (line     0   :read-only t)
  (position 0   :read-only t)
  (item     nil :read-only t))

(defvar *document-command-context-p* nil
  "True while EXECUTE-FRAME-COMMAND runs a command: primitive edits go into the
command's document transaction instead of Cluffer's undo history.")

(defmethod print-object ((object undo-entry) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~a 行~a 列~a~@[ ~s~]"
            (undo-entry-kind object)
            (undo-entry-line object)
            (undo-entry-position object)
            (case (undo-entry-kind object)
              ((:insert :delete) (undo-entry-item object))
              (t nil)))))

;;; ---------------------------------------------------------------------------
;;; 一组编辑
;;; ---------------------------------------------------------------------------

(defstruct (undo-group
            (:constructor %make-undo-group (direction &key keep-redo-p)))
  ;; :UNDO —— 用户编辑录下的一组；:REDO —— 撤销时录下的反向编辑那一组。
  (direction    :undo :read-only t)
  ;; 重做录下的那组会进撤销栈，但**不能**顺手清掉剩下的重做历史。
  (keep-redo-p  nil   :read-only t)
  (entries (make-array 0 :adjustable t :fill-pointer 0) :read-only t))

(defun undo-group-entry-count (group)
  (length (undo-group-entries group)))

(defclass undoable-buffer-mixin ()
  ((%undo-groups      :initform '() :accessor undo-groups)
   (%redo-groups      :initform '() :accessor redo-groups)
   (%undo-open-group  :initform nil :accessor undo-open-group)))

;;; ---------------------------------------------------------------------------
;;; 记录的开与关
;;; ---------------------------------------------------------------------------

(defvar *undo-recording* nil
  "为真时原始编辑才进撤销历史。命令边界（界面层）与 WITH-UNDO-GROUP 绑真。")

(defvar *undo-direction* :undo
  "新开的一组算哪个方向：普通编辑是 :UNDO，撤销过程中是 :REDO。")

(defvar *undo-session* nil
  "撤销/重做过程中绑真：这时不做「打字合并」的上限自动封口（那会把一组拆成两组）。")

(defvar *undo-touched-buffers* '()
  "这次命令里录过东西的缓冲区。命令结束时逐个封口。")

(defparameter +undo-amalgamation-limit+ 1000
  "连续打字合并成一组的上限。到顶就封口另起一组，免得一次 C-_ 撤掉一整天的输入。")

(defparameter +undo-history-limit+ 1000
  "一个缓冲区最多留多少组撤销历史。超出就丢最旧的组。

只限制组数、不限制一组里的条目（那一层由 +UNDO-AMALGAMATION-LIMIT+ 管），所以内存
有上限但不会把「打了一个词」拆开。Emacs 用的是按字节的 undo-limit；这里按组，理由是
组就是用户按一次 C-_ 的单位，丢一整组比丢半组好解释。")

;;; ---------------------------------------------------------------------------
;;; 分组与封口
;;; ---------------------------------------------------------------------------

(defun trim-undo-history (buffer)
  "把 BUFFER 的撤销/重做栈裁到 +UNDO-HISTORY-LIMIT+ 组，丢最旧的。"
  (labels ((trim (groups)
             (if (> (length groups) +undo-history-limit+)
                 (subseq groups 0 +undo-history-limit+)
                 groups)))
    (setf (undo-groups buffer) (trim (undo-groups buffer))
          (redo-groups buffer) (trim (redo-groups buffer))))
  buffer)

(defun seal-undo-group (buffer)
  "把 BUFFER 当前这一组封口：进撤销栈或者重做栈。空组直接丢掉。

**只由命令边界调**（或者 UNDO-ONCE / REDO-ONCE 自己）。封口之后紧接着的编辑会另起
一组。"
  (unless (typep buffer 'undoable-buffer-mixin)
    (return-from seal-undo-group buffer))
  (let ((group (undo-open-group buffer)))
    (when group
      (setf (undo-open-group buffer) nil)
      (when (plusp (undo-group-entry-count group))
        (if (eq (undo-group-direction group) :redo)
            ;; 撤销录下的反向编辑 → 重做栈。
            (push group (redo-groups buffer))
            ;; 新编辑 → 撤销栈。新的编辑让原来的重做历史作废（Emacs 同）：撤销之后
            ;; 又改了东西，那条「重做」已经不是现在这条时间线上的一步了。
            (progn
              (push group (undo-groups buffer))
              (unless (undo-group-keep-redo-p group)
                (setf (redo-groups buffer) '())))))))
  (trim-undo-history buffer)
  buffer)

(defun note-undo-entry (buffer entry)
  "把 ENTRY 记进 BUFFER 当前那一组（不够就开一组）。"
  (when (and *undo-recording* (typep buffer 'undoable-buffer-mixin))
    (let ((group (undo-open-group buffer)))
      ;; 连续打字合并有上限：到顶就封口另起一组。
      (when (and group
                 (null *undo-session*)
                 (eq (undo-group-direction group) :undo)
                 (>= (undo-group-entry-count group) +undo-amalgamation-limit+))
        (seal-undo-group buffer)
        (setf group nil))
      (unless group
        (setf group (if (eq *undo-direction* :redo)
                        (%make-undo-group :redo)
                        (%make-undo-group :undo))
              (undo-open-group buffer) group))
      (vector-push-extend entry (undo-group-entries group))
      (pushnew buffer *undo-touched-buffers*)))
  buffer)

(defmacro with-undo-group (&body body)
  "把 BODY 里的编辑当成**一次命令**：录进一组，退出时封口。

命令边界平时由界面层给（GUI.LISP 的 execute-frame-command）；脚本、REPL、审计里直接
改缓冲区时用这个宏模拟同样的边界。"
  `(let ((*undo-recording*     t)
         (*undo-touched-buffers* '())
         (*undo-direction*      :undo))
     (unwind-protect (progn ,@body)
       (dolist (buffer *undo-touched-buffers*)
         (seal-undo-group buffer)))))

(defmacro with-undo-suppressed (&body body)
  "在 BODY 里关掉撤销记录。

派生刷新、只读镜像重画这类**不是用户编辑**的改动用它包住，避免一次 C-_ 撤出
一堆用户没做过的编辑。它与 WITH-UNDO-GROUP 相对：后者开始分组，前者完全不记。
"
  `(let ((*undo-recording* nil))
     ,@body))

(defun clear-undo-history (buffer)
  "忘掉 BUFFER 的全部撤销/重做历史。读文件之后叫（那是「盘上那份」，不是编辑）。"
  (when (typep buffer 'undoable-buffer-mixin)
    (setf (undo-groups buffer)     '()
          (redo-groups buffer)     '()
          (undo-open-group buffer) nil))
  buffer)

;;; ---------------------------------------------------------------------------
;;; 倒回去
;;; ---------------------------------------------------------------------------

(defun decoration-list-min-line (list-1 list-2)
  "两张装饰表里最靠上的一行的行号；两张都空给 0。"
  (let ((line most-positive-fixnum))
    (dolist (decorations (list list-1 list-2) (if (= line most-positive-fixnum) 0 line))
      (dolist (decoration decorations)
        (setf line (min line (decoration-start-line decoration)))))))

(defmethod (setf decorations) :around (new (buffer decorated-buffer-mixin))
  ;; 装饰是撤销历史的一部分（见文件头）：写之前先把旧表记下来。旧表不可变，存引用即可。
  (let ((old (decorations buffer)))
    (multiple-value-prog1 (call-next-method)
      (unless (eq old new)
        ;; 换掉整张表时也要告诉视图「从哪一行起量过的布局作废了」。各 adjust-* 函数
        ;; 自己也会叫一次 NOTE-DECORATION-CHANGE；这里再叫一次只是把「最小行」放到
        ;; 新旧两表的较小者上，不会重复失效。
        (note-decoration-change buffer (decoration-list-min-line old new))
        ;; 事务里装饰由快照恢复，不再逐次记 Cluffer；命令之外照旧。
        (unless (doc:current-document-transaction buffer)
          (unless (and *document-command-context-p* (not *undo-recording*))
            (when *undo-recording*
              (note-undo-entry buffer
                               (%make-undo-entry :decorations
                                                 :decorations old)))))))))

(defun invert-undo-entry (buffer entry)
  "把 ENTRY 描述的原始编辑倒回去。

行号按**当前**状态解释，调用者保证当前状态就是「这一条刚做完」的那一个（撤销是倒着
逐条放的，REDO-ONCE / UNDO-ONCE 保证这一点）。"
  (let ((line-number (undo-entry-line entry)))
    (ecase (undo-entry-kind entry)
      (:insert
       ;; 插入的逆操作是删掉那个 item。位置上是同一个 item 才算对得上；对不上说明
       ;; 历史与缓冲区脱节了，宁可报出来也不要静默改错地方。
       (let* ((line (eikonal.cluffer:find-line buffer line-number))
              (position (undo-entry-position entry))
              (actual (eikonal.cluffer:item-at-position line position)))
         (unless (eql actual (undo-entry-item entry))
           (error "撤销历史与缓冲区不一致：行~a 列~a 应该是 ~s，实际是 ~s"
                  line-number position (undo-entry-item entry) actual))
         (eikonal.cluffer:delete-item-at-position line position)))
      (:delete
       (eikonal.cluffer:insert-item-at-position
        (eikonal.cluffer:find-line buffer line-number)
        (undo-entry-item entry)
        (undo-entry-position entry)))
      (:split
       ;; 拆行的逆操作是把这一行与它后面那一行并起来（并的是「后面那一行」，不是某个
       ;; 行对象 —— 见文件头）。
       (eikonal.cluffer:join-line (eikonal.cluffer:find-line buffer line-number)))
      (:join
       ;; 合行的逆操作是在原来的长度处再拆开。
       (eikonal.cluffer:split-line-at-position
        (eikonal.cluffer:find-line buffer line-number)
        (undo-entry-position entry)))
      (:decorations
       ;; 写回去就是了；这一写自己会被上面的 :AROUND 记成重做那一条（方向反过来）。
       (setf (decorations buffer) (undo-entry-decorations entry)))))
  buffer)

;;; ---------------------------------------------------------------------------
;;; 在四个原始编辑上挂钩
;;; ---------------------------------------------------------------------------

(defun line-buffer (line)
  "LINE 所属的缓冲区；不属于任何缓冲区时给 NIL（还没挂上去，或者已经被并掉）。"
  (let ((dock (ignore-errors (eikonal.cluffer.internal:dock line))))
    (and dock (ignore-errors (eikonal.cluffer.internal:buffer dock)))))

(defun %record-primitive-edit (buffer primitive cluffer-entry)
  "Put an edit into the open document transaction, else Cluffer's history.

An open transaction is the command loop's: the edit is replayed by
DOCUMENT-UNDO/REDO.  Outside one, Cluffer records as before.  A command that
binds *UNDO-RECORDING* to NIL (help rendering) records neither.
"
  (let ((transaction (doc:current-document-transaction buffer)))
    (cond
      (transaction
       (unless (and *document-command-context-p* (not *undo-recording*))
         (doc:document-note-edit buffer primitive)))
      (*undo-recording*
       (note-undo-entry buffer cluffer-entry)))))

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
                               :item item)
         (%make-undo-entry :insert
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
                                 :item item)
           (%make-undo-entry :delete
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
                               :position position)
         (%make-undo-entry :split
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
                               :position length)
         (%make-undo-entry :join
                           :line (eikonal.cluffer:line-number line)
                           :position length))))))

;;; ---------------------------------------------------------------------------
;;; 撤销与重做
;;; ---------------------------------------------------------------------------

(defun undo-once (buffer)
  "把 BUFFER 最近一组编辑倒回去。没有可撤销的给 NIL。

先封掉「正在打字」的那一组：于是打字打到一半按 C-_ 撤的是刚打的这段。"
  (unless (typep buffer 'undoable-buffer-mixin)
    (return-from undo-once nil))
  (when (undo-open-group buffer)
    (seal-undo-group buffer))
  (let ((group (pop (undo-groups buffer))))
    (when group
      ;; 撤销期间执行的原始编辑照样录 —— 录进重做那一组（方向反过来，于是重做不必
      ;; 另写一份实现）。
      (let ((*undo-recording* t)
            (*undo-session*   t)
            (*undo-direction* :redo))
        (setf (undo-open-group buffer) (%make-undo-group :redo))
        (unwind-protect
             (dolist (entry (reverse (coerce (undo-group-entries group) 'list)))
               (invert-undo-entry buffer entry))
          (seal-undo-group buffer)))
      t)))

(defun redo-once (buffer)
  "把 BUFFER 最近撤销掉的那一组重新做一遍。没有可重做的给 NIL。"
  (unless (typep buffer 'undoable-buffer-mixin)
    (return-from redo-once nil))
  (when (undo-open-group buffer)
    (seal-undo-group buffer))
  (let ((group (pop (redo-groups buffer))))
    (when group
      ;; 这一组录下的反向编辑进撤销栈，但 KEEP-REDO-P 保住剩下的重做历史：连着按重做
      ;; 是一次一次往回走，不是「重做一次就把后面的重做都丢了」。
      (let ((*undo-recording* t)
            (*undo-session*   t)
            (*undo-direction* :undo))
        (setf (undo-open-group buffer) (%make-undo-group :undo :keep-redo-p t))
        (unwind-protect
             (dolist (entry (reverse (coerce (undo-group-entries group) 'list)))
               (invert-undo-entry buffer entry))
          (seal-undo-group buffer)))
      t)))
