;;; 文件的读与写：把一条路径打开成标签页、把缓冲区的正文存回盘上。
;;;
;;; 两种外部表示，**由后缀分派**（见 eikonal.base 的 DOCUMENT-FILE-P）：
;;;
;;;   * `.eikon` —— eikonal 文档：一个页面，写成可运行的形式。读它**就是跑它**（跑完
;;;     得到一个页面，见 eikonal.base 的 LOAD-DOCUMENT-FROM-STREAM），公式这样的行内
;;;     对象原样保住；
;;;   * 其余 —— 纯文本，按 UTF-8 读写。
;;;
;;; 打开一条路径得到两种东西：
;;;
;;;   * **目录** → 锚点标签页（MAKE-ANCHOR-BUFFER）：不读不列，正文只有一行路径。
;;;     它的用处是给 AI 定工作目录（见 chat.lisp 的 BUFFER-ANCHOR）；
;;;   * **文件** → 正文从盘上读进来（MAKE-FILE-BUFFER）。
;;;
;;; 读或写之后都叫一声 NOTE-BUFFER-SAVED：从这一刻起「盘上那份 == 现在这份」。改没改
;;; 是问出来的（BUFFER-MODIFIED-P 比文档形式），不是每键置位的一个标志 —— 理由见
;;; file-io.lisp 里那一段。
;;;
;;; **为什么不用 ESCLADOS 的 FRAME-MAKE-BUFFER-FROM-STREAM / FRAME-SAVE-BUFFER-TO-STREAM**：
;;; 那一对协议只看流、不看路径，而格式正是**由路径的后缀**定的（.eikon 还是纯文本），
;;; 拿不到路径就分派不了。所以这里的入口是路径，不是流。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 读一块缓冲区、写一块缓冲区
;;; ---------------------------------------------------------------------------

(defun path-file-format (path)
  "PATH 该按哪种外部表示读写；由 BASE:*FILE-FORMATS* 按后缀决定。

默认只有 :DOCUMENT（.eikon）与 :TEXT（纯文本）；扩展用 BASE:REGISTER-FILE-FORMAT 登记
新的格式，再在下面 READ-PATH-INTO-BUFFER / %WRITE-BUFFER-TO-STREAM 里加一个 case 分支。
"
  (base:file-format-for-path path))

(defun file-writable-p (path)
  "Whether the process may write PATH; missing/unreadable files count as writable.

Uses POSIX access, so a chmod-readonly file opens read-only in the editor without
needing a sidecar state file.
"
  (handler-case
      (progn (sb-posix:access path sb-posix:w-ok) t)
    (error () nil)))

(defun refresh-buffer-read-only (buffer)
  "Re-check BUFFER's file permissions; a now-unwritable file becomes read-only.

Does not clear a read-only flag that came from the file's own `.eikon` header: it only
adds the filesystem-level refusal.
"
  (let ((path (and buffer (buffer-file buffer))))
    (when (and path (not (file-writable-p path)))
      (setf (base:buffer-read-only-p buffer) t))
    buffer))

(defun call-with-buffer-read-edits (buffer function)
  "在 BUFFER 上跑一次「读盘写正文」，必要时挂起当前命令的事务。

命令边界会在**当前缓冲区**上开一个事务；打开文件/恢复快照是在**另一块**新缓冲区上
写正文。document 层禁止一个事务跨文档（撤销分组会乱），所以先把外层事务挂起，
写完自己的事务再恢复。同一块缓冲区（重读当前文件）仍留在外层事务里。
"
  (let ((transaction (doc:current-document-transaction)))
    (if (and transaction
             (not (eq (doc:document-transaction-document transaction)
                      buffer)))
        (doc:call-with-document-transaction-suspended
         function buffer)
        (funcall function))))

