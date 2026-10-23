;;; Build (and optionally launch) eikonal on the local CLIM checkout.
;;;
;;; The core editor is language-neutral: it never loads a syntax analyzer, and
;;; language support enters only through EIKONAL.EXTENSIONS.ASD.  This
;;; script builds and loads the core; set EIKONAL_EXTENSIONS=1 to load
;;; the extensions as well, and EIKONAL_RUN=1 to open the frame.
;;;
;;; Compiled files are redirected into the workspace by DEV/BOOTSTRAP.LISP
;;; (the sandbox forbids writes outside it, ASDF would otherwise use
;;; ~/.cache/common-lisp); that file also loads quicklisp and registers the
;;; workspace as a source tree.
(cl:in-package #:cl-user)
;; This script is meant to run in CL-USER: the package-local nicknames the
;; editor's own code uses do not exist here, so symbols are written in full.

(load (merge-pathnames "dev/bootstrap.lisp" *load-truename*))

(format t "~&=== 核心依赖（语言中立）解析结果 ===~%")
(dolist (name '("eikonal.clim" "eikonal.clim.core" "eikonal.cluffer" "eikonal.text.editing"
                "eikonal.document" "eikonal.syntax.fundamental" "eikonal.editor"))
  (let ((system (asdf:find-system name nil)))
    (format t "  ~a -> ~a~%" name
            (if system (asdf:system-source-directory system) :NOT-FOUND))))

;;; Extensions are not part of the core and are loaded only on explicit demand
;;; (see EIKONAL.EXTENSIONS.ASD).  The default build has no syntax analyzer and
;;; no language-specific command; right now there is no default extension
;;; either, since the Common Lisp support was removed from the tree.
(format t "~&=== 扩展（默认不加载）===~%")
(dolist (name '("eikonal.extensions"
                "eikonal.api"
                "eikonal.math"
                "eikonal.rich-text"
                "eikonal.image"
                "eikonal.markdown"
                ;; 聊天框的模型后端（同进程接隔壁的 harness）也在这一档：它要拉进 harness 的
                ;; 一大批系统，只有要真连模型时才加载 —— (asdf:load-system "eikonal.chat.harness")。
                "eikonal.chat.harness"))
  (let ((system (asdf:find-system name nil)))
    (format t "  ~a -> ~a~%" name
            (if system (asdf:system-source-directory system) :NOT-FOUND))))

