;;; 会话落盘的**磁盘布局**：状态目录、工作区目录名、会话文件路径，以及按目录扫文件。
;;;
;;; 从 STORE.LISP 拆出来（2026-11-12，文件大小 ratchet）：那一份仍是「会话 ↔ Lisp 可读
;;; 数据」和「怎么原子地写、怎么读回来」，这一份只管**文件放在哪**。两半合起来的布局是：
;;;
;;;   <状态目录>/chats/<工作区>/<会话 id>.sexp    一条对话一个文件（版本 2）
;;;   <状态目录>/chats/<工作区>/workspace.sexp    挂载记录（锚点 + 当前会话）
;;;
;;; 工作区就是会话的锚点目录（后端拿它当 cwd；见 SESSION.LISP 的 CHAT-SESSION-ANCHOR）。
;;; 同一个目录下可以有很多条对话（NEW-CHAT-SESSION 每开一条新的就多一条），它们同属一个
;;; 工作区，落在同一个目录里。
;;;
;;; `<工作区>` 是「可读 slug + 路径哈希」，例如 `local-projects-7c3a91e2`：人能一眼看出是
;;; 哪个目录，哈希保证不同路径（哪怕目录名相同）落进不同目录。规则见 CHAT-WORKSPACE-KEY。
;;; 没有锚点的会话（审计、临时会话）落在 `chats/scratch/`。
;;;
;;; **目录即清单**：`chats/<工作区>/*.sexp` 列出来就是这个工作区的全部对话（按文件名
;;; 排除 `workspace.sexp` 挂载记录）；挂载记录不抄一份对话列表（抄了就会有过期的第二
;;; 真相），只记锚点与 `:CURRENT`。
(cl:in-package #:eikonal.chat)

;;; ---------------------------------------------------------------------------
;;; 状态目录与文件名
;;; ---------------------------------------------------------------------------

(defparameter +chat-store-directory-name+ ".eikonal.d"
  "没有 EIKONAL_STATE_DIR 时用的目录名（挂在用户主目录下）。

它与 GUI 的 +INIT-FILE-DIRECTORY+ 是同一个名字，但那一份在别的系统里，聊天这一层不
依赖 GUI，所以这里再写一次。")

(defparameter +chat-store-session-directory-name+ "chats"
  "每会话文件的根目录名（在状态目录下）；它下面再按工作区分层。")

(defparameter +chat-workspace-record-stem+ "workspace"
  "工作区挂载记录的文件名主干；`workspace` 这个会话 id 保留给它。")

(defparameter +chat-workspace-record-name+ "workspace.sexp"
  "工作区挂载记录的文件名（在 `chats/<工作区>/` 里）。

会话文件现在也是 `.sexp`，所以扫描 `*.sexp` 时必须按文件名排除这一份；`workspace`
这个 id 也不能当会话 id（见 `CHAT-SESSION-ID-SAFE-P`），否则会话文件会覆盖记录。")

(defparameter +chat-workspace-slug-limit+ 40
  "工作区目录名里可读 slug 的最大字符数；超了截断（哈希那 8 位始终保留）。")

(defun chat-state-directory ()
  "会话状态放在哪个目录：环境变量 `EIKONAL_STATE_DIR` 非空就用它，否则 `~/.eikonal.d/`。

返回值一定是带尾斜杠的目录 pathname —— 调用方直接 `merge-pathnames` 拼文件名就行。"
  (let ((env (uiop:getenv "EIKONAL_STATE_DIR")))
    (if (and env (plusp (length env)))
        (uiop:ensure-directory-pathname env)
        (merge-pathnames (make-pathname :directory (list :relative +chat-store-directory-name+))
                         (user-homedir-pathname)))))

(defun chat-store-directory ()
  "每会话文件的根目录：状态目录下的 `chats/`。"
  (merge-pathnames
   (make-pathname :directory (list :relative +chat-store-session-directory-name+))
   (chat-state-directory)))

(defun chat-temp-directory ()
  "eikonal 的临时目录：`$TMPDIR/eikonal/`（通常 `/tmp/eikonal/`）。
临时文件尽量放这里，不要写进 `~/.eikonal.d/` 或仓库工作区。"
  (let ((temp (uiop:getenv "TMPDIR")))
    (merge-pathnames
     "eikonal/"
     (if (and temp (plusp (length temp)))
         (uiop:ensure-directory-pathname temp)
         #p"/tmp/"))))

(defun chat-diagnostic-directory ()
  "运行/测试诊断日志目录：`<temp>/eikonal/logs/`（通常 `/tmp/eikonal/logs/`）。

crash log、启动首帧 dump、对话版面 dump、可选的 eval log 都放这里；
截图和探针日志同样优先放 `/tmp`，不要放 `~/.eikonal.d/`。"
  (merge-pathnames "logs/" (chat-temp-directory)))

;;; ---------------------------------------------------------------------------
;;; 工作区：一个锚点目录一层
;;; ---------------------------------------------------------------------------

(defun chat-workspace-anchor-namestring (anchor)
  "锚点目录的规范 namestring：绝对路径、带尾斜杠。

哈希必须对**同一个目录**永远算出同一个值，所以相对锚点先并到本进程工作目录上 ——
否则从不同 cwd 启动会把同一个工作区算成两个目录。"
  (let* ((path (uiop:ensure-directory-pathname anchor))
         (absolute (if (eq (first (pathname-directory path)) :absolute)
                       path
                       (merge-pathnames path (uiop:getcwd)))))
    (namestring absolute)))

(defun chat-workspace-slug (anchor)
  "CHAT-WORKSPACE-KEY 里那半截可读名字；ANCHOR 为 NIL 时是 `scratch`。"
  (if (null anchor)
      "scratch"
      (let* ((namestring (chat-workspace-anchor-namestring anchor))
             (parts (pathname-directory (uiop:ensure-directory-pathname namestring)))
             (name (car (last parts)))
             (raw (if (stringp name) name "root"))
             (out (make-string-output-stream))
             (separator-p t))
        (loop for ch across (string-downcase raw)
              do (cond ((or (char<= #\a ch #\z)
                            (char<= #\0 ch #\9)
                            (member ch '(#\- #\_ #\.)))
                        (write-char ch out)
                        (setf separator-p (member ch '(#\- #\_ #\.))))
                       ((not separator-p)
                        (write-char #\- out)
                        (setf separator-p t))))
        (let ((slug (string-trim "._-" (get-output-stream-string out))))
          (when (> (length slug) +chat-workspace-slug-limit+)
            (setf slug (string-right-trim
                        "._-" (subseq slug 0 +chat-workspace-slug-limit+))))
          (if (plusp (length slug)) slug "workspace")))))

(defun chat-workspace-hash (namestring)
  "NAMESTRING 的 FNV-1a 32 位哈希（对字符码算，跨进程稳定）。

不用 SXHASH：SBCL 的 SXHASH 在这里够稳，但它只是实现细节，换实现/换版本就可能变；
工作区目录名一旦变了，旧的会话就找不回来了。"
  (eikonal.util:fnv1a-32 namestring))

(defun chat-workspace-key (anchor)
  "ANCHOR（锚点目录）在 `chats/` 下的目录名：`<slug>-<8 位哈希>`。

SLUG 取目录名本身、只留 `[a-z0-9._-]`，其余字符折成一个 `-`，截到
+CHAT-WORKSPACE-SLUG-LIMIT+（收尾的标点去掉）；目录名全是别的字符时用 `workspace`。
HASH 是锚点规范 namestring 的 FNV-1a 32 位值，八位小写十六进制 —— 它让两个同名但不同
路径的目录分得开，而 slug 让人不用查表就知道这是哪个工作区。

没有锚点的会话（审计、临时会话）用一个固定的 `scratch`：它们不属于任何工作区。"
  (if (null anchor)
      "scratch"
      (let ((namestring (chat-workspace-anchor-namestring anchor)))
        (string-downcase
         (format nil "~a-~8,'0x"
                 (chat-workspace-slug anchor)
                 (chat-workspace-hash namestring))))))

(defun chat-workspace-directory (anchor)
  "锚点 ANCHOR 这个工作区的目录：`chats/<工作区>/`。"
  (merge-pathnames
   (make-pathname :directory (list :relative (chat-workspace-key anchor)))
   (chat-store-directory)))

(defun chat-workspace-record-pathname (anchor)
  "工作区 ANCHOR 的挂载记录：`chats/<工作区>/workspace.sexp`。"
  (merge-pathnames +chat-workspace-record-name+ (chat-workspace-directory anchor)))

(defun chat-session-id-safe-p (id)
  "会话 id 能不能直接拼进文件名：字母数字、连字符、下划线、点；拒绝路径分隔符与 `..`。

生成的 id 是 `<time>-<internal-time>-<counter>-<random>`；这里收紧是为了防止损坏/
被篡改的状态文件把 `:id` 写成 `../../foo`，下一次保存时写出工作区目录。审计与脚本
会用 `audit-chat-log` 这类带字母的 id，所以不能只允许数字。

`workspace` 保留给工作区挂载记录 `workspace.sexp`：会话文件也是 `.sexp`，同名 id
会覆盖记录。"

  (and (stringp id)
       (plusp (length id))
       (not (string-equal id +chat-workspace-record-stem+))
       (not (char= (char id 0) #\.))
       (not (find #\/ id))
       (not (find #\\ id))
       (not (search ".." id))
       (every (lambda (character)
                (or (alphanumericp character)
                    (member character '(#\- #\_ #\.) :test #'char=)))
              id)))

(defun chat-session-pathname (session)
  "SESSION 的落盘文件：`chats/<它的工作区>/<会话 id>.sexp`。"
  (let ((id (chat-session-id session)))
    (unless (chat-session-id-safe-p id)
      (error "会话 id 不合法（不能拼进文件名）：~s" id))
    (merge-pathnames
     (format nil "~a.sexp" id)
     (chat-workspace-directory (chat-session-anchor session)))))

;;; ---------------------------------------------------------------------------
;;; 按目录扫（加载端用）
;;; ---------------------------------------------------------------------------

(defun chat-store-read-form (path &key (what "会话文件"))
  "Read one Lisp data file's single form, or NIL when it is unreadable.

A broken file is reported and skipped; one bad session must not take the rest of
the store down.
"
  (handler-case
      (let ((*read-eval* nil))
        (with-open-file (in path :direction :input :external-format :utf-8)
          (read in nil nil)))
    (error (condition)
      (warn "~a ~a 读不动，跳过：~a" what path condition)
      nil)))

(defun chat-store-list-session-files (directory)
  "DIRECTORY 里**直接躺着**的 `*.sexp`（不递归），按文件名排。

`workspace.sexp` 是挂载记录，不是会话文件，按文件名排除。会话 id 前头是零填充的
创建时间，所以文件名的顺序就是创建顺序。按 mtime 排会让「今天又保存了一条旧会话」
看起来像最新的 —— 那正是恢复时当前会话会认错的那条路。
"
  (and (probe-file directory)
       (sort (loop for path in (directory (merge-pathnames "*.sexp" directory))
                   unless (string= (file-namestring path)
                                   +chat-workspace-record-name+)
                     collect path)
             #'string< :key #'namestring)))

(defun chat-store-list-workspace-directories (directory)
  "DIRECTORY 下面的一级子目录（每个是一个工作区），按目录名排。"
  (and (probe-file directory)
       (sort (uiop:subdirectories directory) #'string< :key #'namestring)))

(defun chat-store-workspace-current-id (directory)
  "读工作区目录的挂载记录，返回 `:CURRENT`（会话 id）；没有记录/版本不认识就是 NIL。"
  (let* ((path (merge-pathnames +chat-workspace-record-name+ directory))
         (data (and (probe-file path)
                    (chat-store-read-form path :what "工作区记录"))))
    (when (and (listp data) (eql (getf data :version) 1))
      (getf data :current))))
