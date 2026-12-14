;;; MI3.3：commit 的原子性、undo 粒度与提交后光标 path。
;;;
;;;   sbcl --non-interactive --load check-commit-atomicity.lisp
;;;
;;; 目标（roadmap §11 MI3.3）：
;;; - 连续键入、连续退格、模板提交各只有一条预期 undo；
;;; - commit 后光标落在确定的语义格，旧 path 不被复用。
;;;
;;; 前半用真实 document session（object-edit + undo amalgamation），后半用
;;; headless edit state 直接断言 path。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.math"))

;;; ---------------------------------------------------------------------------
;;; 一、真实 session 的 undo 粒度
;;; ---------------------------------------------------------------------------

(eikonal.editor.api:define-mode formula-atomicity-mode
    (:description "Formula commit atomicity" :lighter "FCA")
  nil)

(defmethod eikonal.editor.api:mode-document-capabilities
    ((mode formula-atomicity-mode))
  (declare (ignore mode))
  '(:text.edit :inline.object :object.edit :selection :copy))

(defun make-session ()
  (let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
         (document (eikonal.document:make-simple-document
                    :nodes (list
                            (eikonal.editor.api:make-inline-object formula))))
         (session (eikonal.editor.api:make-document-session
                   document
                   :mode (eikonal.editor.api:find-mode "formula-atomicity-mode")
                   :backend :tree))
         (state (eikonal.math:ensure-formula-edit-state
                 (eikonal.editor.api:session-view-state session))))
    (setf (eikonal.math:formula-edit-state-formula state) formula
          (eikonal.math:formula-edit-state-node-index state) 0
          (eikonal.math:formula-edit-state-path state) nil)
    (let ((eikonal.math::*formula-edit-document* document))
      (eikonal.math:formula-editor-focus state formula nil))
    (values session document state)))

(defun run-key (session document state thunk &key amalgamate)
  (let ((eikonal.math::*formula-edit-document* document))
    (eikonal.document:call-with-document-command-transaction
     document thunk :amalgamate amalgamate :owner session)))

(defun type-keys (session document state text &key (amalgamate t))
  (loop for character across text
        do (run-key session document state
                    (lambda ()
                      (eikonal.math:formula-editor-type-character
                       state character))
                    :amalgamate amalgamate)))

(defun backspace-keys (session document state count)
  (dotimes (i count)
    (declare (ignore i))
    (run-key session document state
             (lambda () (eikonal.math:formula-editor-backspace state))
             :amalgamate t)))

(defun expression (state)
  (eikonal.math:formula-expression
   (eikonal.math:formula-edit-state-formula state)))

