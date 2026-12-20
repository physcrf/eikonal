;;; MI3.5：随机键序列的性质测试（确定性 PRNG）。
;;;
;;;   sbcl --non-interactive --load check-token-property.lisp
;;;
;;; 三条性质：
;;; 1. 任意键序列不抛未捕获错误；
;;; 2. 每一步的表达式仍是合法公式形式、焦点 path 仍有效，typing 结束时不残留
;;;    typing-path/pending-text；
;;; 3. 一段任意输入之后连续退格会收敛到规范空树 (EMPTY)，并在之后保持稳定。
;;;
;;; 随机数用固定 LCG，失败时可复现；真实按键延迟由 check-formula-typing-perf
;;; 负责（p95 < 16ms），本文件只测状态性质。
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
;;; 确定性 PRNG 与按键表
;;; ---------------------------------------------------------------------------

(defvar *seed* 20261125)

(defun next-random (limit)
  (setf *seed* (mod (+ (* *seed* 1103515245) 12345) 2147483648))
  (mod (ash *seed* -16) limit))

(defparameter +property-chars+
  (concatenate 'string
               "abcdefghijklmnopqrstuvwxyz"
               "0123456789"
               "+-*/^_=<>.,;|()[]{}'!°"
               "αβγ∞≤≥≠→∈"))

(defparameter +property-keys+
  (vector :char :char :char :char
          :space :tab :backspace :left :right :up :down
          :undo :redo))

(defun random-key ()
  (let ((kind (aref +property-keys+ (next-random (length +property-keys+)))))
    (if (eq kind :char)
        (char +property-chars+ (next-random (length +property-chars+)))
        kind)))

;;; ---------------------------------------------------------------------------
;;; 驱动一个键
;;; ---------------------------------------------------------------------------

(defun fresh-state (&optional (initial (eikonal.math:empty)))
  (let* ((formula (eikonal.math:make-math-formula initial))
         (state (eikonal.math:ensure-formula-edit-state
                 (eikonal.editor.api:make-view-state))))
    (eikonal.math:formula-editor-focus state formula nil)
    state))

(defun state-ended-p (state)
  "公式对象已被删掉/退出：随机序列到此为止，后续按键不再有意义。"
  (null (eikonal.math:formula-edit-state-formula state)))

(defun expression-of (state)
  (let ((formula (eikonal.math:formula-edit-state-formula state)))
    (and formula (eikonal.math:formula-expression formula))))

(defun path (state)
  (eikonal.math:formula-edit-state-path state))

(defun typing (state)
  (or (eikonal.math:formula-edit-state-typing state) ""))

(defun pending (state)
  (or (eikonal.math::formula-edit-state-pending-text state) ""))

