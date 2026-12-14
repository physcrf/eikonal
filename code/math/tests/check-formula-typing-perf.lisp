;;; MI1 M4：500 节点以内击键延迟门槛。
;;;
;;;   sbcl --non-interactive --load check-formula-typing-perf.lisp
;;;
;;; 测的是真实的编辑路径（FORMULA-EDITOR-TYPE-CHARACTER：解析 -> 结构替换 ->
;;; 提交排版），不是单独排版。M4 的门槛是 p95 < 16ms/键；本轮把 math-noads 的
;;; 线性符号表查找换成哈希、把 operator-noads/binary-function-noads 的
;;; (append noads …) 换成尾指针，500 节点从 p95 ~59ms 降到 ~6ms。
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


(defun wide-formula (arguments)
  "A formula with about ARGUMENTS nodes: (+ x x … x)."
  (apply #'eikonal.math:plus (loop repeat arguments collect (eikonal.math:var "x"))))

(defun percentile (sorted fraction)
  (let ((index (min (1- (length sorted))
                    (floor (* fraction (length sorted))))))
    (nth index sorted)))

(defun measure-keystrokes (nodes keys)
  "Type KEYS characters into the first leaf of a NODES-node formula."
  (let* ((formula (eikonal.math:make-math-formula (wide-formula nodes)))
         (state (eikonal.math:ensure-formula-edit-state
                 (eikonal.editor.api:make-view-state))))
    (eikonal.math:formula-editor-focus state formula '(0))
    ;; 预热：字体/符号表/hash 表都已建好，只量编辑本身。
    (dotimes (i 10)
      (eikonal.math:formula-editor-type-character
       state (code-char (+ 97 (mod i 26)))))
    (let ((times '()))
      (dotimes (i keys)
        (let ((start (get-internal-real-time)))
          (eikonal.math:formula-editor-type-character
           state (code-char (+ 97 (mod i 26))))
          (push (/ (* 1000.0 (- (get-internal-real-time) start))
                   internal-time-units-per-second)
                times)))
      (sort times #'<))))

(defun check-budget (label nodes keys expected-p95)
  (let* ((sorted (measure-keystrokes nodes keys))
         (p50 (percentile sorted 0.50))
         (p95 (percentile sorted 0.95))
         (mean (/ (reduce #'+ sorted) (length sorted))))
    (format t "~&@@@ ~a：n=~d keys=~d mean=~,2fms p50=~,2fms p95=~,2fms max=~,2fms~%"
            label nodes keys mean p50 p95 (first (last sorted)))
    (check (format nil "~a：p95 < ~,0fms/键" label expected-p95)
           (< p95 expected-p95)
           (format nil "p95=~,2fms" p95))
    (check (format nil "~a：均值 < ~,0fms/键" label expected-p95)
           (< mean expected-p95)
           (format nil "mean=~,2fms" mean))))

(eikonal.editor.api:define-mode formula-session-perf-mode
    (:description "Formula session perf" :lighter "FP")
  nil)

(defmethod eikonal.editor.api:mode-document-capabilities
    ((mode formula-session-perf-mode))
  (declare (ignore mode))
  '(:text.edit :inline.object :object.edit :selection :copy))

(defun measure-session-commits (document-nodes formula-nodes keys)
  "Measure FORMULA-COMMIT-EDIT against a real document session.

The old budget measured a bare view state, which takes the no-session fallback;
this one exercises the path a keystroke actually uses on a surface: replace the
node, resolve it through the document, and keep the next commit O(1)."
  (let* ((formula (eikonal.math:make-math-formula (wide-formula formula-nodes)))
         (nodes (append (loop repeat document-nodes
                              collect (eikonal.document:make-text-run "x"))
                        (list (eikonal.editor.api:make-inline-object formula))))
         (document (eikonal.document:make-simple-document :nodes nodes))
         (session (eikonal.editor.api:make-document-session
                   document :mode (eikonal.editor.api:find-mode
                                   "formula-session-perf-mode")
                   :backend :tree))
         (state (eikonal.math:ensure-formula-edit-state
                 (eikonal.editor.api:make-view-state)))
         (times '()))
    (setf (eikonal.math:formula-edit-state-formula state) formula
          (eikonal.math:formula-edit-state-node-index state) document-nodes
          (eikonal.math:formula-edit-state-path state) nil)
    (let ((eikonal.math::*formula-edit-document* document))
      (eikonal.math:formula-editor-focus state formula nil)
      (dotimes (i 5)
        (let* ((current (eikonal.math:formula-edit-state-formula state))
               (before (eikonal.math:formula-node current)))
          (eikonal.math:formula-commit-edit
           state before :session session
           :after (eikonal.math:plus before (eikonal.math:var "y")))))
      (dotimes (i keys)
        (let* ((current (eikonal.math:formula-edit-state-formula state))
               (before (eikonal.math:formula-node current))
               (start (get-internal-real-time)))
          (eikonal.math:formula-commit-edit
           state before :session session
           :after (eikonal.math:plus before (eikonal.math:var "y")))
          (push (/ (* 1000.0 (- (get-internal-real-time) start))
                   internal-time-units-per-second)
                times)))
      (sort times #'<))))

(defun check-session-budget (document-nodes formula-nodes keys expected-p95)
  (let* ((sorted (measure-session-commits document-nodes formula-nodes keys))
         (p50 (percentile sorted 0.50))
         (p95 (percentile sorted 0.95))
         (mean (/ (reduce #'+ sorted) (length sorted))))
    (format t "~&@@@ session ~d doc nodes / ~d formula nodes：keys=~d mean=~,2fms p50=~,2fms p95=~,2fms~%"
            document-nodes formula-nodes keys mean p50 p95)
    (check (format nil "session 提交 p95 < ~,0fms/键" expected-p95)
           (< p95 expected-p95)
           (format nil "p95=~,2fms" p95))
    (check (format nil "session 提交均值 < ~,0fms/键" expected-p95)
           (< mean expected-p95)
           (format nil "mean=~,2fms" mean))))

(check-session-budget 5000 50 30 32)

(check-budget "小公式" 50 40 16)
(check-budget "中公式" 200 40 16)
;; 任务 §2 项 7 的门槛：500 节点以内 p95 < 16ms/键。
(check-budget "500 节点" 500 50 16)
(check-budget "1000 节点（无任务门槛，只记录）" 1000 20 40)

(report-audit :label "公式击键延迟")
(if (zerop *failures*)
    (progn (format t "~&@@@ FORMULA-TYPING-PERF-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FORMULA-TYPING-PERF-FAILED~%") (uiop:quit 1)))
