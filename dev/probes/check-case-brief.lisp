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
(defparameter *probe-root*
  (merge-pathnames (format nil "eikonal-case-brief-probe-~d-~d/"
                           (get-universal-time) (random 1000000))
                   (uiop:temporary-directory)))
(ensure-directories-exist *probe-root*)
(ensure-directories-exist (merge-pathnames "tmp/" *probe-root*))
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames "state/" *probe-root*))
      (uiop:getenv "XDG_CACHE_HOME")
      (namestring (merge-pathnames "cache/" *probe-root*))
      (uiop:getenv "TMPDIR")
      (namestring (merge-pathnames "tmp/" *probe-root*)))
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

;;; --- BL1.3：症状入口（未收口的票 + crash 头部）---------------------------
;;;
;;; 状态目录指到临时目录：CHAT-STATE-DIRECTORY 每次现读环境变量，所以先在真实目录
;;; 上验过「没有票就不出 brief」，再换到「有一张 open 票 + 一条 crash log」的现场。
(let ((dir (uiop:ensure-directory-pathname
            (format nil "/tmp/eikonal-case-brief-~d-~d/"
                    (get-universal-time) (random 100000))))
      (symptom "输入框好卡，打字掉帧。"))
  ;; 指走状态目录之后才开票：票落在 CHAT-STATE-DIRECTORY 下。
  (setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring dir))
  (let* ((ticket (eikonal.chat:make-bug-ticket :title "输入框卡顿"
                                               :symptom symptom
                                               :kind "perf"))
         (crash (merge-pathnames "crash-4006160001.log" dir)))
    (check "临时状态目录里有票文件"
           (and (probe-file (eikonal.chat:bug-ticket-pathname
                             (eikonal.chat:bug-ticket-id ticket)))
                t))
    (with-open-file (out crash :direction :output :if-exists :supersede
                               :external-format :utf-8)
      (format out "!!! UNHANDLED SIMPLE-ERROR~%time: 2026-12-13 22:40:00~%~
                   unix: 4006160001~%thread: main thread~%how: unhandled~%~
                   condition: 转录区刷新时卡住~%~%--- backtrace ---~%~%  0: (FOO)~%"))
    (let ((text (eikonal.chat.harness::case-brief-text symptom :action-space :repair)))
      (check "一句话症状也出 brief（有 open 票）"
             (plusp (length text))
             (format nil "length ~d" (length text)))
      (check "brief 里有那张 open 票"
             (and (search "open tickets" text)
                  (search (eikonal.chat:bug-ticket-id ticket) text)))
      (check "brief 里有 crash 头部（线程/条件/时间）"
             (and (search "latest crash crash-4006160001.log" text)
                  (search "condition: 转录区刷新时卡住" text)
                  (search "time: 2026-12-13 22:40:00" text)))
      (check "brief 不带 backtrace"
             (not (search "FOO)" text)))
      (check "brief 仍然有界"
             (<= (length text) (+ eikonal.chat.harness::+case-brief-max-chars+ 20))
             (format nil "length ~d" (length text))))
    (check ":bug-tickets provider 给出票行 + crash 行"
           (let* ((provider (eikonal.harness.native.context-provider:context-provider-find
                             :bug-tickets))
                  (text (and provider
                             (funcall
                              (eikonal.harness.native.context-provider:context-provider-collect
                               provider)
                              nil))))
             (and (search (eikonal.chat:bug-ticket-id ticket) text)
                  (search "crash crash-4006160001.log" text)
                  (search "转录区刷新时卡住" text)))
           (let ((provider (eikonal.harness.native.context-provider:context-provider-find
                            :bug-tickets)))
             (format nil "provider=~s text=~s" (not (null provider))
                     (and provider
                          (funcall
                           (eikonal.harness.native.context-provider:context-provider-collect
                            provider)
                           nil)))))
    (setf (uiop:getenv "EIKONAL_CASE_BRIEF") "0")
    (unwind-protect
         (check "EIKONAL_CASE_BRIEF=0 关掉整段"
                (string= "" (eikonal.chat.harness::case-brief-text
                             symptom :action-space :repair)))
      (setf (uiop:getenv "EIKONAL_CASE_BRIEF") "1"))
    ;; 票收口之后：只剩一条几天前的 crash log，不该让每个回合都带 brief。
    (eikonal.chat:bug-ticket-set-status ticket :closed)
    (check "没有 open 票时一句话不出 brief（旧 crash log 不算）"
           (string= "" (eikonal.chat.harness::case-brief-text
                        symptom :action-space :repair)))))

(format t "~&@@@ 检查：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
