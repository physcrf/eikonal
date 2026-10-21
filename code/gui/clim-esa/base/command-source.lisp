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

(defmacro define-command (name-and-options params arg-descriptors &body body)
  "CLIM `DEFINE-COMMAND` 的包装：照常定义命令，并记下定义来源。

NAME-AND-OPTIONS 与 CLIM 的写法相同（符号，或 `(符号 :NAME ... :COMMAND-TABLE ...)`）。
内部命令都走这个宏；扩展也可以用它，这样 `COMMAND-SOURCE` 就能回答“这条命令从哪来”。"
  (let ((name (if (consp name-and-options)
                  (first name-and-options)
                  name-and-options)))
    `(progn
       (eikonal.clim:define-command ,name-and-options ,params ,arg-descriptors ,@body)
       (register-command-source ',name (eikonal.base:definition-source)))))
