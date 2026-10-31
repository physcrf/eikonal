;;; platform-write.lisp --- 宿主运行时的受限写（E4a）
;;;
;;; 三个工具：LISP-COMPILE（四种定义算子）、LISP-EVAL（双闸）、LISP-LOAD-SYSTEM。
;;; 安全模型见 docs/platform-introspection-plan.md §7 与 platform-contract.md：
;;;   * 部署闸：EIKONAL_AGENT_RUNTIME_WRITE 显式为 1（或绑定 *PLATFORM-RUNTIME-
;;;     WRITE-ENABLED*）才允许写；默认关闭，`false`/空串都不算开；
;;;   * 符号闸：按**符号身份**拒绝 EXIT/QUIT/RUN-PROGRAM/MAKE-THREAD/FORK 等；
;;;   * 审批：LISP-COMPILE / LISP-EVAL / LISP-LOAD-SYSTEM 由 chat 的
;;;     tools/pre-execute 逐次问；
;;;   * 编译只接受 DEFUN/DEFMETHOD/DEFMACRO/DEFGENERIC，定义名在本项目包里，
;;;     且不能重定义闸门自身；
;;; 静态检查只防手滑，不防 (funcall (intern ...)) 之类的绕过——真正的边界是默认关闭
;;; 与审批；出事的兜底是重启 image（不做硬超时）。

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

(defun platform-lisp-eval (form-string)
  "在宿主 image 里求值一个形式；调用方必须先过部署闸与审批。"
  (unless (platform-lisp-write-enabled-p)
    (error "RUNTIME_COMPILE_REFUSED: 运行时写没有开启（EIKONAL_AGENT_RUNTIME_WRITE）"))
  (let ((form (read-command-argument form-string)))
    (unless form (error "RUNTIME_COMPILE_REFUSED: 读不出这个形式"))
    (platform-write-check-form form)
    (list :form (platform-runtime-print form 500)
          :value (platform-runtime-print (eval form) 1000))))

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
    (asdf:load-system name)
    (list :system name
          :version (ignore-errors
                     (asdf:component-version (asdf:find-system name))))))

(defun platform-write-query (op args)
  (case op
    (:lisp-compile (platform-lisp-compile (getf args :form)))
    (:lisp-eval (platform-lisp-eval (getf args :form)))
    (:lisp-load-system (platform-lisp-load-system (getf args :system)))
    (otherwise (error "未知的运行时写查询：~s" op))))
