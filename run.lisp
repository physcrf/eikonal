;;; Build (and optionally launch) eikonal on the local CLIM checkout.
;;;
;;; The core editor is language-neutral: it never loads a syntax analyzer, and
;;; language support enters only through packages (the runtime loader keeps its
;;; historical system name EIKONAL.PACKAGE.RUNTIME).  This script builds and loads the
;;; core; set EIKONAL_PACKAGES=1 to load the runtime and package manager as well,
;;; and EIKONAL_RUN=1 to open the frame.
;;;
;;; Compiled files are redirected into the workspace by DEV/BOOTSTRAP.LISP
;;; (the sandbox forbids writes outside it, ASDF would otherwise use
;;; ~/.cache/common-lisp); that file also loads quicklisp and registers the
;;; workspace as a source tree.
;;;
;;; EIKONAL_LAUNCH_CORE=1 means run.sh already restored the dumped core and
;;; checked it with IMAGE-STATUS; the full bootstrap scan is skipped.  The old
;;; EIKONAL_CORE check stays for `sbcl --core ... --load run.lisp` probes.
(cl:in-package #:cl-user)
;; 崩溃记录：debugger hook 的落盘实现单独一个文件，bootstrap 之前就能加载（只依赖
;; CL + SB-DEBUG）。终端会滚、会话一关就没了，见 dev/crash-log.lisp 的头注释。
(load (merge-pathnames "dev/crash-log.lisp" *load-truename*))
;; This script is meant to run in CL-USER: the package-local nicknames the
;; editor's own code uses do not exist here, so symbols are written in full.

(let* ((launch (sb-ext:posix-getenv "EIKONAL_LAUNCH_CORE"))
       (core (and (not launch) (sb-ext:posix-getenv "EIKONAL_CORE"))))
  ;; EIKONAL_LAUNCH_CORE 由 run.sh 明确置 1/0（0 = core 预检失败、回退源码）；
  ;; 没有它时保留手工 `EIKONAL_CORE=path sbcl --core … --load run.lisp` 的老用法。
  (unless (or (equal launch "1")
              (and (not launch) core
                   (plusp (length core)) (not (string= core "0"))))
    (load (merge-pathnames "dev/bootstrap.lisp" *load-truename*))))

(format t "~&=== 核心依赖（语言中立）解析结果 ===~%")
(dolist (name '("eikonal.clim" "eikonal.clim.core" "eikonal.conditions"
                "eikonal.text.editing" "eikonal.fold" "eikonal.document"
                "eikonal.rich-text" "eikonal.editor"))
  (let ((system (asdf:find-system name nil)))
    (format t "  ~a -> ~a~%" name
            (if system (asdf:system-source-directory system) :NOT-FOUND))))

;;; Systems shipped in this checkout that load on demand rather than as part of
;;; the core build.  Installable eikonal.* packages are a separate layer: the
;;; package runtime discovers and loads them below, and the summary after
;;; PACKAGES-STARTUP lists exactly what it loaded (name / version / directory).
(format t "~&=== 仓库内系统（随 checkout 提供；按需加载）===~%")
(dolist (entry '(("eikonal.package" . "包系统（归档/依赖/运行时）")
                 ("eikonal.api" . "包公共 API")
                 ;; The chat model backend (same-process bridge to the harness
                 ;; next door) also lives here: it pulls in a big part of harness,
                 ;; so load it only when actually talking to a model.
                 ("eikonal.chat.harness" . "聊天后端，EIKONAL_CHAT=1 时加载")))
  (destructuring-bind (name . label) entry
    (let ((system (asdf:find-system name nil)))
      (format t "  ~a -> ~a  ; ~a~%" name
              (if system (asdf:system-source-directory system) :NOT-FOUND)
              label))))