(defun read-path-into-buffer (buffer path &key (hooks t))
  "把 PATH 的正文读进 BUFFER（.eikon 走文档、其余按 UTF-8 纯文本），读完就算「盘上那份」。

HOOKS 为 NIL 时不跑 BEFORE/AFTER-READ-HOOK：REVERT 先把文件读进临时缓冲区，钩子必须
落到真正被重读的那块缓冲区上，不能落在临时对象上。

`.eikon` 那一支是**载入并运行**：文件跑完给出一个页面，把它的元素插进缓冲区（见
eikonal.base 的 LOAD-DOCUMENT）。所以打开一个 .eikon 与 `(load \"…\")` 是一回事 —— 它是
可执行文件，只该打开信得过的（见 file-io.lisp 文件头那段）。

BUFFER 得是空的：这是「打开一个文件」，不是「往现在这块里插」—— 落盘的标签页都是新造
的缓冲区（见 MAKE-FILE-BUFFER），所以这里不擦也不删。"
  ;; 读进来的是「盘上那份」，不是用户的编辑：撤销历史从这里重新开始。命令里的编辑记在
  ;; 当前命令的 document 事务上，命令外的直接编辑由 document 自己兜底开事务；这一句是
  ;; 给「往一块已经有历史的缓冲区里重读」留的保证 —— 那种时候旧历史已经对不上了。
  (when hooks
    (base:run-hook-for-buffer base:before-read-hook buffer buffer path))
  (doc:document-clear-undo-history buffer)
  (let ((cursor (edit:point buffer)))
    (call-with-buffer-read-edits
     buffer
     (lambda ()
       (if (eq (path-file-format path) :document)
           (let ((document (base:load-document path)))
             (insert-document buffer (base:document-elements document)
                              :cursor cursor)
             (setf (base:buffer-read-only-p buffer)
                   (base:document-read-only-p document)))
           (with-open-file (in path :direction :input :external-format :utf-8)
             (base:fill-buffer-from-stream cursor in))))))
  ;; 文件系统层面的只读（chmod -w）直接反映到缓冲区；.eikon 头里的标志已在上面的分支设过。
  (unless (file-writable-p path)
    (setf (base:buffer-read-only-p buffer) t))
  (base:note-buffer-saved buffer)
  ;; 读入也是一次「与盘同步」：记下写盘时间，之后 SAVE-BUFFER 才比得出「盘上又变了」；
  ;; 不记的话外部改动检查永远看到 NIL，静默覆盖照旧。
  (setf (buffer-file-write-time buffer) (file-write-date path)
        (buffer-file-saved-p buffer) t
        (base:buffer-file-format buffer) (path-file-format path))
  (when hooks
    (base:run-hook-for-buffer base:after-read-hook buffer buffer path))
  buffer)

(defun %write-buffer-to-stream (buffer path stream)
  "把 BUFFER 按 PATH 的后缀选定的格式写进 STREAM。编码失败在关流之前抛。"
  (if (eq (path-file-format path) :document)
      (base:write-document-to-stream buffer stream)
      (base:write-buffer-to-stream buffer stream)))

