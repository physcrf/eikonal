;;; platform-runtime.lisp --- 宿主运行时的只读查询（E3）
;;;
;;; 同进程、同一个 image：定义、arglist、调用方、宏展开、类、系统信息都直接问
;;; SBCL 的内省，不需要跨进程 provider。非 SBCL 时整族不可用（PLATFORM-RUNTIME-
;;; AVAILABLE-P 给 NIL），聊天工具据此不注册。
;;;
;;; 全部只读：不编译、不加载、不改定义。`lisp-macroexpand` 会执行宏展开器（宏本身
;;; 是代码），这是它与「纯读」的边界；契约里把它放在 runtime-read，并且不提供 eval。

(cl:in-package #:eikonal.editor.base)

(defvar *platform-query-error-sites* (make-hash-table :test #'equal)
  "已报过的查询位置：同一处只写一行，避免重画/循环里刷屏。")

(defmacro platform-query ((context) &body body)
  "像 IGNORE-ERRORS 一样返回 NIL，但同一 CONTEXT 第一次出错时写一行到 *error-output*。

平台查询是给 agent 的自述面：单个字段取不到不该让整条查询失败，但也不该无声无息。"
  `(handler-case (progn ,@body)
     (error (condition)
       (unless (gethash ,context *platform-query-error-sites*)
         (setf (gethash ,context *platform-query-error-sites*) t)
         (format *error-output* "~&platform 查询出错（~a）：~a~%" ,context condition))
       nil)))

;;; ---------------------------------------------------------------------------
;;; 可用性与小工具
;;; ---------------------------------------------------------------------------

(defun platform-runtime-available-p ()
  "这个 image 有没有 SBCL 内省。"
  #+sbcl t
  #-sbcl nil)

(defun platform-runtime-symbol (name)
  "把 NAME（符号名/M-x 显示名/包限定名）解析成符号；找不到给 NIL。"
  (when (and name (plusp (length (string-trim '(#\Space) name))))
    (let ((name (string-trim '(#\Space #\Tab #\Return #\Newline) name)))
      (or (platform-query ("platform-runtime-symbol:25") (help-find-symbol name :kind :any))
          (platform-query ("platform-runtime-symbol:26") (read-command-argument name))
          (find-symbol (string-upcase name) :cl)
          (find-symbol (string-upcase name) :cl-user)))))

(defun platform-runtime-truncate (string &optional (limit 2000))
  (when string
    (if (> (length string) limit)
        (concatenate 'string (subseq string 0 limit) "…")
        string)))

(defun platform-runtime-print (object &optional (limit 2000))
  (let ((*print-length* 50)
        (*print-level* 10)
        (*print-circle* t))
    (platform-runtime-truncate (format nil "~s" object) limit)))

;;; ---------------------------------------------------------------------------
;;; describe / arglist
;;; ---------------------------------------------------------------------------

(defun platform-lisp-kind (symbol)
  (cond ((and (fboundp symbol) (macro-function symbol)) :macro)
        ((fboundp symbol) :function)
        ((find-class symbol nil) :class)
        ((boundp symbol) :variable)
        (t :unknown)))

(defun platform-lisp-arglist (name)
  "NAME 的 lambda list；宏/函数都支持，拿不到给 NIL。"
  (let* ((symbol (platform-runtime-symbol name))
         (thing (and symbol
                     (cond ((macro-function symbol))
                           ((fboundp symbol) (symbol-function symbol))))))
    (when (and thing (platform-runtime-available-p))
      (platform-query ("platform-lisp-arglist:60")
        (list :name (string-downcase (symbol-name symbol))
              :arglist (platform-runtime-print
                        (sb-introspect:function-lambda-list thing)))))))

(defun platform-lisp-describe (name)
  "一个符号能说的：类型、值、文档、arglist、定义位置。"
  (let* ((symbol (platform-runtime-symbol name))
         (kind (and symbol (platform-lisp-kind symbol))))
    (when symbol
      (multiple-value-bind (path offset line)
          (platform-query ("platform-lisp-describe:71") (help-symbol-source-info symbol :kind :any))
        (declare (ignore offset))
        (list :name (string-downcase (symbol-name symbol))
              :package (package-name (symbol-package symbol))
              :kind kind
              :value (when (boundp symbol)
                       (platform-runtime-print (symbol-value symbol) 500))
              :documentation (or (platform-query ("platform-lisp-describe:78") (documentation symbol 'function))
                                 (platform-query ("platform-lisp-describe:79") (documentation symbol 'variable))
                                 (platform-query ("platform-lisp-describe:80") (documentation symbol 'type)))
              :arglist (and (member kind '(:function :macro))
                            (getf (platform-lisp-arglist name) :arglist))
              :source (when path
                        (list :path (namestring path) :line line))
              :serializable (and (boundp symbol)
                                 (platform-query ("platform-lisp-describe:86")
                                   (typep (symbol-value symbol)
                                          '(or number string symbol list)))))))))

;;; ---------------------------------------------------------------------------
;;; callers
;;; ---------------------------------------------------------------------------

#+sbcl
(defun platform-source-line (source offset)
  (declare (ignore source))
  (platform-query ("platform-source-line:97")
    (let ((path (sb-introspect:definition-source-pathname source)))
      (and path (help-line-at-character-offset path offset)))))

#-sbcl
(defun platform-source-line (source offset)
  (declare (ignore source offset))
  nil)

#+sbcl
(defun platform-caller-name (function)
  (let ((name (platform-query ("platform-caller-name:108") (sb-kernel::fun-name function))))
    (cond ((symbolp name) (string-downcase (symbol-name name)))
          ((and (consp name) (symbolp (first name)))
           (format nil "~(~a~) ~a" (first name) (rest name)))
          (t (platform-runtime-print name 120)))))

(defun platform-lisp-callers (name &key (limit 50))
  "NAME 的调用方（文件:行 + 名字），最多 LIMIT 条；拿不到给 NIL。"
  (when (platform-runtime-available-p)
    (let* ((symbol (platform-runtime-symbol name))
           (function (and symbol (fboundp symbol) (symbol-function symbol)))
           (callers (and function
                         (platform-query ("platform-lisp-callers:120")
                           (sb-introspect:find-function-callers function)))))
      (when function
        (list :name (string-downcase (symbol-name symbol))
              :count (length callers)
              :callers
              (loop for caller in callers
                    for index from 0
                    while (< index limit)
                    for source = (platform-query ("platform-lisp-callers:129")
                                   (sb-introspect:find-definition-source caller))
                    collect (list :name (platform-caller-name caller)
                                  :path (and source
                                             (platform-query ("platform-lisp-callers:133")
                                               (namestring
                                                (sb-introspect:definition-source-pathname
                                                 source))))
                                  :line (and source
                                             (platform-query ("platform-lisp-callers:138")
                                               (let ((offset
                                                       (sb-introspect:definition-source-character-offset
                                                        source)))
                                                 (and offset
                                                      (platform-source-line
                                                       source offset)))))))
              :truncated (> (length callers) limit))))))

;;; ---------------------------------------------------------------------------
;;; macroexpand / class / system
;;; ---------------------------------------------------------------------------

(defun platform-lisp-macroexpand (form &key (all t))
  "把 FORM（字符串）读成 Lisp 形式并展开；只读，不改定义。

ALL 为真用 MACROEXPAND（反复展开），否则 MACROEXPAND-1。"
  (when (platform-runtime-available-p)
    (let ((object (read-command-argument form)))
      (when object
        (multiple-value-bind (expanded expanded-p)
            (if all (macroexpand object) (macroexpand-1 object))
          (list :form (platform-runtime-print object 1000)
                :expanded (platform-runtime-print expanded)
                :expanded-p (not (null expanded-p))))))))

(defun platform-lisp-class (name)
  "类、父类、槽与文档。"
  (when (platform-runtime-available-p)
    (let* ((symbol (platform-runtime-symbol name))
           (class (and symbol (find-class symbol nil))))
      (when class
        (list :name (string-downcase (symbol-name (class-name class)))
              :superclasses (mapcar (lambda (super)
                                      (string-downcase (symbol-name (class-name super))))
                                    (platform-query ("platform-lisp-class:173")
                                                    (sb-mop:class-direct-superclasses class)))
              :slots (mapcar (lambda (slot)
                               (string-downcase
                                (symbol-name (sb-mop:slot-definition-name slot))))
                             (platform-query ("platform-lisp-class:177") (sb-mop:class-slots class)))
              :documentation (platform-query ("platform-lisp-class:178") (documentation class t)))))))

(defun platform-lisp-system ()
  "宿主实现的版本、features、已加载系统与包数量。"
  (when (platform-runtime-available-p)
    (list :implementation (lisp-implementation-type)
          :version (lisp-implementation-version)
          :features (mapcar #'string-downcase
                            (mapcar #'symbol-name
                                    (remove-if-not #'keywordp
                                                   (copy-list *features*))))
          :systems (sort (mapcar #'string-downcase
                                 (platform-query ("platform-lisp-system:190") (asdf:already-loaded-systems)))
                         #'string-lessp)
          :packages (length (list-all-packages)))))

;;; ---------------------------------------------------------------------------
;;; 分派
;;; ---------------------------------------------------------------------------

(defun platform-runtime-query (op args)
  (case op
    (:runtime-available (platform-runtime-available-p))
    (:lisp-describe (platform-lisp-describe (getf args :name)))
    (:lisp-arglist (platform-lisp-arglist (getf args :name)))
    (:lisp-callers (platform-lisp-callers (getf args :name)
                                          :limit (or (getf args :limit) 50)))
    (:lisp-macroexpand (platform-lisp-macroexpand (getf args :form)
                                                  :all (getf args :all)))
    (:lisp-class (platform-lisp-class (getf args :name)))
    (:lisp-system (platform-lisp-system))
    (otherwise (error "未知的运行时查询：~s" op))))
