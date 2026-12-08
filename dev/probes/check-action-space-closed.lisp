;;; check-action-space-closed.lisp --- U4 manual probe (not part of make test).
;;;
;;;   sbcl --non-interactive --load dev/probes/check-action-space-closed.lisp
;;;
;;; U4: the action space is checked BEFORE execution, not only denied after
;;; creation:
;;;   - platform tools with no per-agent record fall back to the deployment
;;;     allow set (fail-closed), non-platform tools pass;
;;;   - late/platform-looking names are recognized syntactically;
;;;   - creation-time subset assertion is available (no registry -> skip);
;;;   - EIKONAL_AGENT_TRUST=guarded routes lisp-eval to a child, refuses batch,
;;;     hides auto-allow and the session grant; invalid values error.
;;;
;;; Exits 0 with `@@@ ACTION-SPACE-CLOSED-OK`, 1 otherwise.
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defparameter *state* (merge-pathnames "_eikonal-fasl/u4-probe-state/"
                                       (uiop:pathname-parent-directory-pathname
                                        (uiop:pathname-parent-directory-pathname
                                         (uiop:pathname-directory-pathname
                                          *load-truename*)))))
(ensure-directories-exist *state*)
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1"
      (uiop:getenv "EIKONAL_CORE") "0"
      (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*)
      (uiop:getenv "EIKONAL_AGENT_TRUST") "trusted")