(defun write-buffer-to-path (buffer path)
  "把 BUFFER 的正文写进 PATH（.eikon 走文档、其余按 UTF-8 纯文本），并把它记成「盘上那份」：
filepath 换成 PATH、写盘时间记下、改动归零。返回 PATH。

**先写同目录临时文件，成功后再 rename**。以前这里直接 `:supersede` 打开目标文件，SBCL
在打开那一刻就把旧文件截断了；随后某个对象的 MAKE-LOAD-FORM 一报错，用户手里就只剩
一个空文件（实测：一个 208 字节的 .eikon 插入 box-object 后保存，文件直接消失）。原子替换
把「编码失败」与「已有文件」分开：失败只删临时文件，旧文件一个字节不动。

临时文件 -> 原文件这一步还负责**保留权限位、跟随符号链接**：见
BASE:CALL-WITH-ATOMIC-OUTPUT-FILE（0600 的文件存完仍是 0600，别把秘密文件写成 0644）。

写不成功就报错，**不**动 filepath、不更新写盘时间 —— 没写成的文件不该被当成本缓冲区
以后的地方。"
  (let ((path (pathname path)))
    ;; SE1: an agent save path must not write a boundary/TCB file.  The owner's
    ;; interactive commands run without *SELFMOD-AGENT-OPERATION*.
    (when (and eikonal.selfmod:*selfmod-agent-operation*
               (eikonal.selfmod:selfmod-protected-path-p path))
      (eikonal.selfmod:selfmod-check-path path :operation :save-buffer))
    ;; 存盘前钩子：可以在这里拒绝写盘（报错），此时旧文件一个字节都还没动。
    (base:run-hook-for-buffer base:before-save-hook buffer buffer path)
    (base:call-with-atomic-output-file
     path (lambda (out) (%write-buffer-to-stream buffer path out)))
    (setf (buffer-filepath buffer) path
          (buffer-file-write-time buffer) (file-write-date path)
          (buffer-file-saved-p buffer) t
          (base:buffer-file-format buffer) (path-file-format path))
    (base:note-buffer-saved buffer)
    (base:run-hook-for-buffer base:after-save-hook buffer buffer path)
    path))

(defun buffer-file (buffer)
  "BUFFER 已经落盘的那个**文件**路径；没落过盘、或者落的是个目录就给 NIL。

目录那条不算：目录标签页是锚点（正文只有一行路径），它不是「一块文件的内容」。"
  (let ((path (with-noted-errors () (buffer-filepath buffer))))
    (and path (not (base:directory-pathname-p path)) path)))

;;; ---------------------------------------------------------------------------
;;; 存
;;; ---------------------------------------------------------------------------

