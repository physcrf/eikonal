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
  (let ((transaction (eikonal.document:current-document-transaction)))
    (if (and transaction
             (not (eq (eikonal.document:document-transaction-document transaction)
                      buffer)))
        (eikonal.document:call-with-document-transaction-suspended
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
  (eikonal.document:document-clear-undo-history buffer)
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
  (let ((input (read-minibuffer-line
                (eikonal.clim:frame-standard-input frame) prompt)))
    (when input                       ; NIL = Escape 取消
      (let ((input (string-trim '(#\Space #\Tab #\Return #\Newline) input)))
        (when (plusp (length input))
          (let ((given (uiop:parse-native-namestring input)))
            (if (uiop:absolute-pathname-p given)
                given
                (merge-pathnames given (uiop:getcwd)))))))))

(define-condition file-save-conflict (eikonal.base:eikonal.error)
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
    (mini:display-message "那块是聊天输入框，不用存盘。")
    (return-from save-buffer-file nil))
  ;; 目录标签页是 AI 的锚点，正文只有一行路径：BUFFER-FILE 对它给 NIL，于是原来会掉进
  ;; 「另存为」——把那一行路径写进一个新文件，还顺手把标签页的 filepath 改成它，锚点跟
  ;; 着变了。C-x C-s 该说清楚这里没有内容可存。
  (let ((filepath (with-noted-errors () (buffer-filepath buffer))))
    (when (and filepath (base:directory-pathname-p filepath))
      (mini:display-message "这是一个目录标签页（AI 的锚点），没有内容可存。")
      (return-from save-buffer-file nil)))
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
                (mini:display-message "已覆盖：~a" (namestring path))
                (return-from save-buffer-file path))
              (:save-as ()
                :report "另存到别的路径"
                (return-from save-buffer-file (save-buffer-as buffer frame)))
              (:cancel ()
                :report "取消保存，保留磁盘版本"
                (mini:display-message "没有覆盖；C-x C-r 可重读磁盘版本")
                (return-from save-buffer-file nil))))
          (write-buffer-to-path buffer path)
          (mini:display-message "已保存：~a" (namestring path))
          path)
        (save-buffer-as buffer frame))))

