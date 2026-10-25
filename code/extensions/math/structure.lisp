;;;; P3：公式的结构编辑模型。
;;;;
;;;; 公式表达式本身是一棵 Lisp 树。 路径按“参数”编号，而不是按整个列表编号：
;;;;   NIL       整条公式
;;;;   (0)       根形式的第一个参数（(frac a b) 的 a）
;;;;   (0 1)     第一个参数这个形式的第二个参数
;;;; 这样路径与 TeXmacs 的“格”对应，也不会把 head 当成内容。
;;;;
;;;; 这一层只做模型和命令；公式内部的图形光标（cell hit testing）是下一步。

(in-package #:eikonal.math)

;;; ---------------------------------------------------------------------------
;;; Paths
;;; ---------------------------------------------------------------------------

(defun formula-path-value (expression path)
  "The subexpression of EXPRESSION at PATH (NIL is the whole expression)."
  (if (null path)
      expression
      (progn
        (unless (consp expression)
          (error "~s has no subexpression at ~s." expression path))
        (let ((index (first path)))
          (unless (and (integerp index) (<= 0 index)
                       (< index (1- (length expression))))
            (error "~s is not an argument of ~s." index expression))
          (formula-path-value (nth (1+ index) expression) (rest path))))))

(defun formula-path-valid-p (expression path)
  (handler-case (progn (formula-path-value expression path) t)
    (error () nil)))

(defun formula-child-count (expression)
  "How many arguments EXPRESSION has as a formula form (0 for atoms)."
  (if (consp expression) (1- (length expression)) 0))

(defun formula-child (expression index)
  "The INDEX-th argument of EXPRESSION."
  (unless (and (integerp index) (<= 0 index)
               (< index (formula-child-count expression)))
    (error "~s is not an argument of ~s." index expression))
  (nth (1+ index) expression))

(defun formula-path-string (path)
  (if path (format nil "~{~a~^.~}" path) "root"))

(defun formula-path-append (path index)
  (append path (list index)))

(defun formula-path-replace (expression path replacement)
  "A copy of EXPRESSION with the node at PATH replaced by REPLACEMENT."
  (if (null path)
      replacement
      (let* ((index (first path))
             (args (rest expression)))
        (unless (and (integerp index) (<= 0 index) (< index (length args)))
          (error "~s is not an argument of ~s." index expression))
        (cons (first expression)
              (loop for argument in args
                    for i from 0
                    collect (if (= i index)
                                (formula-path-replace argument (rest path) replacement)
                                argument))))))

(defun formula-path-insert (expression path replacement)
  "Insert REPLACEMENT after the node at PATH, as a sibling."
  (unless path
    (error "Cannot insert a sibling at the root."))
  (let* ((parent (butlast path))
         (index (first (last path)))
         (parent-expression (formula-path-value expression parent))
         (args (rest parent-expression)))
    (unless (and (integerp index) (<= 0 index) (< index (length args)))
      (error "~s is not an argument of ~s." index parent-expression))
    (formula-path-replace
     expression parent
     (cons (first parent-expression)
           (append (subseq args 0 (1+ index))
                   (list replacement)
                   (subseq args (1+ index)))))))

(defun formula-path-delete (expression path)
  "Delete the node at PATH from its parent."
  (unless path
    (error "Cannot delete the root."))
  (let* ((parent (butlast path))
         (index (first (last path)))
         (parent-expression (formula-path-value expression parent))
         (args (rest parent-expression)))
    (unless (and (integerp index) (<= 0 index) (< index (length args)))
      (error "~s is not an argument of ~s." index parent-expression))
    (formula-path-replace
     expression parent
     (cons (first parent-expression)
           (append (subseq args 0 index) (subseq args (1+ index)))))))

;;; ---------------------------------------------------------------------------
;;; Focus
;;; ---------------------------------------------------------------------------

(defun formula-editor-current (formula)
  "The subexpression currently focused in FORMULA."
  (formula-path-value (formula-expression formula) (formula-editor-path formula)))

(defun formula-editor-focus (formula path)
  "Focus PATH after checking it is a real part of FORMULA's expression."
  (unless (formula-path-valid-p (formula-expression formula) path)
    (error "~s is not a valid path for ~s." path (formula-expression formula)))
  (setf (formula-editor-path formula) path
        (formula-editor-active-p formula) t)
  formula)

(defun formula-editor-deactivate (formula)
  (setf (formula-editor-active-p formula) nil
        (formula-editor-path formula) nil)
  formula)

(defun formula-editor-focus-parent (formula)
  (let ((path (formula-editor-path formula)))
    (if path
        (formula-editor-focus formula (butlast path))
        (formula-editor-focus formula nil))))

(defun formula-editor-focus-child (formula index)
  (let* ((path (formula-editor-path formula))
         (current (formula-editor-current formula))
         (count (formula-child-count current)))
    (unless (< -1 index count)
      (error "~s has no argument ~s." current index))
    (formula-editor-focus formula (formula-path-append path index))))

(defun formula-editor-focus-first (formula)
  (formula-editor-focus-child formula 0))

(defun formula-editor-focus-last (formula)
  (formula-editor-focus-child formula (1- (formula-child-count
                                          (formula-editor-current formula)))))

(defun formula-editor-focus-sibling (formula delta)
  (let ((path (formula-editor-path formula)))
    (unless path
      (error "The root has no siblings."))
    (let* ((parent (butlast path))
           (index (first (last path)))
           (sibling (+ index delta))
           (count (formula-child-count (formula-path-value
                                        (formula-expression formula) parent))))
      (unless (< -1 sibling count)
        (error "No sibling at offset ~s." delta))
      (formula-editor-focus formula (append parent (list sibling))))))

(defun formula-editor-focus-next (formula)
  (formula-editor-focus-sibling formula 1))

(defun formula-editor-focus-previous (formula)
  (formula-editor-focus-sibling formula -1))

;;; ---------------------------------------------------------------------------
;;; Structural edits
;;; ---------------------------------------------------------------------------

(defun formula-editor-replace (formula replacement)
  "Replace the focused subexpression by REPLACEMENT."
  (let ((path (formula-editor-path formula)))
    (retypeset-formula formula (formula-path-replace
                                (formula-expression formula) path replacement))
    (formula-editor-focus formula path)))

(defun formula-editor-insert (formula replacement)
  "Insert REPLACEMENT as the next sibling of the focused node."
  (let ((path (formula-editor-path formula)))
    (unless path
      (error "Cannot insert a sibling at the root."))
    (let ((new (formula-path-insert (formula-expression formula)
                                    path replacement)))
      (retypeset-formula formula new)
      (formula-editor-focus formula (append (butlast path)
                                            (list (1+ (first (last path)))))))))

(defun formula-empty-slot (formula path)
  "An empty text slot in FORMULA's root package."
  (list (intern "TEXT" (formula-expression-package formula path)) ""))

(defun formula-expression-package (formula path)
  "The package to intern new form heads in: the root form's head package."
  (declare (ignore path))
  (let* ((root (formula-expression formula))
         (package (and (consp root)
                       (symbolp (first root))
                       (symbol-package (first root)))))
    ;; LIST and friends are COMMON-LISP symbols; generated forms must not be
    ;; interned into the locked CL package.
    (if (or (null package) (eq package (find-package :common-lisp)))
        (find-package :common-lisp-user)
        package)))

(defun formula-editor-wrap (formula kind &optional argument)
  "Wrap the focused subexpression in KIND: :FRAC, :SUP, :SUB or :SQRT."
  (let* ((path (formula-editor-path formula))
         (current (formula-editor-current formula))
         (package (formula-expression-package formula path))
         (head (lambda (name) (intern name package)))
         (wrapped (case kind
                    (:frac (list (funcall head "FRAC") current
                                 (or argument (formula-empty-slot formula path))))
                    (:sup (list (funcall head "SUP") current
                                (or argument (formula-empty-slot formula path))))
                    (:sub (list (funcall head "SUB") current
                                (or argument (formula-empty-slot formula path))))
                    (:sqrt (list (funcall head "SQRT") current))
                    (t (error "~s is not a wrapping kind." kind)))))
    (retypeset-formula formula
                       (formula-path-replace (formula-expression formula)
                                             path wrapped))
    (formula-editor-focus formula
                          (case kind
                            (:sqrt (append path '(0)))
                            (t (append path '(1)))))))

(defun formula-editor-type (formula string)
  "Replace the focused node with typed formula content.
A single letter becomes a math variable, an integer becomes a number, and any
other string becomes upright text."
  (let* ((path (formula-editor-path formula))
         (package (formula-expression-package formula path))
         (replacement
           (cond
             ((zerop (length string)) (list (intern "TEXT" package) ""))
             ((and (= (length string) 1)
                   (alpha-char-p (char string 0)))
              (intern (string-upcase string) package))
             ((every #'digit-char-p string)
              (parse-integer string))
             (t (list (intern "TEXT" package) string)))))
    (retypeset-formula formula
                       (formula-path-replace (formula-expression formula)
                                             path replacement))
    (formula-editor-focus formula path)))

(defun formula-editor-delete (formula)
  "Delete the focused node and focus its parent."
  (let ((path (formula-editor-path formula)))
    (unless path
      (error "Cannot delete the root."))
    (retypeset-formula formula (formula-path-delete (formula-expression formula) path))
    (formula-editor-focus formula (butlast path))))

;;; ---------------------------------------------------------------------------
;;; Commands
;;; ---------------------------------------------------------------------------

(defun structure-formula ()
  "The active formula at point, or NIL."
  (let ((formula (formula-at-point)))
    (and formula (formula-editor-active-p formula) formula)))

(defun structure-note (formula)
  (eikonal.esclados.minibuffer:display-message
   "公式[~a] ~s" (formula-path-string (formula-editor-path formula))
   (formula-editor-current formula)))

(defun structure-refresh (formula &optional (message nil))
  (clim-base:refresh-current-pane eikonal.clim:*application-frame*)
  (if message
      (eikonal.esclados.minibuffer:display-message "~a" message)
      (structure-note formula)))

(defun read-formula-expression (prompt default)
  (let ((text (eikonal.clim:accept 'string :prompt prompt :default default))
        (*read-eval* nil)
        (*package* (find-package '#:cl-user)))
    (read-from-string text)))

(clim-base:define-command (com-formula-structure-enter
                                :name "Enter the structural formula editor"
                                :command-table eikonal.editor.base::global-table) ()
  (let ((formula (formula-at-point)))
    (cond ((null formula)
           (eikonal.esclados.minibuffer:display-message "光标处没有公式。"))
          ((not (consp (formula-expression formula)))
           (eikonal.esclados.minibuffer:display-message
            "这条公式不是 Lisp 树，不能做结构编辑。"))
          (t (formula-editor-focus formula nil)
             (structure-refresh formula "公式结构编辑：C-c C-q 退出")))))

(clim-base:define-command (com-formula-structure-exit
                                :name "Leave the structural formula editor"
                                :command-table eikonal.editor.base::global-table) ()
  (let ((formula (structure-formula)))
    (if formula
        (progn (formula-editor-deactivate formula)
               (structure-refresh formula "已退出公式结构编辑"))
        (eikonal.esclados.minibuffer:display-message "没有活动的公式结构编辑。"))))

(clim-base:define-command (com-formula-structure-parent
                                :name "Formula structure: parent"
                                :command-table eikonal.editor.base::global-table) ()
  (let ((formula (structure-formula)))
    (if formula
        (handler-case (progn (formula-editor-focus-parent formula)
                             (structure-note formula))
          (error (c) (eikonal.esclados.minibuffer:display-message "~a" c)))
        (eikonal.esclados.minibuffer:display-message "没有活动的公式结构编辑。"))))

(clim-base:define-command (com-formula-structure-next
                                :name "Formula structure: next sibling"
                                :command-table eikonal.editor.base::global-table) ()
  (let ((formula (structure-formula)))
    (if formula
        (handler-case (progn (formula-editor-focus-next formula)
                             (structure-note formula))
          (error (c) (eikonal.esclados.minibuffer:display-message "~a" c)))
        (eikonal.esclados.minibuffer:display-message "没有活动的公式结构编辑。"))))

(clim-base:define-command (com-formula-structure-previous
                                :name "Formula structure: previous sibling"
                                :command-table eikonal.editor.base::global-table) ()
  (let ((formula (structure-formula)))
    (if formula
        (handler-case (progn (formula-editor-focus-previous formula)
                             (structure-note formula))
          (error (c) (eikonal.esclados.minibuffer:display-message "~a" c)))
        (eikonal.esclados.minibuffer:display-message "没有活动的公式结构编辑。"))))

(clim-base:define-command (com-formula-structure-first
                                :name "Formula structure: first child"
                                :command-table eikonal.editor.base::global-table) ()
  (let ((formula (structure-formula)))
    (if formula
        (handler-case (progn (formula-editor-focus-first formula)
                             (structure-note formula))
          (error (c) (eikonal.esclados.minibuffer:display-message "~a" c)))
        (eikonal.esclados.minibuffer:display-message "没有活动的公式结构编辑。"))))

(clim-base:define-command (com-formula-structure-last
                                :name "Formula structure: last child"
                                :command-table eikonal.editor.base::global-table) ()
  (let ((formula (structure-formula)))
    (if formula
        (handler-case (progn (formula-editor-focus-last formula)
                             (structure-note formula))
          (error (c) (eikonal.esclados.minibuffer:display-message "~a" c)))
        (eikonal.esclados.minibuffer:display-message "没有活动的公式结构编辑。"))))

(clim-base:define-command (com-formula-structure-replace
                                :name "Formula structure: replace"
                                :command-table eikonal.editor.base::global-table) ()
  (let ((formula (structure-formula)))
    (cond ((null formula)
           (eikonal.esclados.minibuffer:display-message "没有活动的公式结构编辑。"))
          (t
           (handler-case
               (let* ((default (format nil "~s" (formula-editor-current formula)))
                      (replacement (read-formula-expression "Replacement" default)))
                 (formula-editor-replace formula replacement)
                 (structure-refresh formula (format nil "已替换：~s" replacement)))
             (error (c)
               (eikonal.esclados.minibuffer:display-message "公式没改：~a" c)))))))

(clim-base:define-command (com-formula-structure-insert
                                :name "Formula structure: insert sibling"
                                :command-table eikonal.editor.base::global-table) ()
  (let ((formula (structure-formula)))
    (cond ((null formula)
           (eikonal.esclados.minibuffer:display-message "没有活动的公式结构编辑。"))
          ((null (formula-editor-path formula))
           (eikonal.esclados.minibuffer:display-message "根节点没有兄弟可插。"))
          (t
           (handler-case
               (let ((replacement (read-formula-expression "Insert" "x")))
                 (formula-editor-insert formula replacement)
                 (structure-refresh formula (format nil "已插入：~s" replacement)))
             (error (c)
               (eikonal.esclados.minibuffer:display-message "公式没改：~a" c)))))))

(clim-base:define-command (com-formula-structure-delete
                                :name "Formula structure: delete"
                                :command-table eikonal.editor.base::global-table) ()
  (let ((formula (structure-formula)))
    (cond ((null formula)
           (eikonal.esclados.minibuffer:display-message "没有活动的公式结构编辑。"))
          ((null (formula-editor-path formula))
           (eikonal.esclados.minibuffer:display-message "不能删整条公式的根。"))
          (t
           (handler-case
               (progn (formula-editor-delete formula)
                      (structure-refresh formula "已删除当前结构"))
             (error (c)
               (eikonal.esclados.minibuffer:display-message "公式没改：~a" c)))))))

(clim-base:define-command (com-formula-structure-type
                                :name "Formula structure: type content"
                                :command-table eikonal.editor.base::global-table) ()
  (let ((formula (structure-formula)))
    (cond ((null formula)
           (eikonal.esclados.minibuffer:display-message "没有活动的公式结构编辑。"))
          (t (handler-case
                 (let ((text (eikonal.clim:accept 'string :prompt "Type"
                                                  :default "")))
                   (formula-editor-type formula text)
                   (structure-refresh formula (format nil "已输入：~s" text)))
               (error (c)
                 (eikonal.esclados.minibuffer:display-message "公式没改：~a" c)))))))

(clim-base:define-command (com-formula-structure-fraction
                                :name "Formula structure: wrap fraction"
                                :command-table eikonal.editor.base::global-table) ()
  (let ((formula (structure-formula)))
    (cond ((null formula)
           (eikonal.esclados.minibuffer:display-message "没有活动的公式结构编辑。"))
          (t (handler-case
                 (let* ((text (eikonal.clim:accept 'string :prompt "Denominator (empty for a slot)"
                                                   :default ""))
                        (denominator (if (zerop (length text))
                                         (formula-empty-slot formula (formula-editor-path formula))
                                         (read-formula-expression "Denominator" text))))
                   (formula-editor-wrap formula :frac denominator)
                   (structure-refresh formula "已包成分数"))
               (error (c)
                 (eikonal.esclados.minibuffer:display-message "公式没改：~a" c)))))))

(clim-base:define-command (com-formula-structure-superscript
                                :name "Formula structure: wrap superscript"
                                :command-table eikonal.editor.base::global-table) ()
  (let ((formula (structure-formula)))
    (cond ((null formula)
           (eikonal.esclados.minibuffer:display-message "没有活动的公式结构编辑。"))
          (t (handler-case
                 (let* ((text (eikonal.clim:accept 'string :prompt "Superscript (empty for a slot)"
                                                   :default ""))
                        (script (if (zerop (length text))
                                    (formula-empty-slot formula (formula-editor-path formula))
                                    (read-formula-expression "Superscript" text))))
                   (formula-editor-wrap formula :sup script)
                   (structure-refresh formula "已包成上标"))
               (error (c)
                 (eikonal.esclados.minibuffer:display-message "公式没改：~a" c)))))))

(clim-base:define-command (com-formula-structure-subscript
                                :name "Formula structure: wrap subscript"
                                :command-table eikonal.editor.base::global-table) ()
  (let ((formula (structure-formula)))
    (cond ((null formula)
           (eikonal.esclados.minibuffer:display-message "没有活动的公式结构编辑。"))
          (t (handler-case
                 (let* ((text (eikonal.clim:accept 'string :prompt "Subscript (empty for a slot)"
                                                   :default ""))
                        (script (if (zerop (length text))
                                    (formula-empty-slot formula (formula-editor-path formula))
                                    (read-formula-expression "Subscript" text))))
                   (formula-editor-wrap formula :sub script)
                   (structure-refresh formula "已包成下标"))
               (error (c)
                 (eikonal.esclados.minibuffer:display-message "公式没改：~a" c)))))))

(clim-base:define-command (com-formula-structure-sqrt
                                :name "Formula structure: wrap square root"
                                :command-table eikonal.editor.base::global-table) ()
  (let ((formula (structure-formula)))
    (cond ((null formula)
           (eikonal.esclados.minibuffer:display-message "没有活动的公式结构编辑。"))
          (t (handler-case
                 (progn (formula-editor-wrap formula :sqrt)
                        (structure-refresh formula "已包成平方根"))
               (error (c)
                 (eikonal.esclados.minibuffer:display-message "公式没改：~a" c)))))))

(eikonal.esclados.command-table-manipulation:set-key
 'com-formula-structure-enter 'eikonal.editor.base::global-table
 '((#\c :control) (#\e :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'com-formula-structure-exit 'eikonal.editor.base::global-table
 '((#\c :control) (#\q :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'com-formula-structure-next 'eikonal.editor.base::global-table
 '((#\c :control) (#\n :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'com-formula-structure-previous 'eikonal.editor.base::global-table
 '((#\c :control) (#\p :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'com-formula-structure-parent 'eikonal.editor.base::global-table
 '((#\c :control) (#\u :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'com-formula-structure-first 'eikonal.editor.base::global-table
 '((#\c :control) (#\f :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'com-formula-structure-last 'eikonal.editor.base::global-table
 '((#\c :control) (#\l :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'com-formula-structure-replace 'eikonal.editor.base::global-table
 '((#\c :control) (#\r :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'com-formula-structure-insert 'eikonal.editor.base::global-table
 '((#\c :control) (#\i :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'com-formula-structure-delete 'eikonal.editor.base::global-table
 '((#\c :control) (#\k :control)))

(eikonal.esclados.command-table-manipulation:set-key
 'com-formula-structure-fraction 'eikonal.editor.base::global-table
 '((#\c :control) (#\/ :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'com-formula-structure-superscript 'eikonal.editor.base::global-table
 '((#\c :control) (#\^ :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'com-formula-structure-subscript 'eikonal.editor.base::global-table
 '((#\c :control) (#\_ :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'com-formula-structure-sqrt 'eikonal.editor.base::global-table
 '((#\c :control) (#\s :control)))

(eikonal.esclados.command-table-manipulation:set-key
 'com-formula-structure-type 'eikonal.editor.base::global-table
 '((#\c :control) (#\t :control)))
