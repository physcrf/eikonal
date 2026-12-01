;;; platform-write.lisp --- 宿主运行时的受限写（E4a）
;;;
;;; 五个入口：LISP-COMPILE（四种定义算子）、LISP-EVAL（双闸）、EVAL-BATCH、
;;; LISP-LOAD-SYSTEM、LISP-LOAD-FILE。
;;; 安全模型见 docs/platform-introspection-plan.md §7 与 platform-contract.md：
;;;   * 部署闸：EIKONAL_AGENT_RUNTIME_WRITE 显式为 1（或绑定 *PLATFORM-RUNTIME-
;;;     WRITE-ENABLED*）才允许写；默认关闭，`false`/空串都不算开；
;;;   * 符号闸：按**符号身份**拒绝 EXIT/QUIT/RUN-PROGRAM/MAKE-THREAD/FORK 等；
;;;   * 审批：live 写在 chat 的 tools/pre-execute 逐次问；选了「本会话内允许」
;;;     之后同一 agent 的四个工具由会话级 grant 放行（LV1，见 harness-live-grant）；
;;;   * 编译只接受 DEFUN/DEFMETHOD/DEFMACRO/DEFGENERIC，定义名在本项目包里，
;;;     且不能重定义闸门自身；
;;; 静态检查只防手滑，不防 (funcall (intern ...)) 之类的绕过——真正的边界是默认关闭
;;; 与审批；出事的兜底是重启 image（不做硬超时）。
;;; 代码默认仍是关；run.sh 自 2026-11-21 起默认设 EIKONAL_AGENT_RUNTIME_WRITE=1
;;; （自开发回路，--no-dev / EIKONAL_DEV=0 关），所以日常开窗即带写闸与 runtime-dev。