(handler-bind ((warning #'muffle-warning))
  (handler-case
      (progn
        (ql:quickload "eikonal.editor" :silent t)
        (format t "~&=== BUILD-OK ===~%"))
    (error (c)
      (format t "~&=== BUILD-FAILED: ~a ===~%" c)
      (uiop:quit 2))))

;;; Assert that the core really did not drag any extension in: extensions are
;;; always loaded explicitly.
(let ((leaked (loop for name in '("eikonal.extensions" "eikonal.api"
                                  "eikonal.math" "eikonal.rich-text"
                                  "eikonal.image" "eikonal.markdown"
                                  "eikonal.chat.harness")
                    for system = (asdf:find-system name nil)
                    when (and system (asdf:component-loaded-p system))
                      collect name)))
  (if leaked
      (format t "~&=== CORE-LEAKS-EXTENSION: ~a ===~%" leaked)
      (format t "~&=== CORE-IS-LANGUAGE-NEUTRAL ===~%")))

;;; The fold-row summary **provider** used to be loaded here (the local model in
;;; ~/.qwen, see code/chat/qwen/).  Removed on 2026-10-13 at the user's request,
;;; whole system included.  The summary layer itself stays (code/chat/summary.lisp)
;;; and is provider-agnostic: with no provider registered a fold row draws the
;;; local preview (the first non-blank line), so nothing here has to be set up.

(when (uiop:getenv "EIKONAL_EXTENSIONS")
  (handler-bind ((warning #'muffle-warning))
    (handler-case
        (progn
          (ql:quickload "eikonal.extensions" :silent t)
          (format t "~&=== EXTENSIONS-LOADED ===~%"))
      (error (c)
        (format t "~&=== EXTENSIONS-FAILED: ~a ===~%" c)
        (uiop:quit 5)))))

;;; The model backend is the other opt-in: EIKONAL_CHAT=1 loads the harness backend
;;; (the same-process bridge to the checkout next door), and
;;; EIKONAL_CHAT_PROFILE=minimal|standard picks which tree it boots - the default
;;; is standard, harness's "standard mode" (file editing, shell, search, skills,
;;; plan, goal, and the goal-round-driver that auto-continues after a turn);
;;; minimal is the one-tool tree, for plain question-and-answer, which never
;;; continues on its own.  The profile is read when the backend is made, i.e.
;;; while loading the system, so the variable has to be set before this block
;;; runs - which is why it is a run.sh environment variable and not a REPL call.
;;;
;;; Loading it here (rather than asking everyone to paste the two forms from
;;; README) also means EIKONAL_CHAT=1 **without** EIKONAL_RUN=1 is a usable
;;; check on its own: it prints which profile the registered backend got.
;;; It stays after the CORE-IS-LANGUAGE-NEUTRAL assertion above on purpose -
;;; the core must still build without it.
(let ((chat (uiop:getenv "EIKONAL_CHAT")))
  (when (and chat (plusp (length chat)) (not (string-equal chat "0")))
    (handler-bind ((warning #'muffle-warning))
      (handler-case
          (progn
            (ql:quickload "eikonal.chat.harness" :silent t)
            (let* ((backend (eikonal.chat:find-chat-backend "harness"))
                   ;; Look the reader up **at run time**: this file is LOADed as
                   ;; source, and EIKONAL.CHAT.HARNESS only came into existence on
                   ;; the line above - writing `eikonal.chat.harness:...` here is a
                   ;; read-time "Package EIKONAL.CHAT.HARNESS does not exist".
                   (profile (and backend
                                 (let ((reader (find-symbol "HARNESS.CHAT.BACKEND.PROFILE"
                                                            "EIKONAL.CHAT.HARNESS")))
                                   (and reader (fboundp reader) (funcall reader backend))))))
              (format t "~&=== CHAT-BACKEND-LOADED: ~a (~a) ===~%"
                      (if backend (eikonal.chat:chat-backend-name backend) :unregistered)
                      (or profile :unknown))))
        (error (c)
          (format t "~&=== CHAT-BACKEND-FAILED: ~a ===~%" c)
          (uiop:quit 6))))))

;;; Only open a window when asked, so the build can be validated on its own.
;;; The VALUE decides, not whether the variable is set: RUN.SH exports
;;; EIKONAL_RUN=0 for "build and load check only", and a test of "is it set at
;;; all" would launch the frame for that too.  Anything but 1 validates only.
(unless (equal "1" (uiop:getenv "EIKONAL_RUN"))
  (format t "~&=== (set EIKONAL_RUN=1 to launch the frame) ===~%")
  (uiop:quit 0))

(format t "~&=== 启动 eikonal，窗口应出现在 DISPLAY=~a~%"
        (or (uiop:getenv "DISPLAY") "?"))
(finish-output)

;;; The editor runs its command loop in a separate thread; an unhandled error
;;; there used to kill the image without printing anything, which made
;;; debugging impossible.  Log every unhandled condition with a backtrace and
;;; flush before giving up.  The debugger hook itself is SBCL-specific; the
;;; thread name and backtrace now go through bordeaux-threads / trivial-backtrace.
#+sbcl
(setf sb-ext:*invoke-debugger-hook*
      (lambda (condition hook)
        (declare (ignore hook))
        (ignore-errors
         (format *error-output*
                 "~&!!! UNHANDLED ~a in thread ~a~%   ~a~%"
                 (type-of condition)
                 (bt:thread-name (bt:current-thread))
                 condition)
         (trivial-backtrace:print-backtrace-to-stream *error-output*)
         (finish-output *error-output*))
        (uiop:quit 3)))

(handler-case (eikonal.editor.base:eikonal)
  (error (c)
    (ignore-errors
     (format *error-output* "~&!!! UNHANDLED (outer) ~a~%   ~a~%" (type-of c) c)
     (trivial-backtrace:print-backtrace-to-stream *error-output*)
     (finish-output *error-output*))
    (uiop:quit 4)))