;;;; Build warning report: the old code muffled every warning, so BUILD-OK did
;;;; not mean the compiler was happy.  Count them instead, keep the normal build
;;;; output clean, and print a summary + a machine-readable details file.
;;;;
;;;; QL:QUICKLOAD's :SILENT path goes through CALL-WITH-QUIET-COMPILATION, whose
;;;; own HANDLER-BIND ((WARNING #'MUFFLE-WARNING)) runs inside ours and wins.
;;;; The three QUICKLOAD calls below pass :VERBOSE T to skip that path; :SILENT
;;;; still silences stdout and the compile chatter.
(defvar *run-warning-total* 0)
(defvar *run-warning-own* 0)
(defvar *run-warning-types* (make-hash-table :test #'equal))
(defvar *run-warning-own-sources* (make-hash-table :test #'equal))
(setf *run-warning-total* 0
      *run-warning-own* 0)
(clrhash *run-warning-types*)
(clrhash *run-warning-own-sources*)

(defun %run-own-source-p (path)
  "True for a compile-time warning from eikonal's own code/ tree."
  (let ((name (and path (namestring path))))
    (and name
         (search "/eikonal/code/" name)
         (not (search "/eikonal.clim/" name))
         (not (search "/eikonal.harness/" name))
         (equal "lisp" (pathname-type (pathname name))))))

(defun %run-note-warning (condition)
  (incf *run-warning-total*)
  (let ((type (symbol-name (type-of condition)))
        (path (or *compile-file-truename* *compile-file-pathname*)))
    (incf (gethash type *run-warning-types* 0))
    (when (%run-own-source-p path)
      (incf *run-warning-own*)
      (incf (gethash (namestring path) *run-warning-own-sources* 0))))
  (muffle-warning condition))

(defun %run-report-warnings ()
  (format t "~&=== BUILD-WARNINGS: ~d own compile ===~%" *run-warning-own*)
  (when (plusp *run-warning-own*)
    (format t "  all warnings this run: ~d (load redefinitions included)~%"
            *run-warning-total*)
    (format t "  by type: ~{~a~^, ~}~%"
            (loop for type being the hash-keys of *run-warning-types*
                    using (hash-value count)
                  collect (format nil "~a ~d" type count))))
  (when (plusp *run-warning-own*)
    (let ((path (merge-pathnames "_eikonal-fasl/build-warnings.sexp"
                                 (uiop:pathname-directory-pathname *load-truename*))))
      (ignore-errors
        (with-open-file (out path :direction :output :if-exists :supersede
                                  :if-does-not-exist :create)
          (format out "(:total ~d :own ~d~% :by-type (~{~s~^ ~})~% :sources (~{~s~^ ~}))~%"
                  *run-warning-total* *run-warning-own*
                  (loop for type being the hash-keys of *run-warning-types*
                          using (hash-value count)
                        collect (cons type count))
                  (loop for source being the hash-keys of *run-warning-own-sources*
                          using (hash-value count)
                        collect (cons source count)))))
      (format t "  details: ~a~%" path))))

(handler-bind ((warning #'%run-note-warning))
  (handler-case
      (progn
        (ql:quickload "eikonal.editor" :silent t :verbose t)
        ;; UD3：eikonal.eikon 文档栈是 core 必载；它把 eikonal.api /
        ;; eikonal.package 带进 core 闭包。内容子系统不在这里加载。
        (ql:quickload "eikonal.eikon" :silent t :verbose t)
        ;; LD1.4：严格模式只在显式要求时打开（run.sh --strict / EIKONAL_STRICT=1），
        ;; 默认 NIL 保留每个按键的 O(1) 路径。包在 quickload 之前还没建立，所以
        ;; 这里用 find-symbol 在运行时查，不能在读这个顶层形式时写 eikonal.document:。
        (when (member (uiop:getenv "EIKONAL_STRICT")
                      '("1" "true" "yes")
                      :test #'string-equal)
          (let ((package (find-package "EIKONAL.DOCUMENT")))
            (when package
              (setf (symbol-value (find-symbol "*EIKONAL-STRICT*" package)) t
                    (symbol-value (find-symbol "*STRICT-DOCUMENT-TRANSACTIONS*"
                                               package))
                    t)))
          (format t "=== STRICT：document 不变量 + 严格事务已打开 ===~%"))
        (format t "~&=== BUILD-OK ===~%"))
    (error (c)
      (format t "~&=== BUILD-FAILED: ~a ===~%" c)
      ;; 部分 fasl 缓存（构建被中断，或两个 build 抢写 _eikonal-fasl）会让
      ;; eikonal.clim 的 SDL FFI class 缺失，表现为 rect.lisp 编译时报
      ;; no class named EIKONAL.CLIM.SDL3.FFI:SDL-POINT（旧缓存也可能是
      ;; EIKONAL.SDL2.FFI:SDL-POINT）。清掉缓存重跑即可，源码没问题。
      (when (or (search "EIKONAL.CLIM.SDL3.FFI" (princ-to-string c))
                (search "EIKONAL.SDL2.FFI" (princ-to-string c)))
        (format t "=== 提示：可能是部分 fasl 缓存损坏；删 _eikonal-fasl（保留 .keep）后重跑 ./run.sh ===~%"))
      (uiop:quit 2))))

;;; Assert that the core really did not drag any package in: packages are
;;; always loaded explicitly.
(let ((leaked (loop for name in '("eikonal.math"
                                  "eikonal.image" "eikonal.markdown"
                                  "eikonal.chat.harness")
                    for system = (asdf:find-system name nil)
                    when (and system (asdf:component-loaded-p system))
                      collect name)))
  (if leaked
      (format t "~&=== CORE-LEAKS-EXTENSION: ~a ===~%" leaked)
      (format t "~&=== CORE-IS-LANGUAGE-NEUTRAL ===~%")))

;;; UD3：应用入口默认加载内容子系统（eikonal.math / image / sketch 与
;;; generic/book 样式）；core 必载入口不加载它们。开关默认开，关掉用
;;; EIKONAL_CONTENT=0 或 ./run.sh --no-content。image 加载即带 sketch。
(let ((content (uiop:getenv "EIKONAL_CONTENT")))
  (unless (and content
               (member (string-downcase content)
                       '("0" "no" "off" "false") :test #'string=))
    (handler-bind ((warning #'%run-note-warning))
      (handler-case
          (progn
            (dolist (system '("eikonal.eikon.generic"
                              "eikonal.eikon.book"
                              "eikonal.math"
                              "eikonal.image"))
              (ql:quickload system :silent t :verbose t)))
        (error (c)
          (format t "~&=== CONTENT-FAILED: ~a ===~%" c)
          (uiop:quit 7))))))

;;; The fold-row summary **provider** used to be loaded here (the local model in
;;; ~/.qwen, see code/chat/qwen/).  Removed on 2026-10-13 at the user's request,
;;; whole system included.  The summary layer itself stays (code/chat/summary.lisp)
;;; and is provider-agnostic: with no provider registered a fold row draws the
;;; local preview (the first non-blank line), so nothing here has to be set up.

(let ((packages (uiop:getenv "EIKONAL_PACKAGES")))
  (when (and packages (plusp (length packages)) (not (string= packages "0")))
    (handler-bind ((warning #'%run-note-warning))
      (handler-case
          (progn
            (ql:quickload "eikonal.package" :silent t :verbose t))
          ;; Auto-load and the lock check happen in EIKONAL's RUN-PACKAGE-STARTUP,
          ;; after the init file.  Calling PACKAGE-STARTUP here first would make
          ;; EIKONAL_PACKAGE_AUTO_LOAD / config.lisp settings useless for this
          ;; launch (2026-11-16 review).
        (error (c)
          (format t "~&=== PACKAGES-FAILED: ~a ===~%" c)
          (uiop:quit 5))))))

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
    (handler-bind ((warning #'%run-note-warning))
      (handler-case
          (progn
            (ql:quickload "eikonal.chat.harness" :silent t :verbose t)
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
(%run-report-warnings)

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
;;; thread name now goes through bordeaux-threads.
;;;
;;; The backtrace printer must stay bounded.  TRIVIAL-BACKTRACE deliberately
;;; falls back to the unbounded SBCL debugger printer (*PRINT-LENGTH* and
;;; *PRINT-LEVEL* bound to NIL); a frame argument holding the page layout or a
;;; formula box tree then makes the crash handler pretty-print gigabytes and
;;; the image dies with HEAP-EXHAUSTED while trying to report the original
;;; condition (2026-12-16).  SB-DEBUG's own print-backtrace is bounded, and we
;;; additionally cap each frame's argument text.
;;;
;;; 2026-12-11: printing was not enough.  Two "editor exited while a turn was
;;; running" reports had no cause left anywhere — the terminal had scrolled and
;;; the chat store only kept "上一次回合在编辑器退出时被打断".  The same report
;;; now also lands in the state directory (dev/crash-log.lisp, one file per
;;; crash), so the next exit names its thread, condition and backtrace.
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
         (let ((sb-ext:*debug-print-variable-alist*
                 (list* (cons '*print-length* 12)
                        (cons '*print-level* 6)
                        (cons '*print-circle* t)
                        (cons '*print-pretty* nil)
                        sb-ext:*debug-print-variable-alist*)))
           (sb-debug:print-backtrace :stream *error-output* :count 80
                                     :argument-limit 4096))
         (finish-output *error-output*))
        (ignore-errors
          (eikonal.crash-log:write-crash-log
           condition
           :thread (ignore-errors (bt:thread-name (bt:current-thread)))
           :how "invoke-debugger-hook"))
        (uiop:quit 3)))

;; Cut 2：真实窗口里失败点上的 restart 由迷你缓冲问一句（审计默认 NIL，不弹）。
(setf eikonal.editor.base:*command-restart-chooser* :prompt)

;; 2026-12-14：外层从 HANDLER-CASE 换成 CALL-WITH-CRASH-REPORT（内部 HANDLER-BIND）。
;; HANDLER-CASE 是**先拆栈再跑 handler**，写进 crash-<unix>.log 的「栈」只剩 load 帧 ——
;; 启动崩溃 invalid number of arguments: 1 那次因此完全看不到落笔点，只能临时改这里
;; 重跑。现在 handler 在信号现场跑，终端和日志里都是真正出事的那一段。
(eikonal.crash-log:call-with-crash-report
 (lambda () (eikonal.editor.base:eikonal))
 :label "outer" :how "outer handler" :exit-code 4)
