;;; ME1：cell 删除意图（作者 2026-12-25 确认的 A 口径）。
;;;
;;;   sbcl --non-interactive --load check-formula-cell-delete.lisp
;;;
;;; Backspace/Delete/整格选区删除 = 删内容：变元序列摘格，定元数槽留
;;; EMPTY，BIG 算符头清成 EMPTY 并保留 body；C-k/cut = 留槽。
;;; 不设门禁，按文件头命令单独复跑。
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
  (eikonal.math:ensure-formula-edit-state
   (eikonal.editor.api:make-view-state)))

(defun expression-of (state)
  (eikonal.math:formula-expression
   (eikonal.math:formula-edit-state-formula state)))

(defun select-cells (formula state first-path last-path)
  "Mark FIRST-PATH and move focus to LAST-PATH."
  (eikonal.math:formula-editor-focus state formula first-path)
  (eikonal.math:formula-editor-mark state)
  (eikonal.math:formula-editor-focus
   state (eikonal.math:formula-edit-state-formula state) last-path))

;;; Delete (前向) 删空一个变元序列里的 TEXT 格：摘格并归一。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:upright "d")
                                   (eikonal.math:var "tau"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0 0) 0)
  (eikonal.math:formula-editor-forward-delete state)
  (check "Delete 整格 TEXT 叶：序列摘格并塌成 τ"
         (equal (expression-of state) 'tau)
         (format nil "~s" (expression-of state))))

;;; 单个字符算符在序列里删内容。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "a") #\= (eikonal.math:var "b"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(1) 0)
  (eikonal.math:formula-editor-forward-delete state)
  (check "Delete 序列里的算符格：摘格"
         (equal (expression-of state) '(list a b))
         (format nil "~s" (expression-of state))))

;;; C-k 是留槽，不是删内容。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0))
  (eikonal.math::formula-editor-clear-cell state)
  (check "C-k/clear-cell 在序列里保留 EMPTY"
         (equal (expression-of state) '(list (empty) b))
         (format nil "~s" (expression-of state))))

;;; cut 对 TEXT 叶走 owner cell，留槽而非往字符串槽写 EMPTY。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:upright "d")
                                   (eikonal.math:var "tau"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0 0) 1)
  (eikonal.math:formula-editor-cut state)
  (check "cut TEXT 叶：清成 EMPTY，不写坏字符串槽"
         (equal (expression-of state) '(list (empty) tau))
         (format nil "~s" (expression-of state))))

;;; 整格选区删除：变元序列内容格摘除，不生成空 LIST。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "a")
                                   (eikonal.math:var "b"))))
       (state (fresh-state)))
  (select-cells formula state '(0) '(1))
  (check "选区端点 (0)(1) 成为两格"
         (equal (eikonal.math:formula-selection-paths state) '((0) (1)))
         (format nil "~s" (eikonal.math:formula-selection-paths state)))
  (eikonal.math:formula-editor-backspace state)
  (check "选区删空两格序列：不留下空 LIST"
         (equal (expression-of state) '(empty))
         (format nil "~s" (expression-of state))))

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "a")
                                   (eikonal.math:var "b")
                                   (eikonal.math:var "c"))))
       (state (fresh-state)))
  (select-cells formula state '(0) '(1))
  (eikonal.math:formula-editor-backspace state)
  (check "选区删两格、剩一格：塌成该格"
         (equal (expression-of state) 'c)
         (format nil "~s" (expression-of state))))

;;; 定元数槽保持结构。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b"))))
       (state (fresh-state)))
  (select-cells formula state '(0) '(1))
  (eikonal.math:formula-editor-backspace state)
  (check "定元数选区删除：两个槽都留 EMPTY"
         (equal (expression-of state) '(frac (empty) (empty)))
         (format nil "~s" (expression-of state))))

;;; 跨 TEXT 叶与后一格：owner 映射后整格删除，不能把 EMPTY 写进字符串。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:text "abc")
                                   (eikonal.math:var "tau"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(0 0) 1)
  (eikonal.math:formula-editor-mark state)
  (eikonal.math:formula-editor-focus
   state (eikonal.math:formula-edit-state-formula state) '(1))
  (eikonal.math:formula-editor-backspace state)
  (check "跨 TEXT 叶选区：整格摘除，不写字符串槽"
         (equal (expression-of state) '(empty))
         (format nil "~s" (expression-of state))))

;;; 多格 cut 仍按留槽语义。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "a")
                                   (eikonal.math:var "b"))))
       (state (fresh-state)))
  (select-cells formula state '(0) '(1))
  (eikonal.math:formula-editor-cut state)
  (check "多格 cut：选区每格都留 EMPTY"
         (equal (expression-of state) '(list (empty) (empty)))
         (format nil "~s" (expression-of state))))

;;; BIG 算符头：Delete 也清算符、保留 body，不从序列摘格。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "a")
                                   (eikonal.math:big :prod)
                                   (eikonal.math:var "k"))))
       (state (fresh-state)))
  (eikonal.math:formula-editor-focus state formula '(1 0) 0)
  (eikonal.math:formula-editor-forward-delete state)
  (check "Delete BIG 算符头：清成 EMPTY、保留 body"
         (equal (expression-of state) '(list a (empty) k))
         (format nil "~s" (expression-of state))))

;;; 一次选区删除是一步 undo。
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq (eikonal.math:var "a")
                                   (eikonal.math:var "b")
                                   (eikonal.math:var "c"))))
       (state (fresh-state)))
  (select-cells formula state '(0) '(1))
  (eikonal.math:formula-editor-backspace state)
  (eikonal.math:formula-editor-undo state)
  (check "选区删除后 undo 恢复两步之前的树"
         (equal (expression-of state) '(list a b c))
         (format nil "~s" (expression-of state))))

(format t "~&@@@ cell 删除检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ CELL-DELETE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CELL-DELETE-FAILED~%") (uiop:quit 1)))
