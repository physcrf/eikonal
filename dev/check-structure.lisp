;;; check-structure.lisp --- the eikonal dependency-closure gate
;;;
;;;   sbcl --non-interactive --load dev/check-structure.lisp
;;;
;;; This is deliberately *not* the workspace gate.  It proves only what the
;;; editor itself needs:
;;;
;;;   1. eikonal.editor builds from the local checkouts;
;;;   2. eikonal.chat.harness loads the harness systems it names, not the
;;;      whole 186-system eikonal.harness umbrella;
;;;   3. the editor image has no process host (socket/terminal) and no
;;;      language/package runtime;
;;;   4. the document protocol still projects an empty buffer.
;;;
;;; The full harness core/host umbrellas belong to dev/check-workspace.lisp,
;;; run by `dev/check-all.sh --workspace`.  Keeping the scopes apart means a
;;; work-in-progress harness system cannot block an editor change.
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

;;; ---------------------------------------------------------------------------
;;; 1. The editor and its narrow chat backend.
;;; ---------------------------------------------------------------------------

;; EIKONAL.EDITOR.BASE must stay usable without the chat model: the text pane,
;; command tables and renderer do not need sessions/messages.
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.editor.base"))
(check "editor.base builds without the chat model"
       (not (loaded-p "eikonal.chat")))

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
(check "editor image does not load the harness core umbrella"
       (not (loaded-p "eikonal.harness")))
(check "editor image does not load the harness host umbrella"
       (not (loaded-p "eikonal.harness.host")))
(check "chat backend registered"
       (not (null (find-symbol "FIND-CHAT-BACKEND" "EIKONAL.CHAT")))
       (and (find-symbol "FIND-CHAT-BACKEND" "EIKONAL.CHAT")
            (funcall (find-symbol "FIND-CHAT-BACKEND" "EIKONAL.CHAT") "harness")))

;;; The core must stay language-neutral: no runtime package and no package
;;; manager in the editor image unless the caller asked for it.
(check "rich-text is part of the editor core"
       (loaded-p "eikonal.rich-text"))
(check "rich-text package exists"
       (not (null (find-package "EIKONAL.RICH-TEXT"))))
;; The fold mechanism is a core system: built with the editor, not an optional
;; runtime package.
(check "fold mechanism is part of the editor core"
       (loaded-p "eikonal.fold"))
(check "fold package exists"
       (not (null (find-package "EIKONAL.FOLD"))))

(dolist (name '("eikonal.package" "eikonal.math"
                "eikonal.image" "eikonal.markdown" "eikonal.link"
                "eikonal.eikon"))
  (check (format nil "editor image does not load ~a" name)
         (not (loaded-p name))))

;;; link is an optional package: the core does not load it and must not have its
;;; package. `eikonal.document:make-link` is only a compatibility entry point;
;;; the forwarding happens once the link package is loaded.
(check "link package is absent from the core image"
       (null (find-package "EIKONAL.LINK")))
(check "eikon package is absent from the core image"
       (null (find-package "EIKONAL.EIKON")))
(check "core registers no concrete document format"
       (and (null (eikonal.base:document-file-p #p"/tmp/x.eikon"))
            (null (eikonal.base:document-file-p #p"/tmp/x.eik"))))

;;; FIND-SYMBOL 的包参数是包指示符：包不存在时会报 PACKAGE-DOES-NOT-EXIST。启动路径
;;; 必须先 FIND-PACKAGE，否则核心镜像（没有包系统）一启动就崩。
(check "没有包系统时启动钩子不报错"
       (eikonal.editor.base::run-package-startup)
       (and (find-symbol "RUN-PACKAGE-STARTUP" "EIKONAL.EDITOR.BASE")
            (not (find-package "EIKONAL.PACKAGE"))))

(format t "~&@@@ 检查 ~d 项，失败 ~d 项~%" *checks* *failures*)
(if (zerop *failures*)
    (format t "~&@@@ STRUCTURE-OK~%")
    (progn (format t "~&@@@ STRUCTURE-FAILED~%") (uiop:quit 1)))
(uiop:quit 0)
