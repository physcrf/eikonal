;;; 检查：TX1.3 GUI 线程归属（editor thread）。
;;;
;;;   sbcl --non-interactive --load dev/checks/check-editor-thread.lisp
;;;
;;; 规则：frame 的编辑入口（SESSION-EDIT / EXECUTE-COMMAND）只该在 editor 线程
;;; 调用。没有 editor thread 时第一次调用把它认下来；strict 下别的线程进来报
;;; THREAD-OWNERSHIP-ERROR，平时第一次 warn。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))
(load (merge-pathnames "support.lisp" *load-truename*))

(defun other-thread ()
  (sb-thread:make-thread (lambda () (sleep 0.05))))

;;; --- 1. 没有 editor thread 时第一次调用认领它 --------------------------------

(let ((eikonal.base:*editor-thread* nil))
  (check "没有 editor thread 时第一次调用认领当前线程"
         (progn (eikonal.base:check-editor-thread 'probe)
                (eq eikonal.base:*editor-thread* sb-thread:*current-thread*))))

;;; --- 2. strict 下别的线程进来报 thread-ownership-error ----------------------

(let* ((eikonal.base:*editor-thread* (other-thread))
       (eikonal.document:*strict-document-transactions* t)
       (document (eikonal.base:make-tree-document
                  :nodes (list (eikonal.document:make-text-run "abc"))))
       (session (eikonal.base:make-document-session document :backend :tree)))
  (check "strict 下 session-edit 跨线程报 thread-ownership-error"
         (handler-case
             (progn (eikonal.base:session-edit
                     session :insert-text
                     :range (eikonal.document:make-document-range
                             (eikonal.document:make-document-position 0 1)
                             (eikonal.document:make-document-position 0 1))
                     :nodes "x")
                    nil)
           (eikonal.document:thread-ownership-error () t)))
  (check "strict 下被拒的跨线程编辑不改正文"
         (equal "abc" (eikonal.document:document-plain-text document))))

;;; --- 3. 非 strict：第一次 warn，第二次不再 warn ------------------------------

(let ((eikonal.base:*editor-thread* (other-thread))
      (eikonal.base:*editor-thread-warned-p* nil)
      (warnings 0))
  (handler-bind ((warning (lambda (condition)
                            (declare (ignore condition))
                            (incf warnings)
                            (muffle-warning))))
    (eikonal.base:check-editor-thread 'first)
    (eikonal.base:check-editor-thread 'second))
  (check "非 strict 跨线程只 warn 一次" (= 1 warnings)
         (format nil "warnings=~d" warnings)))

;;; --- 4. 同线程不 warn 不报错 ------------------------------------------------

(let ((eikonal.base:*editor-thread* sb-thread:*current-thread*)
      (warnings 0))
  (handler-bind ((warning (lambda (condition)
                            (declare (ignore condition))
                            (incf warnings))))
    (eikonal.base:check-editor-thread 'same-thread))
  (check "同一线程编辑零告警" (zerop warnings)))

(report-audit :label "editor 线程")
(unless *check-runner-active*
  (uiop:quit (if (zerop *failures*) 0 1)))
