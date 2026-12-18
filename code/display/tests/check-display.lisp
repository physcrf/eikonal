;;; DE2.1: pure display-function runtime and slot registry.
;;;
;;;   sbcl --non-interactive --disable-debugger --load check-display.lisp
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(load (merge-pathnames "../../../dev/bootstrap.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "../eikonal.display.asd" *tests-directory*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.display" :silent t))

(defpackage #:display-test
  (:use #:cl #:eikonal.display))
(in-package #:display-test)

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun check-error (name expected thunk)
  (handler-case
      (progn (funcall thunk)
             (check name nil "没有报错"))
    (condition (condition)
      (check name (typep condition expected)
             (princ-to-string condition)))))

(defun eval-value (form &key environment budget)
  (display-eval form :environment environment :budget budget))

(defclass probe-display-object () ())

;;; ---------------------------------------------------------------------------
;;; Values, binding, special forms, lambdas
;;; ---------------------------------------------------------------------------

(check "算术与比较"
       (and (= 6 (eval-value '(+ 1 2 3)))
            (= -2 (eval-value '(- 5 7)))
            (= 24 (eval-value '(* 2 3 4)))
            (= 1/2 (eval-value '(/ 1 2)))
            (= 3 (eval-value '(floor 7 2)))
            (= 1 (eval-value '(mod 7 3)))
            (eval-value '(and t 2))
            (null (eval-value '(or nil nil)))
            (eval-value '(not nil)))
       nil)

(check "let/let*/if/cond/case"
       (and (= 3 (eval-value '(let ((x 1) (y 2)) (+ x y))))
            (= 3 (eval-value '(let* ((x 1) (y (+ x 2))) y)))
            (= 2 (eval-value '(if t 2 3)))
            (= 3 (eval-value '(if nil 2 3)))
            (= 2 (eval-value '(cond ((= 1 2) 1) ((= 2 2) 2))))
            (string= "two" (eval-value '(case 2 (1 "one") (2 "two") (otherwise "other"))))
            (string= "other" (eval-value '(case 9 (1 "one") (otherwise "other")))))
       nil)

(check "lambda、闭包与 funcall/apply"
       (and (= 42 (eval-value '((lambda (x) (* x 2)) 21)))
            (= 42 (eval-value '(let ((f (lambda (x) (+ x 40)))) (funcall f 2))))
            (= 3 (eval-value '(funcall (lambda (x y) (+ x y)) 1 2)))
            (= 3 (eval-value '(apply (lambda (x y) (+ x y)) '(1 2))))
            (= 3 (eval-value '(apply (lambda (x y) (+ x y)) 1 '(2))))
            (= 101 (eval-value '((lambda (x &optional (y 1)) (+ (* x 100) y)) 1))))
       nil)

(check "可选参数与 &rest"
       (and (= 4 (eval-value '((lambda (x &optional y) (+ x y)) 2 2)))
            (= 1 (eval-value '((lambda (x &optional (y 1)) (+ x y)) 0)))
            (= 5 (eval-value '((lambda (x &rest rest) (+ x (length rest))) 3 1 2)))
            (equal '(2 3) (eval-value '((lambda (x &rest rest) rest) 1 2 3))))
       nil)

(check "列表与字符串操作"
       (and (equal '(1 2 3) (eval-value '(list 1 2 3)))
            (equal '(1 2) (eval-value '(cons 1 '(2))))
            (= 1 (eval-value '(first '(1 2 3))))
            (equal '(2 3) (eval-value '(rest '(1 2 3))))
            (= 20 (eval-value '(nth 2 '(10 15 20))))
            (= 3 (eval-value '(length "abc")))
            (equal '(1 2 3 4) (eval-value '(append '(1 2) '(3 4))))
            (equal '(3 2 1) (eval-value '(reverse '(1 2 3))))
            (= 1 (eval-value '(getf (quote (:a 1 :b 2)) :a)))
            (equal "abc" (eval-value '(concatenate 'string "a" "bc")))
            (= 3 (eval-value '(string-length "abc")))
            (equal "ABC" (eval-value '(string-upcase "abc")))
            (equal "abc" (eval-value '(string-downcase "ABC")))
            (equal "b" (eval-value '(subseq "abc" 1 2)))
            (equal "abc" (eval-value '(string-trim " " " abc "))))
       nil)

(check "mapcar/remove-if/find-if/every/some/reduce"
       (and (equal '(1 4 9)
                   (eval-value '(mapcar (lambda (x) (* x x)) '(1 2 3))))
            (equal '(1 3)
                   (eval-value '(remove-if (lambda (x) (= 0 (mod x 2))) '(1 2 3 4))))
            (= 2 (eval-value '(find-if (lambda (x) (> x 1)) '(1 2 3))))
            (eval-value '(every (lambda (x) (> x 0)) '(1 2 3)))
            (eval-value '(some (lambda (x) (= x 2)) '(1 2 3)))
            (= 10 (eval-value '(reduce (lambda (a b) (+ a b)) '(1 2 3 4))))
            (= 16 (eval-value '(reduce (lambda (a b) (+ a b)) '(1 2 3) 10))))
       nil)

;;; ---------------------------------------------------------------------------
;;; Document-local helpers and system pure helper registry
;;; ---------------------------------------------------------------------------

(check "文档局部 helper、递归与作用域"
       (let* ((helpers
                (list (list 'twice '(lambda (x) (* 2 x)))
                      (list 'fact '(lambda (n)
                                     (if (= n 0) 1 (* n (fact (- n 1))))))))
              (environment (make-display-environment :helpers helpers)))
         (and (= 42 (eval-value '(twice 21) :environment environment))
              (= 120 (eval-value '(fact 5) :environment environment))
              (check-error "另一个环境看不到局部 helper"
                           'display-unknown-function
                           (lambda () (eval-value '(twice 21))))))
       nil)

(check "局部 helper 不能覆盖内置/系统名字"
       (check-error "局部 helper 覆盖内置 + 报错"
                    'display-helper-error
                    (lambda ()
                      (make-display-environment
                       :helpers (list (list '+ '(lambda (a b) (+ a b)))))))
       nil)

(check "系统纯 helper 注册、调用和冲突"
       (let ((name 'sys-double-system-helper))
         (unwind-protect
              (progn
                (register-display-helper name (lambda (n) (* 2 n)))
                (check "系统 helper 被纯函数调用"
                       (= 42 (eval-value '(sys-double-system-helper 21)))
                       nil)
                (check-error "系统 helper 不能覆盖内置"
                             'display-helper-error
                             (lambda ()
                               (register-display-helper '+ (lambda (a b) (+ a b)))))
                (check-error "局部 helper 不能覆盖系统 helper"
                             'display-helper-error
                             (lambda ()
                               (make-display-environment
                                :helpers
                                (list (list name '(lambda (x) x)))))))
           (unregister-display-helper name))
         (check "注销后系统 helper 不可见"
                (handler-case
                    (progn (eval-value '(sys-double-system-helper 1)) nil)
                  (display-unknown-function () t)))
         t)
       nil)

;;; ---------------------------------------------------------------------------
;;; Restricted format
;;; ---------------------------------------------------------------------------

(check "format 白名单"
       (and (string= "x10" (eval-value '(format "~a~d" "x" 10)))
            (string= "101" (eval-value '(format "~b" 5)))
            (string= "10" (eval-value '(format "~o" 8)))
            (string= "FF" (eval-value '(format "~x" 255)))
            (string= "IV" (eval-value '(format "~@r" 4)))
            (string= "1.5" (eval-value '(format "~f" 1.5)))
            (= 10 (length (eval-value '(format "~10a" "x"))))
            (string= "x~" (eval-value '(format "~a~~" "x")))
            (string= (format nil "x~%") (eval-value '(format "~a~%" "x"))))
       nil)

(check "format 非法指令/参数被拒绝"
       (and (check-error "~s 被拒绝" 'display-format-error
                         (lambda () (eval-value '(format "~s" "x"))))
            (check-error "~{...~} 被拒绝" 'display-format-error
                         (lambda () (eval-value '(format "~{~a~}" '(1 2)))))
            (check-error "~// 被拒绝" 'display-format-error
                         (lambda () (eval-value '(format "~/foo/" "x"))))
            (check-error "~? 被拒绝" 'display-format-error
                         (lambda () (eval-value '(format "~?" "~a" '(1)))))
            (check-error "字符参数被拒绝" 'display-format-error
                         (lambda () (eval-value '(format "~10,'0a" "x"))))
            (check-error "@ 修饰被拒绝" 'display-format-error
                         (lambda () (eval-value '(format "~@a" "x"))))
            (check-error "动态控制串也校验" 'display-format-error
                         (lambda () (eval-value '(let ((c "~s")) (format c "x")))))
            (check-error "函数值不能传给 format" 'display-format-error
                         (lambda () (eval-value '(format "~a" (lambda (x) x))))))
       nil)

;;; ---------------------------------------------------------------------------
;;; Budgets
;;; ---------------------------------------------------------------------------

(check "步数预算"
       (let ((environment
               (make-display-environment
                :helpers (list (list 'inf '(lambda (n) (inf (+ n 1))))))))
         (check-error "死循环被步数预算截断" 'display-budget-exceeded
                      (lambda ()
                        (eval-value '(inf 0)
                                    :environment environment
                                    :budget (make-display-budget
                                             :max-steps 200
                                             :max-depth 1000)))))
       nil)

(check "递归深度预算"
       (let ((environment
               (make-display-environment
                :helpers (list (list 'deep '(lambda (n)
                                              (if (= n 0) 0 (deep (- n 1)))))))))
         (check-error "递归深度被限制" 'display-budget-exceeded
                      (lambda ()
                        (eval-value '(deep 20)
                                    :environment environment
                                    :budget (make-display-budget
                                             :max-steps 10000
                                             :max-depth 5)))))
       nil)

(check "字符串长度预算"
       (check-error "超长字符串被预算拒绝" 'display-budget-exceeded
                    (lambda ()
                      (eval-value '(format "~10a" "x")
                                  :budget (make-display-budget
                                           :max-string-length 5)))))

(check "预算每次调用重新计数"
       (let ((budget (make-display-budget :max-steps 100)))
         (and (= 2 (eval-value '(+ 1 1) :budget budget))
              (= 3 (eval-value '(+ 1 2) :budget budget))))
       nil)

;;; ---------------------------------------------------------------------------
;;; Closed language
;;; ---------------------------------------------------------------------------

(check "未知 Lisp 函数不可调用"
       (and (check-error "eval 不可用" 'display-unknown-function
                         (lambda () (eval-value '(eval '(+ 1 2)))))
            (check-error "setf 不可用" 'display-unknown-function
                         (lambda () (eval-value '(setf x 1))))
            (check-error "car 未登记" 'display-unknown-function
                         (lambda () (eval-value '(car '(1 2)))))
            (check-error "random 不可用" 'display-unknown-function
                         (lambda () (eval-value '(random 5))))
            (check-error "function 不能拿未登记符号" 'display-unknown-function
                         (lambda () (eval-value '(function car)))))
       nil)

(check "纯值谓词"
       (and (display-pure-value-p 1)
            (display-pure-value-p "x")
            (display-pure-value-p '(1 "x" :k))
            (not (display-pure-value-p (eval-value '(lambda (x) x))))
            (not (display-pure-value-p (cons 1 2))))
       nil)

;;; ---------------------------------------------------------------------------
;;; Slot registry
;;; ---------------------------------------------------------------------------

(let* ((field (make-display-slot-field :name :level
                                       :type :integer
                                       :revision :heading-tree))
       (name :de2-test-heading-number)
       (default-form '(lambda (ctx) (getf ctx :level))))
  (unwind-protect
       (progn
         (let ((slot (register-display-slot
                      name
                      :owner :test-system
                      :contract-version 2
                      :context-schema (list field)
                      :output-type :string
                      :default default-form
                      :input-revisions '(:heading-tree :document-numbering)
                      :cache-dependencies '(:heading-tree :function-config))))
           (check "槽描述可查"
                  (and (eq slot (find-display-slot name))
                       (eq (display-slot-owner slot) :test-system)
                       (= (display-slot-contract-version slot) 2)
                       (eq (display-slot-output-type slot) :string)
                       (= (length (display-slot-context-schema slot)) 1)
                       (eq (display-slot-field-revision field) :heading-tree)
                       (equal (display-slot-input-revisions slot)
                              '(:heading-tree :document-numbering))
                       (member name (mapcar #'display-slot-name
                                            (list-display-slots))))))
         (check-error "同槽名重复登记报错" 'display-slot-error
                      (lambda ()
                        (register-display-slot
                         name
                         :owner :other
                         :context-schema (list field)
                         :output-type :string)))
         (unregister-display-slot name)
         (check "槽注销" (null (find-display-slot name))))
    (unregister-display-slot name)))

(check "槽输出类型/契约版本/字段校验"
       (and (check-error "不支持的输出类型" 'display-slot-error
                         (lambda ()
                           (register-display-slot
                            :de2-test-bad-output :owner :test
                            :context-schema nil :output-type :wat)))
            (check-error "契约版本必须为正" 'display-slot-error
                         (lambda ()
                           (register-display-slot
                            :de2-test-bad-version :owner :test
                            :context-schema nil :output-type :string
                            :contract-version 0)))
            (check-error "schema 字段必须完整" 'display-slot-error
                         (lambda ()
                           (register-display-slot
                            :de2-test-bad-schema :owner :test
                            :context-schema (list :not-a-field)
                            :output-type :string))))
       nil)

(check "文档值构造器、seq 与输出类型"
       (let* ((text (eval-value '(make-text-run "Hello")))
              (bold (eval-value '(make-text-run "x" :attributes (list :bold t))))
              (line (eval-value '(make-line-break)))
              (para (eval-value '(make-block :paragraph (seq "Hello " (make-text-run "world")))))
              (heading (eval-value '(make-block :heading (seq "H")
                                                :attributes '(:heading-level 2))))
              (table (eval-value '(make-block :table
                                              (list (make-block :table-row
                                                                (list (make-block :table-cell
                                                                                  (seq "A"))))))))
              (inline-values (eval-value '(seq "a" (make-text-run "b")
                                               (list (make-line-break))))))
         (and (typep text 'eikonal.document:text-run)
              (string= "Hello" (eikonal.document:node-text text))
              (eq t (getf (eikonal.document:node-attributes bold) :bold))
              (typep line 'eikonal.document:line-break)
              (typep para 'eikonal.document:block)
              (eq :paragraph (eikonal.document:node-block-kind para))
              (eq 2 (getf (eikonal.document:node-attributes heading)
                          :heading-level))
              (eq :table (eikonal.document:node-block-kind table))
              (= 3 (length inline-values))
              (display-output-valid-p "x" :string)
              (display-output-valid-p text :inline)
              (display-output-valid-p inline-values :inline)
              (display-output-valid-p (list para heading table) :blocks)
              (display-output-valid-p nil :inline)
              (display-output-valid-p nil :blocks)
              (not (display-output-valid-p para :string))
              (not (display-output-valid-p para :inline))
              (not (display-output-valid-p inline-values :blocks))
              (display-output-valid-p t :boolean)
              (not (display-output-valid-p 1 :boolean))
              (display-output-valid-p 3 :number)))
       nil)

(check "generated-inline 输出允许内部链接属性"
       (let ((node (eikonal.document:make-text-run
                    "x" :attributes (list :link "#a"))))
         (and (display-output-valid-p (list node) :generated-inline)
              (not (display-output-valid-p (list node) :inline))))
       nil)

(check "非法形状、属性、kind 被拒绝"
       (and (check-error "未登记的块 kind"
                         'display-error
                         (lambda ()
                           (eval-value '(make-block :not-registered
                                                    (list (make-text-run "x"))))))
            (check-error "块孩子必须是节点"
                         'display-error
                         (lambda ()
                           (eval-value '(make-block :paragraph '("x")))))
            (check-error "表格单元格拒绝换行"
                         'display-error
                         (lambda ()
                           (eval-value '(make-block :table-cell
                                                    (list (make-line-break))))))
            (check-error "块不允许 :label 身份属性"
                         'display-error
                         (lambda ()
                           (eval-value '(make-block :heading (seq "H")
                                                    :attributes '(:label "x")))))
            (check-error "文字不允许 :link 属性"
                         'display-error
                         (lambda ()
                           (eval-value '(make-text-run "x"
                                                       :attributes '(:link "http://x")))))
            (check-error "文字属性值必须是布尔"
                         'display-error
                         (lambda ()
                           (eval-value '(make-text-run "x"
                                                       :attributes '(:bold 1)))))
            (check-error "make-text-run 需要字符串"
                         'display-error
                         (lambda () (eval-value '(make-text-run 1)))))
       nil)

(check "纯对象构造器与 make-inline-object"
       (let ((name 'probe-make-display-object))
         (unwind-protect
              (progn
                (register-display-object-constructor
                 name
                 (lambda () (make-instance 'probe-display-object))
                 :test (lambda (object) (typep object 'probe-display-object)))
                (let ((inline (eval-value '(make-inline-object
                                            (probe-make-display-object)))))
                  (and (typep inline 'eikonal.document:inline-object)
                       (typep (eikonal.document:node-object inline)
                              'probe-display-object)
                       (display-output-valid-p inline :inline)
                       (not (display-output-valid-p inline :blocks))
                       (check-error "make-inline-object 拒绝非注册对象"
                                    'display-error
                                    (lambda () (eval-value '(make-inline-object 42))))
                       (check-error "make-inline-object 拒绝 lambda"
                                    'display-error
                                    (lambda ()
                                      (eval-value '(make-inline-object
                                                    (lambda (x) x)))))))
           (unregister-display-object-constructor name))))
       nil)

(check "块 kind 注册与注销"
       (let ((kind :de2-test-display-block))
         (unwind-protect
              (progn
                (register-display-block-kind kind :owner :test)
                (check "自定义块 kind 可构造"
                       (typep (eval-value `(make-block ,kind
                                                       (list (make-text-run "x"))))
                              'eikonal.document:block)
                       nil))
           (unregister-display-block-kind kind))
         (check "未登记 kind 构造失败"
                (handler-case
                    (progn (eval-value `(make-block ,kind (list (make-text-run "x"))))
                           nil)
                  (display-error () t)))
         t)
       nil)

(check "节点预算"
       (check-error "seq 产生的节点超预算" 'display-budget-exceeded
                    (lambda ()
                      (eval-value '(seq "a" "b" "c")
                                  :budget (make-display-budget :max-nodes 2)))))

(check "display-call 与 case 列表键"
       (let ((function (eval-value '(lambda (x) (* x 3)))))
         (and (= 9 (display-call function '(3)))
              (string= "yes"
                       (eval-value '(case 2 ((1 2) "yes") (otherwise "no"))))))
       nil)

(format t "~&@@@ DE2.1/DE2.2 显示函数检查：~d 项，失败 ~d 项~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
