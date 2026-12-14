;;; check-structure.lisp --- eikonal dependency-closure probe（手动，不是门禁）
;;;
;;;   sbcl --non-interactive --load dev/probes/check-structure.lisp
;;;
;;; This is deliberately *not* the workspace gate.  It proves only what the
;;; editor itself needs:
;;;
;;;   1. eikonal.editor builds from the local checkouts;
;;;   2. eikonal.chat.harness loads the harness systems it names, not the
;;;      whole eikonal.harness umbrella;
;;;   3. the editor core loads eikonal.eikon + package runtime but no
;;;      content subsystems (math/image/markdown) or harness umbrella;
;;;   4. the document protocol still projects an empty buffer.
;;;
;;; The full harness core/host umbrellas belong to dev/check-workspace.lisp,
;;; run by anything automatic.  Keeping the scopes apart means a
;;; work-in-progress harness system cannot block an editor change.
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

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
  (asdf:load-system "eikonal.chat.harness")
  (asdf:load-system "eikonal.eikon"))

(check "document protocol system is loaded" (loaded-p "eikonal.document"))
(let ((node-count (find-symbol "DOCUMENT-NODE-COUNT" "EIKONAL.DOCUMENT"))
      (plain-text (find-symbol "DOCUMENT-PLAIN-TEXT" "EIKONAL.DOCUMENT"))
      (make-buffer (find-symbol "MAKE-EMPTY-TEXT-BUFFER" "EIKONAL.BUFFER")))
  (check "an empty buffer projects to an empty document"
         (let ((buffer (and make-buffer (funcall make-buffer))))
           (and node-count plain-text buffer
                (eql 0 (funcall node-count buffer))
                (string= "" (funcall plain-text buffer))))))

(check "turn API is loaded" (loaded-p "eikonal.harness.boot.turn"))
(check "minimal profile tree is loaded" (loaded-p "eikonal.harness.boot.minimal"))
(check "editor image does not load the harness core umbrella"
       (not (loaded-p "eikonal.harness")))
(check "editor image does not load the harness host umbrella"
       (not (loaded-p "eikonal.harness.host")))
(check "chat backend registered"
       (not (null (find-symbol "FIND-CHAT-BACKEND" "EIKONAL.CHAT")))
       (and (find-symbol "FIND-CHAT-BACKEND" "EIKONAL.CHAT")
            (funcall (find-symbol "FIND-CHAT-BACKEND" "EIKONAL.CHAT") "harness")))

;;; UD3: the document stack and package manager are part of the mandatory
;;; core; content subsystems remain optional.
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

(check "eikonal package manager is part of the core"
       (loaded-p "eikonal.package"))
(check "eikonal.eikon document stack is part of the core"
       (loaded-p "eikonal.eikon"))
(dolist (name '("eikonal.math" "eikonal.image"
                "eikonal.markdown" "eikonal.sketch"))
  (check (format nil "editor image does not load ~a" name)
         (not (loaded-p name))))

;;; HX1: hyperlink is a core component, not an optional runtime package.  The
;;; package is built with the editor and the old eikonal.link package is gone.
(check "hyperlink is part of the editor core"
       (loaded-p "eikonal.editor.base"))
(check "hyperlink package exists"
       (not (null (find-package "EIKONAL.HYPERLINK"))))
(check "old link package is absent from the core image"
       (null (find-package "EIKONAL.LINK")))
(check "eikon package is part of the core image"
       (not (null (find-package "EIKONAL.EIKON"))))
(check "core registers the .eikon document format"
       (and (eikonal.base:document-file-p #p"/tmp/x.eikon")
            (null (eikonal.base:document-file-p #p"/tmp/x.eik"))))

;;; 包系统现在是 core 的一部分；启动路径仍用 FIND-PACKAGE 兜底，EIKONAL_PACKAGES=0
;;; 时跳过自动加载（见 GUI 的 RUN-PACKAGE-STARTUP）。
(check "package startup hook is available"
       (and (find-symbol "RUN-PACKAGE-STARTUP" "EIKONAL.EDITOR.BASE")
            (find-package "EIKONAL.PACKAGE")))

(format t "~&@@@ 检查 ~d 项，失败 ~d 项~%" *checks* *failures*)
(if (zerop *failures*)
    (format t "~&@@@ STRUCTURE-OK~%")
    (progn (format t "~&@@@ STRUCTURE-FAILED~%") (uiop:quit 1)))
(uiop:quit 0)