(cl:in-package #:eikonal.editor.base)

(defvar *platform-runtime-write-enabled* nil
  "测试/显式开启用；部署侧用环境变量 EIKONAL_AGENT_RUNTIME_WRITE。")

(defun platform-lisp-write-enabled-p ()
  (or *platform-runtime-write-enabled*
      (let ((value (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE")))
        (and value (string= value "1")))))

(defparameter *platform-write-denied-symbols*
  (remove nil
          (list (find-symbol "EXIT" "SB-EXT")
                (find-symbol "QUIT" "SB-EXT")
                (find-symbol "SAVE-LISP-AND-DIE" "SB-EXT")
                (find-symbol "RUN-PROGRAM" "UIOP")
                (find-symbol "LAUNCH-PROGRAM" "UIOP")
                (find-symbol "MAKE-THREAD" "BT")
                (find-symbol "FORK" "SB-POSIX")
                (find-symbol "DELETE-PACKAGE" "CL")
                (find-symbol "RENAME-PACKAGE" "CL")))
  "按符号身份拒绝的表；名字匹配会误杀用户自己的 EXIT，也会漏掉别名。")

(defparameter +platform-compile-operators+
  '("DEFUN" "DEFMETHOD" "DEFMACRO" "DEFGENERIC"))

(defparameter *platform-write-protected-names*
  '("PLATFORM-LISP-WRITE-ENABLED-P"
    "PLATFORM-LISP-COMPILE"
    "PLATFORM-LISP-EVAL"
    "PLATFORM-LISP-LOAD-SYSTEM"
    "PLATFORM-WRITE-CHECK-FORM"
    "PLATFORM-WRITE-CHECK-NAME-PACKAGE"
    "PLATFORM-WRITE-QUERY"
    "*PLATFORM-RUNTIME-WRITE-ENABLED*")
  "运行时写闸门自身；不允许通过 LISP-COMPILE 重定义。")

(defun platform-write-check-form (form)
  "递归检查 FORM 里有没有被禁的符号；有就报错。"
  (cond ((symbolp form)
         (when (member form *platform-write-denied-symbols* :test #'eq)
           (error "RUNTIME_COMPILE_REFUSED: 符号 ~s 被禁用" form)))
        ((consp form)
         (platform-write-check-form (car form))
         (platform-write-check-form (cdr form)))))

(defun platform-write-check-name-package (name)
  "DEFUN 之类的定义名只允许本项目包与 CL-USER，且不能重定义写闸门。"
  (when (and (symbolp name)
             (member (symbol-name name) *platform-write-protected-names*
                     :test #'string=))
    (error "RUNTIME_COMPILE_REFUSED: 不能重定义运行时写闸门 ~s" name))
  (let ((package (and (symbolp name) (symbol-package name))))
    (unless (and package
                 (let ((package-name (package-name package)))
                   (or (member package-name '("CL-USER" "COMMON-LISP-USER")
                               :test #'string=)
                       (and (>= (length package-name) 7)
                            (string= "EIKONAL" package-name :end2 7)))))
      (error "RUNTIME_COMPILE_REFUSED: 只能在本项目包（EIKONAL* / CL-USER）里定义，~s 不合法"
             name))))

(defun platform-lisp-compile (form-string)
  "编译一条定义：只接受 DEFUN/DEFMETHOD/DEFMACRO/DEFGENERIC。"
  (unless (platform-lisp-write-enabled-p)
    (error "RUNTIME_COMPILE_REFUSED: 运行时写没有开启（EIKONAL_AGENT_RUNTIME_WRITE）"))
  (let* ((form (read-command-argument form-string))
         (operator (and (consp form) (symbolp (car form)) (symbol-name (car form)))))
    (unless (member operator +platform-compile-operators+ :test #'string=)
      (error "RUNTIME_COMPILE_REFUSED: 只接受 ~{~a~^/ ~}，收到 ~s"
             +platform-compile-operators+ operator))
    (platform-write-check-form form)
    (when (member operator '("DEFUN" "DEFMACRO" "DEFGENERIC") :test #'string=)
      (platform-write-check-name-package (second form)))
    (let ((value (eval form)))
      (list :form (platform-runtime-print form 500)
            :value (platform-runtime-print value 500)))))

(defun %platform-lisp-eval (form-string restart &key (approval :ask) package
                                                     session-id)
  "PLATFORM-LISP-EVAL plus the :RESTART plumbing (kept out of the API surface).

APPROVAL is the approval kind recorded in the eval log: :ASK for a per-call
approval, :SESSION when a session grant let the call through (LV1).

SESSION-ID is the eval session the call belongs to (the chat harness sends
`chat:<id>`); NIL/empty is the shared \"default\" session.  The session owns the
package, so `(in-package ...)` persists to the next call in that conversation;
PACKAGE, when given, only seeds this call."
  (unless (platform-lisp-write-enabled-p)
    (error "RUNTIME_COMPILE_REFUSED: 运行时写没有开启（EIKONAL_AGENT_RUNTIME_WRITE）"))
  (let ((*eval-approval* approval))
    (eval-result-plist
     (eval-session-eval-string
      session-id form-string
      :source :tool
      :caller :agent
      :thread :worker
      :package (and (stringp package) (plusp (length package)) package)
      :timeout 15
      :approval approval
      :restart restart
      :read-eval nil
      :check #'platform-write-check-form))))

(defun platform-lisp-eval (form-string)
  "在宿主 image 里求值一个形式；调用方必须先过部署闸与审批。

A0 的输出改成 EVAL-RESULT 的稳定 plist（条件、restart、输出、image 身份），
不再返回 `:form` / `:value` 两格文本。读取时 `*READ-EVAL*` 仍关着：符号闸在
读之后、求值之前，`#.` 不会先跑。

公开签名保持不变（API 基线）：需要记 `:session` / `:ask` 的调用方走内部的
`%PLATFORM-LISP-EVAL`，那是这一层工具自己的事，不是 eikonal.api 的面。"
  (%platform-lisp-eval form-string nil :approval :ask))

(defun platform-lisp-eval-batch (forms &key (package nil) (timeout 15) (approval :ask)
                                           session-id)
  "Evaluate FORMS (1..20 form strings) in this image, in order.

One approval covers the batch; the answer is the stable EVAL-RESULT plist with
one nested result per form.  FORMS is validated here rather than in the tool so
the same entry can serve a future socket client.

PACKAGE seeds the first form; NIL means the session's package, then CL-USER.
Each later form is evaluated in the package the previous result left behind."
  (unless (platform-lisp-write-enabled-p)
    (error "RUNTIME_COMPILE_REFUSED: 运行时写没有开启（EIKONAL_AGENT_RUNTIME_WRITE）"))
  (unless (and (vectorp forms)
               (<= 1 (length forms) 20)
               (every (lambda (form)
                        (and (stringp form) (plusp (length form))))
                      forms))
    (error "RUNTIME_COMPILE_REFUSED: forms 必须是 1..20 个非空字符串"))
  (let* ((package (and (stringp package) (plusp (length package)) package))
         (*eval-approval* approval))
    (eval-result-plist
     (eval-session-eval-batch
      session-id (coerce forms 'list)
      :source :tool
      :caller :agent
      :thread :worker
      :package package
      :timeout timeout
      :approval approval
      :check #'platform-write-check-form))))

(defparameter *child-replay-limit* 20
  "How many successful transcript forms a child replays by default.")

(defun %child-replay-forms (session-id limit)
  "Successful, non-replay transcript forms of SESSION-ID, oldest first.

Answers (VALUES FORMS PACKAGE): PACKAGE is the session's package, so the child
starts replay in the same package the forms were recorded in (unqualified
symbols would otherwise land in the target form's package).  The parent extracts
the text; the child re-reads and gates it.  Replay entries are skipped so
replaying a replayed session does not duplicate itself."
  (let* ((limit (max 1 (min (or limit *child-replay-limit*) 20)))
         (row (and session-id
                   (eval-session-transcript-summary session-id :limit 200)))
         (entries (reverse (getf row :entries)))
         (candidates
           (remove-if-not
            (lambda (entry)
              (and (eq (getf entry :status) :ok)
                   (not (eq (getf entry :source) :replay))
                   (let ((form (getf entry :form)))
                     (and (stringp form) (plusp (length form))))))
            entries)))
    (values (loop for entry in (last candidates limit)
                  collect (getf entry :form))
            (getf row :package))))

(defun platform-eval-child (form-string &key profile (timeout 60) package restart
                                        replay-session replay-limit
                                        (replay-stop-on-error t) session-id)
  "Evaluate one form in a fresh child image; no live-image gate or approval.

PROFILE is a keyword or string: :CORE (bare CL) or :WORKSPACE (eikonal.editor).
The child is an image boundary, not an OS sandbox; the symbol gate still runs
in this image before the process is spawned.

REPLAY-SESSION asks the child to first re-evaluate this conversation's successful
forms (newest REPLAY-LIMIT, default 20, oldest first).  That needs :WORKSPACE (a
:CORE image has no eikonal packages) and a session id; the answer carries
:REPLAY (:COUNT :FAILED :RESULTS).  Replay never writes the parent image."
  (let* ((package (if (and package
                           (or (not (stringp package))
                               (plusp (length package))))
                      package
                      *package*))
         (profile-name (if (and (stringp profile) (plusp (length profile)))
                           profile
                           "workspace"))
         (profile (if (keywordp profile)
                      profile
                      (intern (string-upcase profile-name) :keyword)))
         (replay-forms nil)
         (replay-package nil))
    (when replay-session
      (when (eq profile :core)
        (error "REPLAY_NEEDS_WORKSPACE: :replay-session 不能和 :core 一起用"))
      (unless session-id
        (error "REPLAY_SESSION_NEEDS_SESSION: :replay-session 需要对话的 session"))
      (multiple-value-setq (replay-forms replay-package)
        (%child-replay-forms session-id replay-limit)))
    (eval-result-plist
     (eval-string form-string
                  :source :tool
                  :caller :agent
                  :thread :child
                  :profile profile
                  :package package
                  :timeout (or timeout 60)
                  :approval :none
                  :read-eval nil
                  :restart restart
                  :check #'platform-write-check-form
                  :replay-forms replay-forms
                  :replay-package replay-package
                  :replay-stop-on-error replay-stop-on-error))))

(defun platform-lisp-load-system (system)
  "ASDF 加载一个系统；调用方必须先过部署闸与审批。"
  (unless (platform-lisp-write-enabled-p)
    (error "RUNTIME_COMPILE_REFUSED: 运行时写没有开启（EIKONAL_AGENT_RUNTIME_WRITE）"))
  (unless (and (stringp system) (plusp (length (string-trim '(#\Space) system))))
    (error "RUNTIME_COMPILE_REFUSED: 系统名不能为空"))
  (let ((name (string-trim '(#\Space #\Tab #\Return #\Newline) system)))
    (unless (and (>= (length name) 7)
                 (string-equal "eikonal" name :end2 7))
      (error "RUNTIME_COMPILE_REFUSED: 只能加载 eikonal* 系统，~s 不合法" name))
    ;; 装到一半炸了，image 一样已经不是源码那一代了——照样记一代，别让代际数说谎。
    (handler-case (asdf:load-system name)
      (error (condition)
        (platform-note-image-load :system (format nil "~a（失败）" name))
        (error condition)))
    (list :system name
          :version (with-noted-errors ()
                     (asdf:component-version (asdf:find-system name)))
          :generation (platform-note-image-load :system name))))

;;; ---------------------------------------------------------------------------
;;; 文件级装载（自举的中间档）
;;; ---------------------------------------------------------------------------
;;;
;;; 整系统 load-system 在同一 image 里会因命令重复注册炸（见 platform-self.lisp 文件头与
;;; 历史审计 check-self-hosting），而每次小改都重启又太重。这一档只装「顶层全是
;;; 定义」的源文件：不碰类、不碰命令表、不跑 eval-when；装坏了重启就回到源码那一代。
;;;
;;; 判定按**顶层算子**做，不按文件名或声明：文件里只要有一条 (set-key ...) 或
;;; (defclass ...)，整份拒绝 —— 半装进去比不装更难查。
;;;
;;; 读+判+求值是一条流：`in-package` 必须真的作用到后面的读，所以不能先整份读完再判
;;; （那样后面的符号会 intern 在错的包里）。这里就是一个小号 LOAD。

(defparameter +platform-load-file-operators+
  '("IN-PACKAGE" "DECLAIM" "DEFUN" "DEFMETHOD" "DEFMACRO" "DEFGENERIC"
    "DEFPARAMETER" "DEFVAR" "DEFCONSTANT")
  "文件级装载允许的顶层算子。类/结构/命令表/eval-when 都不在里面：那些必须重启。")

(defun %load-file-check-form (path form)
  "判一条顶层 FORM 能不能装；不能就报出是哪种算子。"
  (unless (and (consp form) (symbolp (car form)))
    (error "RUNTIME_COMPILE_REFUSED: ~a 里有不是形式的顶层内容" path))
  (let ((operator (symbol-name (car form))))
    (unless (member operator +platform-load-file-operators+ :test #'string=)
      (error "RUNTIME_COMPILE_REFUSED: ~a 顶层有 (~a ...)，文件级装载不安全；这类改动要重启"
             path operator))
    (when (member operator '("DEFUN" "DEFMACRO" "DEFGENERIC"
                             "DEFPARAMETER" "DEFVAR" "DEFCONSTANT")
                  :test #'string=)
      (let ((name (second form)))
        (when (and (symbolp name)
                   (member (symbol-name name) *platform-write-protected-names*
                           :test #'string=))
          (error "RUNTIME_COMPILE_REFUSED: 不能重定义运行时写闸门 ~s" name))))))

(defun %load-file-check-source (path)
  "Apply the file-level operator whitelist to every top-level form in PATH.

Used by --compile-load before COMPILE-FILE so a class/structure/EVAL-WHEN file
cannot execute compile-time code and then be refused only at load time; the
compile path and the load path must see the same whitelist.
"
  (with-open-file (in path :direction :input :external-format :utf-8)
    (let ((*read-eval* nil)
          (*package* (find-package :cl-user)))
      (loop for form = (read in nil :eof)
            until (eq form :eof)
            do (%load-file-check-form path form))))
  t)

(defun %load-file-into-image (file &key (require-repo t))
  "把一份 .lisp 源文件逐条判、逐条装进当前 image（LOAD-FILE 的唯一实现）。

REQUIRE-REPO 为真时只允许 eikonal 仓库里的文件（镜像内 agent 工具）；socket 的
`--load` 是显式开发通道，允许仓库外的探针文件，但同样要过运行时写闸与顶层算子
白名单（见 +PLATFORM-LOAD-FILE-OPERATORS+）。"
  (unless (platform-lisp-write-enabled-p)
    (error "RUNTIME_COMPILE_REFUSED: 运行时写没有开启（EIKONAL_AGENT_RUNTIME_WRITE）"))
  (let* ((root (and require-repo (platform-eikonal-root)))
         ;; 调用方可能给字符串（工具参数）或 pathname（socket 的 :load-file 已在
         ;; EVAL-LOAD-FILE 里 ensure-pathname 过）。两种都收（2026-11-21）。
         (path (cond ((stringp file)
                      (with-noted-errors () (uiop:parse-native-namestring file)))
                     ((pathnamep file) file)
                     (t nil)))
         (truename (and path (uiop:probe-file* path))))
    (unless truename
      (error "RUNTIME_COMPILE_REFUSED: 找不到要装载的文件 ~s" file))
    (when (and require-repo (not (and root (uiop:subpathp truename root))))
      (error "RUNTIME_COMPILE_REFUSED: 只允许装载 eikonal 仓库里的文件，~a 不在 ~a 底下"
             truename root))
    (unless (string-equal "lisp" (or (pathname-type truename) ""))
      (error "RUNTIME_COMPILE_REFUSED: 只允许 .lisp 源文件，~a 不是" truename))
    (let ((forms 0)
          (operators '())
          (definitions '()))
      (handler-case
          (with-open-file (in truename :direction :input :external-format :utf-8)
            (let ((*read-eval* nil)
                  (*package* (find-package :cl-user)))
              (loop for form = (read in nil :eof)
                    until (eq form :eof)
                    do (incf forms)
                       (%load-file-check-form truename form)
                       (let ((operator (symbol-name (car form))))
                         (pushnew operator operators :test #'string=)
                         (when (member operator '("DEFUN" "DEFMACRO" "DEFGENERIC")
                                       :test #'string=)
                           (push (symbol-name (second form)) definitions)))
                       ;; 判一条装一条：与 LOAD 一样，IN-PACKAGE 立刻对后面的读生效。
                       (eval form))))
        (error (condition)
          (platform-note-image-load :file (format nil "~a（失败）" (namestring truename)))
          (error "RUNTIME_LOAD_FILE_PARTIAL: ~a 装到一半失败（~a）；这个 image 已经不一致，重启"
                 truename condition)))
      (list :file (namestring truename)
            :forms forms
            :operators (nreverse operators)
            :definitions (nreverse definitions)
            :generation (platform-note-image-load :file (namestring truename))))))

(defun platform-lisp-load-file (file)
  "镜像内 agent 的 LOAD-FILE：只装 eikonal 仓库里的 .lisp，顶层算子受白名单限制。

调用方必须先过部署闸与审批；实现与 socket 的 `--load` 共用 %LOAD-FILE-INTO-IMAGE。
返回 (:file :forms :operators :definitions :generation)。"
  (%load-file-into-image file :require-repo t))

(defun platform-write-query (op args)
  (case op
    (:lisp-compile (platform-lisp-compile (getf args :form)))
    ((:eval :lisp-eval) (%platform-lisp-eval (getf args :form)
                                             (getf args :restart)
                                             :approval (or (getf args :approval) :ask)
                                             :package (getf args :package)
                                             :session-id (getf args :session-id)))
    (:eval-batch (platform-lisp-eval-batch (getf args :forms)
                                           :package (getf args :package)
                                           :timeout (or (getf args :timeout) 15)
                                           :approval (or (getf args :approval) :ask)
                                           :session-id (getf args :session-id)))
    (:lisp-load-system (platform-lisp-load-system (getf args :system)))
    (:lisp-load-file (platform-lisp-load-file (getf args :file)))
    (otherwise (error "未知的运行时写查询：~s" op))))
