;;; check-hooks-typed.lisp --- NY1.4: typed hooks + once。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-hooks-typed.lisp
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(eikonal.mode:define-hook probe-typed-hook
  :documentation "测试用 typed hook"
  :signature ((value integer)))

(defvar *typed-seen* '())
(defun probe-typed-handler (value)
  (push value *typed-seen*))

(check "签名登记到钩子"
       (equal '((value integer))
              (eikonal.mode:hook-signature
               (eikonal.mode:find-hook 'probe-typed-hook))))

(eikonal.mode:add-hook 'probe-typed-hook #'probe-typed-handler)
(eikonal.mode:run-hook 'probe-typed-hook 42)
(check "正确 handler 能跑" (equal '(42) *typed-seen*))

(eikonal.mode:define-hook probe-once-hook)
(let ((seen '()))
  (eikonal.mode:add-hook 'probe-once-hook
                         (lambda () (push :ran seen))
                         :once t)
  (eikonal.mode:run-hook 'probe-once-hook)
  (eikonal.mode:run-hook 'probe-once-hook)
  (check "once handler 只跑一次" (equal '(:ran) seen)))

(let ((bad-handler (lambda (first second)
                     (declare (ignore first second)))))
  (check "错误 arity 的 handler 在 add-hook 被拒绝"
         (handler-case
             (progn
               (eikonal.mode:add-hook 'probe-typed-hook bad-handler)
               nil)
           (error () t))))

(check "实参类型不对在 run-hook 被拒绝"
       (handler-case
           (progn
             (eikonal.mode:run-hook 'probe-typed-hook "not-an-integer")
             nil)
         (error () t)))

(eikonal.mode:define-hook probe-untyped-hook)
(eikonal.mode:add-hook 'probe-untyped-hook
                       (lambda (&rest args) (declare (ignore args))))
(check "未声明签名：任意 handler 放行"
       (handler-case
           (progn
             (eikonal.mode:run-hook 'probe-untyped-hook 1 "two")
             t)
         (error () nil)))

(check "钩子摘要含签名和 handler"
       (let ((summary (eikonal.mode:hook-summary-string 'probe-typed-hook)))
         (and (search "((VALUE INTEGER))" summary)
              (search "PROBE-TYPED-HANDLER" summary))))

(check "模式宏自动生成的钩子带签名"
       (let ((hook (eikonal.mode:find-hook
                    'eikonal.mode::read-only-mode-enable)))
         (and hook
              (equal (list (list 'eikonal.mode::buffer t))
                     (eikonal.mode:hook-signature hook)))))

(format t "~&@@@ 检查：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
