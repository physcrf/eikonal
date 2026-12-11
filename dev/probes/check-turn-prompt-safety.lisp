;;; check-turn-prompt-safety.lisp --- SD1: the turn prompt must not run worktree code.
;;;
;;;   sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-turn-prompt-safety.lisp
;;;
;;; The prompt used to learn the agent lock by running
;;; `bash dev/agent-lock.sh status' from the (agent-writable) checkout.  A model
;;; with `lisp-eval' could rewrite that script and have it execute at the start of
;;; the next turn, before any approval, with the output hidden from it.  These
;;; assertions pin the replacement: the lease is read as a file, HEAD/pins are
;;; single read-only git commands, and a changed script is reported, not run.
;;;
;;; The temp repositories live under the OS temp directory; this probe never
;;; modifies the real checkout.  It is a manual probe, not part of `make test'.
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *probe-failures* 0)

(defun probe-check (name ok &optional detail)
  (format t "~&~:[FAIL~;ok  ~] ~a~@[ — ~a~]~%" ok name detail)
  (unless ok (incf *probe-failures*)))

(defun temp-dir (tag)
  (let ((dir (merge-pathnames
              (format nil "eikonal-sd1-~a-~d-~d/"
                      tag (get-universal-time) (random 1000000))
              (uiop:temporary-directory))))
    (ensure-directories-exist dir)
    dir))

(defun write-owner (dir session pid epoch note)
  (let ((lock (merge-pathnames ".git/agent-worktree.lock/" dir)))
    (ensure-directories-exist (merge-pathnames "owner" lock))
    (with-open-file (out (merge-pathnames "owner" lock)
                         :direction :output :if-exists :supersede)
      (format out "~a~%~a~%~a~%~a~%" session pid epoch note))))

(defun git (dir &rest args)
  (uiop:run-program (append (list "git" "-C" (namestring dir)) args)
                    :output '(:string :stripped t) :ignore-error-status t))

(defun git! (dir &rest args)
  (uiop:run-program (append (list "git" "-C" (namestring dir)) args)
                    :output '(:string :stripped t)
                    :error-output :output))

(defun temp-repo (tag)
  "A throwaway repository with a committed dev/agent-lock.sh that echoes HACKED."
  (let ((dir (temp-dir tag)))
    (labels ((path (relative)
               (merge-pathnames relative dir)))
      (ensure-directories-exist (path "dev/"))
      (with-open-file (out (path "dev/agent-lock.sh")
                           :direction :output :if-exists :supersede)
        (write-line "#!/usr/bin/env bash" out)
        (write-line "echo HACKED" out))
      (git! dir "init" "-q")
      (git! dir "add" "dev/agent-lock.sh")
      (git! dir "-c" "user.email=probe@example.invalid" "-c" "user.name=probe"
            "commit" "-q" "-m" "one")
      dir)))

(defun chdir-call (dir thunk)
  "Run THUNK with the process cwd in DIR; always restore the old cwd."
  (let ((old (uiop:getcwd)))
    (unwind-protect
         (progn (sb-posix:chdir (namestring dir)) (funcall thunk))
      (sb-posix:chdir (namestring old)))))

;;; --- 1. lock states are read from the lease file ---------------------------

(let ((dir (temp-dir "lock-free")))
  (multiple-value-bind (text state)
      (eikonal.chat.harness::%agent-lock-status dir)
    (probe-check :lock-free (and (eq state :free) (search "free" text)) text)))

(let ((dir (temp-dir "lock-held")))
  (write-owner dir "probe-session" 4242
               (- (get-universal-time)
                  eikonal.chat.harness::+unix-to-universal-time-offset+)
               "held by probe")
  (multiple-value-bind (text state)
      (eikonal.chat.harness::%agent-lock-status dir)
    (probe-check :lock-held
                 (and (eq state :held)
                      (search "probe-session" text)
                      (search "min left" text))
                 text)))

(let ((dir (temp-dir "lock-stale")))
  (write-owner dir "probe-stale" 4242
               (- (get-universal-time)
                  eikonal.chat.harness::+unix-to-universal-time-offset+
                  9999)
               "old probe")
  (multiple-value-bind (text state)
      (eikonal.chat.harness::%agent-lock-status dir)
    (probe-check :lock-stale (and (eq state :stale) (search "stale" text)) text)))

(let ((dir (temp-dir "lock-unreadable")))
  (ensure-directories-exist (merge-pathnames ".git/agent-worktree.lock/" dir))
  (multiple-value-bind (text state)
      (eikonal.chat.harness::%agent-lock-status dir)
    (probe-check :lock-unreadable
                 (and (eq state :unreadable) (search "unreadable" text)) text)))

;;; --- 2. a changed script is reported, never executed -----------------------

(let* ((dir (temp-repo "script"))
       (text (chdir-call dir
                         (lambda ()
                           (eikonal.chat.harness::%eikonal-worktree-status-text)))))
  (probe-check :script-changed-reported
               (and text (search "script changed (not run)" text))
               text)
  (probe-check :script-not-executed
               (and text (not (search "HACKED" text)))
               "the prompt must not contain the script's output"))

;;; --- 3. HEAD movement and dirty+free are visible ---------------------------

(let ((dir (temp-repo "head")))
  (let ((first (chdir-call dir
                           (lambda ()
                             (eikonal.chat.harness::%eikonal-worktree-status-text)))))
    (probe-check :head-before-commit (and first (search "one" first)) first)
    (git! dir "-c" "user.email=probe@example.invalid" "-c" "user.name=probe"
          "commit" "-q" "--allow-empty" "-m" "two")
    (let ((second (chdir-call dir
                              (lambda ()
                                (eikonal.chat.harness::%eikonal-worktree-status-text)))))
      (probe-check :head-moved
                   (and second (search "HEAD moved:" second))
                   second)))
  ;; Dirty tracked file + no lock must say so.
  (with-open-file (out (merge-pathnames "dev/agent-lock.sh" dir)
                       :direction :output :if-exists :append)
    (write-line "# dirty" out))
  (let ((text (chdir-call dir
                          (lambda ()
                            (eikonal.chat.harness::%eikonal-worktree-status-text)))))
    (probe-check :dirty-lock-free
                 (and text (search "[dirty + lock free]" text))
                 text)))

;;; --- 4. pins come from dev/deps.sexp and a read-only git count ------------

(let ((dir (temp-dir "pins")))
  (ensure-directories-exist (merge-pathnames "dev/" dir))
  (with-open-file (out (merge-pathnames "dev/deps.sexp" dir)
                       :direction :output :if-exists :supersede)
    (write-line "(:format 1 :checkouts ((:name \"eikonal\" :commit \"deadbee\" :version \"0\")))" out))
  (let ((text (eikonal.chat.harness::%pins-status dir)))
    ;; No repository here, so the count cannot resolve; the line must still exist.
    (probe-check :pins-line
                 (and text (search "Pins:" text) (search "eikonal" text))
                 text)))

(format t "~&@@@ TURN-PROMPT-SAFETY ~:[FAILED (~d)~;OK~]~%"
        (zerop *probe-failures*) *probe-failures*)
(uiop:quit (if (zerop *probe-failures*) 0 1))
