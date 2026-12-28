;;; platform-runtime.lisp --- 宿主运行时的只读查询（E3）
;;;
;;; 同进程、同一个 image：定义、arglist、调用方、宏展开、类、系统信息都直接问
;;; SBCL 的内省，不需要跨进程 provider。非 SBCL 时整族不可用（PLATFORM-RUNTIME-
;;; AVAILABLE-P 给 NIL），聊天工具据此不注册。
;;;
;;; 全部只读：不编译、不加载、不改定义。`lisp-macroexpand` 会执行宏展开器（宏本身
;;; 是代码），这是它与「纯读」的边界；契约里把它放在 runtime-read，并且不提供 eval。

(cl:in-package #:eikonal.editor.platform)

;;; ---------------------------------------------------------------------------
;;; 可用性与小工具
;;; ---------------------------------------------------------------------------

(defun platform-runtime-available-p ()
  "这个 image 有没有 SBCL 内省（只支持 SBCL，所以恒为 T）。"
  t)

(defun platform-runtime-symbol (name)
  "把 NAME（符号名/M-x 显示名/包限定名）解析成符号；找不到给 NIL。"
  (when (and name (plusp (length (string-trim '(#\Space) name))))
    (let ((name (string-trim '(#\Space #\Tab #\Return #\Newline) name)))
      (or (with-noted-errors () (help-find-symbol name :kind :any))
          (with-noted-errors () (eikonal.editor.base::read-command-argument name))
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
      (with-noted-errors ()
        (list :name (string-downcase (symbol-name symbol))
              :arglist (platform-runtime-print
                        (sb-introspect:function-lambda-list thing)))))))

(defun platform-lisp-describe (name)
  "一个符号能说的：类型、值、文档、arglist、定义位置。

唯一实现在 EVAL-AGENT 的 DESCRIBE-SYMBOL（socket `:describe` 读同一份）；这里只做
工具面的字段适配：`:NAME` 用裸名（小写），字段名与旧输出保持一致（2026-11-21）。
"
  (let ((row (lisp-describe-symbol name)))
    (when (and row (eq (getf row :status) :ok))
      (list :name (getf row :simple-name)
            :package (getf row :package)
            :kind (getf row :kind)
            :value (getf row :value)
            :documentation (getf row :documentation)
            :arglist (getf row :arglist)
            :source (getf row :source)
            :serializable (getf row :serializable)))))

;;; ---------------------------------------------------------------------------
;;; callers
;;; ---------------------------------------------------------------------------

(defun platform-source-line (source offset)
  (with-noted-errors ()
    (let ((path (sb-introspect:definition-source-pathname source)))
      (and path (help-line-at-character-offset path offset)))))


(defun platform-caller-name (function)
  (let ((name (with-noted-errors () (sb-kernel::fun-name function))))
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
                         (with-noted-errors ()
                           (sb-introspect:find-function-callers function)))))
      (when function
        (list :name (string-downcase (symbol-name symbol))
              :count (length callers)
              :callers
              (loop for caller in callers
                    for index from 0
                    while (< index limit)
                    for source = (with-noted-errors ()
                                   (sb-introspect:find-definition-source caller))
                    collect (list :name (platform-caller-name caller)
                                  :path (and source
                                             (with-noted-errors ()
                                               (namestring
                                                (sb-introspect:definition-source-pathname
                                                 source))))
                                  :line (and source
                                             (with-noted-errors ()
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

唯一实现在 EVAL-AGENT 的 MACROEXPAND-SOURCE（socket `:macroexpand` 读同一份）；
这里按 ALL 选一步还是全展开，字段名与旧输出保持一致（2026-11-21）。
"
  (when (platform-runtime-available-p)
    (let ((row (macroexpand-source form)))
      (when (and row (eq (getf row :status) :ok))
        (list :form (getf row :form)
              :expanded (if all
                            (getf row :fully-expanded)
                            (getf row :expanded))
              :expanded-p (if all
                              (getf row :fully-expanded-p)
                              (getf row :expanded-p)))))))

(defun platform-lisp-class (name)
  "类、父类、槽与文档。"
  (when (platform-runtime-available-p)
    (let* ((symbol (platform-runtime-symbol name))
           (class (and symbol (find-class symbol nil))))
      (when class
        (list :name (string-downcase (symbol-name (class-name class)))
              :superclasses (mapcar (lambda (super)
                                      (string-downcase (symbol-name (class-name super))))
                                    (with-noted-errors ()
                                                    (sb-mop:class-direct-superclasses class)))
              :slots (mapcar (lambda (slot)
                               (string-downcase
                                (symbol-name (sb-mop:slot-definition-name slot))))
                             (with-noted-errors () (sb-mop:class-slots class)))
              :documentation (with-noted-errors () (documentation class t)))))))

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
                                 (with-noted-errors () (asdf:already-loaded-systems)))
                         #'string-lessp)
          :packages (length (list-all-packages)))))


;;; ---------------------------------------------------------------------------
;;; methods / who-* / slots / state (LD1.3)
;;; ---------------------------------------------------------------------------

(defun %platform-symbol-source (symbol &key function)
  "FILE/line for SYMBOL (or its function), or NIL."
  (when (fboundp 'help-symbol-source-info)
    (multiple-value-bind (path offset line)
        (with-noted-errors ()
          (help-symbol-source-info symbol :kind (if function :function :any)))
      (declare (ignore offset))
      (when path
        (list :path (namestring path) :line line)))))

(defun %platform-method-name (method)
  (platform-runtime-print
   (with-noted-errors () (sb-mop:method-generic-function method)) 120))

(defun %platform-method-source (method)
  (let ((source (with-noted-errors ()
                  (sb-introspect:find-definition-source method))))
    (when source
      (list :path (with-noted-errors ()
                    (namestring
                     (sb-introspect:definition-source-pathname source)))
            :line (with-noted-errors ()
                    (let ((offset
                            (sb-introspect:definition-source-character-offset source)))
                      (and offset (platform-source-line source offset))))))))

(defun classp (object)
  (typep object 'class))

(defun %platform-method-combination-name (function)
  "Method combination of generic FUNCTION as a short string, or NIL."
  (let ((name (with-noted-errors ()
                (let ((combination
                        (sb-mop:generic-function-method-combination function)))
                  (and combination
                       (class-name (class-of combination)))))))
    (when name
      (let ((text (string-downcase (symbol-name name))))
        (cond
          ((string= text "standard-method-combination") "standard")
          ((string= text "short-method-combination") "short")
          (t text))))))

(defun %platform-generic-required-count (lambda-list)
  "Number of required arguments in a generic function lambda list."
  (loop for item in lambda-list
        while (not (member item lambda-list-keywords))
        count t))

(defun %platform-query-classes (specializers)
  "Resolve SPECIALIZER names to classes, or signal a reader-friendly error."
  (loop for name in specializers
        collect (let* ((symbol (platform-runtime-symbol name))
                       (class (and symbol (find-class symbol nil))))
                  (unless class
                    (error "查询的类名不是可解析的类：~s" name))
                  class)))

(defun %platform-specializer-compatible-p (specializer query-class)
  "Class-compatible verdict for one method specializer against QUERY-CLASS.

Returns (values verdict reason), VERDICT being :yes, :no or :unknown.  T matches
anything; a class matches when QUERY-CLASS is that class or a subclass; eql and
any other specializer cannot be decided from a class name alone."
  (cond
    ((eq specializer (find-class 't)) (values :yes "t-specializer"))
    ((classp specializer)
     (let ((precedence (with-noted-errors ()
                         (sb-mop:finalize-inheritance query-class)
                         (sb-mop:class-precedence-list query-class))))
       (if (and precedence (member specializer precedence :test #'eq))
           (values :yes "class-specializer")
           (values :no "specializer-mismatch"))))
    ((typep specializer 'sb-mop:eql-specializer)
     (values :unknown "eql-specializer"))
    (t (values :unknown "unknown-specializer"))))

(defun %platform-method-class-compatibility (method query-classes)
  "Class-compatible verdict for METHOD against REQUIRED-ORDER QUERY-CLASSES.

Returns (values verdict reason) where verdict is :yes, :no or :unknown.  A :no
on any required argument rules the method out; without a :no, a single :unknown
keeps the overall answer :unknown instead of claiming a match."
  (let ((verdicts '())
        (reasons '()))
    (loop for specializer in (with-noted-errors ()
                               (sb-mop:method-specializers method))
          for query-class in query-classes
          do (multiple-value-bind (verdict reason)
                 (%platform-specializer-compatible-p specializer query-class)
               (push verdict verdicts)
               (push reason reasons)))
    (cond
      ((member :no verdicts) (values :no "specializer-mismatch"))
      ((member :unknown verdicts)
       (values :unknown (or (find-if (lambda (reason)
                                       (search "eql" reason))
                                     reasons)
                            "unknown-specializer")))
      (t (values :yes "all-specializers-match")))))

(defun %platform-specializer-name (specializer)
  "Class name, `(eql VALUE)`, or a printed fallback for other specializers."
  (cond
    ((classp specializer)
     (string-downcase (symbol-name (class-name specializer))))
    (t
     (let ((value (with-noted-errors ()
                    (sb-mop:eql-specializer-object specializer))))
       (if value
           (format nil "(eql ~a)" (platform-runtime-print value 120))
           (platform-runtime-print specializer 120))))))

(defun %platform-method-row (method class-compatible compatibility-reason limit index)
  (declare (ignore limit index))
  (list :qualifiers
        (mapcar (lambda (q) (string-downcase (symbol-name q)))
                (with-noted-errors () (sb-mop:method-qualifiers method)))
        :specializers
        (mapcar #'%platform-specializer-name
                (with-noted-errors () (sb-mop:method-specializers method)))
        :source (%platform-method-source method)
        :documentation (with-noted-errors () (documentation method t))
        :class-compatible class-compatible
        :compatibility-reason compatibility-reason))

(defun platform-lisp-methods (name &key class
                                   (specializers nil specializers-p)
                                   (limit 50))
  "Methods of generic function NAME with a class-compatible query.

Without CLASS/SPECIALIZERS every method is listed.  CLASS is a one-argument
shorthand.  SPECIALIZERS is a list of class names in required-argument order;
it answers \"which methods could apply to arguments of these classes\", not the
CLOS exact dispatch result.  EQL specializers are :UNKNOWN because their result
depends on the actual value.  The result also carries the generic's lambda
list, documentation and method combination."
  (when (platform-runtime-available-p)
    (let* ((symbol (platform-runtime-symbol name))
           (function (and symbol (fboundp symbol) (symbol-function symbol))))
      (cond
        ((null symbol)
         (list :name (and (stringp name) (string-downcase name))
               :error "symbol not found"
               :count 0 :methods nil :truncated nil))
        ((not (typep function 'generic-function))
         (list :name (string-downcase (symbol-name symbol))
               :error "not a generic function"
               :count 0 :methods nil :truncated nil))
        (t
         (handler-case
             (let* ((methods (with-noted-errors ()
                               (sb-mop:generic-function-methods function)))
                    (lambda-list (with-noted-errors ()
                                   (sb-mop:generic-function-lambda-list function)))
                    (required-count (%platform-generic-required-count lambda-list))
                    (class-name (and (stringp class) (plusp (length class)) class))
                    (query-p (or specializers-p (not (null class-name))))
                    (query-names
                      (cond
                        ((and specializers-p class-name)
                         (error "specializers 和 class 只能给一个。"))
                        (specializers-p
                         (unless (or (listp specializers) (vectorp specializers))
                           (error "specializers 必须是类名数组：~s" specializers))
                         (coerce specializers 'list))
                        (class-name (list class-name))
                        (t nil)))
                    (query-classes
                      (when query-p
                        (unless (= (length query-names) required-count)
                          (error "~a 需要 ~d 个 required 参数，收到 ~d 个类名（~s）。"
                                 (string-downcase (symbol-name symbol))
                                 required-count (length query-names) query-names))
                        (%platform-query-classes query-names))))
               (list :name (string-downcase (symbol-name symbol))
                     :package (and (symbol-package symbol)
                                   (string-downcase
                                    (package-name (symbol-package symbol))))
                     :semantics (if query-p "class-compatible" "all-methods")
                     :lambda-list (platform-runtime-print lambda-list)
                     :required-arguments required-count
                     :documentation (with-noted-errors () (documentation function t))
                     :method-combination
                     (%platform-method-combination-name function)
                     :class (and class-name (string-downcase class-name))
                     :specializers (when query-p (mapcar #'string-downcase query-names))
                     :count (length methods)
                     :methods
                     (loop for method in methods
                           for index from 0
                           while (< index limit)
                           collect
                           (multiple-value-bind (verdict reason)
                               (if query-classes
                                   (%platform-method-class-compatibility
                                    method query-classes)
                                   (values nil nil))
                             (%platform-method-row method verdict reason
                                                    limit index)))
                     :truncated (> (length methods) limit)))
           (error (condition)
             (list :name (string-downcase (symbol-name symbol))
                   :error (platform-runtime-truncate
                           (princ-to-string condition) 500)
                   :count 0 :methods nil :truncated nil))))))))

(defun platform-lisp-who (kind name &key (limit 50))
  "WHO-REFERENCES / WHO-BINDS / WHO-SETS for NAME, with sources when available."
  (when (platform-runtime-available-p)
    (let* ((symbol (platform-runtime-symbol name))
           (rows (and symbol
                      (with-noted-errors ()
                        (ecase kind
                          (:references (sb-introspect:who-references symbol))
                          (:binds (sb-introspect:who-binds symbol))
                          (:sets (sb-introspect:who-sets symbol)))))))
      (list :name (and symbol (string-downcase (symbol-name symbol)))
            :kind kind
            :count (length rows)
            :symbols
            (loop for row in rows
                  for index from 0
                  while (< index limit)
                  collect (list :name (string-downcase (symbol-name row))
                                :kind (platform-lisp-kind row)
                                :source (%platform-symbol-source row)))
            :truncated (> (length rows) limit)))))

(defun %slot-direct-property (class slot-name accessor)
  "Merge ACCESSOR over every direct slot named SLOT-NAME in CLASS's precedence list.

CLASS-SLOTS returns effective slots, which do not carry readers/writers/initargs;
those live on the direct slot definitions."
  (loop for super in (with-noted-errors () (sb-mop:class-precedence-list class))
        nconc (loop for direct in (with-noted-errors ()
                                    (sb-mop:class-direct-slots super))
                    when (eq (sb-mop:slot-definition-name direct) slot-name)
                      nconc (with-noted-errors () (funcall accessor direct)))))

(defun platform-lisp-slots (name)
  "Class slots as structured rows: name, initargs, readers, writers, type, initform."
  (when (platform-runtime-available-p)
    (let* ((symbol (platform-runtime-symbol name))
           (class (and symbol (find-class symbol nil))))
      (when class
        (with-noted-errors () (sb-mop:finalize-inheritance class))
        (let ((slots (with-noted-errors () (sb-mop:class-slots class))))
          (list :name (string-downcase (symbol-name (class-name class)))
                :count (length slots)
                :slots
                (loop for slot in slots
                      for slot-name = (sb-mop:slot-definition-name slot)
                      collect
                      (list :name (string-downcase (symbol-name slot-name))
                            :initargs
                            (mapcar (lambda (arg)
                                      (string-downcase (symbol-name arg)))
                                    (%slot-direct-property
                                     class slot-name
                                     #'sb-mop:slot-definition-initargs))
                            :readers (%slot-direct-property
                                      class slot-name
                                      #'sb-mop:slot-definition-readers)
                            :writers (%slot-direct-property
                                      class slot-name
                                      #'sb-mop:slot-definition-writers)
                            :type (platform-runtime-print
                                   (with-noted-errors ()
                                     (sb-mop:slot-definition-type slot)) 200)
                            :initform (platform-runtime-print
                                       (with-noted-errors ()
                                         (sb-mop:slot-definition-initform slot)) 200)
                            :allocation (with-noted-errors ()
                                          (sb-mop:slot-definition-allocation slot))))))))))

(defun %platform-doc-state (&optional session)
  (with-noted-errors ()
    (let* ((session (or session (eikonal.editor.base::current-document-session)))
           (document (and session (base:session-document session))))
      (when document
        (list :class (string-downcase (class-name (class-of document)))
              :revision (doc:document-revision document)
              :edit-epoch (doc:document-edit-epoch document)
              :nodes (doc:document-node-count document)
              :undo-depth (doc:document-undo-depth document)
              :redo-depth (doc:document-redo-depth document))))))

(defun platform-lisp-state (&optional frame)
  "Document / buffer / transaction / surface / mode state as a plist.

FRAME is the window the caller means.  The agent calls this from the turn
thread, where `*APPLICATION-FRAME*` and the current window point at nothing (or
at another frame), so every frame-derived lookup goes through FRAME; only the
no-frame fallback keeps the old dynamic-variable path for a human command.
"
  (when (platform-runtime-available-p)
    (let* ((frame (or frame
                      (and (boundp 'eikonal.clim:*application-frame*)
                           (symbol-value 'eikonal.clim:*application-frame*))))
           (pane (and (typep frame 'eikonal)
                      (with-noted-errors ()
                        (document-surface-pane-of-frame frame))))
           (session (or (and pane (with-noted-errors ()
                                    (document-surface-session pane)))
                        (with-noted-errors ()
                          (eikonal.editor.base::current-document-session))))
           (document (and session (with-noted-errors ()
                                    (base:session-document session))))
           (buffer (and (typep document 'base:buffer) document))
           (view (and session (with-noted-errors ()
                                (base:session-view-state session))))
           (surface (or pane
                        (with-noted-errors ()
                          (eikonal.editor.base::current-surface-window)))))
      (list
       :document (%platform-doc-state session)
       :buffer (when buffer
                 (list :name (with-noted-errors () (base:buffer-name buffer))
                       :path (with-noted-errors ()
                               (let ((path (doc:document-pathname buffer)))
                                 (and path (namestring path))))
                       :mode (with-noted-errors ()
                               (let ((mode (base:buffer-mode buffer)))
                                 ;; MODE-NAME 是字符串（define-mode 存
                                 ;; `(string-downcase (symbol-name name))`），
                                 ;; 再 SYMBOL-NAME 会报 "not of type SYMBOL"。
                                 (and mode (string-downcase
                                            (base:mode-name mode)))))
                       :read-only (with-noted-errors ()
                                    (base:buffer-read-only-p buffer))
                       ;; PA1.4：与 :buffer 查询同一份 paredit 状态。
                       :paredit (when (eq (with-noted-errors () (base:buffer-mode buffer))
                                          eikonal.lisp-mode:lisp-mode)
                                  (with-noted-errors ()
                                    (eikonal.lisp-mode:paredit-status buffer)))))
       :transaction (list :depth (with-noted-errors ()
                                   (doc:document-transaction-depth))
                          :open (and (with-noted-errors ()
                                       (doc:current-document-transaction document))
                                     t))
       :view (when view
               (list :caret (with-noted-errors ()
                              (let ((caret (base:view-state-caret view)))
                                (and caret
                                     (list :index (doc:document-position-index caret)
                                           :offset (doc:document-position-offset caret)))))
                     :selection (with-noted-errors ()
                                  (let ((range (base:view-state-selection view)))
                                    (and range
                                         (not (doc:range-empty-p range))
                                         t)))))
       :surface (when surface
                  (list :class (string-downcase
                                (class-name (class-of surface)))))
       :frame (and frame (string-downcase (class-name (class-of frame))))))))

;;; ---------------------------------------------------------------------------
;;; 构建图查询（PJ1）：第一次用到时才加载 eikonal.project
;;; ---------------------------------------------------------------------------

(defun %platform-project-arg-present-p (args key)
  (loop for tail on args by #'cddr
        thereis (eq (first tail) key)))

(defun %platform-project-call-args (args)
  "PROJECT-QUERY 的关键字参数：空字符串与没给的可选项都不传。"
  (let ((call-args (list (or (getf args :query) "systems"))))
    (dolist (key '(:system :path :symbol :pattern))
      (let ((value (getf args key)))
        (when (and value (or (not (stringp value)) (plusp (length value))))
          (setf call-args (append call-args (list key value))))))
    (dolist (key '(:limit :layer :operation))
      (let ((value (getf args key)))
        (when value
          (setf call-args (append call-args (list key value))))))
    (dolist (key '(:loaded :include-external))
      (when (%platform-project-arg-present-p args key)
        (setf call-args (append call-args (list key (getf args key))))))
    call-args))

(defun platform-project-query (args)
  "Query EIKONAL.PROJECT: systems / system / file / find-definition / search /
dependents / closure / check.

The system is loaded on first use (a dev tool, not a core dependency) and any
failure becomes a structured (:STATUS :ERROR ...) plist: a missing index must
never take the editor down."
  (handler-case
      (progn
        (unless (find-package "EIKONAL.PROJECT")
          (asdf:load-system "eikonal.project"))
        (let ((query (find-symbol "PROJECT-QUERY" "EIKONAL.PROJECT")))
          (unless (and query (fboundp query))
            (error "EIKONAL.PROJECT 没有 PROJECT-QUERY"))
          (apply (symbol-function query) (%platform-project-call-args args))))
    (error (condition)
      (list :status :error
            :code "PROJECT_QUERY_FAILED"
            :message (platform-runtime-truncate (princ-to-string condition) 500)))))

;;; ---------------------------------------------------------------------------
;;; 分派
;;; ---------------------------------------------------------------------------

(defun platform-runtime-query (op args &optional frame)
  (case op
    (:runtime-available (platform-runtime-available-p))
    (:lisp-describe (platform-lisp-describe (getf args :name)))
    (:lisp-arglist (platform-lisp-arglist (getf args :name)))
    (:lisp-callers (platform-lisp-callers (getf args :name)
                                          :limit (or (getf args :limit) 50)))
    (:lisp-macroexpand (platform-lisp-macroexpand (getf args :form)
                                                  :all (getf args :all)))
    (:lisp-class (platform-lisp-class (getf args :name)))
    (:lisp-slots (platform-lisp-slots (getf args :name)))
    (:lisp-methods
     (let ((specializers (getf args :specializers))
           (limit (or (getf args :limit) 50)))
       (if specializers
           (platform-lisp-methods (getf args :name)
                                  :specializers specializers
                                  :limit limit)
           (platform-lisp-methods (getf args :name)
                                  :class (getf args :class)
                                  :limit limit))))
    (:lisp-who-references (platform-lisp-who :references (getf args :name)
                                             :limit (or (getf args :limit) 50)))
    (:lisp-who-binds (platform-lisp-who :binds (getf args :name)
                                        :limit (or (getf args :limit) 50)))
    (:lisp-who-sets (platform-lisp-who :sets (getf args :name)
                                       :limit (or (getf args :limit) 50)))
    (:lisp-state (platform-lisp-state frame))
    (:lisp-system (platform-lisp-system))
    (:project (platform-project-query args))
    (otherwise (error "未知的运行时查询：~s" op))))
