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
(cl:in-package #:eikonal.editor.platform)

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
        (change nil)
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
                             :duration-ms (elapsed)
                             :change change)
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
                                 ;; compile-load is a real image write: the
                                 ;; transaction records the source file for
                                 ;; STALE and moves the code generation (IS1.0).
                                 (let ((row
                                         (eikonal.editor.platform:call-with-image-change-result
                                          (lambda ()
                                            (let ((*package* (or (and package
                                                                     (find-package package))
                                                                 *package*)))
                                              (load fasl-path :external-format :utf-8))
                                            (list :file (namestring path)))
                                          :kind :load-file
                                          :source (namestring path)
                                          :failure-dirty-p t)))
                                   (setf loaded t
                                         change (getf row :change)))))))))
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
                               (getf (eikonal.editor.platform:platform-lisp-arglist (symbol-name symbol))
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
                             (eikonal.editor.platform:platform-runtime-print (symbol-value symbol) 500)))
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
                    :form (eikonal.editor.platform:platform-runtime-print form 2000)
                    :expanded (eikonal.editor.platform:platform-runtime-print once 4000)
                    :expanded-p (and expanded-p t)
                    :fully-expanded (eikonal.editor.platform:platform-runtime-print fully 4000)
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
  (error 'eikonal.editor.platform:editor-edit-error
         :code code
         :detail (apply #'format nil control arguments)))

(defun %source-designator-path (designator)
  "DESIGNATOR as an absolute, probed pathname, or NIL.

Relative source paths are project-relative in the chats.  Try the process
directory first (shell-style), then the eikonal checkout root and the sibling
workspace root, so \"code/document/list.lisp\" does not fail just because the
window's cwd is one directory above the checkout."
  (let ((path (cond ((pathnamep designator) designator)
                    ((stringp designator)
                     (handler-case (uiop:parse-native-namestring designator)
                       (error () nil)))
                    (t nil))))
    (when path
      (if (uiop:absolute-pathname-p path)
          (uiop:probe-file* path)
          (or (uiop:probe-file* (merge-pathnames path (uiop:getcwd)))
              (let ((root (eikonal.editor.platform:platform-eikonal-root)))
                (and root
                     (uiop:probe-file* (merge-pathnames path root))))
              (let ((workspace (eikonal.editor.platform:platform-workspace-root)))
                (and workspace
                     (uiop:probe-file* (merge-pathnames path workspace)))))))))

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
                      (handler-case (eikonal.editor.platform:editor-edit-target designator frame)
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
                      "没有打开的缓冲区，也找不到文件：~s。~%相对路径已按当前目录、~%~
                       eikonal 仓库根和工作区根查找；仍找不到时请确认路径。~%~
                       源码读取/编辑走 lisp-inspect/lisp-source，或让用户用 ~%~
                       C-x C-f（find-file）打开；用 editor {op:\"buffers\"} 看已打开的缓冲区。"
                      designator)))))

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
  ;; Delimiter balance before the reader: an unbalanced form gets the same
  ;; line/column diagnostic as buffer edits, not a bare end-of-file error.
  (handler-case
      (eikonal.lisp-mode:validate-lisp-form-for-tool
       text :operation :source)
    (eikonal.lisp-mode:paredit-unbalanced (condition) (error condition)))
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
    (eikonal.editor.platform:editor-edit-error (condition) (error condition))
    (error (condition)
      (%source-error "REPLACE_READ_ERROR" "替换文本读不出来：~a" condition))))

(defun %source-apply-replace (document revision start end new-text frame)
  "Apply one whole-form replacement to DOCUMENT at character START/END."
  (let* ((start-position (eikonal.editor.platform:%tree-position-at-flat document start))
         (end-position (eikonal.editor.platform:%tree-position-at-flat document end :end-p t))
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
           (handler-case
               (uiop:run-program (list "cp" "-a"
                                       (format nil "~a/." (string-right-trim "/" (namestring package-dir)))
                                       (namestring dir))
                                 :output nil :error-output nil)
             (error (condition)
               ;; A reported checkpoint failure must not leave a half-copy
               ;; that a later revert would treat as authoritative.
               ; swallow-ok: cleanup of the partial checkpoint after the failure was reported
               (ignore-errors (uiop:delete-directory-tree dir :validate t))
               (error "PACKAGE_CHECKPOINT_FAILED: ~a" condition))))
          (t
           (eikonal.file-io:call-with-atomic-output-file
            marker (lambda (out) (write-string "absent" out))))))
      t)))

