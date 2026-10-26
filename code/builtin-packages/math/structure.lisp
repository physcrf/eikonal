;;;; P3：公式的结构编辑模型。
;;;;
;;;; 公式表达式本身是一棵 Lisp 树。 路径按“参数”编号，而不是按整个列表编号：
;;;;   NIL       整条公式
;;;;   (0)       根形式的第一个参数（(frac a b) 的 a）
;;;;   (0 1)     第一个参数这个形式的第二个参数
;;;; 这样路径与 TeXmacs 的“格”对应，也不会把 head 当成内容。
;;;;
;;;; 这一层是模型、命令和“点到哪一格”的命中测试；直接键入/删除在下一层。

(in-package #:eikonal.math)

;;; ---------------------------------------------------------------------------
;;; 路径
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
;;; 焦点
;;; ---------------------------------------------------------------------------

(defun formula-editor-current (formula)
  "The subexpression currently focused in FORMULA."
  (formula-path-value (formula-expression formula) (formula-editor-path formula)))

(defun formula-editor-focus (formula path)
  "Focus PATH after checking it is a real part of FORMULA's expression."
  (unless (formula-path-valid-p (formula-expression formula) path)
    (error "~s is not a valid path for ~s." path (formula-expression formula)))
  ;; 换一个格就是新的一轮输入；同一个格继续累加（"12" 是一个字符一个字符打出来的）。
  (unless (equal (formula-editor-path formula) path)
    (setf (formula-editor-typing formula) ""
          (formula-editor-typing-path formula) nil))
  (setf (formula-editor-path formula) path
        (formula-editor-active-p formula) t)
  formula)

(defun formula-editor-deactivate (formula)
  (setf (formula-editor-active-p formula) nil
        (formula-editor-path formula) nil
        (formula-editor-typing formula) ""
        (formula-editor-typing-path formula) nil)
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
;;; 结构编辑
;;; ---------------------------------------------------------------------------

(declaim (ftype (function (t) t) formula-record-edit))
(declaim (ftype (function (t t t) t) formula-note-object-edit))
(declaim (special *active-structure-buffer*))

(defun formula-editor-replace (formula replacement)
  "Replace the focused subexpression by REPLACEMENT."
  (let* ((path (formula-editor-path formula))
         (before (formula-expression formula))
         (buffer (or *active-structure-buffer*
                     (ignore-errors (api:current-buffer)))))
    (formula-record-edit formula)
    (prog1 (progn
             (retypeset-formula
              formula (formula-path-replace
                       (formula-expression formula) path replacement))
             (formula-editor-focus formula path))
      (formula-note-object-edit formula before buffer))))

(declaim (ftype (function (t) t) formula-record-edit))
(declaim (ftype (function (t t t) t) formula-note-object-edit))
(declaim (special *active-structure-buffer*))

(defun formula-editor-insert (formula replacement)
  "Insert REPLACEMENT as the next sibling of the focused node."
  (let* ((before (formula-expression formula))
         (buffer (or *active-structure-buffer*
                     (ignore-errors (api:current-buffer)))))
    (let ((path (formula-editor-path formula)))
      (unless path
        (error "Cannot insert a sibling at the root."))
      (let ((new (formula-path-insert (formula-expression formula)
                                      path replacement)))
        (formula-record-edit formula)
        (prog1 (progn
                 (retypeset-formula formula new)
                 (formula-editor-focus
                  formula (append (butlast path)
                                  (list (1+ (first (last path)))))))
          (formula-note-object-edit formula before buffer))))))

(defun formula-empty-slot (formula path)
  "An empty text slot in FORMULA's root package."
  (list (intern "EMPTY" (formula-expression-package formula path))))

(defun formula-expression-package (formula path)
  "The package to intern new form heads in: the root form's head package."
  (declare (ignore path))
  (let* ((root (formula-expression formula))
         (package (and (consp root)
                       (symbolp (first root))
                       (symbol-package (first root)))))
    ;; LIST 之类是 COMMON-LISP 符号；生成的 form 不能 intern 进锁住的 CL 包。
    (if (or (null package) (eq package (find-package :common-lisp)))
        (find-package :common-lisp-user)
        package)))

(declaim (ftype (function (t) t) formula-record-edit))

(defun formula-editor-wrap (formula kind &optional argument)
  "Wrap the focused subexpression in KIND: :FRAC, :SUP, :SUB or :SQRT."
  (let* ((path (formula-editor-path formula))
         (current (formula-editor-current formula))
         (package (formula-expression-package formula path))
         (before (formula-expression formula))
         (buffer (or *active-structure-buffer*
                     (ignore-errors (api:current-buffer))))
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
    (formula-record-edit formula)
    (prog1 (progn
             (retypeset-formula formula
                                (formula-path-replace
                                 (formula-expression formula)
                                 path wrapped))
             (formula-editor-focus formula
                                   (case kind
                                     (:sqrt (append path '(0)))
                                     (t (append path '(1))))))
      (formula-note-object-edit formula before buffer))))

(defparameter +formula-undo-limit+ 200
  "How many in-place formula edits the structural editor remembers.")

(defun formula-record-edit (formula)
  "Remember FORMULA's current expression before an in-place edit."
  (push (formula-expression formula) (formula-editor-undo-stack formula))
  (when (> (length (formula-editor-undo-stack formula)) +formula-undo-limit+)
    (setf (formula-editor-undo-stack formula)
          (subseq (formula-editor-undo-stack formula) 0 +formula-undo-limit+)))
  (setf (formula-editor-redo-stack formula) nil)
  formula)

(declaim (ftype (function (t t) t) formula-restore-expression))

(defun formula-note-object-edit (formula before buffer)
  "Tell BUFFER's open document transaction that FORMULA changed in place.

The two closures keep the object identity: undo/redo retypeset the same formula
instead of replacing the buffer item.  They also drop the formula-local stacks,
so a document undo cannot be followed by a stale local undo of the same run."
  (let ((after (formula-expression formula)))
    (when (and buffer (not (equal before after)))
      (flet ((install (expression)
               (formula-restore-expression formula expression)
               (formula-editor-reset-typing formula)
               (setf (formula-editor-undo-stack formula) '()
                     (formula-editor-redo-stack formula) '())))
        (api:note-document-object-edit
         buffer
         (lambda () (install before))
         (lambda () (install after)))))))

(defmacro with-formula-edit ((formula &key (record t)) &body body)
  "Run BODY as an in-place edit of FORMULA.

Records the local undo step when RECORD, and always tells the buffer's open
document transaction about the before/after expressions.  The command loop opens
that transaction (see GUI.LISP); outside one the note is a no-op."
  (let ((object (gensym "FORMULA"))
        (before (gensym "BEFORE"))
        (buffer (gensym "BUFFER")))
    `(let* ((,object ,formula)
            (,before (formula-expression ,object))
            (,buffer (or *active-structure-buffer*
                         (ignore-errors (api:current-buffer)))))
       (when ,record
         (formula-record-edit ,object))
       (prog1 (progn ,@body)
         (formula-note-object-edit ,object ,before ,buffer)))))

(defun formula-typed-tokens (string)
  "Tokens for typed formula TEXT: integers, identifier strings, operator chars."
  (loop with i = 0
        with n = (length string)
        with tokens = '()
        while (< i n)
        for char = (char string i)
        do (cond
             ((member char '(#\Space #\Tab))
              (incf i))
             ((digit-char-p char)
              (let ((start i))
                (loop while (and (< i n) (digit-char-p (char string i)))
                      do (incf i))
                (push (parse-integer string :start start :end i) tokens)))
             ((alpha-char-p char)
              (let ((start i))
                (loop while (and (< i n)
                                 (or (alpha-char-p (char string i))
                                     (digit-char-p (char string i))))
                      do (incf i))
                (push (subseq string start i) tokens)))
             ((member char '(#\+ #\- #\* #\/ #\^ #\_ #\( #\)))
              (push char tokens)
              (incf i))
             (t (return-from formula-typed-tokens nil)))
        finally (return (nreverse tokens))))

(defun formula-parse-typed-string (string package)
  "Parse a typed formula string into a math expression, or NIL if incomplete.

This is the small infix language of direct formula typing: `+ - * /` with the
usual precedence, `^`/`_` for a superscript/subscript, `a/b` as a fraction and
`(...)` as a parenthesised fence.  A single letter is a variable, digits are a
number, and a longer name is upright text.  The parser answers NIL for anything
it cannot read completely, which leaves the caller free to fall back to text."
  (let ((tokens (formula-typed-tokens string)))
    (when tokens
      (let ((position 0)
            (count (length tokens)))
        (labels ((peek () (and (< position count) (elt tokens position)))
                 (consume () (prog1 (peek) (incf position)))
                 (head (name) (intern name package))
                 (parse-atom ()
                   (let ((token (consume)))
                     (cond
                       ((null token) (error "incomplete"))
                       ((integerp token) token)
                       ((stringp token)
                        (if (= (length token) 1)
                            (intern (string-upcase token) package)
                            (list (head "TEXT") token)))
                       ((char= token #\()
                        (let ((inner (parse-expr)))
                          (unless (and (peek) (char= (consume) #\)))
                            (error "unclosed parenthesis"))
                          (list (head "FENCE") :paren inner)))
                       (t (error "not an atom")))))
                 (parse-power ()
                   (let ((base (parse-atom)))
                     (loop for token = (peek)
                           while (and token (member token '(#\^ #\_)))
                           do (consume)
                              (let ((right (parse-power)))
                                (setf base
                                      (list (head (if (char= token #\^) "SUP" "SUB"))
                                            base right))))
                     base))
                 (parse-term ()
                   (let ((left (parse-power)))
                     (loop for token = (peek)
                           while (and token (member token '(#\* #\/)))
                           do (consume)
                              (let ((right (parse-power)))
                                (setf left
                                      (if (char= token #\*)
                                          (list (head "*") left right)
                                          (list (head "FRAC") left right)))))
                     left))
                 (parse-expr ()
                   (let ((left (parse-term)))
                     (loop for token = (peek)
                           while (and token (member token '(#\+ #\-)))
                           do (consume)
                              (let ((right (parse-term)))
                                (setf left
                                      (list (head (if (char= token #\+) "+" "-"))
                                            left right))))
                     left)))
          (handler-case
              (let ((expression (parse-expr)))
                (if (= position count) expression nil))
            (error () nil)))))))

(defun formula-typed-value (formula string)
  "The math value for typed STRING: parsed infix when possible, else text."
  (let* ((path (formula-editor-path formula))
         (package (formula-expression-package formula path)))
    (or (formula-parse-typed-string string package)
        (cond
          ((zerop (length string)) (list (intern "TEXT" package) ""))
          ((and (= (length string) 1)
                (alpha-char-p (char string 0)))
           (intern (string-upcase string) package))
          ((every #'digit-char-p string)
           (parse-integer string))
          (t (list (intern "TEXT" package) string))))))

(defun formula-editor-replace-content (formula value &key (record t))
  "Install VALUE at the focused path and keep the focus there.

RECORD (the default) pushes the previous expression onto the undo stack.  A
character run records only its first character, so one C-_ takes back the whole
run instead of one keystroke."
  (with-formula-edit (formula :record record)
    (let ((path (formula-editor-path formula)))
      (retypeset-formula formula
                         (formula-path-replace (formula-expression formula)
                                               path value))
      (formula-editor-focus formula path))))

(defun formula-editor-type (formula string)
  "Replace the focused node with typed formula content.
A single letter becomes a math variable, an integer becomes a number, and any
other string becomes upright text.  Simple infix (`a+b`, `x^2`, `a/b`, `(a+b)`)
is parsed into the corresponding structure."
  (formula-editor-replace-content formula (formula-typed-value formula string)))

(defun formula-editor-delete (formula)
  "Delete the focused node and focus its parent."
  (with-formula-edit (formula)
    (let ((path (formula-editor-path formula)))
      (unless path
        (error "Cannot delete the root."))
      (retypeset-formula formula
                         (formula-path-delete (formula-expression formula) path))
      (formula-editor-focus formula (butlast path)))))

(defun formula-editor-reset-typing (formula)
  "Forget the characters typed at the focused cell."
  (setf (formula-editor-typing formula) ""
        (formula-editor-typing-path formula) nil))

(defun formula-atomic-value-p (value)
  "True when VALUE is a cell that typing replaces instead of growing a structure."
  (or (symbolp value)
      (numberp value)
      (stringp value)
      (and (consp value)
           (member (string-upcase (princ-to-string (first value)))
                   '("TEXT" "EMPTY") :test #'string=))))

(defun formula-empty-value-p (value)
  "True when VALUE is the visible empty-slot form, (EMPTY)."
  (and (consp value)
       (string= (string-upcase (princ-to-string (first value))) "EMPTY")))

(defun formula-editor-clear-cell (formula)
  "Replace the focused cell with a visible empty slot, keeping the structure.

Backspace does not splice the argument out: a fixed-arity form (FRAC, SUP, ...)
would become invalid.  The explicit structure-delete command is still there for
removing an argument."
  (with-formula-edit (formula)
    (let ((path (formula-editor-path formula)))
      (retypeset-formula formula
                         (formula-path-replace (formula-expression formula)
                                               path
                                               (formula-empty-slot formula path)))
      (formula-editor-focus formula path)
      (formula-editor-reset-typing formula))))

(defun formula-editor-type-character (formula character)
  "Type CHARACTER into FORMULA's focused cell; return true when consumed.

An atom (variable, number, text, empty slot) accumulates characters: `1' then
`2' becomes 12, `a+b` becomes `(+ a b)`, `x^2` becomes `(sup x 2)`, `a/b`
becomes a fraction.  Once a typed run has produced a compound, further
characters keep re-parsing the whole run, so the structure can still grow.
A compound cell with no typed run has no character of its own, so the key is
swallowed rather than replacing the structure or typing text beside it."
  (let* ((path (formula-editor-path formula))
         (current (formula-editor-current formula))
         (typing (if (equal path (formula-editor-typing-path formula))
                     (formula-editor-typing formula)
                     ""))
         (string (concatenate 'string typing (string character)))
         (value (formula-typed-value formula string)))
    (cond
      ((or (formula-atomic-value-p current) (plusp (length typing)))
       (formula-editor-replace-content
        formula value :record (zerop (length typing)))
       (setf (formula-editor-typing formula) string
             (formula-editor-typing-path formula) path)
       t)
      (t t))))

(defun formula-editor-backspace (formula)
  "Backspace in FORMULA: shorten the typed run, then empty the focused cell.

It never removes an argument from its parent; the cell becomes `(empty)`, which
stays visible and can be typed into again.  A compound cell is left alone:
removing it needs the explicit structure-delete command."
  (let* ((path (formula-editor-path formula))
         (current (formula-editor-current formula))
         (typing (and (equal path (formula-editor-typing-path formula))
                      (formula-editor-typing formula))))
    (cond
      ((and typing (plusp (length typing)))
       (let ((shorter (subseq typing 0 (1- (length typing)))))
         (cond
           ((zerop (length shorter))
            (formula-editor-clear-cell formula))
           (t
            (formula-editor-type formula shorter)
            (setf (formula-editor-typing formula) shorter
                  (formula-editor-typing-path formula) path)))))
      ((formula-empty-value-p current) nil)
      ((formula-atomic-value-p current)
       (formula-editor-clear-cell formula))
      (t nil))))

(defun formula-restore-expression (formula expression)
  "Install EXPRESSION and keep the focus on the same path when it still exists."
  (retypeset-formula formula expression)
  (let ((path (formula-editor-path formula)))
    (formula-editor-focus formula
                          (if (formula-path-valid-p expression path)
                              path
                              nil)))
  (formula-editor-reset-typing formula)
  formula)

(defun formula-editor-undo (formula)
  "Undo FORMULA's last in-place edit; true when there was one."
  (let ((stack (formula-editor-undo-stack formula)))
    (when stack
      (push (formula-expression formula) (formula-editor-redo-stack formula))
      (formula-restore-expression formula
                                  (pop (formula-editor-undo-stack formula)))
      t)))

(defun formula-editor-redo (formula)
  "Redo FORMULA's last undone in-place edit; true when there was one."
  (let ((stack (formula-editor-redo-stack formula)))
    (when stack
      (push (formula-expression formula) (formula-editor-undo-stack formula))
      (formula-restore-expression formula
                                  (pop (formula-editor-redo-stack formula)))
      t)))

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(defvar *active-structure-formula* nil
  "The formula the structural editor owns in the current buffer.

A click on a formula focuses it without moving the text cursor, so the commands
that follow cannot rely on FORMULA-AT-POINT alone; they ask this first.")
(defvar *active-structure-buffer* nil
  "The buffer *ACTIVE-STRUCTURE-FORMULA* belongs to, so switching buffers does
not leave the editor pointing at a formula the user can no longer see.")

(defun structure-formula ()
  "The formula the structural editor owns, or NIL.

The remembered formula wins when it is still active and still belongs to the
current buffer; otherwise fall back to the object at point, which is how the
commands find a formula the user just moved onto.

CURRENT-BUFFER is allowed to fail: a click can arrive while the present window
is the chat input (its view is not an eikonal view), and the remembered formula
is still the right target then."
  (let ((current (ignore-errors (api:current-buffer))))
    (or (and *active-structure-formula*
             (formula-editor-active-p *active-structure-formula*)
             (or (null *active-structure-buffer*)
                 (null current)
                 (eq *active-structure-buffer* current))
             *active-structure-formula*)
        (let ((formula (formula-at-point)))
          (and formula (formula-editor-active-p formula) formula)))))

(defun activate-structure-formula (formula &optional buffer)
  "Make FORMULA the structural editor's target, deactivating the previous one.

BUFFER is the buffer the formula belongs to.  A click passes the view's own
buffer; commands without one fall back to CURRENT-BUFFER."
  (when (and *active-structure-formula*
             (not (eq *active-structure-formula* formula)))
    (formula-editor-deactivate *active-structure-formula*))
  (setf *active-structure-formula* formula
        *active-structure-buffer* (or buffer
                                      (ignore-errors (api:current-buffer))))
  formula)

(defun deactivate-structure-formula (&optional formula)
  "Leave the structural editor and forget its target.

FORMULA is the one the caller resolved (it may have come from FORMULA-AT-POINT
rather than the remembered target); without it the remembered target is used."
  (let ((target (or formula *active-structure-formula*)))
    (when target
      (formula-editor-deactivate target)))
  (setf *active-structure-formula* nil
        *active-structure-buffer* nil))

(defun structure-note (formula)
  (eikonal.esclados.minibuffer:display-message
   "公式[~a] ~s" (formula-path-string (formula-editor-path formula))
   (formula-editor-current formula)))

(defun structure-refresh (formula &optional (message nil))
  (api:refresh-current-pane eikonal.clim:*application-frame*)
  (if message
      (eikonal.esclados.minibuffer:display-message "~a" message)
      (structure-note formula)))

(defun read-formula-expression (prompt default)
  (let ((text (eikonal.clim:accept 'string :prompt prompt :default default))
        (*read-eval* nil)
        (*package* (find-package '#:cl-user)))
    (read-from-string text)))

(api:define-user-command (formula-structure-enter
                                :name "Enter the structural formula editor"
                                :command-table api:global-table) ()
  (let ((formula (formula-at-point)))
    (cond ((null formula)
           (eikonal.esclados.minibuffer:display-message "光标处没有公式。"))
          ((not (consp (formula-expression formula)))
           (eikonal.esclados.minibuffer:display-message
            "这条公式不是 Lisp 树，不能做结构编辑。"))
          (t (activate-structure-formula formula)
             (formula-editor-focus formula nil)
             (structure-refresh formula "公式结构编辑：C-c C-q 退出")))))

(api:define-user-command (formula-structure-exit
                                :name "Leave the structural formula editor"
                                :command-table api:global-table) ()
  (let ((formula (structure-formula)))
    (if formula
        (progn (deactivate-structure-formula formula)
               (structure-refresh formula "已退出公式结构编辑"))
        (eikonal.esclados.minibuffer:display-message "没有活动的公式结构编辑。"))))

(api:define-user-command (formula-structure-parent
                                :name "Formula structure: parent"
                                :command-table api:global-table) ()
  (let ((formula (structure-formula)))
    (if formula
        (handler-case (progn (formula-editor-focus-parent formula)
                             (structure-note formula))
          (error (c) (eikonal.esclados.minibuffer:display-message "~a" c)))
        (eikonal.esclados.minibuffer:display-message "没有活动的公式结构编辑。"))))

(api:define-user-command (formula-structure-next
                                :name "Formula structure: next sibling"
                                :command-table api:global-table) ()
  (let ((formula (structure-formula)))
    (if formula
        (handler-case (progn (formula-editor-focus-next formula)
                             (structure-note formula))
          (error (c) (eikonal.esclados.minibuffer:display-message "~a" c)))
        (eikonal.esclados.minibuffer:display-message "没有活动的公式结构编辑。"))))

(api:define-user-command (formula-structure-previous
                                :name "Formula structure: previous sibling"
                                :command-table api:global-table) ()
  (let ((formula (structure-formula)))
    (if formula
        (handler-case (progn (formula-editor-focus-previous formula)
                             (structure-note formula))
          (error (c) (eikonal.esclados.minibuffer:display-message "~a" c)))
        (eikonal.esclados.minibuffer:display-message "没有活动的公式结构编辑。"))))

(api:define-user-command (formula-structure-first
                                :name "Formula structure: first child"
                                :command-table api:global-table) ()
  (let ((formula (structure-formula)))
    (if formula
        (handler-case (progn (formula-editor-focus-first formula)
                             (structure-note formula))
          (error (c) (eikonal.esclados.minibuffer:display-message "~a" c)))
        (eikonal.esclados.minibuffer:display-message "没有活动的公式结构编辑。"))))

(api:define-user-command (formula-structure-last
                                :name "Formula structure: last child"
                                :command-table api:global-table) ()
  (let ((formula (structure-formula)))
    (if formula
        (handler-case (progn (formula-editor-focus-last formula)
                             (structure-note formula))
          (error (c) (eikonal.esclados.minibuffer:display-message "~a" c)))
        (eikonal.esclados.minibuffer:display-message "没有活动的公式结构编辑。"))))

(api:define-user-command (formula-structure-replace
                                :name "Formula structure: replace"
                                :command-table api:global-table) ()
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

(api:define-user-command (formula-structure-insert
                                :name "Formula structure: insert sibling"
                                :command-table api:global-table) ()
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

(api:define-user-command (formula-structure-delete
                                :name "Formula structure: delete"
                                :command-table api:global-table) ()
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

(api:define-user-command (formula-structure-type
                                :name "Formula structure: type content"
                                :command-table api:global-table) ()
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

(api:define-user-command (formula-structure-fraction
                                :name "Formula structure: wrap fraction"
                                :command-table api:global-table) ()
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

(api:define-user-command (formula-structure-superscript
                                :name "Formula structure: wrap superscript"
                                :command-table api:global-table) ()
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

(api:define-user-command (formula-structure-subscript
                                :name "Formula structure: wrap subscript"
                                :command-table api:global-table) ()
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

(api:define-user-command (formula-structure-sqrt
                                :name "Formula structure: wrap square root"
                                :command-table api:global-table) ()
  (let ((formula (structure-formula)))
    (cond ((null formula)
           (eikonal.esclados.minibuffer:display-message "没有活动的公式结构编辑。"))
          (t (handler-case
                 (progn (formula-editor-wrap formula :sqrt)
                        (structure-refresh formula "已包成平方根"))
               (error (c)
                 (eikonal.esclados.minibuffer:display-message "公式没改：~a" c)))))))

(defun focus-formula-at (formula x y stream &optional buffer)
  "Enter the structural editor at the cell under (X, Y) in FORMULA.

X and Y are pixels from the formula's left edge and top (the click's local
offset).  The deepest tagged source box wins, so the `b' of a fraction's
numerator focuses `(0 1)' rather than the whole numerator; a point no tagged
box covers is the root.  BUFFER is the formula's buffer when the caller already
knows it (a click does); otherwise CURRENT-BUFFER is asked."
  (let ((path (formula-path-at-position formula x y stream)))
    (activate-structure-formula formula buffer)
    (formula-editor-focus formula path)
    (structure-refresh formula)))

(api:define-internal-command (com-formula-focus-at-pointer
                                :name "Focus the formula structure under the pointer"
                                :command-table api:global-table)
    ((formula 'math-formula) (x 'integer) (y 'integer) (stream 't))
  "Click inside a formula: enter the structural editor at the clicked cell.

The text pane's click handler calls INLINE-OBJECT-CLICK, whose formula method
below is the normal entry point; this command is the programmatic/M-x spelling.
X and Y are pixels from the formula's left edge and top."
  (focus-formula-at formula x y stream))

(defmethod api:inline-object-click ((object formula) pane line column x y)
  "A plain left click inside a formula enters the structural editor at that cell.

This is the direct-manipulation path: the text pane resolves the formula from
the layout (there is no presentation record to look up) and hands the object
its local pixel.  LINE and COLUMN name the formula's own buffer item; the
structural editor remembers the object, so the commands that follow work even
though the text cursor need not be exactly on it."
  (declare (ignore line column))
  (let ((buffer (ignore-errors
                  (api:view-buffer (eikonal.clim:stream-default-view pane)))))
    (focus-formula-at object (round x) (round y) pane buffer))
  t)

(defmethod api:inline-object-insert-character ((object formula) character)
  "Type CHARACTER into the focused formula cell instead of the buffer."
  (when (formula-editor-active-p object)
    (formula-editor-type-character object character)))

(defmethod api:inline-object-delete ((object formula) direction)
  "Backspace/Delete inside the focused formula cell.

The key is consumed even when the focus is the formula's root and there is
nothing to delete: the alternative would delete the formula item itself."
  (declare (ignore direction))
  (when (formula-editor-active-p object)
    (formula-editor-backspace object)
    t))

(defmethod api:inline-object-undo ((object formula))
  "Undo the focused formula's last in-place edit; NIL lets buffer undo run."
  (when (formula-editor-active-p object)
    (formula-editor-undo object)))

(defmethod api:inline-object-redo ((object formula))
  "Redo the focused formula's last undone edit; NIL lets buffer redo run."
  (when (formula-editor-active-p object)
    (formula-editor-redo object)))

(eikonal.esclados.command-table-manipulation:set-key
 'formula-structure-enter 'api:global-table
 '((#\c :control) (#\e :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'formula-structure-exit 'api:global-table
 '((#\c :control) (#\q :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'formula-structure-next 'api:global-table
 '((#\c :control) (#\n :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'formula-structure-previous 'api:global-table
 '((#\c :control) (#\p :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'formula-structure-parent 'api:global-table
 '((#\c :control) (#\u :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'formula-structure-first 'api:global-table
 '((#\c :control) (#\f :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'formula-structure-last 'api:global-table
 '((#\c :control) (#\l :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'formula-structure-replace 'api:global-table
 '((#\c :control) (#\r :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'formula-structure-insert 'api:global-table
 '((#\c :control) (#\i :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'formula-structure-delete 'api:global-table
 '((#\c :control) (#\k :control)))

(eikonal.esclados.command-table-manipulation:set-key
 'formula-structure-fraction 'api:global-table
 '((#\c :control) (#\/ :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'formula-structure-superscript 'api:global-table
 '((#\c :control) (#\^ :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'formula-structure-subscript 'api:global-table
 '((#\c :control) (#\_ :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'formula-structure-sqrt 'api:global-table
 '((#\c :control) (#\s :control)))

(eikonal.esclados.command-table-manipulation:set-key
 'formula-structure-type 'api:global-table
 '((#\c :control) (#\t :control)))
