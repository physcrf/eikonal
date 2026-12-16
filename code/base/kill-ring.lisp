;;; kill ring：Emacs 那种「剪切/复制都进同一个环，C-y 取最近一条，M-y 往回翻」的
;;; 粘贴来源。
;;;
;;; 为什么放在 base 而不是 text.editing：
;;;
;;;   * 环是**整个编辑器一份**，不是每个缓冲区一份。Emacs 里在 A 缓冲区 C-w、到 B
;;;     缓冲区 C-y 能粘出来；text.editing 的 insertion-stack 挂在 site 上，跟着缓冲区
;;;     走，正好不该是它的语义。
;;;   * 环里存的是 **document-fragment**（连续节点 + 注解 + 纯文本投影 + 可选来源），
;;;     不是字符串。复制一段带公式、图片或富文本的正文，再粘到另一个缓冲区，节点和属性
;;;     都得跟着走；字符串装不下它们，只能把公式印成 `#<FORMULA …>`。纯文本只是环的
;;;     **投影**，给系统剪贴板与搜索用。从缓冲区剪下的片段另带 KILL-RING-ORIGIN，查看器
;;;     据此跳回原缓冲区/模式/位置。
;;;   * 系统剪贴板不在这里直接调：base 不依赖 CLIM。环变了就跑
;;;     KILL-RING-CHANGED-HOOK，参数是环顶的纯文本；GUI 那一层挂一个把它发布到
;;;     :CLIPBOARD 的回调（见 DELETE-TABLE.LISP）。没有窗口时（审计、REPL）什么都不做。
;;;
;;; 与 Emacs 对齐的几件事：
;;;
;;;   * 连续 kill（C-k C-k、M-d M-d……）接到**同一条**上，前面一条不新开；
;;;     C-M-w（APPEND-NEXT-KILL）之后的第一次 kill 也接上去。接的是 fragment：
;;;     节点直接相连，注解跟着节点数平移。
;;;   * 向后 kill（M-DEL）把新片段放在旧片段**前面**，阅读顺序才是对的。
;;;   * 环有上限 +KILL-RING-MAX+，最旧的被挤掉。
;;;   * YANK-POP 只在上一条命令是 YANK / YANK-POP 时工作：它删掉上一次粘进来的
;;;     那一段，换成环里的下一条。位置由命令层记在 KILL-RING-YANK-* 里。
;;;
;;; 字符串仍然被接受（KILL-RING-PUSH 会把纯文本包成一个只有文本与换行的 fragment）：
;;; 聊天面板的 C-c C-w、审计和临时调用方不需要先认识 document 类型。
(cl:in-package #:eikonal.base)

;;; ---------------------------------------------------------------------------
;;; 环本身
;;; ---------------------------------------------------------------------------

(defvar *kill-ring* '()
  "kill ring，**最新的在前**。元素是 EIKONAL.DOCUMENT:DOCUMENT-FRAGMENT。")

(defvar *kill-ring-index* 0
  "下一次 YANK-POP 取第几条（0 = 最新）。YANK 与任何新 kill 都把它归零。")

(defparameter +kill-ring-max+ 60
  "环里最多留多少条（Emacs 的 KILL-RING-MAX 默认也是 60）。")

(defvar *kill-ring-append-next* nil
  "为真时，下一次 kill 接到环顶而不是新开一条（APPEND-NEXT-KILL / C-M-w）。")

(defvar *last-command* nil
  "上一条执行完的命令名（符号）。界面层在每条命令结束时更新；审计可以自己绑。

  这里只用来判断「上一条是不是 kill」，从而决定这一条接上去还是新开。")

;;; 上一次 YANK 插入的范围，YANK-POP 要把它删掉再换一条。存 (行 列) 而不是缓冲区
;;; 偏移：撤销/编辑之后位置会变，但 YANK-POP 只紧跟在 YANK 后面，那时的行号列号
;;; 正好有效；存缓冲区也顺便挡住「切到别的缓冲区再按 M-y」。
(defvar *kill-ring-yank-buffer* nil)
(defvar *kill-ring-yank-start* nil)
(defvar *kill-ring-yank-end* nil)

(define-hook kill-ring-changed-hook
  :documentation
  "kill ring 变了之后跑；参数是环顶片段的**纯文本**（系统剪贴板只认字符串）。"
  :signature ((text string)))

;;; ---------------------------------------------------------------------------
;;; 来源（origin）
;;;
;;; 片段是快照，但用户从公式/图片/富文本跳到另一块缓冲区、另一种模式之后，常常还想
;;; 「回到刚才那个对象」。所以每次从缓冲区 kill 时，片段额外记一个 origin：源缓冲区
;;; 对象、当时的模式名、行/列范围、文件路径与 document 位置。切片、拼接、粘贴都不会
;;; 改它；它只回答「这段从哪来」。
;;;
;;; BUFFER 是**强引用**：环最多 +KILL-RING-MAX+ 条，回到原处需要它；缓冲区已经关掉时
;;; 查看命令会退回 PATH 或报「来源已关闭」。ORIGIN 是 base 层的数据，不认识 CLIM；
;;; 真正跳过去的 OPEN-KILL-RING-ORIGIN 由界面层实现。
;;; ---------------------------------------------------------------------------

(defstruct (kill-ring-origin
             (:constructor make-kill-ring-origin
                 (&key buffer name path mode start end
                       start-line start-column end-line end-column)))
  (buffer nil)
  (name nil)
  (path nil)
  (mode nil)
  ;; 片段在源缓冲区里的 document 范围（kill 当时的位置）。
  (start nil)
  (end nil)
  ;; 同一范围的行/列快照；回到原处与列表显示用它，缓冲区关闭后也还读得出来。
  (start-line nil)
  (start-column nil)
  (end-line nil)
  (end-column nil))

(defun kill-ring-origin-description (origin)
  "ORIGIN 的一行人话：缓冲区名 [模式] 起行:列–止行:列 路径。"
  (when origin
    (format nil "~a~@[ [~a]~] ~d:~d–~d:~d~@[  ~a~]"
            (or (kill-ring-origin-name origin) "(未命名)")
            (kill-ring-origin-mode origin)
            (1+ (or (kill-ring-origin-start-line origin) 0))
            (1+ (or (kill-ring-origin-start-column origin) 0))
            (1+ (or (kill-ring-origin-end-line origin) 0))
            (1+ (or (kill-ring-origin-end-column origin) 0))
            (let ((path (kill-ring-origin-path origin)))
              (and path (namestring path))))))

(defgeneric open-kill-ring-origin (origin)
  (:documentation
   "Move the editor to ORIGIN's source (buffer, mode and position).  The GUI
supplies the method; EIKONAL.BASE does not know how to switch buffers."))

;;; ---------------------------------------------------------------------------
;;; 读写
;;; ---------------------------------------------------------------------------

(defun kill-ring-empty-p ()
  (null *kill-ring*))

(defun kill-ring-length ()
  (length *kill-ring*))

(defun kill-ring-contents ()
  "环里的片段，最新的在前。返回一份新表，调用方改它不会动到环。"
  (copy-list *kill-ring*))

(defun kill-ring-current (&optional (index *kill-ring-index*))
  "第 INDEX 条片段（0 = 最新）；越界给 NIL。"
  (when (and (integerp index) (<= 0 index) (< index (length *kill-ring*)))
    (nth index *kill-ring*)))

(defun kill-ring-current-text (&optional (index *kill-ring-index*))
  "第 INDEX 条片段的纯文本投影；越界给 NIL。"
  (let ((fragment (kill-ring-current index)))
    (and fragment (doc:document-fragment-plain-text fragment))))

(defun kill-ring-current-origins (&optional (index *kill-ring-index*))
  "第 INDEX 条片段的来源记录，按片段顺序；越界或没有来源给 NIL。"
  (let ((fragment (kill-ring-current index)))
    (and fragment (doc:document-fragment-origins fragment))))

(defun kill-ring-current-origin (&optional (index *kill-ring-index*))
  "第 INDEX 条片段的第一条来源记录（最近一次 kill 的来源）。"
  (first (kill-ring-current-origins index)))

(defun clipboard-push-inline-object (object)
  "Put OBJECT in the kill ring as a one-node inline-object fragment.

This is the bridge for packages whose clipboard is structural (math copies a
subexpression, not a string): a later C-y in a document inserts the object
itself, and CLIPBOARD-CURRENT-INLINE-OBJECTS can hand it back to the package."
  (kill-ring-push
   (doc:make-document-fragment
    :nodes (list (doc:make-inline-object object))))
  object)

(defun clipboard-push-text (text)
  "Put TEXT on the kill ring as a text fragment; return TEXT.

The text half of the clipboard bridge: a package that copied a character range
can publish it for ordinary yank, not only keep it in a private clipboard."
  (kill-ring-push text)
  text)

(defun clipboard-current-text (&optional (index 0))
  "The plain-text projection of kill-ring entry INDEX, or NIL.

This is the text half of the clipboard bridge: a package that wants to paste
ordinary text into its own object reads this, while CLIPBOARD-CURRENT-INLINE-
OBJECTS serves structural objects."
  (kill-ring-current-text index))

(defun clipboard-current-inline-objects (&optional (index 0))
  "The inline objects in kill-ring entry INDEX, in order; NIL when none.

A package reads its own object type out of this (math takes FORMULA objects) and
falls back to its private clipboard only when the ring has nothing relevant."
  (let ((fragment (kill-ring-current index)))
    (when fragment
      (loop for node in (doc:document-fragment-nodes fragment)
            when (typep node 'doc:inline-object)
              collect (doc:node-object node)))))

(defun kill-ring-reset-index ()
  (setf *kill-ring-index* 0)
  (kill-ring-current))

(defun kill-ring-fragment-of (thing)
  "THING 作为环里的一个片段：字符串包成文本片段，document-fragment 原样。"
  (cond ((stringp thing)
         (doc:document-fragment (doc:make-text-document thing)))
        ((doc:document-fragment-p thing) thing)
        (t (error "kill ring 只收字符串或 document-fragment：~s。" thing))))

(defun kill-ring-push (thing &key append prepend origin)
  "把 THING（字符串或 document-fragment）放进环，返回环顶片段。

ORIGIN 是这次 kill 的来源（KILL-RING-ORIGIN，或它的列表），会附在片段上；从缓冲区
复制时由 KILL-FRAGMENT 填，程序直接 push 时可以不给。片段已有的来源保留在前，新的
来源接在后面。

APPEND 为真时接到现有环顶（环空则等同新开）；PREPEND 再为真时把 THING 放在旧内容
**前面**（向后 kill 用），否则放后面。接的是节点序列：旧片段与新片段用
FRAGMENT-CONCATENATE 连起来，注解按节点数平移，来源按片段顺序合并。

空的片段（没有节点）不进环 —— C-k 在缓冲区末尾按一下不该把上一条 kill 顶掉。只含
行内对象、纯文本为空串的片段**要进**：那是复制了一个公式或一张图。环变了会跑
KILL-RING-CHANGED-HOOK（参数是环顶的纯文本投影）；那一步出错不能反过来把编辑弄失败，
所以吞掉（钩子自己该把错误报出来）。"
  (let ((fragment (kill-ring-fragment-of thing)))
    (when origin
      (setf fragment
            (doc:fragment-with-origins
             fragment
             (append (doc:document-fragment-origins fragment)
                     (if (listp origin) origin (list origin))))))
    (unless (doc:fragment-empty-p fragment)
      (cond ((and append *kill-ring*)
             (setf (first *kill-ring*)
                   (if prepend
                       (doc:fragment-concatenate fragment (first *kill-ring*))
                       (doc:fragment-concatenate (first *kill-ring*) fragment))))
            (t
             (push fragment *kill-ring*)
             (when (> (length *kill-ring*) +kill-ring-max+)
               (setf *kill-ring* (subseq *kill-ring* 0 +kill-ring-max+)))))
      (setf *kill-ring-index* 0)
      ;; 钩子出错不该让 kill 失败，但也不能静默吞：留一行给人看。
      (handler-case
          (run-hook kill-ring-changed-hook
                    (doc:document-fragment-plain-text (first *kill-ring*)))
        (error (condition)
          (format *error-output* "~&kill-ring 变更钩子出错：~a~%" condition)))
      (first *kill-ring*))))

(defun kill-ring-rotate ()
  "把 YANK-POP 的指针往旧的方向挪一条，返回那条片段；已经到最旧就给 NIL（指针不动）。"
  (when (< (1+ *kill-ring-index*) (length *kill-ring*))
    (incf *kill-ring-index*)
    (kill-ring-current)))

(defun kill-ring-reset ()
  "忘掉整个环与上一次 YANK 的范围（审计之间、或者以后「清空 kill ring」用）。"
  (setf *kill-ring*              '()
        *kill-ring-index*        0
        *kill-ring-append-next*  nil
        *kill-ring-yank-buffer*  nil
        *kill-ring-yank-start*   nil
        *kill-ring-yank-end*     nil)
  (values))

;;; ---------------------------------------------------------------------------
;;; 上一次 YANK 的范围
;;; ---------------------------------------------------------------------------

(defun kill-ring-note-yank (buffer start end)
  "记下 YANK 在 BUFFER 里插入的范围 START / END（都是 (行 . 列) 的形式）。"
  (setf *kill-ring-yank-buffer* buffer
        *kill-ring-yank-start*  (cons (first start) (second start))
        *kill-ring-yank-end*    (cons (first end) (second end)))
  buffer)

(defun kill-ring-clear-yank ()
  (setf *kill-ring-yank-buffer* nil
        *kill-ring-yank-start*  nil
        *kill-ring-yank-end*    nil)
  (values))