(handler-bind ((warning #'muffle-warning))
  (ql:quickload (list "eikonal.editor" "eikonal.chat.harness") :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "~&@@@ 失败 ~a~@[  ~a~]~%" name detail))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun finish (tag)
  (format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
  (if (zerop *failures*)
      (progn (format t "~&@@@ ~a-OK~%" tag) (uiop:quit 0))
      (progn (format t "~&@@@ ~a-FAILED~%" tag) (uiop:quit 1))))

(defun harness-symbol (name)
  (find-symbol name "EIKONAL.CHAT.HARNESS"))

(defmacro hcall (name &rest args)
  `(funcall (symbol-function (harness-symbol ,name)) ,@args))

(defun allowed (mode)
  (hcall "ACTION-SPACE-ALLOWED-TOOLS" mode))

(defun platform-name-p (name)
  (hcall "%PLATFORM-TOOL-NAME-P" name))

(defun tool-allowed-p (agent name)
  (hcall "ACTION-SPACE-TOOL-ALLOWED-P" agent name))

;;; --- syntactic platform-name recognition (late registration is not an escape)
(check "U4 lisp-* is a platform name" (platform-name-p "lisp-eval"))
(check "U4 editor is a platform name" (platform-name-p "editor"))
(check "U4 editor-act is a platform name" (platform-name-p "editor-act"))
(check "U4 run-test is a platform name" (platform-name-p "run-test"))
(check "U4 bash is not a platform name" (not (platform-name-p "bash")))
(check "U4 read is not a platform name" (not (platform-name-p "read")))
(check "U4 write is not a platform name" (not (platform-name-p "write")))

;;; --- no per-agent record: fall back to the deployment allow set
(setf (symbol-value (harness-symbol "*ACTION-SPACE-GLOBAL*"))
      (list :mode :editor-act
            :allowed (allowed :editor-act)
            :registered (append (allowed :editor-act)
                                (list "lisp-eval" "run-test"))))
(check "U4 editor-act allows editor"
       (tool-allowed-p nil "editor"))
(check "U4 editor-act denies lisp-eval even without a record"
       (not (tool-allowed-p nil "lisp-eval")))
(check "U4 editor-act denies run-test"
       (not (tool-allowed-p nil "run-test")))
(check "U4 non-platform bash still passes"
       (tool-allowed-p nil "bash"))

;;; --- a per-agent record wins over the global set
(let ((agent (list :fake-agent)))
  (setf (gethash agent (symbol-value (harness-symbol "*AGENT-ACTION-SPACES*")))
        (list :mode :runtime-dev
              :allowed (allowed :runtime-dev)
              :registered (allowed :runtime-dev)))
  (check "U4 runtime-dev agent allows lisp-eval"
         (tool-allowed-p agent "lisp-eval"))
  (check "U4 runtime-dev agent allows lisp-load"
         (tool-allowed-p agent "lisp-load"))
  (check "U4 runtime-dev agent allows run-test"
         (tool-allowed-p agent "run-test"))
  (check "U4 runtime-dev agent denies an unlisted platform tool"
         (not (tool-allowed-p agent "lisp-not-registered")))
  (check "U4 runtime-dev agent still passes bash"
         (tool-allowed-p agent "bash")))

;;; --- the subset assertion is a no-op without a registry, and returns T
(check "U4 subset assertion without registry"
       (hcall "%ASSERT-ACTION-SPACE-CLOSED" nil :runtime-read
              (allowed :runtime-read)))

;;; --- the pre-execute gate itself: deny before the tool body runs
(defun fake-exec (name agent &optional arguments)
  (eikonal.harness.native.tools::%make-execution
   :call-id (list :call name)
   :name name
   :agent agent
   :arguments (or arguments eikonal.harness.util.json:+empty-object+)))

(let ((agent (list :gate-editor-act)))
  (setf (gethash agent (symbol-value (harness-symbol "*AGENT-ACTION-SPACES*")))
        (list :mode :editor-act
              :allowed (allowed :editor-act)
              :registered (allowed :editor-act)))
  (let ((row (hcall "%EDITOR-COMMAND-GATE"
                    (fake-exec "lisp-eval" agent)
                    (lambda () :next))))
    (check "U4 gate denies lisp-eval in editor-act"
           (eq (getf row :kind) :deny)
           (format nil "~s" row))
    (check "U4 gate deny reason names ACTION_SPACE_DENIED"
           (search "ACTION_SPACE_DENIED" (getf row :reason)))))
(let ((agent (list :gate-runtime-dev)))
  (setf (gethash agent (symbol-value (harness-symbol "*AGENT-ACTION-SPACES*")))
        (list :mode :runtime-dev
              :allowed (allowed :runtime-dev)
              :registered (allowed :runtime-dev)))
  ;; TRUSTED mode still asks at the gate; the approval answerer auto-grants
  ;; lisp-eval (2026-11-24 decision).  Simulate that grant, then the same call
  ;; must pass the gate.
  (hcall "GRANT-LIVE-WRITE" agent)
  (let ((row (hcall "%EDITOR-COMMAND-GATE"
                    (fake-exec "lisp-eval" agent)
                    (lambda () :next))))
    (check "U4 gate lets granted lisp-eval through in runtime-dev"
           (eq (getf row :kind) :allow)
           (format nil "~s" row)))
  (check "U4 gate lets non-platform bash through"
         (eq (hcall "%EDITOR-COMMAND-GATE"
                    (fake-exec "bash" agent)
                    (lambda () :next))
             :next)))

(setf (uiop:getenv "EIKONAL_AGENT_TRUST") "guarded")
(let ((agent (list :gate-guarded)))
  (setf (gethash agent (symbol-value (harness-symbol "*AGENT-ACTION-SPACES*")))
        (list :mode :runtime-dev
              :allowed (allowed :runtime-dev)
              :registered (allowed :runtime-dev)))
  (check "U4 guarded gate lets lisp-eval through (child route)"
         (eq (hcall "%EDITOR-COMMAND-GATE"
                    (fake-exec "lisp-eval" agent)
                    (lambda () :next))
             :next))
  (let ((row (hcall "%EDITOR-COMMAND-GATE"
                    (fake-exec "lisp-eval" agent (list "op" "batch"))
                    (lambda () :next))))
    (check "U4 guarded gate refuses eval-batch"
           (and (eq (getf row :kind) :deny)
                (search "GUARDED_EVAL_BATCH" (getf row :reason)))
           (format nil "~s" row)))
  (let ((row (hcall "%EDITOR-COMMAND-GATE"
                    (fake-exec "lisp-load" agent (list "op" "compile"))
                    (lambda () :next))))
    (check "U4 guarded gate asks for lisp-compile"
           (eq (getf row :kind) :ask)
           (format nil "~s" row))))
(setf (uiop:getenv "EIKONAL_AGENT_TRUST") "trusted")

;;; --- trust modes
(sb-posix:unsetenv "EIKONAL_AGENT_TRUST")
(check "U4 default trust is trusted"
       (eq (eikonal.editor.platform:platform-agent-trust) :trusted))
(check "U4 trusted is not guarded"
       (not (eikonal.editor.platform:platform-agent-guarded-p)))
(check "U4 trusted auto-allows lisp-eval"
       (hcall "AUTO-ALLOWED-LIVE-EVAL-TOOL-P" "lisp-eval"))

(setf (uiop:getenv "EIKONAL_AGENT_TRUST") "guarded")
(check "U4 guarded trust"
       (eikonal.editor.platform:platform-agent-guarded-p))
(check "U4 guarded hides auto-allow for lisp-eval"
       (not (hcall "AUTO-ALLOWED-LIVE-EVAL-TOOL-P" "lisp-eval")))
(check "U4 guarded hides auto-allow for load-file"
       (not (hcall "AUTO-ALLOWED-LIVE-EVAL-TOOL-P" "lisp-load-file")))

(setf (uiop:getenv "EIKONAL_AGENT_TRUST") "typo")
(check "U4 unknown trust value errors"
       (handler-case
           (progn (eikonal.editor.platform:platform-agent-trust) nil)
         (error () t)))

(setf (uiop:getenv "EIKONAL_AGENT_TRUST") "guarded")
(let* ((before (eikonal.editor.platform:platform-image-state))
       (row (eikonal.editor.platform:%platform-lisp-eval "(+ 40 2)" nil
                                                      :approval :none
                                                      :timeout 30))
       (after (eikonal.editor.platform:platform-image-state)))
  (check "U4 guarded eval is marked"
         (eq (getf row :guarded) t)
         (format nil "~s" (getf row :guarded)))
  (check "U4 guarded eval ok"
         (eq (getf row :status) :ok)
         (format nil "~s" (getf row :status)))
  (check "U4 guarded eval result 42"
         (equal (getf row :printed) "42")
         (format nil "~s" (getf row :printed)))
  (check "U4 guarded eval image is a child"
         (eq (getf (getf row :image) :profile) :child)
         (format nil "~s" (getf (getf row :image) :profile)))
  (check "U4 guarded eval does not mutate the live image"
         (= (getf before :mutation-generation)
            (getf after :mutation-generation)))
  (check "U4 guarded eval does not drift the live image"
         (eq (getf before :drift) (getf after :drift))))

(check "U4 guarded batch is refused"
       (handler-case
           (progn (eikonal.editor.platform:platform-lisp-eval-batch
                   (vector "(+ 1 2)") :approval :none)
                  nil)
         (error (condition)
           (search "GUARDED_EVAL_BATCH_REFUSED" (princ-to-string condition)))))

;;; --- restore for any later call in this image
(setf (uiop:getenv "EIKONAL_AGENT_TRUST") "trusted")

(finish "ACTION-SPACE-CLOSED")