(defun save-buffer-as (buffer &optional (frame eikonal.clim:*application-frame*))
  "问一个路径把 BUFFER 存过去（另存），此后它就是本缓冲区的文件。

原来没有文件的（新缓冲区、目录标签页）顺手改个名：菜单表是按名字建条目的，
叫「*scratch*」而盘上叫 note.txt 会让人以为存错了地方。已经有过文件的就**不动名字**
（Emacs 也这样：另存不改一个本来就有名字的缓冲区）。"
  (let ((path (read-path-argument frame "Write file: ")))
    (unless path
      (mini:display-message "没有输入路径，取消")
      (return-from save-buffer-as nil))
    (let ((had-file (buffer-file buffer)))
      (write-buffer-to-path buffer path)
      ;; 另存之后旧路径的 autosave 快照不该再出现（否则下次启动会被误恢复）。
      (when (and had-file (not (equal had-file path))
                 (fboundp 'autosave-forget-saved-buffer))
        (handler-case (autosave-forget-saved-buffer buffer had-file) (error () nil)))
      (unless had-file
        (setf (utils:name buffer)
              (unique-buffer-name
               frame (base:object-name (base:make-object path :kind :file)))))
      (mini:display-message "已保存：~a" (namestring path))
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
  (let* ((session (handler-case (current-document-session) (error () nil)))
         (document (and session (base:session-document session))))
    (when (and document (not (typep document 'base:buffer)))
      (let ((path (base:document-pathname document)))
        (cond
          ((null path)
           (mini:display-message "这份文档没有对应的文件"))
          (t
           (handler-case
               (progn
                 ;; 先读一遍确认可读；失败时旧 document 一个字节都不动。
                 (base:tree-document-load path)
                 (open-tree-main-surface path)
                 (mini:display-message "已从磁盘重读：~a" (namestring path)))
             (error (condition)
               (mini:display-message "重读失败：~a" condition)))))
        (return-from com-revert-buffer nil))))
  (let* ((buffer (frame:current-buffer))
         (path (and buffer (buffer-file buffer))))
    (if (null path)
        (mini:display-message "这块缓冲区没有对应的文件")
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
          (eikonal.document:document-clear-undo-history buffer)
          (mini:display-message "已从磁盘重读：~a" (namestring path))))))

(eikonal.editor.base:define-user-command (revert-buffer :from com-revert-buffer :name "Revert buffer from disk"
                                                 :command-table global-table
                                                 :safety :destructive :approval :ask
                                                 :undo-group t :agent-callable :conditional
                                                 :condition "缓冲区必须已有文件") ()
  "用户入口：按盘上那份重读当前缓冲区。")

(tbl:set-key 'revert-buffer 'global-table '((#\x :control) (#\r :control)))

;;; ---------------------------------------------------------------------------
;;; 开
;;; ---------------------------------------------------------------------------

(defun find-buffer-for-object (object &optional (frame eikonal.clim:*application-frame*))
  "FRAME 里已经打开着 OBJECT 的那个标签页；没有就 NIL。"
  (let ((path (namestring (base:object-path object))))
    (find-if (lambda (buffer)
               (let ((filepath (with-noted-errors () (buffer-filepath buffer))))
                 (and filepath (equal (namestring filepath) path))))
             (frame:buffers frame))))

(defun make-anchor-buffer (object &optional (frame eikonal.clim:*application-frame*))
  "给**目录**对象造一个「锚点标签页」用的缓冲区：名字取对象名（在 FRAME 里不重复），
filepath 记着那条目录，正文只有一行路径。

它只是个锚点 —— 不读什么、不列目录、不保存（目录没有「一份内容」）。文件标签页走
MAKE-FILE-BUFFER，正文是真读进来的。"
  (let ((buffer (base:make-text-buffer-from-string "")))
    (setf (utils:name buffer) (unique-buffer-name frame (base:object-name object)))
    (setf (buffer-filepath buffer) (base:object-path object))
    (call-with-buffer-read-edits
     buffer
     (lambda ()
       (with-input-from-string
           (stream (format nil "~a~%" (namestring (base:object-path object))))
         (base:fill-buffer-from-stream (edit:point buffer) stream))))
    ;; 正文是这里造出来的（不是从盘上读的），所以对这块缓冲区来说「盘上那份」就是它。
    (base:note-buffer-saved buffer)
    buffer))

(defun make-file-buffer (object &optional (frame eikonal.clim:*application-frame*))
  "给**文件**对象造标签页：名字取文件名（在 FRAME 里不重复）、filepath 记那条路径、
正文从盘上读进来（.eikon 走文档，其余按 UTF-8 纯文本，见 READ-PATH-INTO-BUFFER）。

**filepath 要在读之前记上**：读的一侧（还有「改了没改」的判断、C-x C-s 存回哪儿）都是
照 filepath 认这块缓冲区是哪个文件的。

读完按文件类型选 major mode（见 BASE:FIND-MODE-FOR-PATHNAME）：显式 `-*- mode:`、
精确文件名、shebang、后缀，四选一；没有关联就保持没有模式（fundamental 行为）。"
  (let* ((path (base:object-path object))
         (mode (base:find-mode-for-pathname path))
         ;; DS1 P4：文件缓冲区一律 document 存储。:TEXT 是纯文本；
         ;; :DOCUMENT 的页面元素由 insert-document 写成节点（对象节点已支持），
         ;; 保存用 document-of-buffer 的 document 投影。
         (buffer (base:make-text-buffer-from-string "")))
    (setf (utils:name buffer) (unique-buffer-name frame (base:object-name object)))
    (setf (buffer-filepath buffer) path)
    (read-path-into-buffer buffer path)
    (when mode
      (set-buffer-mode buffer mode frame))
    buffer))

(defvar *tree-document-frames* '()
  "路径 → 打开它的 document surface frame。同一个 tree 文档不重复开窗口。")

(defun live-tree-document-frame (path)
  (let ((frame (cdr (assoc (pathname path) *tree-document-frames*
                           :test #'equal))))
    (and frame
         (member (eikonal.clim:frame-state frame) '(:enabled :shrunk))
         frame)))

(defun tree-document-session-read-only-p (path document)
  "打开 tree 文档时的只读门：页面 header 或文件权限。"
  (or (base:document-read-only document)
      (not (file-writable-p path))))

(defun open-tree-document-path (path)
  "把一个已注册的 tree 文档打开成独立 document surface frame。

页面里的对象不进 buffer 行：格式的 reader 读页面、建节点；只读 header 进 session
的只读门。已经开着同一个路径就抬起来，不重复开。
"
  (let* ((path (pathname path))
         (object (base:make-object path :kind :file))
         (live (live-tree-document-frame path)))
    (if live
        (progn
          (with-noted-errors () (eikonal.clim:raise-frame live))
          object)
        (let* ((format (base:document-format-for-path path))
               (document (base:tree-document-load path))
               (session (base:make-document-session
                         document
                         :mode (and format
                                    (base:find-mode (base:document-format-mode format)))
                         :backend :tree
                         :read-only (tree-document-session-read-only-p
                                     path document)))
               (frame (eikonal.editor.base:open-document-session
                       session
                       :title (file-namestring path))))
          (setf *tree-document-frames*
                (acons path frame
                       (remove path *tree-document-frames*
                               :key #'car :test #'equal)))
          (mini:display-message "打开：~a（document surface）" (namestring path))
          object))))

(defun open-raw-source (path)
  "坏页面的逃生口：把 PATH 当纯文本只读打开。

`.eikon`/`.md` 解析失败时不该只剩「打不开」一条路：源码还在盘上，先让人看见它。
只在原始缓冲区里显示，保存仍然走原文件（只读，避免把页面写坏）。
"
  (let* ((object (base:make-object path :kind :file))
         (buffer (or (find-buffer-for-object object)
                     (let ((buffer (base:make-text-buffer-from-string "")))
                       (setf (utils:name buffer)
                             (unique-buffer-name nil (base:object-name object))
                             (buffer-filepath buffer) (base:object-path object)
                             (base:buffer-file-format buffer) :text)
                       (call-with-buffer-read-edits
                        buffer
                        (lambda ()
                          (with-open-file (in path :direction :input
                                                   :external-format :utf-8)
                            (base:fill-buffer-from-stream
                             (eikonal.text.editing:point buffer) in))))
                       (setf (base:buffer-read-only-p buffer) t
                             (buffer-file-saved-p buffer) t
                             (buffer-file-write-time buffer) (file-write-date path))
                       buffer))))
    (when buffer
      (show-buffer buffer)
      (mini:display-message "以纯文本只读打开 ~a（页面解析失败）"
                            (file-namestring path)))
    object))

(defun open-path (input)
  "按用户敲的路径 INPUT 打开一条路径：目录进 dired（dired 未加载时退回目录锚点
标签页）、文件把正文读进来。

已经开着就切过去。返回那个对象；路径不存在、或者读不出来就给 NIL。

**读不出来不许把错误放出去**：从命令里逃出去的错误进不了调试器，窗口会就此冻住
（同一机制见 CLOSE-BUFFER-TAB 的注释）。所以这里接住，在迷你缓冲里说一声。"
  (let* ((frame eikonal.clim:*application-frame*)
         (given (uiop:parse-native-namestring input))
         (absolute (if (uiop:absolute-pathname-p given)
                       given
                       (merge-pathnames given (uiop:getcwd))))
         (path (cond ((uiop:directory-exists-p absolute)
                      (uiop:ensure-directory-pathname absolute))
                     ((probe-file absolute))
                     (t nil))))
    (unless path
      (mini:display-message "没有这个路径：~a" input)
      (return-from open-path nil))
    ;; 从 dired/临时页打开一个**文件**：先关掉临时页，恢复原来的 session 和布局，
    ;; 否则文件会顶掉临时页，但临时页状态还挂着，下一次 Esc 又把文件换回去。
    ;;
    ;; **顺序不能反**：CLOSE-TEMPORARY-DOCUMENT 会把打开前的布局装回来，包括
    ;; `:OLD-EDITOR-VISIBLE`。先 `SET-EDITOR-VISIBLE` 再关页，从「只聊天 → dired 页 →
    ;; C-x C-f 开文件」这条路上，关页会把编辑区重新藏起来，文件装进看不见的窗格。
    (when (and (not (base:directory-pathname-p path))
               (fboundp 'temporary-document-open-p)
               (temporary-document-open-p frame))
      (close-temporary-document frame))
    ;; 开窗默认只显示聊天面板；C-x C-f / C-M-o / dired 打开文件时必须把编辑区
    ;; 放出来，否则文件被装进一个看不见的窗格（2026-11-16 GUI 审查 §1.2）。
    (when (and (typep frame 'eikonal)
               (not (frame-editor-visible-p frame)))
      (set-editor-visible frame t))
    ;; 已注册的 tree 文档内容真相是 document tree：先走 document surface，
    ;; 不造普通文本标签页。核心不知道具体后缀；`.eikon` 由 eikon 包注册。
    (when (and (not (base:directory-pathname-p path))
               (base:tree-document-format-p path))
      ;; 解析失败时失败点上挂着 :open-source（见 OPEN-TREE-MAIN-SURFACE）；有恢复项就
      ;; 交给命令边界/选择器，没有才在这里报一句 —— handler-case 会先展开栈，restart
      ;; 那时候已经没了。
      (handler-bind ((error (lambda (condition)
                              (unless (find-restart :open-source condition)
                                (mini:display-message "打不开 ~a：~a"
                                                      (namestring path) condition)
                                (return-from open-path nil)))))
        (let ((result (open-tree-main-surface path)))
          (refresh-info-panes frame)
          (return-from open-path result))))
    ;; 目录进 dired（设计见 documentation/dired.md）：dired 未加载时保留旧的目录
    ;; 锚点标签页路径。
    (when (base:directory-pathname-p path)
      (let ((open (cond
                    ((and (typep frame 'eikonal)
                          (fboundp 'open-dired-page))
                     (symbol-function 'open-dired-page))
                    ((fboundp 'open-dired)
                     (symbol-function 'open-dired)))))
        (when open
          (let ((result (funcall open path)))
            (refresh-info-panes frame)
            (return-from open-path result)))))
    (let* ((kind (if (base:directory-pathname-p path) :directory :file))
           (object (base:make-object path :kind kind))
           (buffer (or (find-buffer-for-object object)
                       (handler-case
                           (ecase kind
                             (:directory (make-anchor-buffer object))
                             (:file (make-file-buffer object)))
                         (error (condition)
                           (mini:display-message "打不开 ~a：~a"
                                                 (namestring path) condition))))))
      (unless buffer
        (return-from open-path nil))
      (show-buffer buffer)
      (refresh-info-panes frame)
      (mini:display-message "打开：~a（~a）" (base:object-name object) (namestring path))
      object)))

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(eikonal.editor.base:define-internal-command (com-open-object :name "Open object" :command-table global-table) ()
  "问一条路径（目录或文件）打开成标签页：目录只当锚点，文件把正文读进来。

它的 AI 接到右边的面板上（见 chat.lisp）。路径用 READ-MINIBUFFER-LINE 在迷你缓冲里读
（**不用 ACCEPT**，理由见它的文档字符串）：空的就当取消 —— 于是「按一次键、敲路径、
回车」就够，不会出现「第一次按只吃掉那一下」。"
  (let* ((frame eikonal.clim:*application-frame*)
         (path (read-path-argument frame "Path: ")))
    (if path
        (open-path (namestring path))
        (mini:display-message "没有输入路径，取消"))))

(eikonal.editor.base:define-user-command (open-object :from com-open-object
                                                      :name "Open object"
                                                      :command-table global-table) ()
  "用户入口：问一条路径（目录或文件）打开成标签页（C-M-o）。")

(eikonal.editor.base:define-internal-command (com-find-file :name "Find file" :command-table global-table) ()
  "问一条路径，把文件读进来（C-x C-f）。目录也收 —— 进 dired。"
  (let* ((frame eikonal.clim:*application-frame*)
         (path (read-path-argument frame "Find file: ")))
    (if path
        (open-path (namestring path))
        (mini:display-message "没有输入路径，取消"))))

(eikonal.editor.base:define-user-command (find-file :from com-find-file :name "Find file"
                                                       :command-table global-table) ()
  "用户入口：问一条路径并打开文件（C-x C-f）。

真正的交互仍在内部实现里；用户层只固定公开名字、M-x 名字和键绑定。
")

(define-buffer-command (com-save-buffer global-table :name "Save buffer") ()
  "把当前缓冲区存回它的文件；还没有文件（或那是个目录标签页）就问一个路径，当成另存。

存不成的错误在这里接住：从命令里逃出去的错误会把窗口冻住（见 OPEN-PATH 里那段）。"
  (handler-case (save-buffer-file buffer)
    (error (condition)
      (mini:display-message "存不了：~a" condition))))

(register-internal-command 'com-save-buffer)

(eikonal.editor.base:define-user-command (save-buffer :name "Save buffer"
                                                       :command-table global-table
                                                       :safety :write :approval :never
                                                       :undo-group nil :agent-callable :conditional
                                                       :condition "当前页面必须已有文件")
    (&key (buffer 'buffer :default nil))
  "用户入口：把当前页面存回它的文件（C-x C-s）。

不给 BUFFER 时问主编辑区的 session，所以 `.md` / `.eikon` 树文档与普通缓冲区走同一
条；显式给 BUFFER 的 agent/脚本调用仍只作用于那块缓冲区。
"
  (if buffer
      (com-save-buffer :buffer buffer)
      (com-document-editor-save)))

(define-buffer-command (com-write-file global-table :name "Write file") ()
  "问一个路径把当前缓冲区存过去（另存为，C-x C-w）。"
  (handler-case (save-buffer-as buffer)
    (error (condition)
      (mini:display-message "存不了：~a" condition))))

(register-internal-command 'com-write-file)

(eikonal.editor.base:define-user-command (write-file :name "Write file"
                                                       :command-table global-table)
    (&key (buffer 'buffer :default nil))
  "用户入口：把当前页面另存为（C-x C-w）；tree document 与缓冲区统一走 session。"
  (if buffer
      (com-write-file :buffer buffer)
      (com-document-editor-write-file)))

;;; C-x C-f 找文件、C-x C-s 保存、C-x C-w 另存为（Emacs 的老键），C-M-O 打开对象
;;; （老规矩：目录与文件同一个入口）。C-x 那一族是**两个手势**，所以直接用 TBL:SET-KEY
;;; 写整串（BIND-KEY 是给单手势用的）。
(tbl:set-key 'find-file 'global-table '((#\x :control) (#\f :control)))
(tbl:set-key 'save-buffer 'global-table '((#\x :control) (#\s :control)))
(tbl:set-key 'write-file 'global-table '((#\x :control) (#\w :control)))
(tbl:set-key 'open-object 'global-table '((#\o :control :meta)))


(define-internal-command (com-refresh-read-only
                 :name "Re-check read-only from the file's permissions"
                 :command-table global-table) ()
  "文件权限在编辑器运行期间变化后，手动重新应用只读状态。"
  (let ((buffer (current-buffer)))
    (if buffer
        (progn
          (refresh-buffer-read-only buffer)
          (mini:display-message "只读：~:[否~;是~]"
                                (base:buffer-read-only-p buffer)))
        (mini:display-message "没有当前缓冲区。"))))

(define-user-command (refresh-read-only :from com-refresh-read-only
                      :name "Re-check read-only from the file's permissions"
                      :command-table global-table) ()
  "用户入口：文件权限变化后重新应用只读状态。")
