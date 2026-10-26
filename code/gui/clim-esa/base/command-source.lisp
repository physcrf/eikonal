;;; 命令来源（COMMAND-SOURCE）：一个 CLIM 命令是在哪个文件定义的。
;;;
;;; CLIM 的 `DEFINE-COMMAND` 只把命令塞进命令表，不记来源；M-x / describe 只能报一个
;;; 名字。这里在它外面包一层：照常展开 CLIM 的宏，再把命令符号与 `SOURCE-LOCATION`
;;; 记进 `*COMMAND-SOURCES*`。内部命令都走这个包装（见各命令表文件里的
;;; `EIKONAL.EDITOR.BASE:DEFINE-COMMAND`）；第三方直接用 CLIM 宏定义的命令没有来源，
;;; `COMMAND-SOURCE` 返回 NIL，不假装知道。
;;;
;;; 这是 Lem 的 `COMMAND-SOURCE-LOCATION` 在 eikonal 里的对应物；有了它，
;;; 同名命令跨文件覆盖时也能像 `REGISTER-MODE` 那样报出来。
(cl:in-package #:eikonal.editor.base)

(defvar *command-sources* (make-hash-table :test #'eq)
  "命令符号 → `SB-C:SOURCE-LOCATION`（或 NIL）。")

(defun register-command-source (name source)
  "登记命令 NAME 的定义来源，返回 NAME。

同名命令来自另一个文件会 warning；重载同一个文件不报。"
  (check-type name symbol)
  (let ((old (gethash name *command-sources*)))
    (when (and old
               source
               (eikonal.base:source-location-p old)
               (eikonal.base:source-location-p source)
               (not (equal (eikonal.base:source-location-string old)
                           (eikonal.base:source-location-string source))))
      (warn "命令 ~a 已经在 ~a 定义过，现在又被 ~a 覆盖。"
            name
            (eikonal.base:source-location-string old)
            (eikonal.base:source-location-string source)))
    (setf (gethash name *command-sources*) source)
    name))

(defun command-source (name)
  "命令符号 NAME 的定义来源；没记过就给 NIL。"
  (and (symbolp name) (gethash name *command-sources*)))

(defun command-source-string (name)
  "命令 NAME 的来源文件名；没有就给 NIL。"
  (eikonal.base:source-location-string (command-source name)))

(defun all-command-sources ()
  "所有记过来源的命令，按名字排序；每项是 `(命令 . 来源)`。"
  (sort (loop for name being the hash-keys of *command-sources*
                using (hash-value source)
              collect (cons name source))
        #'string-lessp :key (lambda (pair) (symbol-name (car pair)))))

;;; ---------------------------------------------------------------------------
;;; 命令可见性：用户命令 / 内部命令 / 历史 legacy 兼容值
;;;
;;; `COM-` 是 CLIM 命令的历史命名，不是访问控制。这里另记一份显式可见性：
;;;   :user     用户命令（无 COM- 前缀，M-x / C-h / 用户键绑定可见）
;;;   :internal 内部命令（默认不进用户入口）
;;;   :legacy   历史迁移值，保留给兼容；新命令不再默认落在这里
;;;
;;; `DEFINE-COMMAND` 现在默认登记为 :internal；只有显式 `DEFINE-USER-COMMAND`
;;; 才会出现在用户入口。这样“忘了迁”的命令不会漏进 M-x。
;;; ---------------------------------------------------------------------------

(defparameter +command-visibility-values+ '(:legacy :user :internal))

(defvar *command-visibility* (make-hash-table :test #'eq)
  "命令符号 → :USER / :INTERNAL；没登记的命令默认 :INTERNAL。")

(defun com-command-name-p (name)
  "NAME 是否带 CLIM 的 COM- 前缀（大小写不敏感）。"
  (and (symbolp name)
       (let ((string (symbol-name name)))
         (and (>= (length string) 4)
              (string-equal "COM-" string :end2 4)))))

(defun command-visibility (name)
  "命令 NAME 的可见性：:USER / :INTERNAL / :LEGACY（历史值）。"
  (gethash name *command-visibility* :internal))

(defun (setf command-visibility) (value name)
  (unless (member value +command-visibility-values+ :test #'eq)
    (error "未知的命令可见性 ~s（应为 ~s）" value +command-visibility-values+))
  (setf (gethash name *command-visibility*) value))

(defun user-command-p (name)
  "NAME 是不是显式登记的用户命令。"
  (eq (command-visibility name) :user))

(defun internal-command-p (name)
  "NAME 是不是显式登记的内部命令。"
  (eq (command-visibility name) :internal))

(defun legacy-command-p (name)
  "NAME 是否显式登记为历史 :LEGACY；新命令默认 internal，不再是 legacy。"
  (eq (gethash name *command-visibility*) :legacy))

(defun command-visible-p (name)
  "命令 NAME 是否应出现在用户入口（M-x / 帮助 / 用户键绑定）。

:INTERNAL 不出现；:USER（以及显式保留的 :LEGACY）可见。
"
  (not (internal-command-p name)))

(defun register-user-command (name)
  "把 NAME 登记为用户命令；用户命令不能带 COM- 前缀。"
  (check-type name symbol)
  (when (com-command-name-p name)
    (error "用户命令 ~s 不能带 COM- 前缀；COM- 只留给内部命令。" name))
  (setf (command-visibility name) :user)
  name)

(defun register-internal-command (name)
  "把 NAME 登记为内部命令。"
  (check-type name symbol)
  (setf (command-visibility name) :internal)
  name)

(defmacro define-user-command (name-and-options params arg-descriptors &body body)
  "定义一个用户命令：无 COM- 前缀、M-x / 帮助 / 用户键绑定可见。

NAME-AND-OPTIONS 与 CLIM 的 DEFINE-COMMAND 相同，但命令符号不能带 COM-。
实现逻辑应放在普通函数里；用户命令只负责交互参数和当前上下文。
"
  (let ((name (if (consp name-and-options)
                  (first name-and-options)
                  name-and-options)))
    (when (com-command-name-p name)
      (error "用户命令 ~s 不能带 COM- 前缀；COM- 只留给内部命令。" name))
    `(progn
       (eikonal.clim:define-command ,name-and-options ,params ,arg-descriptors ,@body)
       (register-command-source ',name (eikonal.base:definition-source))
       (register-user-command ',name))))

(defmacro define-internal-command (name-and-options params arg-descriptors &body body)
  "定义一个内部 CLIM 命令：不进用户入口，只由用户命令/内部代码调用。

名字建议带 COM- 前缀；这里不强制，但命令层审计会提示。
"
  (let ((name (if (consp name-and-options)
                  (first name-and-options)
                  name-and-options)))
    `(progn
       (eikonal.clim:define-command ,name-and-options ,params ,arg-descriptors ,@body)
       (register-command-source ',name (eikonal.base:definition-source))
       (register-internal-command ',name))))

(defmacro define-command (name-and-options params arg-descriptors &body body)
  "CLIM `DEFINE-COMMAND` 的包装：定义内部命令，并记下来源。

NAME-AND-OPTIONS 与 CLIM 的写法相同（符号，或 `(符号 :NAME ... :COMMAND-TABLE ...)`）。
这个宏默认产生 :INTERNAL 命令；用户入口应使用 `DEFINE-USER-COMMAND`。"
  (let ((name (if (consp name-and-options)
                  (first name-and-options)
                  name-and-options)))
    `(progn
       (eikonal.clim:define-command ,name-and-options ,params ,arg-descriptors ,@body)
       (register-command-source ',name (eikonal.base:definition-source)))))
