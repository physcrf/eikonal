;;; Build (and optionally launch) Second-Climacs on the local McCLIM checkout.
;;;
;;; The core editor is language-neutral: it never loads a syntax analyzer, and
;;; language support enters only through SECOND-CLIMACS-EXTENSIONS.ASD.  This
;;; script builds and loads the core; set SECOND_CLIMACS_EXTENSIONS=1 to load
;;; the extensions as well, and SECOND_CLIMACS_RUN=1 to open the frame.
;;;
;;; Compiled files are redirected into the workspace because the file sandbox
;;; forbids writes outside it (ASDF would otherwise use ~/.cache/common-lisp);
;;; the same applies to ASDF's user cache, which covers every dependency that
;;; is not matched by an explicit rule below.
(cl:in-package #:cl-user)
;; This script is meant to run in CL-USER: the package-local nicknames the
;; editor's own code uses do not exist here, so symbols are written in full.

(load (merge-pathnames "setup.lisp"
                       (merge-pathnames ".quicklisp/"
                                        (user-homedir-pathname))))

(defvar *workspace* #p"/home/crf/.quicklisp/local-projects/")
(defvar *fasl* (merge-pathnames "_second-climacs-fasl/" *workspace*))

(setf asdf:*user-cache* (merge-pathnames "user-cache/" *fasl*))
(asdf:initialize-output-translations
 `(:output-translations
   (,(merge-pathnames "**/*.*" *workspace*)
    ,(merge-pathnames "**/*.*" *fasl*))
   :inherit-configuration))
(asdf:initialize-source-registry
 `(:source-registry
   (:tree ,*workspace*)
   :inherit-configuration))

(format t "~&=== 核心依赖（语言中立）解析结果 ===~%")
(dolist (name '("eikonal.mcclim" "eikonal.clim.core" "eikonal.cluffer" "eikonal.text.editing"
                "eikonal.syntax.fundamental" "eikonal.clim"))
  (let ((system (asdf:find-system name nil)))
    (format t "  ~a -> ~a~%" name
            (if system (asdf:system-source-directory system) :NOT-FOUND))))

;;; 语言扩展不属于核心，只有收到明确指示才加载（见
;;; SECOND-CLIMACS-EXTENSIONS.ASD）。 默认构建出来的编辑器里没有语法分析器，
;;; 也没有任何语言专属的命令。
(format t "~&=== 语言扩展（默认不加载）===~%")
(dolist (name '("eikonal.syntax.common.lisp"
                "eikonal.clim.common.lisp.view"
                "eikonal.extensions"))
  (let ((system (asdf:find-system name nil)))
    (format t "  ~a -> ~a~%" name
            (if system (asdf:system-source-directory system) :NOT-FOUND))))

(handler-bind ((warning #'muffle-warning))
  (handler-case
      (progn
        (ql:quickload "eikonal.clim" :silent t)
        (format t "~&=== BUILD-OK ===~%"))
    (error (c)
      (format t "~&=== BUILD-FAILED: ~a ===~%" c)
      (uiop:quit 2))))

;;; 断言核心确实没有把任何语言扩展拉进来。
(if (asdf:component-loaded-p
     (asdf:find-system "eikonal.syntax.common.lisp"))
    (format t "~&=== CORE-LEAKS-EXTENSION ===~%")
    (format t "~&=== CORE-IS-LANGUAGE-NEUTRAL ===~%"))

(when (uiop:getenv "SECOND_CLIMACS_EXTENSIONS")
  (handler-bind ((warning #'muffle-warning))
    (handler-case
        (progn
          (ql:quickload "eikonal.extensions" :silent t)
          (format t "~&=== EXTENSIONS-LOADED ===~%"))
      (error (c)
        (format t "~&=== EXTENSIONS-FAILED: ~a ===~%" c)
        (uiop:quit 5)))))

;;; Only open a window when asked, so the build can be validated on its own.
(unless (uiop:getenv "SECOND_CLIMACS_RUN")
  (format t "~&=== (set SECOND_CLIMACS_RUN=1 to launch the frame) ===~%")
  (uiop:quit 0))

(format t "~&=== 启动 Second-Climacs，窗口应出现在 DISPLAY=~a~%"
        (or (uiop:getenv "DISPLAY") "?"))
(finish-output)

;;; The editor runs its command loop in a separate thread; an unhandled error
;;; there used to kill the image without printing anything, which made
;;; debugging impossible.  Log every unhandled condition with a backtrace and
;;; flush before giving up.
(setf sb-ext:*invoke-debugger-hook*
      (lambda (condition hook)
        (declare (ignore hook))
        (ignore-errors
         (format *error-output*
                 "~&!!! UNHANDLED ~a in thread ~a~%   ~a~%"
                 (type-of condition)
                 (sb-thread:thread-name sb-thread:*current-thread*)
                 condition)
         (sb-debug:print-backtrace :count 30 :stream *error-output*)
         (finish-output *error-output*))
        (uiop:quit 3)))

(handler-case (eikonal.clim.base:climacs)
  (error (c)
    (ignore-errors
     (format *error-output* "~&!!! UNHANDLED (outer) ~a~%   ~a~%" (type-of c) c)
     (sb-debug:print-backtrace :count 30 :stream *error-output*)
     (finish-output *error-output*))
    (uiop:quit 4)))
