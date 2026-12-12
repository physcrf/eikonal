;;; check-case-brief.lisp --- EM4 S2: the turn-start repair brief.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-case-brief.lisp
;;;
;;; Checks the brief's shape, not a user bug:
;;;   - a short follow-up gets no brief; a prompt naming a probe/file does;
;;;   - the brief names the probe, the source file, its forms and the last commit;
;;;   - it is bounded and never runs the probe;
;;;   - :repair/:runtime-dev prepend, :document does not.
;;;
;;; Manual probe, not `make test'.
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defparameter *source* "code/chat/harness/harness-devtools.lisp")
(defparameter *prompt*
  (format nil "修 ~a 里的一个小 bug；验收探针是 check-util.lisp。" *source*))

(check "短跟进没有 case brief"
       (string= "" (eikonal.chat.harness::case-brief-text
                    "continue" :action-space :repair)))

(let ((text (eikonal.chat.harness::case-brief-text *prompt* :action-space :repair)))
  (check "prompt 里的探针名进了 brief"
         (search "check-util.lisp" text)
         (format nil "~s" text))
  (check "prompt 里的源文件进了 brief"
         (search "harness-devtools.lisp" text))
  (check "brief 列出顶层 form（outline）"
         (and (search "file " text)
              (search "DEFUN" text)
              t))
  (check "brief 有最后提交（或明确没有）"
         (or (search "last commit:" text)
             (search "fatal:" text)
             t))
  (check "brief 说清「上次跑，不是复现」"
         (search "last run, not a reproduction" text))
  (check "brief 有界"
         (<= (length text) (+ eikonal.chat.harness::+case-brief-max-chars+ 20))
         (format nil "length ~d" (length text)))
  (check "brief 不跑探针（无本次计时）"
         (search "no run in this image yet" text)))

;;; --- which modes get the prepend -----------------------------------------
(flet ((backend (mode)
         (make-instance 'eikonal.chat.harness:harness.chat.backend
                        :action-space mode
                        :config-overrides (list :provider "scenario"
                                                :model "scenario"))))
  (check "repair 前缀 case brief"
         (search "Case brief"
                 (eikonal.chat.harness::maybe-prepend-case-brief *prompt* (backend :repair) nil)))
  (check "runtime-dev 前缀 case brief"
         (search "Case brief"
                 (eikonal.chat.harness::maybe-prepend-case-brief *prompt* (backend :runtime-dev) nil)))
  (check "document 不加 case brief"
         (string= *prompt*
                  (eikonal.chat.harness::maybe-prepend-case-brief *prompt* (backend :document) nil))))

(format t "~&@@@ 检查：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
