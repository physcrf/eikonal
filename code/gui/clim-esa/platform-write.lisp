;;; platform-write.lisp --- 宿主运行时的受限写（E4a）
;;;
;;; 五个入口：LISP-COMPILE（四种定义算子）、LISP-EVAL（双闸）、EVAL-BATCH、
;;; LISP-LOAD-SYSTEM、LISP-LOAD-FILE。
;;; 安全模型见 docs/platform-introspection-plan.md §7 与 platform-contract.md：
;;;   * 部署闸：EIKONAL_AGENT_RUNTIME_WRITE 显式为 1（或绑定 *PLATFORM-RUNTIME-
;;;     WRITE-ENABLED*）才允许写；默认关闭，`false`/空串都不算开；
;;;   * 符号闸：已按 H4（2026-12-04）删除——可信本地用户 + 自改；
;;;   * 源码写：EIKONAL_AGENT_SOURCE_WRITE 可单独关，未设时跟随运行时写闸；
;;;   * 审批：live 写在 chat 的 tools/pre-execute 逐次问；选了「本会话内允许」
;;;     之后同一 agent 的四个工具由会话级 grant 放行（LV1，见 harness-live-grant）；
;;;   * 编译只接受 DEFUN/DEFMETHOD/DEFMACRO/DEFGENERIC，定义名在本项目包里，
;;;     且不能重定义闸门自身；
;;; 静态检查只防手滑，不防 (funcall (intern ...)) 之类的绕过——真正的边界是默认关闭
;;; 与审批；出事的兜底是重启 image（不做硬超时）。
;;; 代码默认仍是关；run.sh 自 2026-11-21 起默认设 EIKONAL_AGENT_RUNTIME_WRITE=1
;;; （自开发回路，--no-dev / EIKONAL_DEV=0 关），所以日常开窗即带写闸与 runtime-dev。

