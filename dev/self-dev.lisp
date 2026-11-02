;;; self-dev.lisp --- 人机结对自修改的一次回合（无窗口；一个进程 = 一次全新 image）
;;;
;;;   sbcl --non-interactive --load dev/self-dev.lisp -- --prompt FILE
;;;
;;; 为什么一进程一回合：结构性改动（类、命令表、宏展开）不能装进活 image —— 同一个
;;; image 里整系统 load 会因命令重复注册报 COMMAND-ALREADY-PRESENT（见
;;; documentation/platform-roadmap.md 的 P4 与 dev/audits/check-self-hosting.lisp）。
;;; 所以每一代都是新起的进程；会话是落盘的，下一轮按 session id 续上同一段对话。
;;; dev/self-dev.sh 围着的就是这一条：回合 → 门禁 → 重启 → 续聊。
;;;
;;; 选项（都在 `--` 之后；缺省值写在注释里）：
;;;   --prompt FILE     这一段要模型做什么（必填）
;;;   --workspace DIR   工作目录，也是沙箱允许写的范围（本 checkout）
;;;   --state DIR       session-id 与日志落在这里
;;;                     （默认 $HOME/.eikonal.d/self-dev/<checkout>）
;;;   --session ID      续这个会话（默认读 STATE/session-id）
;;;   --new             强制开新会话
;;;
;;; 环境：
;;;   SELF_DEV_MODEL             覆盖模型名（默认走 eikonal 的 DeepSeek 配置）
;;;   SELF_DEV_PERMISSION_MODE   workspace-write（默认）/ read-only / danger-full-access
;;;
;;; 输出里 SELF-DEV- 开头的行是给脚本读的：
;;;   SELF-DEV-WORKSPACE <dir>  这一轮的工作目录
;;;   SELF-DEV-SESSION <id>     这一轮的会话 id（失败前能拿到就写）
;;;   SELF-DEV-REASON <kind>    turn/end 的 reason 类型（completed / error / ...）
;;;   SELF-DEV-OK               正常收尾（退出码 0）；其余是 SELF-DEV-FAILED

(cl:in-package #:cl-user)

(load (merge-pathnames "bootstrap.lisp" *load-truename*))

(require :sb-posix)

(let ((init (merge-pathnames ".eikonal.d/config.lisp" (user-homedir-pathname))))
  (when (probe-file init) (load init)))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.harness.boot.standard-driver" :silent t)
  (ql:quickload "eikonal.harness.boot.turn" :silent t))

;;; ---------------------------------------------------------------------------
;;; 参数与状态目录
;;; ---------------------------------------------------------------------------

