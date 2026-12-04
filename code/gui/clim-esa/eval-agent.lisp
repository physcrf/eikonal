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

;;; Sessions moved to EVAL.LISP (2026-12-01, AS1): the package/transcript store
;;; is part of the eval protocol and PLATFORM-WRITE needs it; EVAL-AGENT is
;;; loaded after PLATFORM-WRITE, so a session helper defined here would be an
;;; undefined-function reference at compile time.

;;; ---------------------------------------------------------------------------
;;; COMPILE-FILE: warnings + definitions + optional load
;;; ---------------------------------------------------------------------------

;;; The operator table and name extraction live in EIKONAL.LISP-MODE (SF1): the
;;; source outline and this compile report must agree on what a definition is.

(defun %definition-name (form)
  "The name in FORM, or NIL; see EIKONAL.LISP-MODE:DEFINITION-NAME."
  (eikonal.lisp-mode:definition-name form))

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
                         ((eikonal.lisp-mode:definition-operator-p kind)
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

(defun lisp-describe-symbol (name &optional package)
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
                             (with-noted-errors ()
                               (getf (platform-lisp-arglist (symbol-name symbol))
                                     :arglist)))))
          (multiple-value-bind (path offset line)
              (with-noted-errors ()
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
                           (with-noted-errors ()
                             (platform-runtime-print (symbol-value symbol) 500)))
                  :documentation (symbol-documentation symbol)
                  :arglist arglist
                  :source (when path
                            (list :path (namestring path) :line line))
                  :serializable (and (boundp symbol)
                                     (with-noted-errors ()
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
;;; Source index and whole-form replacement (SF1)
;;; ---------------------------------------------------------------------------
;;;
;;; The index is text-level: character offsets into the buffer/file, not document
;;; positions.  Only REPLACE-FORM converts them, on the frame thread, and applies
;;; one EDITOR-EDIT transaction with the caller's revision.  The path is never
;;; written behind the editor: an unopened file is opened first, then edited
;;; through the same transaction/undo path.

(defun %source-error (code control &rest arguments)
  "Signal an EDITOR-EDIT-ERROR with CODE (SF1's own vocabulary)."
  (error 'editor-edit-error
         :code code
         :detail (apply #'format nil control arguments)))

(defun %source-designator-path (designator)
  "DESIGNATOR as an absolute, probed pathname, or NIL."
  (let ((path (cond ((pathnamep designator) designator)
                    ((stringp designator)
                     (handler-case (uiop:parse-native-namestring designator)
                       (error () nil)))
                    (t nil))))
    (when path
      (let ((absolute (if (uiop:absolute-pathname-p path)
                          path
                          (merge-pathnames path (uiop:getcwd)))))
        (uiop:probe-file* absolute)))))

(defun %source-file-text (path)
  "PATH's UTF-8 text, byte-for-byte as the editor would read it."
  (with-open-file (in path :direction :input :external-format :utf-8)
    (with-output-to-string (out)
      (loop for character = (read-char in nil nil)
            while character
            do (write-char character out)))))

(defun %source-text-stamp (text)
  "An opaque revision stamp for TEXT on disk (FNV-1a 32, cross-process stable).

An unopened file has no DOCUMENT-REVISION; this stamp lets OUTLINE and
REPLACE-FORM agree on \"the text I showed you\" without pretending it is the
editor's revision.  Once the file opens, the document revision takes over."
  (eikonal.util:fnv1a-32 text))

(defun %source-resolve (designator frame)
  "Answer (VALUES DOCUMENT PATH): an open document for DESIGNATOR when there is
one, and the probed pathname (which may exist without being open)."
  (let* ((target (and frame
                      (handler-case (editor-edit-target designator frame)
                        (error () nil))))
         (path (cond (target (handler-case (document-pathname target)
                              (error () nil)))
                     ((or (stringp designator) (pathnamep designator))
                      (%source-designator-path designator)))))
    (values target path)))

(defun %source-current-text (designator frame)
  "Answer (VALUES TEXT DOCUMENT PATH).  An open document wins over the disk."
  (multiple-value-bind (target path) (%source-resolve designator frame)
    (cond
      (target
       (values (doc:document-plain-text target) target path))
      ((and path (uiop:file-exists-p path))
       (values (%source-file-text path) nil path))
      (t
       (%source-error "BUFFER_NOT_FOUND"
                      "没有打开的缓冲区，找不到文件：~s" designator)))))

(defun %source-index (text document)
  "SOURCE-FORM-INDEX for TEXT; the document's package seeds the reader."
  (eikonal.lisp-mode:source-form-index
   text
   :package (and (typep document 'base:buffer)
                 (with-noted-errors () (base:buffer-package document)))))

(defun %source-find-form (index &key index-number name)
  "The row in INDEX named NAME (unique) or at 0-based INDEX-NUMBER.

FORM_NOT_FOUND / FORM_NOT_UNIQUE are stable codes: the caller may retry with an
index after looking at the outline."
  (let ((forms (getf index :forms)))
    (cond
      ((and (integerp index-number) (<= 0 index-number) (< index-number (length forms)))
       (nth index-number forms))
      ((integerp index-number)
       (%source-error "FORM_NOT_FOUND" "form 下标越界：~a（共 ~a 个）"
                      index-number (length forms)))
      ((and name (plusp (length (string name))))
       (let ((candidates
               (remove-if-not
                (lambda (form)
                  (let ((form-name (getf form :name)))
                    (and form-name (string-equal form-name (string name)))))
                forms)))
         (cond
           ((null candidates)
            (if (getf index :unreadable-at)
                (%source-error "SOURCE_UNREADABLE"
                               "文件在字符 ~a 之后读不下去，form ~s 没有被索引"
                               (getf index :unreadable-at) name)
                (%source-error "FORM_NOT_FOUND" "没有名为 ~s 的顶层 form" name)))
           ((rest candidates)
            (%source-error "FORM_NOT_UNIQUE"
                           "~s 有 ~a 个候选：~{~a~^, ~}；请改用 :index"
                           name (length candidates)
                           (mapcar (lambda (form) (getf form :index)) candidates)))
           (t (first candidates)))))
      (t
       (%source-error "FORM_NOT_FOUND" "需要 :name 或 :index")))))

(defun %source-lines (text)
  "TEXT split into lines, keeping a trailing empty line."
  (loop with start = 0
        for newline = (position #\Newline text :start start)
        collect (subseq text start (or newline (length text)))
        while newline
        do (setf start (1+ newline))))

(defun %source-diff (old new)
  "A small line diff (common prefix/suffix, bounded) for REPLACE-FORM's preview."
  (let* ((old-lines (%source-lines old))
         (new-lines (%source-lines new))
         (prefix 0)
         (old-length (length old-lines))
         (new-length (length new-lines))
         (suffix 0))
    (loop while (and (< prefix old-length) (< prefix new-length)
                     (string= (nth prefix old-lines) (nth prefix new-lines)))
          do (incf prefix))
    (loop while (and (< (+ prefix suffix) old-length)
                     (< (+ prefix suffix) new-length)
                     (string= (nth (- old-length 1 suffix) old-lines)
                              (nth (- new-length 1 suffix) new-lines)))
          do (incf suffix))
    (let* ((removed (subseq old-lines prefix (- old-length suffix)))
           (added (subseq new-lines prefix (- new-length suffix)))
           (limit 40))
      (with-output-to-string (out)
        (format out "@@ -~a,~a +~a,~a~%"
                (1+ prefix) (length removed)
                (1+ prefix) (length added))
        (loop for line in removed
              for count from 0
              do (if (< count limit)
                     (format out "-~a~%" line)
                     (return (format out "-...~%"))))
        (loop for line in added
              for count from 0
              do (if (< count limit)
                     (format out "+~a~%" line)
                     (return (format out "+...~%"))))))))

(defun lisp-source-outline (designator &optional frame)
  "Top-level forms of DESIGNATOR as the SF1 data shape."
  (multiple-value-bind (text document path) (%source-current-text designator frame)
    (let ((index (%source-index text document)))
      (list :path (and path (namestring path))
            :revision (if document
                          (doc:document-revision document)
                          (%source-text-stamp text))
            :package (getf index :package)
            :unreadable-at (getf index :unreadable-at)
            :forms (getf index :forms)))))

(defun lisp-source-form (designator &key index-number name frame)
  "One top-level form of DESIGNATOR: its row plus its exact source text."
  (multiple-value-bind (text document path) (%source-current-text designator frame)
    (let* ((index (%source-index text document))
           (form (%source-find-form index :index-number index-number :name name))
           (start (getf form :start))
           (end (getf form :end)))
      (append form
              (list :path (and path (namestring path))
                    :text (subseq text start end))))))

(defun %source-read-one-form (text package)
  "Read exactly one form from TEXT (comments/whitespace after it allowed)."
  (handler-case
      (let ((*read-eval* nil)
            (*package* (or (find-package package) *package*))
            (eof (list :eof)))
        (multiple-value-bind (form position)
            (read-from-string text nil eof)
          (when (eq form eof)
            (%source-error "REPLACE_READ_ERROR" "替换文本是空的或没有完整 form。"))
          (let ((rest (eikonal.lisp-mode:%skip-trivia text position)))
            (when (< rest (length text))
              (%source-error "REPLACE_READ_ERROR"
                             "替换文本必须恰好一个 form，后面还有内容：~s"
                             (subseq text rest (min (length text) (+ rest 80))))))
          form))
    (editor-edit-error (condition) (error condition))
    (error (condition)
      (%source-error "REPLACE_READ_ERROR" "替换文本读不出来：~a" condition))))

(defun %source-apply-replace (document revision start end new-text frame)
  "Apply one whole-form replacement to DOCUMENT at character START/END."
  (let* ((start-position (%tree-position-at-flat document start))
         (end-position (%tree-position-at-flat document end :end-p t))
         (result (editor-edit-in-frame
                  document revision
                  (list (list :op :replace
                              :start start-position
                              :end end-position
                              :text new-text))
                  frame)))
    result))

;;; ---------------------------------------------------------------------------
;;; Package/config checkpoint (B6, same generation as source snapshots)
;;; ---------------------------------------------------------------------------

(defun %package-checkpoint-dir (generation)
  (merge-pathnames (format nil "~d/packages" generation) (%source-checkpoint-root)))

(defun %package-checkpoint-absent-marker (generation)
  (merge-pathnames (format nil "~d/packages.absent" generation) (%source-checkpoint-root)))

(defun record-package-checkpoint (&optional action)
  "Snapshot PACKAGE-DIRECTORY once for the current turn, before a package change.

The snapshot is a recursive copy (cp -a) under the same generation as source
snapshots; an absent package directory is recorded with a .packages.absent
marker so revert can remove it again."
  (declare (ignore action))
  (when *source-checkpoint-armed-p*
    (let* ((dir (%package-checkpoint-dir *source-checkpoint-generation*))
           (marker (%package-checkpoint-absent-marker *source-checkpoint-generation*))
           (package-dir (merge-pathnames ".eikonal.d/packages/"
                                          (user-homedir-pathname))))
      ;; PACKAGE-DIRECTORY is authoritative when the package system is loaded.
      (when (find-package "EIKONAL.PACKAGE")
        (let ((fn (find-symbol "PACKAGE-DIRECTORY" "EIKONAL.PACKAGE")))
          (when (and fn (fboundp fn))
            (setf package-dir (funcall fn)))))
      (unless (or (probe-file dir) (probe-file marker))
        (ensure-directories-exist (%source-checkpoint-root))
        (cond
          ((and package-dir (probe-file package-dir))
           (ensure-directories-exist dir)
           (ignore-errors
             (uiop:run-program (list "cp" "-a"
                                     (format nil "~a/." (string-right-trim "/" (namestring package-dir)))
                                     (namestring dir))
                               :output nil :error-output nil)))
          (t
           (eikonal.file-io:call-with-atomic-output-file
            marker (lambda (out) (write-string "absent" out))))))
      t)))

(defun %restore-package-checkpoint (generation)
  "Restore the package directory snapshot for GENERATION; answer T if restored."
  (let ((dir (%package-checkpoint-dir generation))
        (marker (%package-checkpoint-absent-marker generation))
        (package-dir nil))
    (when (find-package "EIKONAL.PACKAGE")
      (let ((fn (find-symbol "PACKAGE-DIRECTORY" "EIKONAL.PACKAGE")))
        (when (and fn (fboundp fn))
          (setf package-dir (funcall fn)))))
    (cond
      ((probe-file dir)
       (when package-dir
         (ignore-errors
           (uiop:run-program (list "rm" "-rf" (namestring package-dir))
                             :output nil :error-output nil))
         (ensure-directories-exist package-dir)
         (ignore-errors
           (uiop:run-program (list "cp" "-a"
                                   (format nil "~a/." (string-right-trim "/" (namestring dir)))
                                   (namestring package-dir))
                             :output nil :error-output nil)))
       (ignore-errors (uiop:delete-directory-tree dir :validate t))
       t)
      ((probe-file marker)
       (when package-dir
         (ignore-errors
           (uiop:run-program (list "rm" "-rf" (namestring package-dir))
                             :output nil :error-output nil)))
       (ignore-errors (delete-file marker))
       t)
      (t nil))))

;;; ---------------------------------------------------------------------------
;;; Per-turn source checkpoints (B6, H3 in-process)
;;; ---------------------------------------------------------------------------
;;;
;;; Scope: files edited through LISP-SOURCE-REPLACE-FORM during a chat turn.
;;; The first edit of a path in a turn copies the whole file to
;;; <state>/source-checkpoints/<generation>/; M-X REVERT-LAST-TURN copies those
;;; snapshots back.  Package installs / config files are not covered by this
;;; first slice; the checkpoint is explicit, not an image transaction.

(defvar *source-checkpoint-generation* 0)
(defvar *source-checkpoint-armed-p* nil
  "T while a chat turn is running; manual edits outside a turn are not recorded.")
(defparameter *source-checkpoint-limit* 20
  "Keep at most this many turn directories; older ones are pruned on begin.")
(defparameter *source-checkpoint-directory-name* "source-checkpoints/")

(defun %source-checkpoint-root ()
  (let ((env (uiop:getenv "EIKONAL_STATE_DIR")))
    (merge-pathnames
     *source-checkpoint-directory-name*
     (if (and env (plusp (length env)))
         (uiop:ensure-directory-pathname env)
         (merge-pathnames ".eikonal.d/" (user-homedir-pathname))))))

(defun %source-checkpoint-dir (generation)
  (merge-pathnames (format nil "~d/" generation) (%source-checkpoint-root)))

(defun begin-source-checkpoint-turn ()
  "Arm source checkpoints for the next chat turn; answer the new generation."
  (setf *source-checkpoint-armed-p* t)
  (incf *source-checkpoint-generation*)
  ;; B6: package/config changes in this turn share the same generation.
  (let ((hook (find-symbol "*PACKAGE-CHANGE-HOOK*" "EIKONAL.PACKAGE")))
    (when hook
      (setf (symbol-value hook) #'record-package-checkpoint)))
  ;; Keep only the newest LIMIT generations.
  (ignore-errors
    (let* ((root (%source-checkpoint-root))
           (dirs (sort (remove-if-not
                        (lambda (path)
                          (ignore-errors (parse-integer (car (last (pathname-directory path))))))
                        (uiop:subdirectories root))
                       #'string< :key #'namestring)))
      (loop while (> (length dirs) *source-checkpoint-limit*)
            do (uiop:delete-directory-tree (pop dirs) :validate t))))
  *source-checkpoint-generation*)

(defun end-source-checkpoint-turn ()
  "Disarm recording; called when the turn thread unwinds."
  (setf *source-checkpoint-armed-p* nil)
  *source-checkpoint-generation*)

(defun %source-checkpoint-key (path)
  (format nil "~8,'0x" (sxhash (namestring path))))

(defun record-source-checkpoint (path)
  "Snapshot PATH once for the current turn, if a turn is armed and PATH exists."
  (when (and *source-checkpoint-armed-p* path)
    (let* ((truename (ignore-errors (probe-file path)))
           (dir (%source-checkpoint-dir *source-checkpoint-generation*))
           (key (and truename (%source-checkpoint-key truename)))
           (snapshot (and key (merge-pathnames (format nil "~a.snapshot" key) dir)))
           (path-file (and key (merge-pathnames (format nil "~a.path" key) dir))))
      (when (and truename snapshot (not (probe-file snapshot)))
        (ensure-directories-exist snapshot)
        (let ((text (with-open-file (in truename :direction :input
                                               :external-format :utf-8)
                      (with-output-to-string (out)
                        (let ((chunk (make-string 8192)))
                          (loop for count = (read-sequence chunk in)
                                while (plusp count)
                                do (write-string chunk out :end count)))))))
          (eikonal.file-io:call-with-atomic-output-file
           path-file
           (lambda (out) (write-string (namestring truename) out)))
          (eikonal.file-io:call-with-atomic-output-file
           snapshot
           (lambda (out) (write-string text out))))
        t))))

(defun %source-checkpoint-read (path)
  (with-open-file (in path :direction :input :external-format :utf-8)
    (with-output-to-string (out)
      (let ((chunk (make-string 8192)))
        (loop for count = (read-sequence chunk in)
              while (plusp count)
              do (write-string chunk out :end count))))))

(defun %refresh-reverted-buffers (paths frame)
  "Reload any open buffer whose file was just written back; answer how many."
  (if (null frame)
      0
      (let ((count 0))
        (dolist (path paths count)
          (let ((buffer (ignore-errors
                          (find-buffer-for-object
                           (base:make-object path :kind :file) frame))))
            (when buffer
              ;; Read into a temporary buffer, then swap it in: reading directly
              ;; into a non-empty buffer appends instead of replacing.
              (let ((source (base:make-text-buffer-from-string "")))
                (setf (buffer-filepath source) path)
                (when (ignore-errors (read-path-into-buffer source (pathname path) :hooks nil))
                  (ignore-errors
                    (%replace-buffer-from-source buffer source)
                    (setf (base:buffer-read-only-p buffer)
                          (base:buffer-read-only-p source)
                          (buffer-file-write-time buffer)
                          (buffer-file-write-time source)
                          (buffer-file-saved-p buffer) t
                          (base:buffer-file-format buffer)
                          (base:buffer-file-format source))
                    (base:note-buffer-saved buffer)
                    (doc:document-clear-undo-history buffer))
                  (incf count)))))))))

(defun %revert-last-turn (&key frame)
  "Copy the newest checkpoint generation's snapshots back; answer how many files."
  (let* ((root (%source-checkpoint-root))
         (dirs (ignore-errors
                 (sort (remove-if-not
                        (lambda (path)
                          (ignore-errors (parse-integer (car (last (pathname-directory path))))))
                        (uiop:subdirectories root))
                       #'string> :key #'namestring))))
    (if (null dirs)
        0
        (let ((dir (first dirs))
              (count 0)
              (paths '()))
          (dolist (path-file (ignore-errors (directory (merge-pathnames "*.path" dir))))
            (let* ((base (pathname-name path-file))
                   (snapshot (merge-pathnames (format nil "~a.snapshot" base) dir))
                   (original (ignore-errors (string-trim '(#\Space #\Tab #\Newline)
                                                         (%source-checkpoint-read path-file)))))
              (when (and original snapshot (probe-file snapshot))
                (let ((text (%source-checkpoint-read snapshot)))
                  (eikonal.file-io:call-with-atomic-output-file
                   original
                   (lambda (out) (write-string text out)))
                  (push original paths)
                  (incf count)))))
          ;; Restore packages before deleting the generation directory.
          (%restore-package-checkpoint
           (parse-integer (car (last (pathname-directory dir)))))
          (ignore-errors (uiop:delete-directory-tree dir :validate t))
          (values count (%refresh-reverted-buffers (nreverse paths) frame))))))

(defun lisp-source-replace-form (designator new-text
                                 &key index-number name revision dry-run frame)
  "Replace one top-level form of DESIGNATOR with NEW-TEXT.

REVISION is mandatory: DOCUMENT-REVISION for an open document, or the opaque
stamp OUTLINE answered for a file that is not open.  A file that is not open is
opened first; the disk file is never written directly.  DRY-RUN answers the
preview without touching the document."
  (unless (and (stringp new-text) (plusp (length new-text)))
    (%source-error "REPLACE_READ_ERROR" "new-text 必须是非空字符串。"))
  (multiple-value-bind (text document path) (%source-current-text designator frame)
    (let* ((index (%source-index text document))
           (form (%source-find-form index
                                    :index-number index-number :name name))
           (start (getf form :start))
           (end (getf form :end))
           (old-text (subseq text start end))
           (row-package (getf form :package)))
      (%source-read-one-form new-text row-package)
      (cond
        (dry-run
         (list :status :ok
               :dry-run t
               :path (and path (namestring path))
               :revision (if document
                             (doc:document-revision document)
                             revision)
               :index (getf form :index)
               :name (getf form :name)
               :start start
               :end end
               :old-text old-text
               :new-text new-text
               :diff (%source-diff old-text new-text)))
        (t
         (unless (integerp revision)
           (%source-error "DOCUMENT_CHANGED"
                          "replace 需要 revision；先 lisp-source-outline 再带回来。"))
         (unless (platform-source-write-enabled-p)
           (%source-error "RUNTIME_COMPILE_REFUSED"
                          "源码写没有开启（EIKONAL_AGENT_SOURCE_WRITE / RUNTIME_WRITE）"))
         (when (null frame)
           (%source-error "NO_FRAME" "替换需要在编辑器窗口里执行。"))
         (let ((target document)
               (target-revision revision))
           (unless target
             (unless (eql revision (%source-text-stamp text))
               (%source-error "DOCUMENT_CHANGED"
                              "磁盘文本已经变了（stamp ~a，期望 ~a）。"
                              (%source-text-stamp text) revision))
             (unless (open-path (namestring path))
               (%source-error "BUFFER_NOT_FOUND" "打不开 ~a。" path))
             (setf target (or (editor-edit-target path frame)
                              (editor-buffer-by-designator (namestring path) frame)))
             (unless target
               (%source-error "BUFFER_NOT_FOUND" "打开后仍找不到 ~a 的缓冲区。" path))
             ;; The document that just opened must still hold the text the
             ;; caller previewed; otherwise a concurrent save changed it.
             (let ((opened-text (doc:document-plain-text target)))
               (unless (and (<= end (length opened-text))
                            (string= old-text (subseq opened-text start end)))
                 (%source-error "DOCUMENT_CHANGED"
                                "打开后的文本与 outline 不一致，替换已取消。")))
             (setf target-revision (doc:document-revision target)))
           (when (and document
                      (not (eql revision (doc:document-revision document))))
             (%source-error "DOCUMENT_CHANGED"
                            "缓冲区 revision ~a 与传入的 ~a 不一致。"
                            (doc:document-revision document) revision))
           (record-source-checkpoint path)
           (let ((result (%source-apply-replace
                          target target-revision start end new-text frame)))
             (list :status :ok
                   :dry-run nil
                   :path (and path (namestring path))
                   :index (getf form :index)
                   :name (getf form :name)
                   :start start
                   :end end
                   :revision-before (getf result :revision-before)
                   :revision-after (getf result :revision-after)
                   :undo-count (or (getf result :undo-count) 1)
                   :old-text old-text
                   :new-text new-text))))))))

;;; ---------------------------------------------------------------------------
;;; In-process agent surface (same core as the socket ops)
;;; ---------------------------------------------------------------------------

(defun %agent-compile-file (file &key package load)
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

(defmethod platform-agent-query (op args &optional frame)
  "PLATFORM-QUERY method for the in-process agent tools.

The socket ops and these tools call the same functions; there is one
implementation and two adapters.  COMPILE-FILE here never loads: loading is the
gated LISP-LOAD-FILE path, not a read-only compile.  FRAME is needed by the
source ops: a buffer's text is frame-owned, and an unopened file must be opened
on the frame thread."
  (case op
    (:lisp-compile-file
     (%agent-compile-file (getf args :file) :package (getf args :package)))
    (:lisp-apropos
     (apropos-symbols (getf args :pattern)
                      (getf args :package)
                      (or (getf args :limit) 50)))
    (:lisp-find-definition
     (find-definition-source (getf args :name) (getf args :package)))
    (:lisp-disassemble
     (disassemble-symbol (getf args :name) (getf args :package)))
    (:lisp-source-outline
     (lisp-source-outline (getf args :path) frame))
    (:lisp-source-form
     (lisp-source-form (getf args :path)
                       :index-number (getf args :index)
                       :name (getf args :name)
                       :frame frame))
    (:lisp-source-replace-form
     (lisp-source-replace-form (getf args :path)
                               (getf args :new-text)
                               :index-number (getf args :index)
                               :name (getf args :name)
                               :revision (getf args :revision)
                               :dry-run (getf args :dry-run)
                               :frame frame))
    (otherwise
     (error "未知的 agent 查询：~s" op))))
