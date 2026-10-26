;;; base 包共用的命令相关宏（define-buffer-command、define-command-specialization(s)、
;;; define-unit-specializations、bind-key）与 buffer/cursor/unit/direction 这几个
;;; presentation 类型。
(cl:in-package #:eikonal.editor.base)

(eikonal.clim:define-presentation-type buffer ()
  :inherit-from t)

(eikonal.clim:define-presentation-type cursor ()
  :inherit-from t)

(eikonal.clim:define-presentation-type-abbreviation unit ()
  `((member ,@(edit:all-units))
    :name-key ,(alexandria:compose #'symbol-name #'class-name #'class-of)))

(eikonal.clim:define-presentation-type-abbreviation direction ()
  '(member :forward :backward))

;;;

(defun bind-key (table key command-name &rest command-arguments)
  "Bind COMMAND-NAME in TABLE.  KEY is one keystroke or a sequence of keystrokes."
  (let ((command `(,command-name ,@command-arguments)))
    (if (and (listp key) (every #'listp key))
        (tbl:set-key command table key)
        (tbl:set-key command table (list key)))))

(defun bind-user-key (table key command-name &rest command-arguments)
  "Bind a USER command in TABLE; refuse internal/legacy commands.

This is the public binding entry point.  Internal code can still use BIND-KEY for
COM- commands it owns, but packages and user configuration should not bind an
implementation detail through the user-facing API.
"
  (unless (user-command-p command-name)
    (error "~s 不是用户命令（可见性 ~s）；用户键绑定请用 DEFINE-USER-COMMAND 定义。"
           command-name (command-visibility command-name)))
  (apply #'bind-key table key command-name command-arguments))

(defun %command-lambda-list-keyword-p (object)
  (and (symbolp object) (member object lambda-list-keywords :test #'eq)))

(defun %command-parameter-name (parameter)
  "命令 lambda list 里一项所绑定的变量名：符号本身，或 (变量 ...) 的第一个。

CLIM 的命令参数后面还可以跟 presentation 类型和 :DEFAULT，例如
(BUFFER 'BUFFER :DEFAULT (CURRENT-BUFFER))，所以这里只看第一项；关键字名写成
((:FOO BAR) ...) 这种形式时取 BAR。"
  (if (consp parameter)
      (let ((name (first parameter)))
        (if (consp name) (second name) name))
      parameter))

(defun %insert-buffer-parameter (extra-parameters function-name)
  "把 BUFFER 参数插进 EXTRA-PARAMETERS，返回新的命令 lambda list。

不能直接套 ALEXANDRIA:PARSE-ORDINARY-LAMBDA-LIST：命令 lambda list 不是普通
lambda list，`(UNIT 'UNIT :DEFAULT ...)` 这种项会被它当成「变量 + 初值 + 提供的
变量」而拒绝。这里只做一件事——按 `&KEY` 切开、原样拼回去，只在正确的位置插入。

`&ALLOW-OTHER-KEYS` 和 `&AUX` 后面不能再跟参数，所以 BUFFER 必须插在它们**前面**；
固定加在末尾的话，调用方一旦写这两个关键字，展开期就会报一句看不出所以然的
lambda list 错。"
  (let ((buffer-parameter '(buffer 'buffer :default (current-buffer))))
    (when (find 'buffer extra-parameters
                :key (lambda (item)
                       (unless (%command-lambda-list-keyword-p item)
                         (%command-parameter-name item))))
      (error "~S 的参数里已经有 BUFFER：DEFINE-BUFFER-COMMAND 会再插一个。"
             function-name))
    (let ((key (position '&key extra-parameters)))
      (if key
          (let* ((tail (nthcdr (1+ key) extra-parameters))
                 (stop (position-if (lambda (item)
                                      (member item '(&allow-other-keys &aux)
                                              :test #'eq))
                                    tail)))
            (append (subseq extra-parameters 0 (1+ key))
                    (if stop (subseq tail 0 stop) tail)
                    (list buffer-parameter)
                    (if stop (subseq tail stop) '())))
          (let ((aux (position '&aux extra-parameters)))
            (append (if aux (subseq extra-parameters 0 aux) extra-parameters)
                    (list '&key buffer-parameter)
                    (if aux (subseq extra-parameters aux) '())))))))

(defmacro define-buffer-command ((function-name command-table &key (name t))
                                 (&rest extra-parameters)
                                 &body body)
  `(eikonal.editor.base:define-command (,function-name :command-table ,command-table
                                        :name          ,name)
       ,(%insert-buffer-parameter extra-parameters function-name)
     ,@body))

(defmacro define-command-specialization ((command-table name base-command
                                          &optional keystroke)
                                         &body arguments)
  `(progn
     (eikonal.editor.base:define-command (,name :name t :command-table ,command-table)
         ()
       (,base-command ,@arguments))

     ,@(when keystroke
         `((bind-key ',command-table ',keystroke ',name)))))

(defmacro define-command-specializations ((command-table base-command)
                                          &body clauses)
  (flet ((process-clause (clause)
           (destructuring-bind (name (&rest arguments) &optional gesture) clause
             `(define-command-specialization (,command-table ,name ,base-command
                                              ,@(when gesture `(,gesture)))
                ,@arguments))))
    `(progn ,@(mapcar #'process-clause clauses))))

(defmacro define-unit-specializations ((command-table base-command
                                        &key (name-template '(com #:- :unit #:- :direction)))
                                       &body clauses)

  (flet ((process-clause (clause)
           (destructuring-bind (unit modifiers &optional forward-key backward-key) clause
             (labels ((name (direction)
                        (apply #'alexandria:symbolicate
                               (sublis `((:unit . ,unit) (:direction . ,direction))
                                       name-template)))
                      (expand (direction key)
                        `(,(name direction) (:unit ,unit :direction ,direction)
                          ,@(when key `((,key  ,@modifiers))))))
               `(,(expand :forward  forward-key)
                 ,(expand :backward backward-key))))))
    `(define-command-specializations (,command-table ,base-command)
       ,@(alexandria:mappend #'process-clause clauses))))