(cl:in-package #:eikonal.editor.platform)

(defvar *platform-runtime-write-enabled* nil
  "测试/显式开启用；部署侧用环境变量 EIKONAL_AGENT_RUNTIME_WRITE。")

(defun platform-lisp-write-enabled-p ()
  (or *platform-runtime-write-enabled*
      (let ((value (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE")))
        (and value (string= value "1")))))

(defun platform-source-write-enabled-p ()
  "Whether agent source edits (LISP-SOURCE-REPLACE-FORM) are allowed.

EIKONAL_AGENT_SOURCE_WRITE is the separate switch; when unset it follows the
runtime write gate, so the default stays one knob for the trusted-local setup,
while source edits can be disabled without disabling eval/compile."
  (let ((value (uiop:getenv "EIKONAL_AGENT_SOURCE_WRITE")))
    (cond ((and value (string= value "1")) t)
          ((and value (string= value "0")) nil)
          (t (platform-lisp-write-enabled-p)))))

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
    (when (member operator '("DEFUN" "DEFMACRO" "DEFGENERIC") :test #'string=)
      (platform-write-check-name-package (second form)))
    (when (and (string= operator "DEFGENERIC")
               (%defgeneric-lambda-list-restart-p form))
      (error 'load-restart-required
             :path nil :operator operator
             :reason "DEFGENERIC 的 lambda list 与已加载的 generic 不同，已编译调用点会失效"))
    (let ((value (eikonal.editor.platform:call-with-image-write (lambda () (eval form))
                                       :timeout eikonal.editor.platform:*platform-image-write-timeout*)))
      (eikonal.editor.platform:platform-note-image-mutation :compile (%eval-mutation-name form))
      (list :form (eikonal.editor.platform:platform-runtime-print form 500)
            :value (eikonal.editor.platform:platform-runtime-print value 500)
            :image (eikonal.editor.platform:image-identity)))))

(defun %platform-lisp-eval (form-string restart &key (approval :ask) package
                                                     session-id (thread :worker)
                                                     (timeout 15))
  "PLATFORM-LISP-EVAL plus the :RESTART plumbing (kept out of the API surface).

APPROVAL is the approval kind recorded in the eval log: :ASK for a per-call
approval, :SESSION when a session grant let the call through (LV1).

SESSION-ID is the eval session the call belongs to (the chat harness sends
`chat:<id>`); NIL/empty is the shared \"default\" session.  The session owns the
package, so `(in-package ...)` persists to the next call in that conversation;
PACKAGE, when given, only seeds this call.

U4 GUARDED: when EIKONAL_AGENT_TRUST=guarded, the form runs in a fresh child
image and the editor image is never evaluated.  The result carries
:guarded t and :image with :profile :child; frame/buffer probes are unavailable
in this mode.  Child eval needs no live write gate (it cannot touch the image),
so the deployment gate is skipped on this path only."
  (if (eikonal.editor.platform:platform-agent-guarded-p)
      (let ((*eval-approval* approval))
        (append
         (eval-result-plist
          (eval-session-eval-string
           session-id form-string
           :source :tool
           :caller :agent
           :thread :child
           :package (and (stringp package) (plusp (length package)) package)
           :timeout timeout
           :approval :none
           :restart restart
           :read-eval nil))
         (list :guarded t :eval-profile :child)))
      (progn
        (unless (platform-lisp-write-enabled-p)
          (error "RUNTIME_COMPILE_REFUSED: 运行时写没有开启（EIKONAL_AGENT_RUNTIME_WRITE）"))
        (let* ((frame (and (eq thread :frame)
                           (fboundp 'eikonal.editor.platform:eval-target-frame)
                           (funcall 'eikonal.editor.platform:eval-target-frame)))
               (*eval-approval* approval)
               (eikonal.clim:*application-frame*
                 (or frame
                     (and (boundp 'eikonal.clim:*application-frame*)
                          (symbol-value 'eikonal.clim:*application-frame*)))))
          (eval-result-plist
           (eval-session-eval-string
            session-id form-string
            :source :tool
            :caller :agent
            :thread thread
            :package (and (stringp package) (plusp (length package)) package)
            :timeout timeout
            :approval approval
            :restart restart
            :read-eval nil))))))

(defun platform-lisp-eval (form-string)
  "在宿主 image 里求值一个形式；调用方必须先过部署闸与审批。

A0 的输出改成 EVAL-RESULT 的稳定 plist（条件、restart、输出、image 身份），
不再返回 `:form` / `:value` 两格文本。读取时 `*READ-EVAL*` 仍关着，`#.` 不会
先跑；符号闸已按 H4（可信本地）删除。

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
  (when (eikonal.editor.platform:platform-agent-guarded-p)
    (error "GUARDED_EVAL_BATCH_REFUSED: guarded 模式不跑批量 live eval；一次一条 lisp-eval（会走 child），或用 eval 工具逐条跑"))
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
))))

(defparameter *child-replay-limit* 20
  "How many successful transcript forms a child replays by default.")

(defun %child-replay-forms (session-id limit)
  "Successful, non-replay transcript forms of SESSION-ID, oldest first.

Answers a list of (:package NAME :form TEXT) plists so the child binds each
entry's own package before reading it.  Replay entries are skipped so replaying
a replayed session does not duplicate itself."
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
    (loop for entry in (last candidates limit)
          collect (list :package (getf entry :package)
                        :form (getf entry :form)))))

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
         (replay-forms nil))
    (when replay-session
      (when (eq profile :core)
        (error "REPLAY_NEEDS_WORKSPACE: :replay-session 不能和 :core 一起用"))
      (unless session-id
        (error "REPLAY_SESSION_NEEDS_SESSION: :replay-session 需要对话的 session"))
      (setf replay-forms (%child-replay-forms session-id replay-limit)))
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
                              :replay-forms replay-forms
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
    (eikonal.editor.platform:call-with-image-write
     (lambda ()
       ;; 装到一半炸了，image 一样已经不是源码那一代了——照样记一代，别让代际数说谎。
       (handler-case (asdf:load-system name)
         (error (condition)
           (eikonal.editor.platform:platform-note-image-load :system (format nil "~a（失败）" name))
           (error condition)))
       (list :system name
             :version (with-noted-errors ()
                        (asdf:component-version (asdf:find-system name)))
             :generation (eikonal.editor.platform:platform-note-image-load :system name)
             :image (eikonal.editor.platform:image-identity)))
     :timeout eikonal.editor.platform:*platform-image-write-timeout*)))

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

(define-condition load-restart-required (error)
  ((path :initarg :path :initform nil :reader load-restart-required-path)
   (operator :initarg :operator :initform nil :reader load-restart-required-operator)
   (reason :initarg :reason :initform nil :reader load-restart-required-reason))
  (:report
   (lambda (condition stream)
     (format stream "RUNTIME_COMPILE_REFUSED: ~@[~a ~]顶层有 (~a ...)~@[：~a~]，文件级装载不安全；这类改动要重启"
             (load-restart-required-path condition)
             (load-restart-required-operator condition)
             (load-restart-required-reason condition))))
  (:documentation
   "A structural change was refused by the file-level operator whitelist.

A distinct class lets the source tools answer :RESTART-REQUIRED without matching
on message text.  The report keeps the historical RUNTIME_COMPILE_REFUSED text so
socket callers and older probes still see the same phrase."))

(defparameter +platform-declaim-whitelist+ '("SPECIAL" "INLINE" "FTYPE")
  "DECLAIM declarations a live load may still apply.

U8: DEFCONSTANT/DECLAIM/DEFGENERIC can change semantics that compiled call sites
depend on; only these harmless declaration kinds stay loadable.  Everything else
is a structural change and must restart, like DEFCLASS/DEFSTRUCT.")
 
(defun %defgeneric-lambda-list-restart-p (form)
  "True when FORM redefines a generic with a different lambda list."
  (let ((name (second form))
        (new-list (third form)))
    (and (symbolp name)
         new-list
         (fboundp name)
         (typep (symbol-function name) 'generic-function)
         (not (equal new-list
                     (sb-mop:generic-function-lambda-list
                      (symbol-function name)))))))

(defun %defconstant-conflict-p (form)
  "True when FORM rebinds a bound constant to a different literal value.

Only constantp values are compared; a non-literal initializer is left alone
(evaluating it at check time could run code twice or have side effects)."
  (let ((name (second form))
        (value (third form)))
    (and (symbolp name)
         (boundp name)
         (constantp value)
         (not (equal (symbol-value name) (eval value))))))

(defun %declaim-allowed-p (form)
  "True when every declaration in FORM is in +PLATFORM-DECLAIM-WHITELIST+."
  (every (lambda (declaration)
           (and (consp declaration)
                (symbolp (car declaration))
                (member (symbol-name (car declaration))
                        +platform-declaim-whitelist+ :test #'string=)))
         (rest form)))

(defun %load-file-check-form (path form)
  "判一条顶层 FORM 能不能装；不能就报出是哪种算子。"
  (unless (and (consp form) (symbolp (car form)))
    (error "RUNTIME_COMPILE_REFUSED: ~a 里有不是形式的顶层内容" path))
  (let ((operator (symbol-name (car form))))
    (unless (member operator +platform-load-file-operators+ :test #'string=)
      (error 'load-restart-required :path path :operator operator))
    (when (member operator '("DEFUN" "DEFMACRO" "DEFGENERIC"
                             "DEFPARAMETER" "DEFVAR" "DEFCONSTANT")
                  :test #'string=)
      (let ((name (second form)))
        (when (and (symbolp name)
                   (member (symbol-name name) *platform-write-protected-names*
                           :test #'string=))
          (error "RUNTIME_COMPILE_REFUSED: 不能重定义运行时写闸门 ~s" name))))
    (cond
      ((string= operator "DEFGENERIC")
       (when (%defgeneric-lambda-list-restart-p form)
         (error 'load-restart-required
                :path path :operator operator
                :reason "DEFGENERIC 的 lambda list 与已加载的 generic 不同，已编译调用点会失效")))
      ((string= operator "DEFCONSTANT")
       (when (%defconstant-conflict-p form)
         (error 'load-restart-required
                :path path :operator operator
                :reason "DEFCONSTANT 已绑定且新字面值与旧值不同")))
      ((string= operator "DECLAIM")
       (unless (%declaim-allowed-p form)
         (error 'load-restart-required
                :path path :operator operator
                :reason (format nil "DECLAIM 只允许 ~{~a~^/ ~}，收到 ~s"
                                +platform-declaim-whitelist+ (rest form))))))
    ))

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
  (eikonal.editor.platform:with-image-write (:timeout eikonal.editor.platform:*platform-image-write-timeout*)
   (let* ((root (and require-repo (eikonal.editor.platform:platform-eikonal-root)))
         ;; 调用方可能给字符串（工具参数）或 pathname（socket 的 :load-file 已在
         ;; EVAL-LOAD-FILE 里 ensure-pathname 过）。两种都收（2026-11-21）。
         (path (cond ((stringp file)
                      (with-noted-errors () (uiop:parse-native-namestring file)))
                     ((pathnamep file) file)
                     (t nil)))
         (truename (and path (uiop:probe-file* path))))
    (unless truename
      (error "RUNTIME_COMPILE_REFUSED: 找不到要装载的文件 ~s" file))
    (when (and require-repo
               (not (or (and root (uiop:subpathp truename root))
                        (let ((workspace (eikonal.editor.platform:platform-workspace-root)))
                          (and workspace (uiop:subpathp truename workspace))))))
      (error "RUNTIME_COMPILE_REFUSED: 只允许装载 eikonal 仓库或工作区里的文件，~a 不在 ~a 底下"
             truename (or root (eikonal.editor.platform:platform-workspace-root))))
    (unless (string-equal "lisp" (or (pathname-type truename) ""))
      (error "RUNTIME_COMPILE_REFUSED: 只允许 .lisp 源文件，~a 不是" truename))
    (let ((forms 0)
          (operators '())
          (definitions '()))
      ;; 先把整份文件的顶层算子都判一遍，再开始 eval：后面的 form 不合法时，
      ;; 前面的定义不会被装进 image 后才报错；这类拒绝不是“装到一半”，
      ;; 所以不记失败代际。
      (%load-file-check-source truename)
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
          (eikonal.editor.platform:platform-note-image-load :file (format nil "~a（失败）" (namestring truename)))
          (error "RUNTIME_LOAD_FILE_PARTIAL: ~a 装到一半失败（~a）；这个 image 已经不一致，重启"
                 truename condition)))
      (list :file (namestring truename)
            :forms forms
            :operators (nreverse operators)
            :definitions (nreverse definitions)
            :generation (eikonal.editor.platform:platform-note-image-load :file (namestring truename))
            :image (eikonal.editor.platform:image-identity))))))

(defun %load-form-into-image (text file &key package)
  "Load just the top-level forms of TEXT (a replaced form) into this image.

LISP-SOURCE {op:\"replace-form\", load:true} used to re-evaluate the whole file,
which could reset DEFPARAMETERs and re-run DECLAIMs the agent did not touch.
This path evaluates only the replaced text, with the same gates as a file load:
write gate, eikonal checkout, .lisp, and the top-level operator whitelist.  All
forms are checked before any is evaluated, so a multi-form replacement cannot
half-load.

PACKAGE seeds the reader (the buffer's package); IN-PACKAGE forms are honored
while reading, exactly as in a file."
  (unless (platform-lisp-write-enabled-p)
    (error "RUNTIME_COMPILE_REFUSED: 运行时写没有开启（EIKONAL_AGENT_RUNTIME_WRITE）"))
  (eikonal.editor.platform:with-image-write (:timeout eikonal.editor.platform:*platform-image-write-timeout*)
   (let* ((path (cond ((stringp file)
                       (with-noted-errors () (uiop:parse-native-namestring file)))
                      ((pathnamep file) file)
                      (t nil)))
          (truename (and path (uiop:probe-file* path)))
          (root (eikonal.editor.platform:platform-eikonal-root)))
    (unless truename
      (error "RUNTIME_COMPILE_REFUSED: 找不到要装载的文件 ~s" file))
    (when (not (or (and root (uiop:subpathp truename root))
                   (let ((workspace (eikonal.editor.platform:platform-workspace-root)))
                     (and workspace (uiop:subpathp truename workspace)))))
      (error "RUNTIME_COMPILE_REFUSED: 只允许装载 eikonal 仓库或工作区里的文件，~a 不在 ~a 底下"
             truename (or root (eikonal.editor.platform:platform-workspace-root))))
    (unless (string-equal "lisp" (or (pathname-type truename) ""))
      (error "RUNTIME_COMPILE_REFUSED: 只允许 .lisp 源文件，~a 不是" truename))
    (let ((read-package (or (and package (find-package package))
                            (find-package :cl-user)))
          (forms '()))
      (with-input-from-string (in (or text ""))
        (let ((*read-eval* nil)
              (*package* read-package))
          (loop for form = (read in nil :eof)
                until (eq form :eof)
                do (push form forms)
                   (when (and (consp form) (symbolp (car form))
                              (string= (symbol-name (car form)) "IN-PACKAGE"))
                     (let ((next (find-package (second form))))
                       (when next (setf *package* next)))))))
      (setf forms (nreverse forms))
      (unless forms
        (error "RUNTIME_COMPILE_REFUSED: 新文本里没有顶层 form"))
      (dolist (form forms)
        (%load-file-check-form truename form))
      (let ((definitions '()))
        (handler-case
            (let ((*read-eval* nil)
                  (*package* read-package))
              (dolist (form forms)
                (let ((operator (symbol-name (car form))))
                  (when (member operator '("DEFUN" "DEFMACRO" "DEFGENERIC")
                                :test #'string=)
                    (push (symbol-name (second form)) definitions)))
                (eval form)))
          (error (condition)
            ;; Same accounting as a file load: a form that fails after the
            ;; checks still moved the image, so the generation must say so.
            (eikonal.editor.platform:platform-note-image-load :file (format nil "~a（失败）"
                                                    (namestring truename)))
            (error "RUNTIME_LOAD_FILE_PARTIAL: ~a 装到一半失败（~a）；这个 image 已经不一致，重启"
                   truename condition)))
        (list :file (namestring truename)
              :forms (length forms)
              :definitions (nreverse definitions)
              :generation (eikonal.editor.platform:platform-note-image-load :file (namestring truename))
              :image (eikonal.editor.platform:image-identity)))))))

(defun platform-lisp-load-file (file &key (thread :worker))
  "镜像内 agent 的 LOAD-FILE：只装 eikonal 仓库里的 .lisp，顶层算子受白名单限制。

调用方必须先过部署闸与审批；实现与 socket 的 `--load` 共用 %LOAD-FILE-INTO-IMAGE。
返回 (:file :forms :operators :definitions :generation)。

THREAD :FRAME 时在 frame 线程上装载（UI/CLIM 相关定义需要它）；缺省 :WORKER
仍走调用线程。"
  (let ((frame (and (eq thread :frame)
                    (fboundp 'eikonal.editor.platform:eval-target-frame)
                    (funcall 'eikonal.editor.platform:eval-target-frame))))
    (cond
      ((eq thread :frame)
       (unless frame
         (error "NO_FRAME: :thread :frame 需要活编辑器窗口"))
       (editor-call-on-frame
        frame
        (lambda () (%load-file-into-image file :require-repo t))
        :seconds 60))
      (t
       (%load-file-into-image file :require-repo t)))))

(defun %parse-image-test-output (text)
  "Parse the @@@ lines of DEV/CHECKS/RUN.LISP into counts and failed names."
  (let ((checks 0)
        (failures 0)
        (failed '())
        (ok nil))
    (dolist (line (uiop:split-string (or text "") :separator '(#\Newline)))
      (cond
        ((search "@@@ 失败 " line)
         (incf checks)
         (incf failures)
         (push (string-trim '(#\Space #\Tab #\Return)
                            (subseq line (length "@@@ 失败 ")))
               failed))
        ((search "@@@ 通过 " line)
         (incf checks))
        ((search "@@@ TEST-OK" line)
         (setf ok t))))
    (values checks failures (nreverse failed) ok)))

(defun %test-output-summary (checks failures failed text)
  "Bounded agent-facing output: one line when green, failures + a tail when red."
  (if (zerop failures)
      (format nil "~a checks, 0 failures" checks)
      (let ((tail (last (uiop:split-string (or text "") :separator '(#\Newline))
                        40)))
        (format nil "~a checks, ~a failures~%failed: ~{~a~^, ~}~%~{~a~%~}"
                checks failures failed tail))))

(defun platform-run-test-image (&key (timeout 120))
  "Load EIKONAL.TEST into this image and run EIKONAL.TEST:RUN-ALL there.

The load goes through PLATFORM-LISP-LOAD-SYSTEM, so it is recorded in the image
generation/checkpoint recipe; the old path ran ASDF inside EVAL-BATCH, which was
an untracked image load.  The answer is the child runner's shape plus :GENERATION
and a bounded :OUTPUT (failures and a tail; never the 382 passing lines)."
  (unless (platform-lisp-write-enabled-p)
    (error "RUNTIME_COMPILE_REFUSED: 运行时写没有开启（EIKONAL_AGENT_RUNTIME_WRITE）"))
  ;; LOAD-SYSTEM and EVAL-BATCH take the image lock themselves (in that order:
  ;; no session lock here).  Holding it across both would not add serialization
  ;; but would make the lock ordering harder to audit.
  (let* ((load (platform-lisp-load-system "eikonal.test"))
         (row (platform-lisp-eval-batch
               (vector "(eikonal.test:run-all)")
               :timeout timeout :approval :none))
         (text (or (getf row :output) (getf row :printed) "")))
    (multiple-value-bind (checks failures failed ok)
        (%parse-image-test-output text)
      (eikonal.editor.platform:platform-note-image-drift :tests)
      (list :status (if (and ok (zerop failures)) :ok :failed)
            :mode :image
            :tests checks
            :failures failures
            :failed-names failed
            :duration-ms (getf row :duration-ms)
            :generation (getf load :generation)
            :image (eikonal.editor.platform:image-identity)
            :output (%test-output-summary checks failures failed text)))))

(defun platform-write-query (op args)
  (case op
    (:lisp-compile (platform-lisp-compile (getf args :form)))
    ((:eval :lisp-eval) (%platform-lisp-eval (getf args :form)
                                             (getf args :restart)
                                             :approval (or (getf args :approval) :ask)
                                             :package (getf args :package)
                                             :session-id (getf args :session-id)
                                             :thread (or (getf args :thread) :worker)
                                             :timeout (or (getf args :timeout) 15)))
    (:eval-batch (platform-lisp-eval-batch (getf args :forms)
                                           :package (getf args :package)
                                           :timeout (or (getf args :timeout) 15)
                                           :approval (or (getf args :approval) :ask)
                                           :session-id (getf args :session-id)))
    (:lisp-load-system (platform-lisp-load-system (getf args :system)))
    (:lisp-load-file (platform-lisp-load-file (getf args :file)
                                               :thread (or (getf args :thread) :worker)))
    (otherwise (error "未知的运行时写查询：~s" op))))
