;;; kill ring：Emacs 那种「剪切/复制都进同一个环，C-y 取最近一条，M-y 往回翻」的
;;; 粘贴来源。
;;;
;;; 为什么放在 base 而不是 text.editing：
;;;
;;;   * 环是**整个编辑器一份**，不是每个缓冲区一份。Emacs 里在 A 缓冲区 C-w、到 B
;;;     缓冲区 C-y 能粘出来；text.editing 的 insertion-stack 挂在 site 上，跟着缓冲区
;;;     走，正好不该是它的语义。
;;;   * 环里的东西是纯文本。命令层（DELETE-TABLE.LISP）把一次 kill 删下来的正文交给
;;;     这里，粘贴时再取回去；这一层不认识光标、缓冲区，也不认识 CLIM。
;;;   * 系统剪贴板不在这里直接调：base 不依赖 CLIM。环变了就跑
;;;     KILL-RING-CHANGED-HOOK，GUI 那一层挂一个「把最新一条发布到 :CLIPBOARD」的
;;;     回调（见 DELETE-TABLE.LISP）。没有窗口时（审计、REPL）什么都不做。
;;;
;;; 与 Emacs 对齐的几件事：
;;;
;;;   * 连续 kill（C-k C-k、M-d M-d……）接到**同一条**上，前面一条不新开；
;;;     C-M-w（APPEND-NEXT-KILL）之后的第一次 kill 也接上去。
;;;   * 向后 kill（M-DEL）把新正文放在旧正文**前面**，阅读顺序才是对的。
;;;   * 环有上限 +KILL-RING-MAX+，最旧的被挤掉。
;;;   * YANK-POP 只在上一条命令是 YANK / YANK-POP 时工作：它删掉上一次粘进来的
;;;     那一段，换成环里的下一条。位置由命令层记在 KILL-RING-YANK-* 里。

(cl:in-package #:eikonal.base)

;;; ---------------------------------------------------------------------------
;;; 环本身
;;; ---------------------------------------------------------------------------

(defvar *kill-ring* '()
  "kill ring，**最新的在前**。元素是字符串。")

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
  "kill ring 变了之后跑；参数是环顶那条正文。GUI 用它把正文发布到系统剪贴板。")

;;; ---------------------------------------------------------------------------
;;; 读写
;;; ---------------------------------------------------------------------------

(defun kill-ring-empty-p ()
  (null *kill-ring*))

(defun kill-ring-length ()
  (length *kill-ring*))

(defun kill-ring-contents ()
  "环里的正文，最新的在前。返回一份新表，调用方改它不会动到环。"
  (copy-list *kill-ring*))

(defun kill-ring-current (&optional (index *kill-ring-index*))
  "第 INDEX 条（0 = 最新）；越界给 NIL。"
  (when (and (integerp index) (<= 0 index) (< index (length *kill-ring*)))
    (nth index *kill-ring*)))

(defun kill-ring-reset-index ()
  (setf *kill-ring-index* 0)
  (kill-ring-current))

(defun kill-ring-push (text &key append prepend)
  "把 TEXT 放进环，返回环顶。

APPEND 为真时接到现有环顶（环空则等同新开）；PREPEND 再为真时 TEXT 放在旧正文
**前面**（向后 kill 用），否则放后面。

空正文不进环 —— C-k 在缓冲区末尾按一下不该把上一条 kill 顶掉。环变了会跑
KILL-RING-CHANGED-HOOK；那一步出错不能反过来把编辑弄失败，所以吞掉（钩子自己该
把错误报出来）。"
  (when (and text (plusp (length text)))
    (let ((text (if (stringp text) text (princ-to-string text))))
      (cond ((and append *kill-ring*)
             (setf (first *kill-ring*)
                   (if prepend
                       (concatenate 'string text (first *kill-ring*))
                       (concatenate 'string (first *kill-ring*) text))))
            (t
             (push text *kill-ring*)
             (when (> (length *kill-ring*) +kill-ring-max+)
               (setf *kill-ring* (subseq *kill-ring* 0 +kill-ring-max+)))))
      (setf *kill-ring-index* 0)
      (ignore-errors (run-hook kill-ring-changed-hook (first *kill-ring*)))
      (first *kill-ring*))))

(defun kill-ring-rotate ()
  "把 YANK-POP 的指针往旧的方向挪一条，返回那一条；已经到最旧就给 NIL（指针不动）。"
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