(defun %restore-package-checkpoint (generation)
  "Restore the package directory snapshot for GENERATION.

Answers (values restored-p failures).  Each failures entry is a plist
(:stage :reason); callers merge it into the revert result instead of treating
a partially restored package directory as success."
  (let ((dir (%package-checkpoint-dir generation))
        (marker (%package-checkpoint-absent-marker generation))
        (package-dir nil)
        (failures '()))
    (when (find-package "EIKONAL.PACKAGE")
      (let ((fn (find-symbol "PACKAGE-DIRECTORY" "EIKONAL.PACKAGE")))
        (when (and fn (fboundp fn))
          (setf package-dir (funcall fn)))))
    (flet ((record (stage condition)
             (push (list :stage stage :reason (princ-to-string condition))
                   failures)))
      (cond
        ((probe-file dir)
         (let ((removed-p t))
           (when package-dir
             (handler-case
                 (uiop:run-program (list "rm" "-rf" (namestring package-dir))
                                   :output nil :error-output nil)
               (error (condition)
                 (setf removed-p nil)
                 (record :remove-package-directory condition)))
             (ensure-directories-exist package-dir)
             (when removed-p
               (handler-case
                   (uiop:run-program
                    (list "cp" "-a"
                          (format nil "~a/." (string-right-trim "/" (namestring dir)))
                          (namestring package-dir))
                    :output nil :error-output nil)
                 (error (condition)
                   (record :copy-package-directory condition)))))
           (handler-case
               (uiop:delete-directory-tree dir :validate t)
             (error (condition)
               (record :delete-package-checkpoint condition)))
           (values (null failures) failures)))
        ((probe-file marker)
         (when package-dir
           (handler-case
               (uiop:run-program (list "rm" "-rf" (namestring package-dir))
                                 :output nil :error-output nil)
             (error (condition)
               (record :remove-package-directory condition))))
         (handler-case
             (delete-file marker)
           (error (condition)
             (record :delete-absent-marker condition)))
         (values (null failures) failures))
        (t (values nil failures))))))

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
(defvar *source-checkpoint-active-turns* 0
  "Number of chat turns currently active.  Multiple conversations may run at
once; recording stays armed until the last of them unwinds.")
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

(defun %source-checkpoint-generation-number (path)
  "Integer generation named by directory PATH, or NIL.

Generation directories are named with unpadded integers, so callers must compare
them as numbers: sorting their namestrings puts \"9\" after \"10\"."
  (let ((name (car (last (pathname-directory path)))))
    (and (stringp name)
         (multiple-value-bind (number end)
             (parse-integer name :junk-allowed t)
           (and number (= end (length name)) number)))))

(defun %source-checkpoint-generations ()
  "((GENERATION . DIRECTORY) ...) for the checkpoint root, oldest first."
  (let ((root (%source-checkpoint-root)))
    ; swallow-ok: checkpoint generation 目录探测回落为空
    (sort (loop for path in (ignore-errors (uiop:subdirectories root))
                for generation = (%source-checkpoint-generation-number path)
                when generation collect (cons generation path))
          #'< :key #'car)))

(defun begin-source-checkpoint-turn ()
  "Arm source checkpoints for the next chat turn; answer the new generation."
  (incf *source-checkpoint-active-turns*)
  (setf *source-checkpoint-armed-p* t)
  ;; The counter lives only in this image, but the state directory survives
  ;; restarts.  Never reuse a generation that already has a directory: a stale
  ;; snapshot would otherwise win over the first edit of the new turn.
  (let ((latest (first (last (%source-checkpoint-generations)))))
    (setf *source-checkpoint-generation*
          (1+ (max *source-checkpoint-generation*
                    (if latest (car latest) 0)))))
  ;; B6: package/config changes in this turn share the same generation.
  (let* ((package (find-package "EIKONAL.PACKAGE"))
         (hook (and package (find-symbol "*PACKAGE-CHANGE-HOOK*" package))))
    (when hook
      (setf (symbol-value hook) #'record-package-checkpoint)))
  ;; IS1.4: record the mutation generation at turn start so REVERT can tell
  ;; "this turn only evaluated definitions" from "this turn changed no image".
  ; swallow-ok: turn meta 与旧 generation 清理是可选元数据/清理；source snapshot 仍记录
  (ignore-errors
    (let ((meta (merge-pathnames "meta.sexp"
                                 (%source-checkpoint-dir *source-checkpoint-generation*))))
      (ensure-directories-exist meta)
      (eikonal.file-io:call-with-atomic-output-file
       meta
       (lambda (out)
         (let ((*print-readably* t))
           (write (list :generation *source-checkpoint-generation*
                        :mutation-generation
                        (getf (eikonal.editor.platform:platform-image-state)
                              :mutation-generation)
                        :at (get-universal-time))
                  :stream out))))))
  ;; Keep only the newest LIMIT generations.
  ; swallow-ok: turn meta 与旧 generation 清理是可选元数据/清理；source snapshot 仍记录
  (ignore-errors
    (let ((dirs (%source-checkpoint-generations)))
      (loop while (> (length dirs) *source-checkpoint-limit*)
            do (uiop:delete-directory-tree (cdr (pop dirs)) :validate t))))
  *source-checkpoint-generation*)

(defun end-source-checkpoint-turn ()
  "Disarm recording; called when the turn thread unwinds."
  (when (plusp *source-checkpoint-active-turns*)
    (decf *source-checkpoint-active-turns*))
  (unless (plusp *source-checkpoint-active-turns*)
    (setf *source-checkpoint-armed-p* nil))
  *source-checkpoint-generation*)

(defun %source-checkpoint-key (path)
  (format nil "~8,'0x" (sxhash (namestring path))))

(defun %source-checkpoint-note-edit (dir key truename
                                    &key form-index package before after kind)
  "Append one edit record (path/form-index/package/before/after/generation).

IS1.4: the snapshot is the whole before-file; this sidecar says WHICH form
changed and keeps the old/new text, so a future revert can replay a form
instead of the whole file.  It is information, not a second source of truth."
  (when (and dir key truename)
    (let ((file (merge-pathnames (format nil "~a.edits" key) dir)))
      (ensure-directories-exist file)
      (with-open-file (out file :direction :output :if-exists :append
                                  :if-does-not-exist :create
                                  :external-format :utf-8)
        (let ((*print-readably* t))
          (write (list :path (namestring truename)
                       :form-index form-index
                       :package (and package
                                     (etypecase package
                                       (string package)
                                       (package (package-name package))
                                       (symbol (symbol-name package))))
                       :before before
                       :after after
                       :kind kind
                       :generation *source-checkpoint-generation*
                       :at (get-universal-time))
                 :stream out))
        (terpri out)))))

(defun record-source-checkpoint (path &key form-index package before after kind
                                      snapshot-text)
  "Snapshot PATH once for the current turn, if a turn is armed and PATH exists.

IS1.4: also append an .edits record with the form index, package and old/new
text (KIND is :REPLACE-FORM or :WRITE-FILE).

SNAPSHOT-TEXT, when given, is the document content before the edit (the open
buffer's text, including unsaved edits).  It is stored beside the disk snapshot
so a revert restores both the file and the open buffer without losing what was
in the buffer before the turn."
  (when (and *source-checkpoint-armed-p* path)
    ; swallow-ok: probe-file 路径解析回落；不可解析路径没有可快照文件
    (let* ((truename (ignore-errors (probe-file path)))
           (dir (%source-checkpoint-dir *source-checkpoint-generation*))
           (key (and truename (%source-checkpoint-key truename)))
           (snapshot (and key (merge-pathnames (format nil "~a.snapshot" key) dir)))
           (buffer-snapshot (and key (merge-pathnames
                                      (format nil "~a.buffer-snapshot" key) dir)))
           (path-file (and key (merge-pathnames (format nil "~a.path" key) dir))))
      (when (and truename key)
        (%source-checkpoint-note-edit dir key truename
                                      :form-index form-index :package package
                                      :before before :after after :kind kind))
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
           (lambda (out) (write-string text out)))
          (when (and snapshot-text buffer-snapshot
                     (not (probe-file buffer-snapshot)))
            (eikonal.file-io:call-with-atomic-output-file
             buffer-snapshot
             (lambda (out) (write-string snapshot-text out)))))
        t))))

(defun %source-checkpoint-read (path)
  (with-open-file (in path :direction :input :external-format :utf-8)
    (with-output-to-string (out)
      (let ((chunk (make-string 8192)))
        (loop for count = (read-sequence chunk in)
              while (plusp count)
              do (write-string chunk out :end count))))))

(defun %refresh-reverted-buffers (paths frame &key texts)
  "Reload any open buffer whose file was just written back.

TEXTS is the list (PATH BUFFER-TEXT SAVED-P DISK-TEXT) built by %REVERT-LAST-TURN
from .buffer-snapshot sidecars.  For such a path the buffer takes BUFFER-TEXT and
its saved flag follows SAVED-P, so unsaved edits that existed before the turn are
restored without being written to disk.  Other paths are read back from disk.
Answers (values count failures); failures are plists (:path :stage :reason) so a
failed buffer restore cannot be reported as a completed refresh."
  (if (null frame)
      (values 0 nil)
      (let ((count 0)
            (failures '()))
        (dolist (path paths)
          (let* ((buffer
                   (handler-case
                       (eikonal.editor.base::find-buffer-for-object
                        (base:make-object path :kind :file) frame)
                     (error (condition)
                       (push (list :path path :stage :find-buffer
                                   :reason (princ-to-string condition))
                             failures)
                       nil)))
                 (entry (and texts (assoc path texts :test #'equal))))
            (when buffer
              ;; Read into a temporary buffer, then swap it in: reading directly
              ;; into a non-empty buffer appends instead of replacing.
              (let* ((buffer-text (and entry (second entry)))
                     (saved-p (if entry (third entry) t))
                     (disk-text (and entry (fourth entry)))
                     (source (if buffer-text
                                 (base:make-text-buffer-from-string buffer-text)
                                 (base:make-text-buffer-from-string ""))))
                (setf (eikonal.editor.base::buffer-filepath source) path)
                (let ((ready-p
                        (if buffer-text
                            (progn
                              (setf (eikonal.editor.base::buffer-file-write-time source)
                                    ; swallow-ok: write-time metadata only; the saved buffer text still replaces the buffer
                                    (ignore-errors (file-write-date (pathname path))))
                              ;; A string-built source has no suffix to infer a
                              ;; format from; keep the buffer's own format.
                              (setf (base:buffer-file-format source)
                                    (or (base:buffer-file-format buffer)
                                        (base:buffer-file-format source)))
                              t)
                            (handler-case
                                (progn
                                  (eikonal.editor.base::read-path-into-buffer
                                   source (pathname path) :hooks nil)
                                  t)
                              (error (condition)
                                (push (list :path path :stage :read-buffer
                                            :reason (princ-to-string condition))
                                      failures)
                                nil)))))
                  (when ready-p
                    (handler-case
                        (progn
                          (eikonal.editor.base::%replace-buffer-from-source
                           buffer source)
                          (setf (base:buffer-read-only-p buffer)
                                (base:buffer-read-only-p source)
                                (eikonal.editor.base::buffer-file-write-time buffer)
                                (eikonal.editor.base::buffer-file-write-time source)
                                (eikonal.editor.base::buffer-file-saved-p buffer) saved-p
                                (base:buffer-file-format buffer)
                                (base:buffer-file-format source))
                          (when saved-p
                            (base:note-buffer-saved buffer))
                          (when (and (not saved-p) disk-text)
                            ;; The buffer is modified relative to the restored
                            ;; file; keep the saved baseline equal to that file,
                            ;; not to the agent's pre-revert save.
                            (let ((disk-source
                                    (base:make-text-buffer-from-string disk-text)))
                              (base:note-buffer-saved disk-source)
                              (setf (base:buffer-saved-document buffer)
                                    (base:buffer-saved-document disk-source))))
                          (doc:document-clear-undo-history buffer)
                          (incf count))
                      (error (condition)
                        (push (list :path path :stage :replace-buffer
                                    :reason (princ-to-string condition))
                              failures)))))))))
        (values count (nreverse failures)))))

(defun %source-checkpoint-meta (dir)
  "Read the turn's meta.sexp (:generation :mutation-generation :at), or NIL."
  (let ((file (merge-pathnames "meta.sexp" dir)))
    (when (probe-file file)
      (handler-case
          (with-open-file (in file :direction :input :external-format :utf-8)
            (let ((*read-eval* nil))
              (read in nil nil)))
        (error () nil)))))

(defun %source-checkpoint-edit-count (dir)
  "How many .edits records the turn recorded (informational)."
  (let ((count 0))
    ; swallow-ok: edits 计数是信息性诊断；读取失败跳过该文件/按 0
    (dolist (file (ignore-errors (directory (merge-pathnames "*.edits" dir))) count)
      (when file
        ; swallow-ok: edits 计数是信息性诊断；读取失败跳过该文件/按 0
        (ignore-errors
          (with-open-file (in file :direction :input :external-format :utf-8)
            (let ((*read-eval* nil))
              (loop for record = (read in nil :eof)
                    until (eq record :eof)
                    do (incf count)))))))))

(defun %revert-last-turn-raw (&key frame (reload nil))
  "Copy the newest checkpoint generation's snapshots back; report the image.

U2: restoring source files is not an image rollback.  This function now says so
in its return value:

  (:restored N :refreshed R :image :reloaded|:reload-required|:restart-required|
                                             :no-image-change
   :reason <string> :image-identity IDENTITY
   [:reloaded-files ...] [:failed-file ...])

The default (RELOAD NIL) restores files/buffers and reports :RELOAD-REQUIRED
when one of them is recorded as loaded into this image (its definitions are
still live, so behavior remains new until a reload or a restart).  RELOAD T
first checks every affected file against the same top-level whitelist, then
loads them; a structural change stops before any file is loaded and reports
:RESTART-REQUIRED instead of half-installing."
  (eikonal.editor.platform:with-image-change-result (:kind :revert :source nil)
   (let* ((dirs (mapcar #'cdr
                        (reverse (%source-checkpoint-generations)))))
    (if (null dirs)
        (list :restored 0
              :refreshed 0
              :image :no-image-change
              :reason "没有可回滚的回合"
              :image-identity (eikonal.editor.platform:image-identity))
        (let* ((dir (first dirs))
               (meta (%source-checkpoint-meta dir))
               (edits (%source-checkpoint-edit-count dir))
               (eval-changes-p
                 (and meta
                      (> (getf (eikonal.editor.platform:platform-image-state)
                               :mutation-generation)
                         (getf meta :mutation-generation))))
               (paths '())
               (buffer-restores '())
               (failures '()))
          (dolist (path-file (directory (merge-pathnames "*.path" dir)))
            (let* ((base (pathname-name path-file))
                   (snapshot (merge-pathnames (format nil "~a.snapshot" base) dir))
                   (buffer-snapshot (merge-pathnames
                                     (format nil "~a.buffer-snapshot" base) dir))
                   (original
                     (handler-case
                         (string-trim '(#\Space #\Tab #\Newline)
                                      (%source-checkpoint-read path-file))
                       (error (condition)
                         (push (list :path path-file :stage :read-path
                                     :reason (princ-to-string condition))
                               failures)
                         nil))))
              (when (and original snapshot (probe-file snapshot))
                (let ((text (%source-checkpoint-read snapshot))
                      (buffer-text (and (probe-file buffer-snapshot)
                                        (%source-checkpoint-read buffer-snapshot))))
                  (eikonal.file-io:call-with-atomic-output-file
                   original
                   (lambda (out) (write-string text out)))
                  (push original paths)
                  (when buffer-text
                    (push (list original buffer-text (string= text buffer-text) text)
                          buffer-restores))))))
          ;; Restore packages before deleting the generation directory.
          (multiple-value-bind (package-restored package-failures)
              (%restore-package-checkpoint
               (parse-integer (car (last (pathname-directory dir)))))
            (declare (ignore package-restored))
            (setf failures (append failures package-failures)))
          (handler-case
              (uiop:delete-directory-tree dir :validate t)
            (error (condition)
              (push (list :path dir :stage :delete-generation
                          :reason (princ-to-string condition))
                    failures)))
          (let* ((paths (nreverse paths))
                 (count (length paths))
                 (identity (eikonal.editor.platform:image-identity))
                 (loaded (eikonal.editor.platform:platform-image-loaded-file-names))
                 (affected
                   (remove-if-not
                    (lambda (path)
                      (handler-case
                          (let ((truename
                                  (uiop:probe-file*
                                   (uiop:parse-native-namestring path))))
                            (and truename
                                 (member (namestring truename) loaded
                                         :test #'equal)))
                        (error (condition)
                          (push (list :path path :stage :resolve-affected
                                      :reason (princ-to-string condition))
                                failures)
                          ;; A path we cannot resolve may still be live-loaded:
                          ;; conservatively keep it in the reload/restart set.
                          t)))
                    paths)))
            (multiple-value-bind (refreshed refresh-failures)
                (%refresh-reverted-buffers
                 paths frame :texts (nreverse buffer-restores))
              (setf failures (append failures refresh-failures))
            (cond
              ((null paths)
               (if eval-changes-p
                   (list :restored 0
                         :refreshed refreshed
                         :image :restart-required
                         :edits edits
                         :eval-changes-p t
                         :failed failures
                         :reason "这一回合只有 eval 定义（没有源文件）；in-image 回滚不支持，重启或重放旧定义"
                         :image-identity identity)
                   (list :restored 0
                         :refreshed refreshed
                         :image :no-image-change
                         :edits edits
                         :failed failures
                         :reason "这一回合只恢复了包/配置，没有源文件"
                         :image-identity identity)))
              ((null affected)
               (if eval-changes-p
                   (list :restored count
                         :refreshed refreshed
                         :image :restart-required
                         :edits edits
                         :eval-changes-p t
                         :failed failures
                         :reason "源文件已恢复，但这一回合另有 eval 定义仍在 image 里；重启或重放旧定义"
                         :image-identity identity)
                   (list :restored count
                         :refreshed refreshed
                         :image :no-image-change
                         :edits edits
                         :failed failures
                         :reason "源文件已恢复；这些文件没有装进当前 image"
                         :image-identity identity)))
              ((not reload)
               (list :restored count
                     :refreshed refreshed
                     :image :reload-required
                     :affected (length affected)
                     :edits edits
                     :failed failures
                     :reason (format nil "源文件已恢复；~d 个文件的定义仍在 image 里，重载或重启后才回到旧行为"
                                      (length affected))
                     :image-identity (eikonal.editor.platform:image-identity)))
              (t
               ;; Check every affected file before evaluating any: a
               ;; structural form must refuse the whole reload, not leave the
               ;; first files installed and the rest not.
               (let ((problem nil)
                     (units '()))
                 (handler-case
                     (dolist (path affected)
                       ;; IS1.1: read once and keep the unit; the reload below
                       ;; passes it to %LOAD-FILE-INTO-IMAGE instead of re-reading.
                       (let ((unit (eikonal.editor.platform:read-source-unit path)))
                         (eikonal.editor.platform:validate-source-unit unit)
                         (push (cons path unit) units)))
                   (eikonal.editor.platform:load-restart-required (condition)
                     (setf problem (princ-to-string condition)))
                   (error (condition)
                     (setf problem (princ-to-string condition))))
                 (if problem
                     (progn
                       (list :restored count
                             :refreshed refreshed
                             :image :restart-required
                             :affected (length affected)
                             :failed failures
                             :reason problem
                             :image-identity (eikonal.editor.platform:image-identity)))
                     (let ((reloaded '())
                           (failed nil))
                       (dolist (pair (nreverse units))
                         (let ((path (car pair)))
                           (handler-case
                               (progn
                                 (eikonal.editor.platform:%load-file-into-image
                                  path :require-repo t :unit (cdr pair))
                                 (push path reloaded))
                             (eikonal.editor.platform:load-restart-required (condition)
                               (setf failed (list :path path
                                                  :reason (princ-to-string condition)))
                               (return))
                             (error (condition)
                               (setf failed (list :path path
                                                  :reason (princ-to-string condition)))
                               (return)))))
                       ;; The transaction layer records DRIFT :REVERTED from
                       ;; the :RELOADED/:RELOAD-REQUIRED result; the nested
                       ;; loads have already moved the code generation.
                       (if failed
                           (list :restored count
                                 :refreshed refreshed
                                 :image :restart-required
                                 :affected (length affected)
                                 :reloaded-files (nreverse reloaded)
                                 :failed-file failed
                                 :failed failures
                                 :reason (getf failed :reason)
                                 :image-identity (eikonal.editor.platform:image-identity))
                           (list :restored count
                                 :refreshed refreshed
                                 :image :reloaded
                                 :affected (length affected)
                                 :edits edits
                                 :reloaded-files (nreverse reloaded)
                                 :failed failures
                                 :reason (format nil "源文件已恢复，并重装了 ~d 个文件"
                                                  (length reloaded))
                                 :image-identity (eikonal.editor.platform:image-identity)))))))))))))))

(defun %revert-rollback-status (result)
  "Classify a revert result as :COMPLETE, :PARTIAL or :RESTART-REQUIRED."
  (case (getf result :image)
    ((:reloaded :no-image-change)
     (if (getf result :failed) :partial :complete))
    (:reload-required :partial)
    (:restart-required :restart-required)
    (t :unknown)))

(defun %revert-last-turn (&key frame (reload nil))
  "Copy the newest checkpoint generation's snapshots back; report the image.

Adds :ROLLBACK-STATUS to the raw result: :COMPLETE when the files came back and
either no live definition is pending or the reload finished; :PARTIAL when the
source is back but live definitions still need a reload; :RESTART-REQUIRED when
a structural change or failed reload leaves the image on the new code."
  (let ((result (%revert-last-turn-raw :frame frame :reload reload)))
    (append result (list :rollback-status (%revert-rollback-status result)))))

(defun %source-save-and-load (target save load frame &key form-text form-package)
  "Save TARGET (a buffer) and optionally load it; answer the save/load plist.

The buffer edit already happened through the document transaction.  SAVE uses
SAVE-BUFFER-FILE on the frame thread; a buffer without a file is refused here so
SAVE never falls into SAVE-BUFFER-AS's minibuffer prompt on the frame thread.

LOAD implies SAVE.  With FORM-TEXT (LISP-SOURCE replace-form) only the replaced
text is loaded, through %LOAD-FORM-INTO-IMAGE; without it (write-file) the whole
file is loaded, as before.  Structural refusals signal LOAD-RESTART-REQUIRED,
which is classified by type, not by message text."
  (let ((save (or save load))
        (saved-path nil)
        (save-error nil)
        (load-status (if load :skipped nil))
        (load-result nil)
        (load-error nil)
        (restart-condition nil))
    (when save
      (cond
        ((not (typep target 'base:buffer))
         (setf save-error "目标不是可保存的文件缓冲区"))
        ; swallow-ok: buffer-file 属性探测回落；保存路径随后报告没有文件，不吞保存结果
        ((null (ignore-errors (buffer-file target)))
         (setf save-error "缓冲区还没有文件；先给文件命名，save 不会弹出另存为。"))
        (t
         (handler-case
             (let ((saved (save-buffer-file target frame)))
               (when saved
                 (setf saved-path (namestring saved))))
           (error (condition)
             (setf save-error (princ-to-string condition))))
         (unless saved-path
           (setf save-error (or save-error "缓冲区没有保存（只读/无文件？）"))))))
    (when load
      (cond
        ((null saved-path)
         (setf load-status :failed
               load-error (or save-error "没有保存成功，未装载")))
        (t
         (handler-case
             (setf load-result
                   (if (and form-text (plusp (length form-text)))
                       (eikonal.editor.platform:%load-form-into-image form-text saved-path
                                              :package form-package)
                       (eikonal.editor.platform:%load-file-into-image saved-path :require-repo t))
                   load-status :ok)
           (eikonal.editor.platform:load-restart-required (condition)
             (setf load-status :restart-required
                   load-error (princ-to-string condition)
                   restart-condition condition))
           (error (condition)
             (setf load-status :failed
                   load-error (princ-to-string condition)))))))
    (list :saved (and saved-path t)
          :save-path saved-path
          :save-error save-error
          :load-status load-status
          :load load-result
          :load-error load-error
          :restart-condition restart-condition
          :restart-required (and restart-condition
                                (eikonal.selfmod:selfmod-pending-restart-state))
          :image (eikonal.editor.platform:image-identity))))

(defun %source-page-snapshot (frame)
  "主编辑窗格当前显示的那一页。

缓冲区页返回 BUFFER（让 SHOW-BUFFER 恢复它，保留 line view 等既有语义）；
`.md` / `.eikon` 这类 tree document 页没有 BUFFER，返回它的 SESSION 对象。"
  (let* ((pane (and frame
                    ; swallow-ok: 源码修改前的当前页面快照是可选 UI 状态；找不到页面返回 NIL
                    (ignore-errors
                      (eikonal.editor.surface:main-surface-current-pane frame))))
         ; swallow-ok: 源码修改前的当前页面快照是可选 UI 状态；找不到页面返回 NIL
         (session (and pane (ignore-errors (document-surface-session pane))))
         ; swallow-ok: 源码修改前的当前页面快照是可选 UI 状态；找不到页面返回 NIL
         (document (and session (ignore-errors (base:session-document session)))))
    (cond
      ((typep document 'base:buffer) document)
      ((and session document) session)
      (t nil))))

(defun %source-restore-page (page frame)
  "把 PAGE 放回主编辑区：agent 改源码之前用户正在看的那一页。

源码写只是**写文件**；OPEN-PATH 会把要改的文件切成当前页面，写完就停在源文件
上，用户眼前那一页被换掉了（2026-12-08 报「每次思考完为什么默认给我打开了
eikonal 源代码文件？应该保持在当前页面」）。

PAGE 可能是 BUFFER，也可能是 tree document 的 SESSION（`.md` / `.eikon` 页）。
旧实现只认 `CURRENT-BUFFER`，文档页拿不到缓冲区就成了 NIL，源文件一开就再也
回不去（2026-12-15 报「在编辑面板打开源代码」）。恢复失败也不该把一次成功的写
算成失败。"
  (when (and page frame)
    ; swallow-ok: 源码写入后恢复之前页面是可选 UI 恢复；失败不改变写操作成功
    (ignore-errors
      (if (typep page 'base:buffer)
          (eikonal.editor.base:show-buffer page frame)
          (let ((document (base:session-document page)))
            (eikonal.editor.surface:show-session-in-main-surface frame page)
            (setf (frame-main-surface-tree-document frame)
                  (and (typep document 'base:tree-document) document)))))))

(defun lisp-source-replace-form (designator new-text
                                 &key index-number name revision dry-run frame
                                      save load)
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
         (when path
           (eikonal.selfmod:selfmod-check-path path :operation :write-source))
         (unless (integerp revision)
           (%source-error "DOCUMENT_CHANGED"
                          "replace 需要 revision；先 lisp-inspect {op:\"source-outline\"} 再带回来。"))
         (unless (eikonal.editor.platform:platform-source-write-enabled-p)
           (%source-error "RUNTIME_COMPILE_REFUSED"
                          "源码写没有开启（EIKONAL_AGENT_SOURCE_WRITE / RUNTIME_WRITE）"))
          (when (null frame)
            (%source-error "NO_FRAME" "替换需要在编辑器窗口里执行。"))
          (let ((page-before (unless document
                               (%source-page-snapshot frame)))
                (target document)
                (target-revision revision)
                ;; 源文件锚点可能属于另一个工作区；切页时别顺带把聊天面板换到
                ;; 那条（可能几千条历史的）会话上，否则重放转录会卡住 frame。
                (eikonal.editor.chat:*hold-chat-panel* t))
           (unless target
             (unless (eql revision (%source-text-stamp text))
               (%source-error "DOCUMENT_CHANGED"
                              "磁盘文本已经变了（stamp ~a，期望 ~a）。"
                              (%source-text-stamp text) revision))
             (unless (open-path (namestring path))
               (%source-error "BUFFER_NOT_FOUND" "打不开 ~a。" path))
             (setf target (or (eikonal.editor.platform:editor-edit-target path frame)
                              (eikonal.editor.base::editor-buffer-by-designator (namestring path) frame)))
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
           (let ((form-package (and (typep target 'base:buffer)
                                    ; swallow-ok: buffer-package/before 文本是 checkpoint 元数据；替换主路径 %SOURCE-APPLY-REPLACE 未吞
                                    (ignore-errors (base:buffer-package target)))))
             ;; IS1.4: record which form and the old/new span (the whole-file
             ;; snapshot above is still the restore source).
             (record-source-checkpoint path
                                       :form-index (getf form :index)
                                       :package form-package
                                       ; swallow-ok: buffer-package/before 文本是 checkpoint 元数据；替换主路径 %SOURCE-APPLY-REPLACE 未吞
                                       :before (ignore-errors
                                                 (subseq old-text start end))
                                       :after new-text
                                       :kind :replace-form
                                       :snapshot-text text))
           (let* ((result (%source-apply-replace
                           target target-revision start end new-text frame))
                  (form-package (and (typep target 'base:buffer)
                                     ; swallow-ok: buffer-package/before 文本是 checkpoint 元数据；替换主路径 %SOURCE-APPLY-REPLACE 未吞
                                     (ignore-errors (base:buffer-package target)))))
              (prog1
                  (append
                   (list :status :ok
                         :dry-run nil
                         :path (and path (namestring path))
                         :index (getf form :index)
                         :name (getf form :name)
                         :start start
                         :end end
                         :revision-before (getf result :revision-before)
                         :revision-after (getf result :revision-after)
                         :undo-count (or (getf result :undo-count) 1))
                   (%source-save-and-load target save load frame
                                          :form-text new-text
                                          :form-package form-package)
                   (list :old-text old-text
                         :new-text new-text))
                ;; 保存/装载都做完再放回用户原来那一页：中途切回去等于一边改一边抢页面。
                (%source-restore-page page-before frame)))))))))

(defun lisp-source-write-file (designator new-text
                                &key revision dry-run save load frame)
  "Replace the whole of DESIGNATOR's buffer/file with NEW-TEXT.

REVISION is mandatory, like LISP-SOURCE-REPLACE-FORM: the document revision for
an open buffer, or the file stamp from OUTLINE for a file that is not open.  A
not-open file is opened first; the disk is never written directly.  DRY-RUN
previews.  SAVE/LOAD are the same chain as REPLACE-FORM."
  (unless (stringp new-text)
    (%source-error "REPLACE_READ_ERROR" "new-text 必须是字符串。"))
  ;; A whole-file write is a Lisp source edit: check delimiters before opening
  ;; the target or recording a checkpoint.
  (eikonal.lisp-mode:validate-lisp-form-for-tool
   new-text :operation :source)
  (multiple-value-bind (text document path) (%source-current-text designator frame)
    (let ((target document)
          (target-revision revision)
          (old-text text)
          ;; 用户在看的这一页；改名/写文件不该把它换成源文件（见 %SOURCE-RESTORE-PAGE）。
          (page-before (unless document
                         (%source-page-snapshot frame)))
          ;; 见 LISP-SOURCE-REPLACE-FORM 里同一绑定：内部切页不动聊天面板。
          (eikonal.editor.chat:*hold-chat-panel* t))
      (cond
        (dry-run
         (list :status :ok
               :dry-run t
               :path (and path (namestring path))
               :revision (if document
                             (doc:document-revision document)
                             revision)
               :old-text old-text
               :new-text new-text
               :diff (%source-diff old-text new-text)))
        (t
         (when path
           (eikonal.selfmod:selfmod-check-path path :operation :write-source))
         (unless (integerp revision)
           (%source-error "DOCUMENT_CHANGED"
                          "write-file 需要 revision；先 lisp-inspect {op:\"source-outline\"} 再带回来。"))
         (unless (eikonal.editor.platform:platform-source-write-enabled-p)
           (%source-error "RUNTIME_COMPILE_REFUSED"
                          "源码写没有开启（EIKONAL_AGENT_SOURCE_WRITE / RUNTIME_WRITE）"))
         (when (null frame)
           (%source-error "NO_FRAME" "write-file 需要在编辑器窗口里执行。"))
         (unless target
           (unless (eql revision (%source-text-stamp text))
             (%source-error "DOCUMENT_CHANGED"
                            "磁盘文本已经变了（stamp ~a，期望 ~a）。"
                            (%source-text-stamp text) revision))
           (unless (open-path (namestring path))
             (%source-error "BUFFER_NOT_FOUND" "打不开 ~a。" path))
           (setf target (or (eikonal.editor.platform:editor-edit-target path frame)
                            (eikonal.editor.base::editor-buffer-by-designator (namestring path) frame)))
           (unless target
             (%source-error "BUFFER_NOT_FOUND" "打开后仍找不到 ~a 的缓冲区。" path))
           (setf target-revision (doc:document-revision target))
           ;; The file could have changed between the stamp check and OPEN-PATH.
           ;; Replace the text the buffer actually holds, and refuse if it is no
           ;; longer the text the caller's revision was computed from.
           (let ((opened-text (doc:document-plain-text target)))
             (unless (eql revision (%source-text-stamp opened-text))
               (%source-error "DOCUMENT_CHANGED"
                              "打开后的文本与 outline 不一致，write-file 已取消。"))
             (setf text opened-text
                   old-text opened-text)))
         (when (and document
                    (not (eql revision (doc:document-revision document))))
           (%source-error "DOCUMENT_CHANGED"
                          "缓冲区 revision ~a 与传入的 ~a 不一致。"
                          (doc:document-revision document) revision))
         (record-source-checkpoint path
                                   :before old-text
                                   :after new-text
                                   :kind :write-file
                                   :snapshot-text text)
          (let ((result (%source-apply-replace
                         target target-revision 0 (length text) new-text frame)))
            (prog1
                (append
                 (list :status :ok
                       :dry-run nil
                       :path (and path (namestring path))
                       :revision-before (getf result :revision-before)
                       :revision-after (getf result :revision-after)
                       :undo-count (or (getf result :undo-count) 1))
                 (%source-save-and-load target save load frame)
                 (list :old-text old-text :new-text new-text))
              ;; 保存/装载做完再放回用户原来那一页。
              (%source-restore-page page-before frame))))))))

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
  (unless (eikonal.editor.platform:platform-lisp-write-enabled-p)
    (error "RUNTIME_COMPILE_REFUSED: 运行时写没有开启（EIKONAL_AGENT_RUNTIME_WRITE）"))
  (let* ((path (handler-case (uiop:ensure-pathname file) (error () nil)))
         (truename (and path (uiop:probe-file* path))))
    (unless (and truename
                 (eikonal.editor.platform:image-source-root-p truename))
      (error "RUNTIME_COMPILE_REFUSED: 只允许编译 eikonal 仓库、工作区或 EIKONAL_DEV_ROOTS 里的文件，~a"
             file))
    (eikonal.selfmod:selfmod-check-path truename :operation :compile-file)
    ;; --compile-load must not become a second, unwhitelisted loader: apply the
    ;; same top-level operator check before COMPILE-FILE runs EVAL-WHEN.
    (when load
      ;; IS1.1: the same single reader the load path uses; no separate pre-read.
      (eikonal.editor.platform:validate-source-unit
       (eikonal.editor.platform:read-source-unit truename)))
    (eval-compile-file truename :package package :load load)))

(defparameter +read-file-max-bytes+ (* 8 1024 1024)
  "Largest file EDITOR-READ-FILE will read from disk in one call.

The buffer branch is bounded by what the editor already holds; the disk branch
used to slurp the whole file before the tool windowed it, so a log file could
stall or OOM the image.  Larger files stay available through the harness READ
tool, which has its own window." )

(defun %resolve-directory-root (path)
  "PATH as a directory pathname with any .. components resolved.

Environment/session paths arrive as e.g.
`.../dev/agent-eval/../../_eikonal-fasl/...`; UIOP's SUBPATHP is lexical, so an
unresolved `..` makes a legitimate child look outside the root.  TRUENAME
resolves it; a directory that does not exist yet keeps its lexical form."
  (when path
    (let ((dir (uiop:ensure-directory-pathname path)))
      ; swallow-ok: 目录 truename 解析回落 lexical path
      (or (ignore-errors (truename dir)) dir))))

(defun %resolve-file-path (path)
  "PATH as a file pathname with a resolved directory (the file need not exist)."
  ; swallow-ok: 路径 truename/directory/name 解析回落 lexical path
  (or (ignore-errors (truename path))
      ; swallow-ok: 路径 truename/directory/name 解析回落 lexical path
      (let* ((directory (ignore-errors
                          (uiop:pathname-directory-pathname path)))
             (root (and directory (%resolve-directory-root directory)))
             ; swallow-ok: 路径 truename/directory/name 解析回落 lexical path
             (name (ignore-errors (file-namestring path))))
        (if (and root name)
            (merge-pathnames name root)
            path))))

(defun %read-file-allowed-p (truename workspace)
  "Whether a disk read may read TRUENAME: the eikonal checkout or WORKSPACE.

Open buffers are allowed by the buffer branch (the user opened them).  This is
the disk fallback's boundary: EDITOR-READ-FILE is a source tool, not a second
unbounded READ, and it must not become a way around the harness file policy."
  (let ((root (%resolve-directory-root (eikonal.editor.platform:platform-eikonal-root)))
        (workspace (%resolve-directory-root workspace)))
    (or (and root (uiop:subpathp truename root))
        (and workspace (uiop:subpathp truename workspace)))))

(defun %screenshot-path-allowed-p (path workspace)
  "Whether a screenshot may be written at PATH: the temp dir or the conversation
WORKSPACE.

The agent-facing snapshot used to accept an arbitrary path from an
editor-read action space, which made a read-only mode able to overwrite any
writable file with PNG bytes.  Temporary screenshots default to /tmp; the user
state dir is deliberately not allowed.  The socket keeps its own path; this
gate is only the in-process tool's."
  (let ((path (%resolve-file-path path))
        (workspace (%resolve-directory-root workspace))
        (temp (%resolve-directory-root (uiop:temporary-directory)))
        (eikonal-temp (%resolve-directory-root
                       (eikonal.chat:chat-temp-directory))))
    (or (and workspace (uiop:subpathp path workspace))
        (and temp (uiop:subpathp path temp))
        (and eikonal-temp (uiop:subpathp path eikonal-temp)))))

(defmethod eikonal.editor.platform:platform-agent-query (op args &optional frame)
  "PLATFORM-QUERY method for the in-process agent tools.

The socket ops and these tools call the same functions; there is one
implementation and two adapters.  COMPILE-FILE here never loads: loading is the
gated LISP-LOAD-FILE path, not a read-only compile.  FRAME is needed by the
source ops: a buffer's text is frame-owned, and an unopened file must be opened
on the frame thread."
  (case op
    (:lisp-compile-file
     (%agent-compile-file (getf args :file) :package (getf args :package)))
    (:run-test-image
     (eikonal.editor.platform:platform-run-test-image :timeout (or (getf args :timeout) 120)))
    (:lisp-compile-load
     (%agent-compile-file (getf args :file) :package (getf args :package)
                          :load t))
    (:screenshot
     (let* ((frame (or frame
                       (and (fboundp 'eikonal.editor.platform:eval-target-frame)
                            (funcall 'eikonal.editor.platform:eval-target-frame))))
            (raw-path (getf args :path))
            (workspace (getf args :workspace))
            (workspace-dir (and workspace (%resolve-directory-root workspace)))
            (path (cond
                    ((and (stringp raw-path) (plusp (length raw-path)))
                     (let ((given (uiop:ensure-pathname raw-path)))
                       (cond
                         ((uiop:absolute-pathname-p given) given)
                         (workspace-dir (merge-pathnames given workspace-dir))
                         (t (error "RUNTIME_COMPILE_REFUSED: 截图需要会话工作区，不能用当前目录兜底：~a" raw-path)))))
                    (t
                     (funcall 'eikonal.editor.platform:default-screenshot-path :png)))))
       (unless (%screenshot-path-allowed-p path (getf args :workspace))
         (error "RUNTIME_COMPILE_REFUSED: 截图只允许写临时目录或会话工作区，~a 不在允许的根里；不要把测试产物写进 ~/.eikonal.d/。"
                path))
       (ensure-directories-exist path)
       (let ((row (funcall 'eikonal.editor.platform:frame-screenshot frame :path path
                           :format (or (getf args :format) :png))))
         ;; EV1: a screenshot without the scene it came from is not evidence.
         ;; Record image id/window/focus/panes/composer + mtime + sha256 in a
         ;; sidecar; finish compares this with the turn and current scene.
         (append row
                 (list :scene-evidence
                       (eikonal.editor.platform::platform-write-screenshot-scene
                        path
                        (eikonal.editor.platform:platform-scene frame)))))))
    (:read-file
     (let* ((path (getf args :path))
            (workspace (getf args :workspace))
            ; swallow-ok: agent query 的目标/路径/修改标记/外部变更探测回落为缺省
            (target (and frame (ignore-errors (eikonal.editor.platform:editor-edit-target path frame)))))
       (if target
           ; swallow-ok: agent query 的目标/路径/修改标记/外部变更探测回落为缺省
           (let ((target-path (or (ignore-errors (document-pathname target)) path)))
             (list :source :buffer
                   :path (if (pathnamep target-path)
                             (namestring target-path)
                             target-path)
                   :text (doc:document-plain-text target)
                   ; swallow-ok: agent query 的目标/路径/修改标记/外部变更探测回落为缺省
                   :modified (not (null (ignore-errors (base:buffer-modified-p target))))
                   :revision (doc:document-revision target)
                   :disk-stale (and (fboundp 'buffer-external-change-p)
                                    ; swallow-ok: agent query 的目标/路径/修改标记/外部变更探测回落为缺省
                                    (ignore-errors
                                      (buffer-external-change-p target)))))
           (let ((truename (and path (%source-designator-path path))))
             (unless truename
               (error "READ_FILE_NOT_FOUND: ~s（相对路径已试当前目录、eikonal 仓库根和工作区根；用 editor {op:\"buffers\"} 看打开的缓冲，或让用户用 C-x C-f 打开）"
                      path))
             (unless (%read-file-allowed-p truename workspace)
               (error "RUNTIME_COMPILE_REFUSED: read-file 只读 eikonal 仓库或会话工作区内的文件，~a 不在允许的根里"
                      truename))
             (let ((size (with-open-file (in truename
                                             :element-type '(unsigned-byte 8))
                           (file-length in))))
               (when (> size +read-file-max-bytes+)
                 (error "READ_FILE_TOO_LARGE: ~a 是 ~a 字节，超过上限 ~a；用 read 的窗口读"
                        truename size +read-file-max-bytes+)))
             (list :source :disk
                   :path (namestring truename)
                   :text (uiop:read-file-string truename)
                   :modified nil
                   :revision nil)))))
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
                               :save (getf args :save)
                               :load (getf args :load)
                               :frame frame))
    (:lisp-source-write-file
     (lisp-source-write-file (getf args :path)
                             (getf args :text)
                             :revision (getf args :revision)
                             :dry-run (getf args :dry-run)
                             :save (getf args :save)
                             :load (getf args :load)
                             :frame frame))
    (otherwise
     (error "未知的 agent 查询：~s" op))))
