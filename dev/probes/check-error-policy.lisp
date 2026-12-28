;;; check-error-policy.lisp --- CR1 A-group fail-closed/report checks.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-error-policy.lisp
;;;
;;; Manual probe, not a gate.  It checks the A-group failure boundaries without
;;; opening a window.
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.api" :silent t)
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.package" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

;; Permission presets: a query/set failure must fail closed, not leave the
;; session on the old preset.
(check "权限收敛失败是 fail-closed 的环境条件"
       (handler-case
           (progn
             (eikonal.chat.harness::%permission-reconcile-call
              :set (lambda () (error "boom")))
             nil)
         (eikonal.chat.harness::harness-permission-reconcile-error (condition)
           (and (eq :set
                    (eikonal.chat.harness::harness-permission-reconcile-error-stage
                     condition))
                (search "boom" (princ-to-string condition))
                t))))

(check "权限收敛错误继承 eikonal-environment-error"
       (subtypep 'eikonal.chat.harness::harness-permission-reconcile-error
                 'eikonal.conditions:eikonal-environment-error))

;; Protected path recognition: a recognition failure must reach the gate,
;; not be treated as "not protected".
(let ((original (symbol-function 'eikonal.selfmod:selfmod-protected-path-p)))
  (unwind-protect
       (progn
         (setf (symbol-function 'eikonal.selfmod:selfmod-protected-path-p)
               (lambda (path)
                 (declare (ignore path))
                 (error "protected-path probe failure")))
         (check "保护路径识别失败不被当成普通路径"
                (handler-case
                    (progn
                      (eikonal.chat.harness::%selfmod-command-protected-tokens
                       "probe/foo.lisp")
                      nil)
                  (error (condition)
                    (search "protected-path probe failure"
                            (princ-to-string condition))))))
    (setf (symbol-function 'eikonal.selfmod:selfmod-protected-path-p) original)))

;; Delegation gate: unreadable execution context must deny, never call next.
(let ((original-name
        (symbol-function 'eikonal.harness.api.values:execution-name))
      (next-called nil))
  (unwind-protect
       (progn
         (setf (symbol-function 'eikonal.harness.api.values:execution-name)
               (lambda (exec)
                 (declare (ignore exec))
                 (error "execution probe failure")))
         (let ((result (eikonal.chat.harness::%delegation-capability-gate
                        nil (lambda () (setf next-called t)))))
           (check "能力门禁读取失败会 deny 且不放行"
                  (and (eq :deny (getf result :kind))
                       (search "DELEGATION_GATE_ERROR" (getf result :reason))
                       (not next-called)))))
    (setf (symbol-function 'eikonal.harness.api.values:execution-name)
          original-name)))

;; Definition snapshot coverage decides whether a snapshot failure aborts.
(check "可覆盖的定义快照种类"
       (and (eikonal.chat.harness::%definition-snapshot-kind-p :defun)
            (eikonal.chat.harness::%definition-snapshot-kind-p "defmethod")
            (not (eikonal.chat.harness::%definition-snapshot-kind-p :defparameter))))

;; Revert result classification and buffer-restore failures are reported.
(check "回滚有失败项时不是 :COMPLETE"
       (eq :partial
           (eikonal.editor.platform::%revert-rollback-status
            (list :image :reloaded :failed (list (list :reason "probe"))))))

(let ((original
        (symbol-function 'eikonal.editor.base::find-buffer-for-object)))
  (unwind-protect
       (progn
         (setf (symbol-function 'eikonal.editor.base::find-buffer-for-object)
               (lambda (&rest args)
                 (declare (ignore args))
                 (error "find-buffer probe failure")))
         (multiple-value-bind (count failures)
             (eikonal.editor.platform::%refresh-reverted-buffers
              (list "probe-buffer.lisp") t)
           (check "缓冲区恢复失败进入 failures"
                  (and (zerop count)
                       (= 1 (length failures))
                       (eq :find-buffer (getf (first failures) :stage))))))
    (setf (symbol-function 'eikonal.editor.base::find-buffer-for-object)
          original)))

(check "package-change hook 失败向上传播"
       (let ((eikonal.package::*package-change-hook*
               (lambda (action)
                 (declare (ignore action))
                 (error "package hook probe failure"))))
         (handler-case
             (progn (eikonal.package::note-package-change :install) nil)
           (error (condition)
             (search "package hook probe failure"
                     (princ-to-string condition))))))

(format t "~&@@@ CR1-A ~d/~d 通过~%" (- *checks* *failures*) *checks*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