(defparameter *argv*
  (let ((tail (member "--" sb-ext:*posix-argv* :test #'string=)))
    (if tail (rest tail) '()))
  "`--` 之后的参数。别的都算 SBCL 的。")

(defun option (name &optional default)
  "NAME 后面的那个参数；没给就用 DEFAULT。"
  (let ((tail (member name *argv* :test #'string=)))
    (if (and tail (rest tail)) (second tail) default)))

(defun flag (name) (and (member name *argv* :test #'string=) t))

(defun directory-string (path)
  "PATH 的目录名，去掉末尾的斜杠（harness 的 CWD 与 workspace 都按这个形状收）。"
  (let ((name (namestring (uiop:ensure-directory-pathname path))))
    (if (> (length name) 1) (string-right-trim "/" name) name)))

(defun default-state-dir ()
  "状态默认落在 ~/.eikonal.d/self-dev/<checkout>/：**不在仓库里**，免得回滚时被
git clean 顺手删掉。"
  (merge-pathnames
   (format nil "self-dev/~a/"
           (car (last (pathname-directory *checkout*))))
   (merge-pathnames ".eikonal.d/" (user-homedir-pathname))))

(defun state-file (state name)
  (merge-pathnames name (uiop:ensure-directory-pathname state)))

(defun read-session-id (state)
  "读上一轮落下的 session id；没有就给 NIL。"
  (let ((path (state-file state "session-id")))
    (when (probe-file path)
      (let ((text (string-trim '(#\Space #\Tab #\Return #\Newline)
                               (uiop:read-file-string path))))
        (unless (zerop (length text)) text)))))

(defun write-session-id (state id)
  "原子地记下 ID：先写同目录临时文件，再 rename。

用 SB-POSIX:RENAME 而不是 UIOP:RENAME-FILE-OVERWRITING-TARGET：后者在受限文件系统
（沙箱/overlay）下会「返回成功但什么都没做」，于是 state/session-id 永远停在 .tmp。"
  (ensure-directories-exist (state-file state "session-id"))
  (let ((tmp (state-file state "session-id.tmp"))
        (final (state-file state "session-id")))
    (with-open-file (out tmp :direction :output
                             :if-exists :supersede
                             :if-does-not-exist :create
                             :external-format :utf-8)
      (write-string id out)
      (terpri out))
    #+sbcl (sb-posix:rename (namestring tmp) (namestring final))
    #-sbcl (progn (uiop:copy-file tmp final) (delete-file tmp))
    final))

(defun read-prompt ()
  (let ((path (option "--prompt")))
    (unless path
      (error "缺少 --prompt FILE（这一轮要模型做什么）"))
    (unless (probe-file path)
      (error "找不到提示词文件 ~a" path))
    (uiop:read-file-string (uiop:parse-native-namestring path))))

(defun read-rollback-note (state)
  "读上一轮回滚留下的提交哈希；读到就删掉——同一次回滚只提醒一轮。"
  (let ((path (state-file state "last-rollback")))
    (when (probe-file path)
      (prog1 (string-trim '(#\Space #\Tab #\Return #\Newline)
                          (uiop:read-file-string path))
        (ignore-errors (delete-file path))))))

(defun prompt-with-context (state prompt)
  "把「上一轮被回滚」写进这一轮的开头。不说的话，模型会接着一段已经不存在的改动
往下做（它的会话里记着那些改动）。"
  (let ((base (read-rollback-note state)))
    (if (and base (plusp (length base)))
        (format nil "[自修改循环] 上一轮门禁失败，仓库已回滚到 ~a；那一轮的改动不在工作树里。~%~%~a"
                base prompt)
        prompt)))

;;; ---------------------------------------------------------------------------
;;; 一个回合
;;; ---------------------------------------------------------------------------

(defun resolve-config (workspace)
  (eikonal.harness.boot.standard-driver:resolve-config
   (append
    (list :workspace workspace
          :permission-mode (or (uiop:getenv "SELF_DEV_PERMISSION_MODE")
                               "workspace-write"))
    (when (uiop:getenv "SELF_DEV_MODEL")
      (list :config-overrides
            (list :model (uiop:getenv "SELF_DEV_MODEL")))))))

(defun open-agent (ctx config workspace session-id)
  "按 SESSION-ID 续聊；没有就新开。续不上（会话被删/格式变了）退回新会话并说出来——
一个坏 id 不该让整轮白跑。"
  (if session-id
      (handler-case
          (eikonal.harness.boot.turn:resume-agent ctx config session-id)
        (error (condition)
          (format t "SELF-DEV-RESUME-FAILED ~a~%" condition)
          (eikonal.harness.boot.turn:create-agent ctx config workspace)))
      (eikonal.harness.boot.turn:create-agent ctx config workspace)))

(defun turn-ended-p (data)
  "TURN/END 的 event-data 是否表示正常收尾。

RUN-TURN 的第二个值是整条 event-data（`(:turn 1 :reason (:kind \"completed\"))`），
不是它文档里说的「reason」——所以先取一层 :REASON，再读 :KIND；KIND 可能是字符串
（持久化形状）也可能是关键字（内存形状），两种都认。"
  (let ((kind (getf (or (getf data :reason) data) :kind)))
    (and kind (string-equal (string kind) "completed"))))

(defun run-one-turn ()
  "跑一个回合，返回退出码。会话 id 一拿到就落盘：回合中途崩了，下一轮还接得上。"
  (let* ((workspace (directory-string (or (option "--workspace") *checkout*)))
         (state (uiop:ensure-directory-pathname (or (option "--state") (default-state-dir))))
         (session-id (unless (flag "--new")
                       (or (option "--session") (read-session-id state))))
         (prompt (prompt-with-context state (read-prompt)))
         (config (resolve-config workspace)))
    (format t "SELF-DEV-WORKSPACE ~a~%" workspace)
    (multiple-value-bind (ctx path)
        (eikonal.harness.boot.standard-driver:boot-tree config)
      (unwind-protect
           (multiple-value-bind (agent id dispose)
               (open-agent ctx config workspace session-id)
             (format t "SELF-DEV-SESSION ~a~%" id)
             (write-session-id state id)
             (unwind-protect
                  (handler-case
                      (multiple-value-bind (session reason)
                          (eikonal.harness.boot.turn:run-turn agent prompt)
                        (let ((kind (getf (or (getf reason :reason) reason) :kind)))
                          (format t "SELF-DEV-REASON ~a~%" kind)
                          (format t "--- answer ---~%~a~%"
                                  (eikonal.harness.boot.turn:session-answer session))
                          (if (turn-ended-p reason)
                              (progn (format t "SELF-DEV-OK~%") 0)
                              (progn (format t "SELF-DEV-FAILED ~a~%" kind) 1))))
                    (error (condition)
                      (format t "SELF-DEV-TURN-ERROR ~a~%" condition)
                      (format t "SELF-DEV-FAILED turn-error~%")
                      1))
                (when dispose (funcall dispose))))
        (eikonal.harness.boot.standard-driver:dispose-tree ctx path)))))

(let ((code (handler-case (run-one-turn)
              (error (condition)
                (format t "SELF-DEV-FAILED ~a~%" condition)
                2))))
  (finish-output)
  (uiop:quit code))
