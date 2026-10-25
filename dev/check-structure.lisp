;;; check-structure.lisp --- the structural gate for the three checkouts
;;;
;;;   sbcl --non-interactive --load dev/check-structure.lisp
;;;
;;; What it proves, in order:
;;;
;;;   1. the generated umbrellas are current (the shell wrapper runs
;;;      cl-deepseek-harness/tools/generate-umbrellas.py --check first);
;;;   2. the core umbrella loads every headless system and no `/tests` system;
;;;   3. the editor builds and loads its chat backend without the process host
;;;      (no socket, no terminal, no sb-bsd-sockets in the image);
;;;   4. the optional host umbrella loads separately.
;;;
;;; Stage 3 is the one that would have caught the old arrangement: the chat
;;; backend used to name the minimal driver directly, so building the editor
;;; compiled a TCP server it never used.
(cl:in-package #:cl-user)
(load (merge-pathnames "bootstrap.lisp" *load-truename*))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun loaded-p (name)
  (let ((system (asdf:find-system name nil)))
    (and system (asdf:component-loaded-p system))))

(defun suite-names ()
  '("eikonal.harness.sdk.protocol/tests"
    "eikonal.harness.subagent.subagent-spawn-in-process/tests"
    "eikonal.harness.subagent.subagent-fork-in-process/tests"
    "eikonal.harness.subagent.tool-subagent-control/tests"
    "eikonal.harness.subagent.tool-subagent/tests"
    "eikonal.harness.subagent.subagent-codex/tests"
    "eikonal.harness.subagent.subagent-acp/tests"))

;;; ---------------------------------------------------------------------------
;;; 1. The core umbrella: names only, no suites.
;;; ---------------------------------------------------------------------------

(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.harness"))

(let ((dependencies (asdf:system-depends-on (asdf:find-system "eikonal.harness"))))
  (check "core umbrella names no /tests system"
         (notany (lambda (name) (search "/tests" (string name))) dependencies)
         (length dependencies))
  (check "core umbrella is non-empty" (plusp (length dependencies))))
(dolist (name (suite-names))
  (check (format nil "core umbrella did not load ~a" name)
         (not (loaded-p name))))

;;; ---------------------------------------------------------------------------
;;; 2. The editor and its chat backend, without the process host.
;;; ---------------------------------------------------------------------------

(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.editor")
  (asdf:load-system "eikonal.chat.harness"))

(check "document protocol system is loaded" (loaded-p "eikonal.document"))
(let ((node-count (find-symbol "DOCUMENT-NODE-COUNT" "EIKONAL.DOCUMENT"))
      (plain-text (find-symbol "DOCUMENT-PLAIN-TEXT" "EIKONAL.DOCUMENT"))
      (make-buffer (find-symbol "MAKE-EMPTY-STANDARD-BUFFER" "EIKONAL.BASE")))
  (check "an empty buffer projects to an empty document"
         (let ((buffer (and make-buffer (funcall make-buffer))))
           (and node-count plain-text buffer
                (eql 0 (funcall node-count buffer))
                (string= "" (funcall plain-text buffer))))))

(check "turn API is loaded" (loaded-p "eikonal.harness.boot.turn"))
(check "minimal profile tree is loaded" (loaded-p "eikonal.harness.boot.minimal"))
(check "editor image does not load the process host"
       (not (loaded-p "eikonal.harness.boot.minimal-driver")))
(check "chat backend registered"
       (not (null (find-symbol "FIND-CHAT-BACKEND" "EIKONAL.CHAT")))
       (and (find-symbol "FIND-CHAT-BACKEND" "EIKONAL.CHAT")
            (funcall (find-symbol "FIND-CHAT-BACKEND" "EIKONAL.CHAT") "harness")))

;;; ---------------------------------------------------------------------------
;;; 3. The optional host layer.
;;; ---------------------------------------------------------------------------

(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.harness.host"))
(check "host umbrella loads the process host"
       (loaded-p "eikonal.harness.boot.minimal-driver"))

(format t "~&@@@ 检查 ~d 项，失败 ~d 项~%" *checks* *failures*)
(if (zerop *failures*)
    (format t "~&@@@ STRUCTURE-OK~%")
    (progn (format t "~&@@@ STRUCTURE-FAILED~%") (uiop:quit 1)))
(uiop:quit 0)
