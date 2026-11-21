;;; EVAL-AGENT --- AI-facing compile diagnostics, introspection and sessions.
;;;
;;; DL1 follow-up: eval alone is not a Lisp development environment.  An agent
;;; that edits a file needs the compiler's warnings, the definitions the file
;;; contains, a way to ask the image about a symbol/macro/definition, and a
;;; package/context that survives one-shot client calls.  This file is that
;;; surface; EVAL-SOCKET exposes it over the local socket.
;;;
;;; Everything here is read-mostly.  COMPILE-FILE may load the fasl when the
;;; caller asks for it; introspection never evaluates the user's forms except
;;; MACROEXPAND (which only expands, it does not run the expansion).
(cl:in-package #:eikonal.editor.base)

(require :sb-introspect)

;;; ---------------------------------------------------------------------------
;;; Sessions: the package/context that survives a one-shot client call
;;; ---------------------------------------------------------------------------

(defparameter *eval-session-history-limit* 50
  "How many eval entries each session keeps.")

(defstruct (eval-session (:constructor make-eval-session (name)))
  (name "default" :type string)
  (package nil)
  (history '())
  (created (get-universal-time) :type integer)
  (updated (get-universal-time) :type integer))

(defvar *eval-sessions* (make-hash-table :test #'equal)
  "session name -> EVAL-SESSION.")
(defvar *eval-session-lock* (eikonal.clim.sys:make-lock "eikonal eval sessions")
  "Guards *EVAL-SESSIONS* and each session's history.")

(defun find-eval-session (name &key (create t))
  "The session called NAME (created on demand unless CREATE is NIL)."
  (when (and name (plusp (length name)))
    (eikonal.clim.sys:with-lock-held (*eval-session-lock*)
      (or (gethash name *eval-sessions*)
          (when create
            (setf (gethash name *eval-sessions*)
                  (make-eval-session name)))))))

(defun eval-session-package-name (name)
  "The package designator stored on session NAME, or NIL."
  (let ((session (find-eval-session name :create nil)))
    (and session (eval-session-package session))))

(defun note-eval-session (name package form result)
  "Record one eval/compile result on session NAME; answer the session."
  (let ((session (find-eval-session name)))
    (when session
      (eikonal.clim.sys:with-lock-held (*eval-session-lock*)
        (when package
          (let ((home (if (packagep package)
                          package
                          (find-package package))))
            (setf (eval-session-package session)
                  (if home (package-name home) (princ-to-string package)))))
        (setf (eval-session-updated session) (get-universal-time)
              (eval-session-history session)
              (let ((entry (list :at (get-universal-time)
                                 :form form
                                 :status (getf result :status)
                                 :duration-ms (getf result :duration-ms)
                                 :printed (getf result :printed))))
                (if (>= (length (eval-session-history session))
                        *eval-session-history-limit*)
                    (cons entry (butlast (eval-session-history session)))
                    (cons entry (eval-session-history session)))))))
    session))

(defun eval-session-plist (name)
  "Session NAME as a plist (created on demand); answers NIL for an empty name."
  (let ((session (find-eval-session name)))
    (when session
      (list :name (eval-session-name session)
            :package (eval-session-package session)
            :created (eval-session-created session)
            :updated (eval-session-updated session)
            :history-count (length (eval-session-history session))))))

(defun eval-session-history-entries (name &key (limit 20))
  "Newest-first eval entries recorded on session NAME."
  (let ((session (find-eval-session name :create nil)))
    (when session
      (eikonal.clim.sys:with-lock-held (*eval-session-lock*)
        (let ((history (eval-session-history session)))
          (subseq history 0 (min (or limit 20) (length history))))))))

;;; ---------------------------------------------------------------------------
;;; COMPILE-FILE: warnings + definitions + optional load
;;; ---------------------------------------------------------------------------

(defparameter +definition-operators+
  '("defun" "defmacro" "defgeneric" "defmethod" "defclass" "defstruct"
    "define-condition" "define-application-frame" "define-internal-command"
    "define-presentation-type" "define-presentation-method" "define-symbol-macro"
    "defparameter" "defvar" "defconstant" "defsetf" "defpackage"
    "define-eikonal-mode" "define-mode")
  "Top-level operators whose second element names something worth reporting.")

(defun %definition-name (form)
  "The name in FORM, or NIL; handles DEFSTRUCT's (NAME OPTIONS...) shape."
  (let ((raw (second form)))
    (cond
      ((null raw) nil)
      ((symbolp raw) (symbol-name raw))
      ((and (consp raw) (symbolp (first raw))) (symbol-name (first raw)))
      (t nil))))

(defun %line-at-offset (path offset)
  "1-based line for byte OFFSET; 0 when the file cannot be read."
  (handler-case
      (with-open-file (in path :element-type '(unsigned-byte 8))
        (let* ((limit (min offset (file-length in)))
               (buffer (make-array limit :element-type '(unsigned-byte 8))))
          (read-sequence buffer in)
          (1+ (count 10 buffer))))
    (error () 0)))

(defun scan-source-definitions (path)
  "Top-level definitions in PATH as (:NAME :TYPE :LINE) plists.

Reads forms without evaluating them.  IN-PACKAGE changes the reader's package,
so names after it intern where the file says they do."
  (handler-case
      (with-open-file (in path :external-format :utf-8)
        (let ((*read-eval* nil)
              (*package* (find-package :cl-user))
              (definitions '()))
          (loop for position = (file-position in)
                for form = (read in nil :eof)
                until (eq form :eof)
                do (when (and (consp form) (symbolp (first form)))
                     (let ((kind (string-downcase (symbol-name (first form)))))
                       (cond
                         ((string= kind "in-package")
                          (let ((package (find-package (second form))))
                            (when package (setf *package* package))))
                         ((member kind +definition-operators+ :test #'string=)
                          (let ((name (%definition-name form)))
                            (when name
                              (push (list :name name
                                          :type (intern (string-upcase kind) :keyword)
                                          :line (%line-at-offset path position))
                                    definitions))))))))
          (nreverse definitions)))
    (error () '())))

(defun %compile-state-directory ()
  (merge-pathnames "compile-cache/" (eikonal.chat:chat-state-directory)))

(defun eval-compile-file (path &key load package)
  "Compile PATH in this image; answer a structured plist.

Warnings are collected as (:CLASS :MESSAGE :SEVERITY) entries instead of
landing on a terminal an agent cannot see.  DEFINITIONS is scanned from the
source, so it is available even when compilation fails.  When LOAD is true the
fasl is loaded after a successful compile.  PACKAGE is bound as the reader's
package for the compile (and for the load), so a file without IN-PACKAGE still
reads its unqualified symbols where the caller asked."
  (let ((path (handler-case (uiop:ensure-pathname path) (error () nil)))
        (start (get-internal-real-time))
        (warnings '())
        (output "")
        (loaded nil)
        (fasl nil))
    (labels ((elapsed ()
               (round (* 1000 (- (get-internal-real-time) start))
                      internal-time-units-per-second))
             (result (status &rest keys)
               (append (list :status status
                             :path (and path (namestring path))
                             :warnings (reverse warnings)
                             :definitions (and path (scan-source-definitions path))
                             :loaded loaded
                             :duration-ms (elapsed))
                       keys))
             (finish (status &rest keys)
               (when (and fasl (probe-file fasl))
                 (handler-case (delete-file fasl) (error () nil)))
               (apply #'result status keys)))
      (cond
        ((null path)
         (result :failed :error "compile-file needs a path"))
        ((not (probe-file path))
         (result :failed :error (format nil "no such file: ~a" path)))
        (t
         (handler-case
             (progn
               (setf fasl (merge-pathnames
                           (format nil "compile-~d-~d.fasl"
                                   (get-universal-time) (random 1000000))
                           (%compile-state-directory)))
               (ensure-directories-exist fasl)
               (let ((warnings-p nil)
                     (failure-p nil))
                 (setf output
                       (with-output-to-string (stream)
                         (let ((*standard-output* stream)
                               (*error-output* stream)
                               (*package* (or (and package (find-package package))
                                              *package*))
                               (*compile-verbose* nil)
                               (*compile-print* nil))
                           (handler-bind
                               ((warning
                                  (lambda (condition)
                                    (push (list :class (string-downcase
                                                        (symbol-name
                                                         (class-name
                                                          (class-of condition))))
                                                :message (princ-to-string condition)
                                                :severity :warning)
                                          warnings)
                                    (muffle-warning condition))))
                             (multiple-value-bind (fasl-path compile-warnings-p
                                                   compile-failure-p)
                                 (compile-file path :output-file fasl
                                                    :external-format :utf-8)
                               (setf fasl fasl-path
                                     warnings-p compile-warnings-p
                                     failure-p compile-failure-p)
                               (when (and load fasl-path (not failure-p))
                                 (let ((*package* (or (and package
                                                          (find-package package))
                                                      *package*)))
                                   (load fasl-path :external-format :utf-8))
                                 (setf loaded t)))))))
                 (finish (if failure-p :failed :ok)
                         :warnings-p (and warnings-p t)
                         :failure-p (and failure-p t)
                         :output output)))
           (error (condition)
             (finish :failed :error (princ-to-string condition) :output output))))))))

;;; ---------------------------------------------------------------------------
;;; Introspection: ask the image instead of guessing from source
;;; ---------------------------------------------------------------------------

(defun resolve-symbol (name &optional package)
  "Read NAME as a symbol designator in PACKAGE; NIL when it is not a symbol."
  (let ((package (or (find-package package) *package*)))
    (cond
      ((symbolp name) name)
      ((not (stringp name)) nil)
      ;; Unqualified names use FIND-SYMBOL: a typo must not intern a new symbol
      ;; into the package just because an agent asked about it.
      ((not (find #\: name))
       (multiple-value-bind (symbol status)
           (find-symbol (string-upcase name) package)
         ;; 裸名先认调用方包；找不到再按 M-x/编辑器包的显示名找（与平台查询的
         ;; HELP-FIND-SYMBOL 同一套，2026-11-21）。socket 的 --describe 因此也能
         ;; 查编辑器函数，不要求调用方先给包。
         (or (and status symbol)
             (help-find-symbol name :kind :any))))
      (t
       (handler-case
           (multiple-value-bind (object position)
               (let ((*package* package) (*read-eval* nil))
                 (read-from-string name))
             (and (symbolp object) (= position (length name)) object))
         (error () nil))))))

(defun symbol-kind (symbol)
  (cond
    ((and (fboundp symbol) (macro-function symbol)) :macro)
    ((and (fboundp symbol)
          (typep (fdefinition symbol) 'generic-function)) :generic-function)
    ((fboundp symbol) :function)
    ((boundp symbol) :variable)
    ((find-class symbol nil) :class)
    (t :symbol)))

(defun symbol-documentation (symbol)
  (or (documentation symbol 'function)
      (documentation symbol 'variable)
      (documentation symbol 'type)
      (documentation symbol 'structure)))

(defun describe-symbol (name &optional package)
  "DESCRIBE the symbol named NAME; answer a plist with the text and the fields.

这是 describe 的唯一实现：socket `:describe` 与平台 `:lisp-describe` 都读它。
`:NAME` 带包（`PKG::NAME`），`:SIMPLE-NAME` 是裸名；`:VALUE` / `:ARGLIST` /
`:SOURCE` / `:SERIALIZABLE` 给工具面用（2026-11-21 起平台那份不再自己算一遍）。
"
  (let* ((symbol (resolve-symbol name package))
         (home (and symbol (symbol-package symbol))))
    (if (null symbol)
        (list :status :failed :error (format nil "no such symbol: ~a" name))
        (let* ((kind (symbol-kind symbol))
               (arglist (and (member kind '(:function :macro :generic-function))
                             (with-noted-errors ("describe-symbol:arglist")
                               (getf (platform-lisp-arglist (symbol-name symbol))
                                     :arglist)))))
          (multiple-value-bind (path offset line)
              (with-noted-errors ("describe-symbol:source")
                (help-symbol-source-info symbol :kind :any))
            (declare (ignore offset))
            (list :status :ok
                  :name (format nil "~a::~a"
                                (if home (package-name home) "NIL")
                                (symbol-name symbol))
                  :simple-name (string-downcase (symbol-name symbol))
                  :package (if home (package-name home) "NIL")
                  :kind kind
                  :bound (and (boundp symbol) t)
                  :fbound (and (fboundp symbol) t)
                  :value (when (boundp symbol)
                           (with-noted-errors ("describe-symbol:value")
                             (platform-runtime-print (symbol-value symbol) 500)))
                  :documentation (symbol-documentation symbol)
                  :arglist arglist
                  :source (when path
                            (list :path (namestring path) :line line))
                  :serializable (and (boundp symbol)
                                     (with-noted-errors ("describe-symbol:serializable")
                                       (typep (symbol-value symbol)
                                              '(or number string symbol list))))
                  :text (with-output-to-string (stream)
                          (describe symbol stream))))))))

(defun apropos-symbols (pattern &optional package (limit 50))
  "APROPOS-LIST as structured rows."
  (let ((package (or (find-package package) *package*)))
    (list :status :ok
          :pattern pattern
          :package (package-name package)
          :symbols
          (loop for symbol in (apropos-list pattern package)
                for count from 0
                when (< count limit)
                  collect (list :name (symbol-name symbol)
                                :package (and (symbol-package symbol)
                                              (package-name (symbol-package symbol)))
                                :kind (symbol-kind symbol)
                                :documentation (symbol-documentation symbol))))))

(defun macroexpand-source (string &optional package)
  "Read one form from STRING and answer MACROEXPAND-1 / MACROEXPAND."
  (let ((package (or (find-package package) *package*)))
    (handler-case
        (multiple-value-bind (form position)
            (let ((*package* package) (*read-eval* nil))
              (read-from-string string))
          (unless (= position (length string))
            (error "trailing content after form at ~a" position))
          (multiple-value-bind (once expanded-p)
              (macroexpand-1 form)
            (multiple-value-bind (fully fully-p)
                (macroexpand form)
              (list :status :ok
                    :form (platform-runtime-print form 2000)
                    :expanded (platform-runtime-print once 4000)
                    :expanded-p (and expanded-p t)
                    :fully-expanded (platform-runtime-print fully 4000)
                    :fully-expanded-p (and fully-p t)))))
      (error (condition)
        (list :status :failed :error (princ-to-string condition))))))

(defun find-definition-source (name &optional package)
  "SB-INTROSPECT source location for the symbol/function NAME."
  (let* ((symbol (resolve-symbol name package))
         (object (cond ((null symbol) nil)
                       ((fboundp symbol) (fdefinition symbol))
                       ((boundp symbol) symbol)
                       (t nil))))
    (cond
      ((null symbol)
       (list :status :failed :error (format nil "no such symbol: ~a" name)))
      ((null object)
       (list :status :failed
             :error (format nil "~a is neither fbound nor bound" symbol)))
      (t
       (handler-case
           (let ((source (sb-introspect:find-definition-source object)))
             (list :status :ok
                   :name (format nil "~a::~a"
                                 (let ((home (or (symbol-package symbol)
                                                 (find-package package))))
                                   (if home (package-name home) "NIL"))
                                 (symbol-name symbol))
                   :path (and (sb-introspect:definition-source-pathname source)
                              (namestring
                               (sb-introspect:definition-source-pathname source)))
                   :form-path (sb-introspect:definition-source-form-path source)
                   :character-offset
                   (sb-introspect:definition-source-character-offset source)
                   :file-write-date
                   (sb-introspect:definition-source-file-write-date source)))
         (error (condition)
           (list :status :failed :error (princ-to-string condition))))))))

(defun disassemble-symbol (name &optional package)
  "DISASSEMBLE the function named NAME; answer its text (bounded)."
  (let ((symbol (resolve-symbol name package)))
    (cond
      ((null symbol)
       (list :status :failed :error (format nil "no such symbol: ~a" name)))
      ((not (fboundp symbol))
       (list :status :failed :error (format nil "~a is not fbound" symbol)))
      (t
       (handler-case
           (let ((text (with-output-to-string (stream)
                         (let ((*standard-output* stream))
                           (disassemble (fdefinition symbol))))))
             (list :status :ok
                   :name (symbol-name symbol)
                   :text (subseq text 0 (min (length text) 20000))
                   :truncated (> (length text) 20000)))
         (error (condition)
           (list :status :failed :error (princ-to-string condition))))))))

;;; ---------------------------------------------------------------------------
;;; In-process agent surface (same core as the socket ops)
;;; ---------------------------------------------------------------------------

(defun %agent-compile-file (file &optional package &key load)
  "COMPILE-FILE for the agent surface: eikonal checkout only, write gate on.

COMPILE-FILE can run compile-time EVAL-WHEN forms, so it is a write-class
operation even when LOAD is NIL.  The socket ops and the in-process tools both
come through here; the socket may also ask for LOAD (the --compile-load path),
the in-process tool never does (loading is the separate gated LISP-LOAD-FILE).
"
  (unless (platform-lisp-write-enabled-p)
    (error "RUNTIME_COMPILE_REFUSED: 运行时写没有开启（EIKONAL_AGENT_RUNTIME_WRITE）"))
  (let* ((path (handler-case (uiop:ensure-pathname file) (error () nil)))
         (truename (and path (uiop:probe-file* path)))
         (root (platform-eikonal-root)))
    (unless (and truename root (uiop:subpathp truename root))
      (error "RUNTIME_COMPILE_REFUSED: 只允许编译 eikonal 仓库里的文件，~a" file))
    ;; --compile-load must not become a second, unwhitelisted loader: apply the
    ;; same top-level operator check before COMPILE-FILE runs EVAL-WHEN.
    (when load
      (%load-file-check-source truename))
    (eval-compile-file truename :package package :load load)))

(defmethod platform-agent-query (op args)
  "PLATFORM-QUERY method for the in-process agent tools.

The socket ops and these tools call the same functions; there is one
implementation and two adapters.  COMPILE-FILE here never loads: loading is the
gated LISP-LOAD-FILE path, not a read-only compile."
  (case op
    (:lisp-compile-file
     (%agent-compile-file (getf args :file) (getf args :package)))
    (:lisp-apropos
     (apropos-symbols (getf args :pattern)
                      (getf args :package)
                      (or (getf args :limit) 50)))
    (:lisp-find-definition
     (find-definition-source (getf args :name) (getf args :package)))
    (:lisp-disassemble
     (disassemble-symbol (getf args :name) (getf args :package)))
    (otherwise
     (error "未知的 agent 查询：~s" op))))