(defun press (state key)
  "按一个键；返回 T，未捕获错误时返回 (values NIL condition)。"
  (handler-case
      (progn
        (etypecase key
          (character
           (eikonal.math:formula-editor-type-character state key))
          (keyword
           (case key
             (:space (eikonal.math:formula-editor-type-character state #\Space))
             (:tab (eikonal.math:formula-editor-type-character state #\Tab))
             (:backspace (eikonal.math:formula-editor-backspace state))
             (:left (eikonal.math:formula-editor-move state :left))
             (:right (eikonal.math:formula-editor-move state :right))
             (:up (eikonal.math:formula-editor-move state :up))
             (:down (eikonal.math:formula-editor-move state :down))
             (:undo (eikonal.math:formula-editor-undo state))
             (:redo (eikonal.math:formula-editor-redo state)))))
        t)
    (error (condition) (values nil condition))))

(defun valid-expression-p (expression)
  (or (symbolp expression)
      (numberp expression)
      (stringp expression)
      (and (consp expression)
           (symbolp (first expression)))))

(defun state-problem (state)
  "返回违反不变量的简短描述，或 NIL。"
  (unless (state-ended-p state)
    (let ((expression (expression-of state)))
      (cond
        ((not (valid-expression-p expression))
         (list :invalid-expression expression))
        ((not (eikonal.math:formula-path-valid-p expression (path state)))
         (list :invalid-path (path state) expression))
        ((and (zerop (length (typing state)))
              (eikonal.math::formula-edit-state-typing-path state))
         (list :stale-typing-path
               (eikonal.math::formula-edit-state-typing-path state)))
        ((and (plusp (length (pending state)))
              (zerop (length (typing state))))
         (list :pending-without-typing (pending state)))))))

;;; ---------------------------------------------------------------------------
;;; 1+2. 随机序列：不报错、每一步状态合法
;;; ---------------------------------------------------------------------------

(let ((failures 0))
  (dotimes (run 80)
    (let ((state (fresh-state))
          (problem nil)
          (stop nil)
          (keys '()))
      (dotimes (step 12)
        (unless stop
          (let ((key (random-key)))
            (push key keys)
            (multiple-value-bind (ok condition) (press state key)
              (if (not ok)
                  (setf problem (list :error key (type-of condition)
                                      (princ-to-string condition))
                        stop t)
                  (if (state-ended-p state)
                      (setf stop t)
                      (let ((issue (state-problem state)))
                        (when issue
                          (setf problem issue stop t)))))))))
      (when problem
        (incf failures)
        (when (< failures 6)
          (format t "~&@@@ 随机序列失败 run=~d keys=~s problem=~s~%"
                  run (reverse keys) problem)))))
  (check "80 段随机键序列无未捕获错误/无非法状态"
         (zerop failures)
         (format nil "failures=~d" failures)))

;;; ---------------------------------------------------------------------------
;;; 3. 任意输入 -> 连续退格 -> 规范空树
;;; ---------------------------------------------------------------------------

(let ((failures 0))
  (dotimes (run 20)
    (let ((state (fresh-state))
          (keys '()))
      ;; 先随机打一段（最多 8 键）。
      (dotimes (step 8)
        (let ((key (random-key)))
          (push key keys)
          ; swallow-ok: 测试属性探针故意吞掉无效按键/提交，记录违反状态后继续
          (ignore-errors (press state key))))
      ;; 再退格到空；40 次足够覆盖最深的结构。
      (dotimes (step 40)
        (multiple-value-bind (ok condition) (press state :backspace)
          ;; 在空根上退格会删掉公式对象并结束状态，这是合法终点，不算错误。
          (unless (or ok (state-ended-p state))
            (incf failures)
            (when (< failures 6)
              (format t "~&@@@ 退格报错 run=~d step=~d error=~a~%"
                      run step condition))))
        (when (state-ended-p state) (return)))
      (let ((expression (expression-of state)))
        (unless (or (state-ended-p state) (equal expression '(empty)))
          (incf failures)
          (when (< failures 6)
            (format t "~&@@@ 退格未收敛 run=~d keys=~s expr=~s~%"
                    run (reverse keys) expression)))
        ;; 再退一次仍是空树（幂等，不会把状态弄坏）。
        ; swallow-ok: 测试属性探针故意吞掉无效按键/提交，记录违反状态后继续
        (ignore-errors (press state :backspace))
        (unless (or (state-ended-p state)
                    (equal (expression-of state) '(empty)))
          (incf failures)
          (when (< failures 6)
            (format t "~&@@@ 空树上退格不稳定 run=~d expr=~s~%"
                    run (expression-of state)))))))
  (check "20 段随机输入退格后收敛到 (EMPTY) 且稳定"
         (zerop failures)
         (format nil "failures=~d" failures)))

;;; ---------------------------------------------------------------------------
;;; 4. 随机序列之后 commit 收尾干净
;;; ---------------------------------------------------------------------------

(let ((failures 0))
  (dotimes (run 20)
    (let ((state (fresh-state)))
      (dotimes (step 10)
        ; swallow-ok: 测试属性探针故意吞掉无效按键/提交，记录违反状态后继续
        (ignore-errors (press state (random-key))))
      ; swallow-ok: 测试属性探针故意吞掉无效按键/提交，记录违反状态后继续
      (ignore-errors (eikonal.math::commit-formula-token state))
      (let ((issue (state-problem state)))
        (when (or issue
                  (plusp (length (typing state)))
                  (plusp (length (pending state))))
          (incf failures)
          (when (< failures 6)
            (format t "~&@@@ commit 残留 run=~d issue=~s typing=~s pending=~s~%"
                    run issue (typing state) (pending state)))))))
  (check "20 段随机输入 commit 后无残留"
         (zerop failures)
         (format nil "failures=~d" failures)))

(report-audit :label "MI3 随机键序列性质")
(if (zerop *failures*)
    (progn (format t "~&@@@ TOKEN-PROPERTY-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ TOKEN-PROPERTY-FAILED~%") (uiop:quit 1)))
