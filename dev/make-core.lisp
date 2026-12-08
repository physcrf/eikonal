;;; make-core.lisp --- dump the editor systems into a reusable SBCL core.
;;;
;;; The core contains eikonal.editor (and its CLIM/chat dependencies) but no
;;; frame, no SDL window and no user config.  A child can start with
;;; `sbcl --core _eikonal-fasl/eikonal.core` and skip ASDF/compilation.
;;;
;;; Deliberately not dumped: EIKONAL.PACKAGE, installable packages, the chat
;;; harness backend, ~/.eikonal.d/config.lisp.  Source is still the truth; the
;;; core is a cache (see 2026-11-RP1-repl-image.md in documentation/archive/2026-11-archive-batch3.tar.gz, A3).
(cl:in-package #:cl-user)

(load (merge-pathnames "bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defparameter *core-path*
  (merge-pathnames "eikonal.core"
                   (merge-pathnames "_eikonal-fasl/" *checkout*)))

(ensure-directories-exist *core-path*)

;; A dumped image must not think the bootstrap marker is still set: audits load
;; dev/bootstrap.lisp inside the core to install their private EIKONAL_FASL_DIR.
(setf (symbol-value (find-symbol "*EIKONAL-BOOTSTRAP-LOADED*" :cl-user)) nil)
(format t "~&=== CORE-BUILD-OK ===~%")
(format t "~&metadata: ~a~%"
        (eikonal.editor.platform:write-core-metadata))
(format t "~&core: ~a~%" (namestring *core-path*))
(finish-output)

(sb-ext:save-lisp-and-die *core-path*
                           :executable nil
                           :save-runtime-options t
                           :compression nil)