(defun read-path-argument (frame prompt)
  "在迷你缓冲上问一条路径，相对路径按进程当前目录补全；空串与 Escape 都算取消，给 NIL。

用 READ-MINIBUFFER-LINE 而不是 CLIM 的 ACCEPT：理由见它的文档字符串（ACCEPT 在迷你
缓冲上要么吃键要么报错）。"
  (let ((input (eikonal.editor.chat:read-minibuffer-line
                (eikonal.clim:frame-standard-input frame) prompt)))
    (when input                       ; NIL = Escape 取消
      (let ((input (string-trim '(#\Space #\Tab #\Return #\Newline) input)))
        (when (plusp (length input))
          (let ((given (uiop:parse-native-namestring input)))
            (if (uiop:absolute-pathname-p given)
                given
                (merge-pathnames given (uiop:getcwd)))))))))

(define-condition file-save-conflict (base:eikonal.error)
  ((path :initarg :path :reader file-save-conflict-path))
  (:report (lambda (condition stream)
             (format stream "磁盘上的 ~a 比缓冲区里的版本新；保存会覆盖它。"
                     (file-save-conflict-path condition)))))

(defun buffer-external-change-p (buffer)
  "BUFFER 的文件在盘上是不是比它读入/存出时更新。

只对**已经落过盘**的缓冲区有意义：从没读写过的（file-write-time 为 NIL）没有可比基准。
AI 工具或别的编辑器改了盘上的文件时，这里为真；保存前问一声，别静默覆盖。
"
  (let ((path (buffer-file buffer))
        (known (with-noted-errors () (buffer-file-write-time buffer))))
    (and path known
         (let ((disk (with-noted-errors () (file-write-date path))))
           (and disk (> disk known))))))

(defun save-buffer-file (buffer &optional (frame eikonal.clim:*application-frame*))
  "存 BUFFER：有文件就写回去；没有（或者那是个目录标签页）就问一个路径，当成另存。"
  ;; 聊天输入框那块缓冲区不是页面、也没有文件（见 chat.lisp）—— 人可能正把字打在那里
  ;; 时按了 C-x C-s，那不该变成「给这句话找一个文件存起来」。
  (when (and frame
             (with-noted-errors () (eq buffer (frame-chat-input-buffer frame))))
    (display-message "那块是聊天输入框，不用存盘。")
    (return-from save-buffer-file nil))
  ;; 目录标签页是 AI 的锚点，正文只有一行路径：BUFFER-FILE 对它给 NIL，于是原来会掉进
  ;; 「另存为」——把那一行路径写进一个新文件，还顺手把标签页的 filepath 改成它，锚点跟
  ;; 着变了。C-x C-s 该说清楚这里没有内容可存。
  (let ((filepath (with-noted-errors () (buffer-filepath buffer))))
    (when (and filepath (base:directory-pathname-p filepath))
      (display-message "这是一个目录标签页（AI 的锚点），没有内容可存。")
      (return-from save-buffer-file nil)))
  ;; 只读缓冲区（超大页/坏页的源码分页、只读页）不能把当前显示的一段写回原文件。
  (when (base:buffer-read-only-p buffer)
    (display-message "缓冲区是只读的，不能保存：~a"
                          (or (with-noted-errors () (buffer-filepath buffer))
                              (eikonal.clim.esa.utils:name buffer)))
    (return-from save-buffer-file nil))
  (let ((path (buffer-file buffer)))
    (if path
        (progn
          (when (buffer-external-change-p buffer)
            ;; 盘上的版本更新了：AI 的 edit/write、另一个编辑器、git 都可能。
            ;; 不在命令体里自己问 yes/no：失败点建立 restart，由命令边界的恢复选择器
            ;; （人）或 :recovery（agent 重调）来选，结果都进同一个 COMMAND-OUTCOME。
            (restart-case
                (error 'file-save-conflict :path path)
              (:overwrite ()
                :report "覆盖磁盘上的版本"
                (write-buffer-to-path buffer path)
                (display-message "已覆盖：~a" (namestring path))
                (return-from save-buffer-file path))
              (:save-as ()
                :report "另存到别的路径"
                (return-from save-buffer-file (save-buffer-as buffer frame)))
              (:cancel ()
                :report "取消保存，保留磁盘版本"
                (display-message "没有覆盖；C-x C-r 可重读磁盘版本")
                (return-from save-buffer-file nil))))
          (write-buffer-to-path buffer path)
          (display-message "已保存：~a" (namestring path))
          path)
        (save-buffer-as buffer frame))))

(defun save-buffer-as (buffer &optional (frame eikonal.clim:*application-frame*))
  "问一个路径把 BUFFER 存过去（另存），此后它就是本缓冲区的文件。

原来没有文件的（新缓冲区、目录标签页）顺手改个名：菜单表是按名字建条目的，
叫「*scratch*」而盘上叫 note.txt 会让人以为存错了地方。已经有过文件的就**不动名字**
（Emacs 也这样：另存不改一个本来就有名字的缓冲区）。"
  (let ((path (read-path-argument frame "Write file: ")))
    (unless path
      (display-message "没有输入路径，取消")
      (return-from save-buffer-as nil))
    (let ((had-file (buffer-file buffer)))
      (write-buffer-to-path buffer path)
      ;; 另存之后旧路径的 autosave 快照不该再出现（否则下次启动会被误恢复）。
      (when (and had-file (not (equal had-file path))
                 (fboundp 'autosave-forget-saved-buffer))
        (handler-case (autosave-forget-saved-buffer buffer had-file) (error () nil)))
      (unless had-file
        (setf (eikonal.clim.esa.utils:name buffer)
              (unique-buffer-name
               frame (base:object-name (base:make-object path :kind :file)))))
      (display-message "已保存：~a" (namestring path))
      path)))

(eikonal.editor.base:define-internal-command (com-revert-buffer :name "Revert buffer from disk"
                                          :command-table global-table) ()
  "把当前缓冲区的正文按盘上那份重读，丢掉未保存的修改。

只在缓冲区有文件时有效；读之前不追问（这是显式的「放弃我的修改」命令）。

**先读进临时缓冲区，成功后才整体替换**：旧实现先 ERASE 再读，文件打不开/编码错误时
缓冲区已经空了，而且 READ-PATH-INTO-BUFFER 在开头就清掉撤销历史，连「擦除」都撤不回来。
"
  ;; 先看当前窗格的 session：`.md`/`.eikon` 是 tree document，不是 BUFFER。
  ;; 以前这里直接取 FRAME:CURRENT-BUFFER，而 tree 文档不在缓冲区表里 —— 打开 .md
  ;; 后按 C-x C-r 会重读**上一个**缓冲区（用户未保存的改动无声消失）。tree 文档
  ;; 走「重新装一次」：新 document、干净撤销历史、光标回开头。
  (let* ((session (handler-case (eikonal.editor.surface:current-document-session) (error () nil)))
         (document (and session (base:session-document session))))
    (when (and document (not (typep document 'base:buffer)))
      ;; tree 文档走「原地重读」：新 document、新 session，旧撤销历史跟着旧 document
      ;; 一起丢掉。以前这里调 OPEN-TREE-MAIN-SURFACE，而它在同一路径已经显示时**拒绝
      ;; 重读**（还提示「切回原页面」），于是 C-x C-r 对页面等于没做（2026-11-27）。
      (handler-case
          (let ((fresh (eikonal.editor.surface:document-current-reload :force t)))
            (if (null fresh)
                (display-message "这份文档没有对应的文件")
                (let ((reloaded (base:session-document fresh)))
                  (display-message "已从磁盘重读：~a（~d 个节点）"
                                        (namestring (base:document-pathname reloaded))
                                        (doc:document-node-count reloaded)))))
        (error (condition)
          (display-message "重读失败：~a" condition)))
      (return-from com-revert-buffer nil)))
  (let* ((buffer (eikonal.clim.esa.frame:current-buffer))
         (path (and buffer (buffer-file buffer))))
    (if (null path)
        (display-message "这块缓冲区没有对应的文件")
        (let ((source (base:make-text-buffer-from-string "")))
          ;; 临时缓冲区也照正常路径读：.eikon 求值/编码/对象插入都在这里完成；失败时
          ;; 原 BUFFER 没有被碰过。钩子不挂在临时对象上，成功后再对原缓冲区跑。
          (base:run-hook-for-buffer base:before-read-hook buffer buffer path)
          (setf (buffer-filepath source) path)
          (read-path-into-buffer source path :hooks nil)
          (%replace-buffer-from-source buffer source)
          ;; 只读、写盘时间、文件格式都跟盘上那份走；filepath 保持原路径。
          (setf (base:buffer-read-only-p buffer) (base:buffer-read-only-p source)
                (buffer-file-write-time buffer) (buffer-file-write-time source)
                (buffer-file-saved-p buffer) t
                (base:buffer-file-format buffer) (base:buffer-file-format source))
          (base:note-buffer-saved buffer)
          (base:run-hook-for-buffer base:after-read-hook buffer buffer path)
          ;; 重读后旧撤销历史对不上；清掉它（当前事务若已开着，命令提交后仍会留下
          ;; 一条可撤销的「重读」，比旧行为更安全）。
          (doc:document-clear-undo-history buffer)
          (display-message "已从磁盘重读：~a" (namestring path))))))

(eikonal.editor.base:define-user-command (revert-buffer :from com-revert-buffer :name "Revert buffer from disk"
                                                 :command-table global-table
                                                 :safety :destructive :approval :ask
                                                 :undo-group t :agent-callable :conditional
                                                 :discards-unsaved t
                                                 :condition "缓冲区必须已有文件") ()
  "用户入口：按盘上那份重读当前缓冲区。")

(set-key 'revert-buffer 'global-table '((#\x :control) (#\r :control)))
