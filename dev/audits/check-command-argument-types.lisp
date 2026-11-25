;;; 审计：命令参数类型不再静默退化成字符串（Q3-G1 第一片）。
;;;
;;;   sbcl --non-interactive --load check-command-argument-types.lisp
;;;
;;; 回答什么问题
;;; ------------
;;; 1. 每条用户命令声明的参数类型，`PARSE-COMMAND-ARGUMENT` 都认识吗？还是又退回
;;;    "读不出就当字符串交出去"？
;;; 2. 支持的类型真的按类型解析吗（integer / member / or / keyword / mode /
;;;    minor-mode / string）？
;;; 3. 只能从界面对象取得的类型（presentation-only）会不会被 M-x/agent 当字符串
;;;    硬塞给命令？
;;;
;;; 判据（G1 第一片）
;;; -----------------
;;;   * 所有声明的类型要么可解析，要么在 `+PRESENTATION-ONLY-ARGUMENT-TYPES+` 里；
;;;   * 未知类型 → 报错（不是静默字符串）；
;;;   * presentation-only 类型 → 报错，提示「只能从界面上的对象取得」；
;;;   * `split-window` 的 direction 用 `(member :horizontal :vertical)`，
;;;     不再用 `keyword`（那会让 M-x 输入 "vertical" 变成字符串）。
;;;
;;; 哪条断言曾在哪个 bug 上红过
;;; ----------------------------
;;;   * 「所有命令参数类型都可解析」：G1 之前 7 条带参命令里 `keyword`、
;;;     `minor-mode` 与三个 presentation 类都没分支，全部退化成字符串；
;;;     `split-window` 的 :keyword 甚至会让 `(eq direction :horizontal)` 永远假。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defun simple-type-name (ptype)
  "符号类型按名字比：命令里写的是 EIKONAL.EDITOR.BASE::MODE，不是 CL-USER::MODE。"
  (and (symbolp ptype) (string-upcase (symbol-name ptype))))

