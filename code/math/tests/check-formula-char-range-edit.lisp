;;; 审计：字符范围选区上的编辑。
;;;
;;;   sbcl --non-interactive --load check-formula-char-range-edit.lisp
;;;
;;; P0-B：同一叶内的字符范围（anchor/focus 同 path、offset 不同）在
;;; FORMULA-SELECTION-PATHS 里会塌成一个单元格；Backspace/键入/Delete/粘贴
;;; 以前因此清空整个叶。这里逐项验证只 splice 选中的子串，并且 undo 能回来。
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


(defun fresh-state ()
  (eikonal.math:ensure-formula-edit-state (eikonal.editor.api:make-view-state)))

(defun state-for-range (initial from to &optional (path '(0)))
  (let* ((formula (eikonal.math:make-math-formula initial))
         (state (fresh-state)))
    (eikonal.math:formula-editor-focus state formula path from)
    (eikonal.math:formula-editor-mark state)
    (eikonal.math:formula-editor-focus state formula path to)
    state))

(defun expression-of (state)
  (eikonal.math:formula-expression
   (eikonal.math:formula-edit-state-formula state)))

;;; "abcd" 的 1..3 是 "bc"；每种编辑只应动这两个字符。
(let ((state (state-for-range (eikonal.math:frac (eikonal.math:text "abcd") (eikonal.math:var "c")) 1 3)))
  (eikonal.math:formula-editor-backspace state)
  (check "字符范围 Backspace 只删子串"
         (equal (expression-of state) '(frac (text "ad") c))
         (format nil "~s" (expression-of state))))

(let ((state (state-for-range (eikonal.math:frac (eikonal.math:text "abcd") (eikonal.math:var "c")) 1 3)))
  (eikonal.math:formula-editor-type-character state #\X)
  (check "字符范围键入替换子串"
         (equal (expression-of state) '(frac (text "aXd") c))
         (format nil "~s" (expression-of state))))

(let ((state (state-for-range (eikonal.math:frac (eikonal.math:text "abcd") (eikonal.math:var "c")) 1 3)))
  (eikonal.math:formula-editor-forward-delete state)
  (check "字符范围 Delete 只删子串"
         (equal (expression-of state) '(frac (text "ad") c))
         (format nil "~s" (expression-of state))))

(let ((state (state-for-range (eikonal.math:frac (eikonal.math:text "abcd") (eikonal.math:var "c")) 1 3)))
  (setf (eikonal.math:formula-edit-state-clipboard state)
        (eikonal.math::make-formula-text-clipboard :text "XY"))
  (eikonal.math:formula-editor-paste state)
  (check "字符范围粘贴替换子串"
         (equal (expression-of state) '(frac (text "aXYd") c))
         (format nil "~s" (expression-of state))))

;;; 数字叶同样按字符 splice；删光后回到空槽，而不是把整格变成别的数字。
(let ((state (state-for-range (eikonal.math:frac 123 (eikonal.math:var "b")) 1 3)))
  (eikonal.math:formula-editor-backspace state)
  (check "数字叶字符范围只删选中的位"
         (equal (expression-of state) '(frac 1 b))
         (format nil "~s" (expression-of state))))

(let ((state (state-for-range (eikonal.math:frac 1 #\b) 0 1)))
  (eikonal.math:formula-editor-backspace state)
  (check "数字叶删光回到空槽"
         (equal (expression-of state) '(frac (empty) b))
         (format nil "~s" (expression-of state))))

;;; undo：一次字符范围编辑是一步。
(let ((state (state-for-range (eikonal.math:frac (eikonal.math:text "abcd") (eikonal.math:var "c")) 1 3)))
  (eikonal.math:formula-editor-backspace state)
  (eikonal.math:formula-editor-undo state)
  (check "字符范围编辑可一步撤销"
         (equal (expression-of state) '(frac (text "abcd") c))
         (format nil "~s" (expression-of state))))

;;; 不同 path 的单元格选区仍走结构 rewrite，不受字符范围影响。
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0))
  (eikonal.math:formula-editor-mark state)
  (eikonal.math:formula-editor-focus state formula '(1))
  (eikonal.math:formula-editor-backspace state)
  (check "跨格选区仍按结构清空"
         (equal (expression-of state) '(frac (empty) (empty)))
         (format nil "~s" (expression-of state))))

(format t "~&@@@ 字符范围编辑数 = ~a，失败数 = ~a~%@@@ DONE~%"
        (- *checks* *failures*) *failures*)
(finish-output)