(defun emptyp (state)
  (equal (expression state) '(empty)))

;;; A. 连续键入 + 模板提交 = 一条 undo。
(let (session document state)
  (multiple-value-setq (session document state) (make-session))
  (type-keys session document state "cos")
  (type-keys session document state " ")
  (check "cos + Space 后是 COS 模板"
         (search "COS" (format nil "~s" (expression state)))
         (format nil "~s" (expression state)))
  (check "cos + Space 一次 undo 回到 EMPTY"
         (and (eikonal.editor.api:session-undo session)
              (emptyp state))
         (format nil "~s" (expression state))))

;;; B. 连续退格 = 一条 undo（从 EMPTY 回到 AB 只一步）。
(let (session document state)
  (multiple-value-setq (session document state) (make-session))
  (type-keys session document state "ab")
  (backspace-keys session document state 2)
  (check "ab 退两格后是 EMPTY" (emptyp state)
         (format nil "~s" (expression state)))
  (check "连续退格一次 undo 回到 AB"
         (and (eikonal.editor.api:session-undo session)
              (equal (expression state) 'ab))
         (format nil "~s" (expression state))))

;;; C. 模板安装 + 边界确认 = 一条 undo。
(let (session document state)
  (multiple-value-setq (session document state) (make-session))
  (type-keys session document state "sqrt")
  (type-keys session document state " ")
  (check "sqrt + Space 后是 SQRT 模板"
         (search "SQRT" (format nil "~s" (expression state)))
         (format nil "~s" (expression state)))
  (check "sqrt 提交一次 undo 回到 EMPTY"
         (and (eikonal.editor.api:session-undo session)
              (emptyp state))
         (format nil "~s" (expression state))))

;;; ---------------------------------------------------------------------------
;;; 二、commit 后的光标 path（headless）
;;; ---------------------------------------------------------------------------

(defun fresh-state (&optional (initial (eikonal.math:empty)))
  (let* ((formula (eikonal.math:make-math-formula initial))
         (state (eikonal.math:ensure-formula-edit-state
                 (eikonal.editor.api:make-view-state))))
    (eikonal.math:formula-editor-focus state formula nil)
    state))

(defun typed (state string)
  (loop for character across string
        do (eikonal.math:formula-editor-type-character state character))
  state)

(defun path (state)
  (eikonal.math:formula-edit-state-path state))

(defun path-value (state &optional (path (path state)))
  (eikonal.math:formula-path-value
   (eikonal.math:formula-expression
    (eikonal.math:formula-edit-state-formula state))
   path))

;;; sqrt 提交后焦点在根号内容格 (0)，不是旧的根 path。
(let ((state (fresh-state)))
  (typed state "sqrt")
  (eikonal.math::commit-formula-token state)
  (check "sqrt 提交后 path=(0)" (equal (path state) '(0))
         (format nil "path=~s" (path state)))
  (check "sqrt 提交后 path 指向空槽"
         (equal (path-value state) '(empty))
         (format nil "value=~s" (path-value state)))
  (check "sqrt 提交后旧根 path 不是当前 path" (not (null (path state)))
         (format nil "path=~s" (path state))))

;;; sinx：键入时焦点已经在 SIN 的内容格里，x 就在那里。
(let ((state (fresh-state)))
  (typed state "sinx")
  (check "sinx 后 path=(0)" (equal (path state) '(0))
         (format nil "path=~s expr=~s" (path state)
                 (eikonal.math:formula-expression
                  (eikonal.math:formula-edit-state-formula state))))
  (check "sinx 后 path 指向 X"
         (let ((value (path-value state)))
           (and (symbolp value)
                (string= "X" (symbol-name value))))
         (format nil "value=~s" (path-value state))))

;;; 运算符后再安装模板：焦点在 (+ A (SQRT □)) 的根号内容格 (1 0)。
(let ((state (fresh-state)))
  (typed state "a+sqrt")
  (check "a+sqrt 后 path=(1 0)" (equal (path state) '(1 0))
         (format nil "path=~s expr=~s" (path state)
                 (eikonal.math:formula-expression
                  (eikonal.math:formula-edit-state-formula state))))
  (check "a+sqrt 后 path 指向根号空槽"
         (equal (path-value state) '(empty))
         (format nil "value=~s" (path-value state)))
  (check "a+sqrt 后没有 stale typing"
         (zerop (length (or (eikonal.math:formula-edit-state-typing state) "")))
         (format nil "typing=~s"
                 (eikonal.math:formula-edit-state-typing state))))

;;; 模板提交后继续键入，字符进入新单元格而不是旧原子。
(let ((state (fresh-state)))
  (typed state "sqrt")
  (eikonal.math::commit-formula-token state)
  (typed state "x")
  (check "sqrt 提交后键入 x 进入根号内容"
         (let ((value (path-value state)))
           (and (symbolp value)
                (string= "X" (symbol-name value))))
         (format nil "expr=~s path=~s"
                 (eikonal.math:formula-expression
                  (eikonal.math:formula-edit-state-formula state))
                 (path state))))

(report-audit :label "MI3 commit 原子性")
(if (zerop *failures*)
    (progn (format t "~&@@@ COMMIT-ATOMICITY-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ COMMIT-ATOMICITY-FAILED~%") (uiop:quit 1)))