(defun supported-command-argument-type-p (ptype)
  "PARSE-COMMAND-ARGUMENT 认识 PTYPE 吗？"
  (cond
    ((member (simple-type-name ptype)
             '("STRING" "INTEGER" "KEYWORD" "T" "BLOCK" "PATH" "COMMAND" "BUFFER")
             :test #'equal)
     t)
    ((member (simple-type-name ptype) '("MODE" "MINOR-MODE") :test #'equal)
     t)
    ((consp ptype)
     (case (car ptype)
       ((member completion) t)
       ((or) (every #'supported-command-argument-type-p (cdr ptype)))
       (t nil)))
    (t nil)))

(defun declared-argument-types ()
  "所有用户命令声明的参数类型（已求值）。"
  (let ((rows '()))
    (dolist (command (eikonal.editor.base::help-all-commands))
      (dolist (arg (eikonal.editor.base::command-required-args command))
        (push (cons command (eval (second arg))) rows)))
    (nreverse rows)))

(defun accept-argument-type-p (ptype)
  "PTYPE 是一个节点 presentation 类型吗（M-x 时走 accept 点选）？"
  (and (eikonal.editor.base::presentation-argument-kind ptype) t))

(defun unsupported-argument-types ()
  (remove-if (lambda (row)
               (or (supported-command-argument-type-p (cdr row))
                   (accept-argument-type-p (cdr row))
                   (eikonal.editor.base::presentation-only-argument-type-p (cdr row))))
             (declared-argument-types)))

(defun presentation-only-rows ()
  (remove-if-not (lambda (row)
                   (eikonal.editor.base::presentation-only-argument-type-p (cdr row)))
                 (declared-argument-types)))

(defun parse-error-message (ptype text)
  "PTYPE 解析 TEXT 得到的错误信息；没报错就给 NIL。"
  (handler-case
      (progn (eikonal.editor.base::parse-command-argument ptype text nil) nil)
    (error (condition) (princ-to-string condition))))

(let* ((rows (declared-argument-types))
       (unsupported (unsupported-argument-types))
       (presentation-only (presentation-only-rows))
       (accept-types (remove-if-not (lambda (row) (accept-argument-type-p (cdr row))) rows))
       (all-supported (remove-if (lambda (row)
                                   (or (eikonal.editor.base::presentation-only-argument-type-p
                                        (cdr row))
                                       (accept-argument-type-p (cdr row))))
                                 rows)))
  (check "所有命令参数类型都可解析（或 presentation-only）"
         (null unsupported)
         (format nil "~d 条声明，未知：~{~s~^, ~}"
                 (length rows) (mapcar (lambda (row) (cons (car row) (cdr row))) unsupported)))
  (check "至少有一条真实类型声明（不是空跑）"
         (plusp (length all-supported))
         (format nil "~d 条可解析声明" (length all-supported)))
  (check "presentation-only 类型有声明（说明不是漏掉）"
         (plusp (length presentation-only))
         (format nil "~d 条：~{~s~^, ~}"
                 (length presentation-only) (mapcar #'car presentation-only)))
  (check "节点 presentation 参数走 accept（至少 block/heading/list-item/code-block/link/table-cell）"
         (subsetp '(:block :heading :list-item :code-block :link :table-cell)
                  (mapcar (lambda (row)
                            (eikonal.editor.base::presentation-argument-kind (cdr row)))
                          accept-types))
         (format nil "~d 条 accept 类型" (length accept-types)))

  ;; 解析行为
  (check "integer：42 → 42"
         (eql 42 (eikonal.editor.base::parse-command-argument 'integer "42" nil)))
  (check "member：vertical → :VERTICAL"
         (eq :vertical
             (eikonal.editor.base::parse-command-argument
              '(member :horizontal :vertical) "vertical" nil)))
  (check "member：也可以带冒号（agent 传 \":vertical\"）"
         (eq :vertical
             (eikonal.editor.base::parse-command-argument
              '(member :horizontal :vertical) ":vertical" nil)))
  (check "or：smaller → :SMALLER"
         (eq :smaller
             (eikonal.editor.base::parse-command-argument
              '(or integer (member :smaller :larger :normal)) "smaller" nil)))
  (check "keyword：\":vertical\" 与 \"vertical\" 都得到 :VERTICAL"
         (and (eq :vertical
                  (eikonal.editor.base::parse-command-argument 'keyword ":vertical" nil))
              (eq :vertical
                  (eikonal.editor.base::parse-command-argument 'keyword "vertical" nil))))
  (check "mode：text-mode → 模式对象"
         (string= "text-mode"
             (eikonal.base:mode-name
              (eikonal.editor.base::parse-command-argument 'eikonal.editor.base::mode "text-mode" nil))))
  (check "minor-mode：read-only-mode → minor mode 对象"
         (string= "read-only-mode"
             (eikonal.base:mode-name
              (eikonal.editor.base::parse-command-argument 'eikonal.editor.base::minor-mode "read-only-mode" nil))))
  (check "path：/tmp/x.md → pathname"
         (string= "/tmp/x.md"
                  (namestring
                   (eikonal.editor.base::parse-command-argument 'path "/tmp/x.md" nil))))
  (check "command：split-window → 命令符号"
         (eq 'eikonal.editor.base::split-window
             (eikonal.editor.base::parse-command-argument 'command "split-window" nil)))
  (check "buffer：没有 frame 时明确报错"
         (let ((message (parse-error-message 'buffer "*scratch*")))
           (and message (search "需要一个 frame" message)))
         (parse-error-message 'buffer "*scratch*"))
  (check "string：原样（去首尾空白）"
         (string= "hi"
                  (eikonal.editor.base::parse-command-argument 'string "  hi " nil)))

  ;; 不再静默退化
  (check "未知类型 → 报错"
         (let ((message (parse-error-message 'pathname "x")))
           (and message (search "不支持的参数类型" message)))
         (parse-error-message 'pathname "x"))
  (check "presentation-only → 报错并提示只能点选"
         (let ((message (parse-error-message 'eikonal.editor.base::help-link "x")))
           (and message (search "只能从界面上的对象取得" message)))
         (parse-error-message 'eikonal.editor.base::help-link "x"))

  ;; split-window 的回归：direction 必须是 member，不是 keyword
  (let* ((command (find 'eikonal.editor.base::split-window
                        (eikonal.editor.base::help-all-commands)))
         (arg (and command (first (eikonal.editor.base::command-required-args command))))
         (ptype (and arg (eval (second arg)))))
    (check "split-window 的 direction 是 (member :horizontal :vertical)"
           (equal '(member :horizontal :vertical) ptype)
           ptype))

  (format t "~&@@@ 命令参数类型：~d 条声明；文本可解析 ~d，accept ~d，presentation-only ~d，未知 ~d~%"
          (length rows) (length all-supported) (length accept-types)
          (length presentation-only) (length unsupported)))

(unless (report-audit :label "命令参数类型")
  (uiop:quit 1))
(format t "~&@@@ COMMAND-ARGUMENT-TYPES-OK~%")
(finish-output)
