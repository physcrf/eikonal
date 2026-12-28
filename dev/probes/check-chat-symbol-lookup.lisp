;;; check-chat-symbol-lookup.lisp --- CF1.5 符号/包/类/方法失败的下一步。
;;;
;;;   sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-chat-symbol-lookup.lisp
;;;
;;; 覆盖读者错误（未导出符号、错包名、缺失符号）、未定义函数、缺失类和
;;; no-applicable-method；它们必须给出具体包/导出名或 lisp-inspect 下一步，
;;; 且不能在失败前执行形式里的副作用。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload (list "eikonal.editor" "eikonal.document") :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defun eval-message (form)
  (let* ((result (eikonal.editor.platform:eval-string form))
         (plist (eikonal.editor.platform:eval-result-plist result)))
    (values (getf plist :status)
            (getf (getf plist :condition) :message)
            plist)))

(multiple-value-bind (status message)
    (eval-message "(eikonal.editor.base:session-document nil)")
  (check "未导出 SESSION-DOCUMENT 说它内部，并指向 EIKONAL.BASE 导出名"
         (and (eq status :failed)
              (search "内部符号" message)
              (search "EIKONAL.BASE:SESSION-DOCUMENT" message)
              (search "lisp-inspect" message))
         message))

(multiple-value-bind (status message)
    (eval-message "(clim:foo)")
  (check "错包 CLIM 给出相近已加载包与 lisp-inspect"
         (and (eq status :failed)
              (search "EIKONAL.CLIM" message)
              (search "lisp-inspect" message)
              (search "apropos" message))
         message))

(multiple-value-bind (status message)
    (eval-message "(eikonal.editor.base:frobnicate 1)")
  (check "缺失符号给最近导出/下一步"
         (and (eq status :failed)
              (search "lisp-inspect" message)
              (search "apropos" message))
         message))

(multiple-value-bind (status message)
    (eval-message "(no-such-function-for-probe 1)")
  (check "未定义函数给符号查找下一步"
         (and (eq status :failed)
              (search "NO-SUCH-FUNCTION-FOR-PROBE" message)
              (search "lisp-inspect" message))
         message))

(multiple-value-bind (status message)
    (eval-message "(make-instance (quote no-such-class-for-probe))")
  (check "缺失类给 apropos/describe 下一步"
         (and (eq status :failed)
              (search "no-such-class-for-probe" message :test #'char-equal)
              (search "lisp-inspect" message))
         message))

(multiple-value-bind (status message)
    (eval-message "(eikonal.base:session-document 1)")
  (check "无适用方法指向 lisp-inspect methods"
         (and (eq status :failed)
              (search "SESSION-DOCUMENT" message)
              (search "lisp-inspect {op:\"methods\"" message))
         message))

;; 读者在求值前停下：progn 里排在前面的 setf 也不能发生。
(when (boundp 'cl-user::*eval-probe-side-effect*)
  (makunbound 'cl-user::*eval-probe-side-effect*))
(eval-message "(progn (setf cl-user::*eval-probe-side-effect* :bad) (eikonal.editor.base:session-document nil))")
(check "符号预检不执行形式的副作用"
       (not (boundp 'cl-user::*eval-probe-side-effect*))
       (format nil "value=~s"
               (and (boundp 'cl-user::*eval-probe-side-effect*)
                    (symbol-value 'cl-user::*eval-probe-side-effect*))))

(multiple-value-bind (status printed)
    (let ((plist (nth-value 2 (eval-message "(+ 1 2)"))))
      (values (getf plist :status) (getf plist :printed)))
  (check "正常求值不受影响"
         (and (eq status :ok) (string= printed "3"))
         (format nil "status=~s printed=~s" status printed)))

(format t "~&@@@ CHAT-SYMBOL-LOOKUP：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ CHAT-SYMBOL-LOOKUP-~:[FAILED~;OK~]~%" (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
