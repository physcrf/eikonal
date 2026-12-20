;;; ASDF traversal and source-metadata extraction for EIKONAL.PROJECT.
;;;
;;; This file owns three things:
;;;   1. discovery: load the checkout's .asd files (ASDF is the build truth) and
;;;      walk the component tree of every local system;
;;;   2. parsing: read a component's file head, DEFPACKAGE and top-level
;;;      definitions without compiling or loading it;
;;;   3. caching: a process-local index, plus _eikonal-fasl/project-index.sexp
;;;      validated by git commit + (path mtime size) so a fresh image can skip
;;;      the scan when nothing changed.
;;;
;;; The parser never uses the CL reader on project sources: symbols like
;;; CLIM:FRAME do not have to exist in the querying image, and #. must not run.
;;; It scans characters, skipping strings, line/block comments, |escaped|
;;; symbols and #\char literals while tracking parens and line numbers.
(cl:in-package #:eikonal.project)

;;; ---------------------------------------------------------------------------
;;; Directory walk
;;; ---------------------------------------------------------------------------

(defparameter +project-ignored-directories+
  '(".git" "_eikonal-fasl" "dist" ".mutation-fasl" ".mutation-worktree"
    "__pycache__")
  "Directory names never descended into: build caches, archives, git metadata.")

(defun %ignored-directory-p (name)
  (or (member name +project-ignored-directories+ :test #'string-equal)
      (and (plusp (length name)) (char= #\. (char name 0)))))

(defun %walk-files (directory pattern)
  "All files matching PATTERN under DIRECTORY, skipping ignored directories."
  (let ((result '())
        (seen (make-hash-table :test #'equal)))
    (labels ((walk (dir)
               (let ((truename (handler-case (truename dir) (error () nil))))
                 (when (and truename (not (gethash truename seen)))
                   (setf (gethash truename seen) t)
                   (dolist (sub (uiop:subdirectories dir))
                     (let ((name (car (last (pathname-directory sub)))))
                       (unless (%ignored-directory-p name)
                         (walk sub))))
                   (dolist (file (uiop:directory-files dir pattern))
                     (push file result))))))
      (walk directory))
    (nreverse result)))

(defun %asd-files (root)
  "Every .asd under ROOT, sorted; this is how unloaded systems enter the index."
  (sort (%walk-files root "*.asd") #'string< :key #'namestring))

;;; ---------------------------------------------------------------------------
;;; Discovery
;;; ---------------------------------------------------------------------------

(defun %test-system-p (name)
  "Test-only systems are outside the project map (they exist to run checks)."
  (or (member name '("eikonal.test" "eikonal.checks") :test #'string=)
      (uiop:string-suffix-p name "/tests")
      (uiop:string-suffix-p name "/test")))

(defun %external-system-p (name)
  "Vendored systems: kept as dependency boundaries, never file-indexed."
  (or (string= name "eikonal.text.editing")
      (uiop:string-prefix-p "eikonal.utilities.print-items" name)))

(defun %under-root-p (path root)
  (handler-case
      (uiop:subpathp (truename path) (truename root))
    (error () nil)))

(defun %register-asd-files (root)
  "Load every .asd under ROOT so MAP-SYSTEMS can see systems not yet needed.

The system currently being loaded (EIKONAL.PROJECT itself) is skipped: ASDF is
already defining it and a second LOAD-ASD would redefine components mid-load.
Errors are collected and ignored on purpose: one broken sibling .asd must not
make the whole query surface unusable; PROJECT-CHECK reports the gap."
  ; swallow-ok: 项目索引的 ASDF 元数据/来源签名/缓存写入回落；源文件不变
  (let* ((own (ignore-errors
               (asdf:system-source-file (asdf:find-system "eikonal.project"))))
         ; swallow-ok: 项目索引的 ASDF 元数据/来源签名/缓存写入回落；源文件不变
         (own-truename (and own (ignore-errors (truename own)))))
    (dolist (file (%asd-files root))
      (unless (and own-truename
                   ; swallow-ok: 项目索引的 ASDF 元数据/来源签名/缓存写入回落；源文件不变
                   (ignore-errors (equal (truename file) own-truename)))
        (handler-case (asdf:load-asd file)
          (error () nil))))))

(defun %local-systems (root)
  "Defined systems whose .asd lives under ROOT, sorted by name."
  (let ((systems '()))
    (asdf:map-systems
     (lambda (system)
       ; swallow-ok: 项目索引的 ASDF 元数据/来源签名/缓存写入回落；源文件不变
       (let ((source (ignore-errors (asdf:system-source-file system))))
         (when (and source (%under-root-p source root))
           (push system systems)))))
    (sort systems #'string< :key (lambda (system)
                                   (project-system-key
                                    (asdf:component-name system))))))

(defun %system-description (system)
  ; swallow-ok: 项目索引的 ASDF 元数据/来源签名/缓存写入回落；源文件不变
  (let ((description (ignore-errors (asdf/component:component-description system))))
    (and (stringp description) description)))

(defun %system-deps (system)
  "Forward :DEPENDS-ON edges, normalized and de-duplicated, order preserved."
  (let ((deps '()))
    (dolist (designator (asdf:system-depends-on system))
      (let ((name (project-dependency-name designator)))
        (when name
          (pushnew name deps :test #'string-equal))))
    (nreverse deps)))

(defun %system-loaded-p (name)
  (and (member name (asdf:already-loaded-systems) :test #'string-equal) t))

(defun %system-files (system)
  "Relative paths of every CL source component, recursively."
  (let ((files '()))
    (labels ((walk (component)
               (cond
                 ((typep component 'asdf:cl-source-file)
                  (let ((pathname (asdf:component-pathname component)))
                    (when pathname (push pathname files))))
                 (t
                  (dolist (child (asdf:component-children component))
                    (walk child))))))
      (walk system))
    (nreverse files)))

;;; ---------------------------------------------------------------------------
;;; Character scanner
;;; ---------------------------------------------------------------------------

(defun %whitespace-char-p (char)
  (member char '(#\Space #\Tab #\Newline #\Return #\Page) :test #'char=))

(defun %delimiter-char-p (char)
  (or (%whitespace-char-p char)
      (member char '(#\( #\) #\" #\; #\' #\` #\,) :test #'char=)))

(defun %skip-block-comment (text position)
  "POSITION is at #|; return the index just past the matching |# (nesting ok)."
  (let ((length (length text))
        (depth 1)
        (position (+ position 2)))
    (loop while (and (< position length) (plusp depth))
          do (let ((char (char text position)))
               (cond
                 ((and (char= char #\#)
                       (< (1+ position) length)
                       (char= #\| (char text (1+ position))))
                  (incf depth)
                  (incf position 2))
                 ((and (char= char #\|)
                       (< (1+ position) length)
                       (char= #\# (char text (1+ position))))
                  (decf depth)
                  (incf position 2))
                 (t (incf position)))))
    position))

(defun %skip-string (text position)
  "POSITION is at the opening quote; return the index past the closing quote."
  (let ((length (length text))
        (position (1+ position)))
    (loop while (< position length)
          do (let ((char (char text position)))
               (cond ((char= char #\\)
                      (incf position 2))
                     ((char= char #\")
                      (return (1+ position)))
                     (t (incf position))))
          finally (return (min position length)))))

(defun %skip-escaped-symbol (text position)
  "POSITION is at |; return the index past the closing | (\\\\ escapes)."
  (let ((length (length text))
        (position (1+ position)))
    (loop while (< position length)
          do (let ((char (char text position)))
               (cond ((char= char #\\)
                      (incf position 2))
                     ((char= char #\|)
                      (return (1+ position)))
                     (t (incf position))))
          finally (return (min position length)))))

(defun %skip-char-literal (text position)
  "POSITION is at #\\; return the index past the character or character name."
  (let* ((length (length text))
         (start (+ position 2)))
    (if (>= start length)
        length
        (let ((char (char text start)))
          (if (%delimiter-char-p char)
              (1+ start)
              (loop for index from start below length
                    when (%delimiter-char-p (char text index))
                      do (return index)
                    finally (return length)))))))

(defun %skip-space-and-comments (text position)
  (let ((length (length text)))
    (loop
      (when (>= position length) (return position))
      (let ((char (char text position)))
        (cond
          ((%whitespace-char-p char) (incf position))
          ((char= char #\;)
           (setf position (or (position #\Newline text :start position) length)))
          ((and (char= char #\#)
                (< (1+ position) length)
                (char= #\| (char text (1+ position))))
           (setf position (%skip-block-comment text position)))
          (t (return position)))))))

(defun %read-string-token (text position)
  "Read a double-quoted string starting at POSITION; return text and next index."
  (let ((length (length text))
        (position (1+ position))
        (chars '()))
    (loop while (< position length)
          do (let ((char (char text position)))
               (cond
                 ((char= char #\")
                  (return (values (coerce (nreverse chars) 'string) (1+ position))))
                 ((char= char #\\)
                  (when (< (1+ position) length)
                    (push (char text (1+ position)) chars))
                  (incf position 2))
                 (t (push char chars) (incf position))))
          finally (return (values (coerce (nreverse chars) 'string)
                                  (min position length))))))

(defun %read-escaped-symbol-token (text position)
  "Read a |escaped symbol| starting at POSITION; return text and next index."
  (let ((length (length text))
        (position (1+ position))
        (chars '()))
    (loop while (< position length)
          do (let ((char (char text position)))
               (cond
                 ((char= char #\|)
                  (return (values (coerce (nreverse chars) 'string) (1+ position))))
                 ((char= char #\\)
                  (when (< (1+ position) length)
                    (push (char text (1+ position)) chars))
                  (incf position 2))
                 (t (push char chars) (incf position))))
          finally (return (values (coerce (nreverse chars) 'string)
                                  (min position length))))))

(defun %read-atom-token (text position)
  "Read one bare token (symbol, number, #:foo, #+sbcl, #.) from POSITION."
  (let ((length (length text))
        (start position))
    (loop while (< position length)
          do (let ((char (char text position)))
               (when (%delimiter-char-p char)
                 (return))
               (incf position)))
    (values (subseq text start position) position)))

(defun %source-token (text position)
  "Next token at/after POSITION: VALUES(kind, text, start, next).

Kinds are :OPEN, :CLOSE, :STRING, :SYMBOL, :PREFIX or NIL at end of file.
START is the opening paren for :OPEN (for #( it is the paren, not the #), so
%FORM-END can be called with it directly."
  (let ((length (length text)))
    (setf position (%skip-space-and-comments text position))
    (when (>= position length)
      (return-from %source-token (values nil nil position position)))
    (let ((char (char text position)))
      (cond
        ((char= char #\() (values :open "(" position (1+ position)))
        ((char= char #\)) (values :close ")" position (1+ position)))
        ((char= char #\")
         (multiple-value-bind (string next) (%read-string-token text position)
           (values :string string position next)))
        ((char= char #\|)
         (multiple-value-bind (string next) (%read-escaped-symbol-token text position)
           (values :symbol string position next)))
        ((char= char #\') (values :prefix "'" position (1+ position)))
        ((char= char #\`) (values :prefix "`" position (1+ position)))
        ((char= char #\,)
         (if (and (< (1+ position) length)
                  (char= #\@ (char text (1+ position))))
             (values :prefix ",@" position (+ position 2))
             (values :prefix "," position (1+ position))))
        ((char= char #\#)
         (let ((next (and (< (1+ position) length) (char text (1+ position)))))
           (cond
             ((eql next #\()
              ;; #( reader syntax: report the paren so %FORM-END balances.
              (values :open "#(" (1+ position) (+ position 2)))
             ((eql next #\')
              (values :prefix "#'" position (+ position 2)))
             ((eql next #\|)
              (values :symbol "#|" position (%skip-block-comment text position)))
             ((eql next #\\)
              (let ((end (%skip-char-literal text position)))
                (values :symbol (subseq text position end) position end)))
             (t
              (multiple-value-bind (token end) (%read-atom-token text position)
                (values :symbol token position end))))))
        (t
         (multiple-value-bind (token end) (%read-atom-token text position)
           (values :symbol token position end)))))))

(defun %form-end (text start)
  "START is at an opening paren; return the index just past its matching close."
  (let ((length (length text))
        (position (1+ start))
        (depth 1))
    (loop while (and (< position length) (plusp depth))
          do (let ((char (char text position)))
               (cond
                 ((char= char #\")
                  (setf position (%skip-string text position)))
                 ((char= char #\;)
                  (setf position (or (position #\Newline text :start position) length)))
                 ((and (char= char #\#)
                       (< (1+ position) length)
                       (char= #\| (char text (1+ position))))
                  (setf position (%skip-block-comment text position)))
                 ((and (char= char #\#)
                       (< (1+ position) length)
                       (char= #\\ (char text (1+ position))))
                  (setf position (%skip-char-literal text position)))
                 ((char= char #\|)
                  (setf position (%skip-escaped-symbol text position)))
                 ((char= char #\()
                  (incf depth)
                  (incf position))
                 ((char= char #\))
                  (decf depth)
                  (incf position))
                 (t (incf position)))))
    (min position length)))

(defun %line-at (text position)
  "1-based line number of POSITION (0 = first character)."
  (1+ (count #\Newline text :end (min position (length text)))))

(defun %line-count (text)
  "Line count the way a file viewer shows it: final newline does not add one."
  (let ((newlines (count #\Newline text)))
    (if (and (plusp (length text))
             (not (char= #\Newline (char text (1- (length text))))))
        (1+ newlines)
        newlines)))

(defun %collapse-whitespace (string)
  (string-trim '(#\Space #\Tab #\Newline #\Return)
               (with-output-to-string (out)
                 (let ((pending nil))
                   (loop for char across string
                         do (if (%whitespace-char-p char)
                                (setf pending t)
                                (progn
                                  (when pending (write-char #\Space out))
                                  (setf pending nil)
                                  (write-char char out))))))))

(defun %token-name (kind token)
  (cond
    ((eq kind :string) token)
    ((null kind) nil)
    (t (project-symbol-name token))))

;;; ---------------------------------------------------------------------------
;;; DEFPACKAGE
;;; ---------------------------------------------------------------------------

(defun %clause-items (text position)
  "Read the items of a DEFPACKAGE clause; return (items . index after close).

POSITION is just after the clause keyword.  Items are (KIND . TEXT) pairs.
"
  (let ((depth 1)
        (items '()))
    (loop
      (multiple-value-bind (kind token start next) (%source-token text position)
        (declare (ignore start))
        (cond
          ((null kind)
           (return (values (nreverse items) next)))
          ((eq kind :open)
           (incf depth)
           (push (cons kind token) items)
           (setf position next))
          ((eq kind :close)
           (decf depth)
           (setf position next)
           (when (zerop depth)
             (return (values (nreverse items) position))))
          (t
           (push (cons kind token) items)
           (setf position next)))))))

(defun %package-item-name (item)
  (let ((kind (car item))
        (text (cdr item)))
    (if (eq kind :string)
        text
        (project-symbol-name text))))

(defun %parse-defpackage (form-text)
  "Return (values packages imports export-count package-line) for one form."
  (let ((packages '())
        (imports '())
        (exports 0)
        (line (%line-at form-text 0)))
    (multiple-value-bind (open-kind open-token open-start next)
        (%source-token form-text 0)
      (declare (ignore open-token open-start))
      (when (eq open-kind :open)
        (multiple-value-bind (head-kind head-token head-start head-next)
            (%source-token form-text next)
          (declare (ignore head-start))
          (when (and (eq head-kind :symbol)
                     (string= "DEFPACKAGE" (project-symbol-name head-token)))
            (multiple-value-bind (name-kind name-token name-start name-next)
                (%source-token form-text head-next)
              (declare (ignore name-start))
              (when (member name-kind '(:symbol :string))
                (pushnew (%token-name name-kind name-token) packages
                         :test #'string=)
                (let ((position name-next))
                  (loop
                    (multiple-value-bind (kind token start next)
                        (%source-token form-text position)
                      (declare (ignore token))
                      (cond
                        ((or (null kind) (eq kind :close))
                         (return))
                        ((not (eq kind :open))
                         (setf position next))
                        (t
                         (multiple-value-bind (clause-kind clause-token clause-start
                                               clause-next)
                             (%source-token form-text next)
                           (declare (ignore clause-start))
                           (if (and (member clause-kind '(:symbol :string))
                                    clause-token)
                               (let ((clause (project-keyword-name clause-token)))
                                 (multiple-value-bind (items after)
                                     (%clause-items form-text clause-next)
                                   (cond
                                     ((string= clause "USE")
                                      ;; Home packages are only the package being
                                      ;; defined; :USE is not a dependency edge the
                                      ;; index models (import-from is).
                                      nil)
                                     ((string= clause "IMPORT-FROM")
                                      (let ((package (find-if
                                                      (lambda (item)
                                                        (member (car item)
                                                                '(:symbol :string)))
                                                      items)))
                                        (when package
                                          (pushnew (%package-item-name package) imports
                                                   :test #'string=))))
                                     ((string= clause "EXPORT")
                                      (incf exports
                                            (count-if (lambda (item)
                                                        (member (car item)
                                                                '(:symbol :string)))
                                                      items)))
                                     ((string= clause "SHADOWING-IMPORT-FROM")
                                      (let ((package (find-if
                                                      (lambda (item)
                                                        (member (car item)
                                                                '(:symbol :string)))
                                                      items)))
                                        (when package
                                          (pushnew (%package-item-name package) imports
                                                   :test #'string=)))))
                                   (setf position after)))
                               (setf position (%form-end form-text start)))))))))))))))
    (values packages imports exports line)))

;;; ---------------------------------------------------------------------------
;;; Top-level definitions and file head
;;; ---------------------------------------------------------------------------

(defparameter +plain-definition-heads+
  '("DEFUN" "DEFMACRO" "DEFGENERIC" "DEFMETHOD" "DEFCLASS"))

(defun %plain-definition-head-p (head)
  (member head +plain-definition-heads+ :test #'string=))

(defun %command-definition-head-p (head)
  "DEFINE-COMMAND / DEFINE-USER-COMMAND / DEFINE-INTERNAL-COMMAND / ..."
  (and (>= (length head) 8)
       (uiop:string-prefix-p "DEFINE-" head)
       (string= "-COMMAND" head :start2 (- (length head) 8))))

(defun %definition-kind (head)
  (cond ((string= head "DEFUN") :function)
        ((string= head "DEFMACRO") :macro)
        ((string= head "DEFGENERIC") :generic)
        ((string= head "DEFMETHOD") :method)
        ((string= head "DEFCLASS") :class)
        ((%command-definition-head-p head) :command)
        (t nil)))

(defun %definition-name-and-end (text after-head)
  "Read the defined name (or the first item of a (name ...) form)."
  (multiple-value-bind (kind token start next) (%source-token text after-head)
    (cond
      ((eq kind :open)
       ;; (define-command (com-foo ...) ...) or (defun (setf foo) ...).
       (multiple-value-bind (first-kind first-token first-start first-next)
           (%source-token text next)
         (declare (ignore first-start))
         (let ((first-name (%token-name first-kind first-token)))
           (if (and first-name (string= first-name "SETF"))
               (multiple-value-bind (second-kind second-token second-start second-next)
                   (%source-token text first-next)
                 (declare (ignore second-start second-next))
                 (values (%token-name second-kind second-token)
                         (%form-end text start)))
               (values first-name (%form-end text start))))))
      ((member kind '(:symbol :string))
       (values (%token-name kind token) next))
      (t (values nil next)))))

(defun %definition-signature (text kind name-end)
  "The lambda list after NAME, or NIL for DEFCLASS and list-shaped forms."
  (unless (eq kind :class)
    (loop with position = name-end
          do (multiple-value-bind (token-kind token start next)
                 (%source-token text position)
               (declare (ignore token))
               (cond
                 ((null token-kind) (return nil))
                 ((eq token-kind :open)
                  (return (%collapse-whitespace
                           (subseq text start (%form-end text start)))))
                 ((member token-kind '(:symbol :prefix :string))
                  (setf position next))
                 (t (return nil)))))))

(defun %parse-definition (text head after-head form-start)
  "A definition plist, or NIL when the name could not be read."
  (let ((kind (%definition-kind head)))
    (multiple-value-bind (name name-end)
        (%definition-name-and-end text after-head)
      (when (and name kind)
        (list :kind kind
              :name name
              :line (%line-at text form-start)
              :signature (%definition-signature text kind name-end))))))

(defun %purpose-from-text (text file-name)
  "First line when it is a ;;; header, else NIL.  Strips \"file.lisp --- \"."
  (with-input-from-string (stream text)
    (loop for line = (read-line stream nil nil)
          while line
          do (let ((trimmed (string-trim '(#\Space #\Tab #\Return) line)))
               (cond
                 ((zerop (length trimmed)) nil)
                 ((and (>= (length trimmed) 3)
                       (string= trimmed ";;;" :end1 3))
                  (let ((body (string-left-trim '(#\; #\Space #\Tab) trimmed)))
                    (when file-name
                      (dolist (separator '(" --- " " -- "))
                        (let ((prefix (concatenate 'string file-name separator)))
                          (when (and (>= (length body) (length prefix))
                                     (string-equal body prefix
                                                   :end1 (length prefix)
                                                   :end2 (length prefix)))
                            (setf body (subseq body (length prefix)))))))
                    (return (and (plusp (length body)) body))))
                 (t (return nil)))))))

(defun %parse-source (text &key file-name)
  "Parse one file's head, home packages, imports and top-level definitions."
  (let ((position 0)
        (definitions '())
        (packages '())
        (imports '())
        (exports 0)
        (package-line nil))
    (loop
      (multiple-value-bind (kind token start next) (%source-token text position)
        (declare (ignore token))
        (when (null kind) (return))
        (setf position next)
        (when (eq kind :open)
          (multiple-value-bind (head-kind head-token head-start head-next)
              (%source-token text next)
            (declare (ignore head-start))
            (let ((head (and (eq head-kind :symbol)
                             (project-symbol-name head-token))))
              (cond
                ((and head (string= head "DEFPACKAGE"))
                 (let ((end (%form-end text start)))
                   (multiple-value-bind (found-packages found-imports found-exports found-line)
                       (%parse-defpackage (subseq text start end))
                     (declare (ignore found-line))
                     (setf packages (append packages found-packages)
                           imports (append imports found-imports)
                           exports (+ exports found-exports)
                           package-line (or package-line (%line-at text start))))
                   (setf position end)))
                ((and head (or (%plain-definition-head-p head)
                               (%command-definition-head-p head)))
                 (let ((definition (%parse-definition text head head-next start)))
                   (when definition (push definition definitions))
                   (setf position (%form-end text start))))
                (t
                 (setf position (%form-end text start)))))))))
    (list :purpose (%purpose-from-text text file-name)
          :packages (sort (remove-duplicates packages :test #'string=) #'string<)
          :imports (sort (remove-duplicates imports :test #'string=) #'string<)
          :exports exports
          :package-line package-line
          :definitions (sort definitions
                             (lambda (left right)
                               (< (getf left :line) (getf right :line)))))))

(defun %parse-file (root relative system)
  "PROJECT-FILE for one relative component path; SYSTEM is its first owner."
  (let* ((absolute (merge-pathnames relative root))
         (text (handler-case
                   (uiop:read-file-string absolute :external-format :utf-8)
                 (error () "")))
         (parsed (%parse-source text :file-name (file-namestring absolute))))
    (make-project-file
     :path relative
     :name (project-stem relative)
     :system system
     :layer (project-layer-for-path relative)
     :purpose (getf parsed :purpose)
     :packages (getf parsed :packages)
     :imports (getf parsed :imports)
     :definitions (getf parsed :definitions)
     :lines (%line-count text)
     :package-line (getf parsed :package-line))))

;;; ---------------------------------------------------------------------------
;;; Index assembly
;;; ---------------------------------------------------------------------------

(defun %timestamp ()
  (multiple-value-bind (second minute hour day month year)
      (decode-universal-time (get-universal-time))
    (format nil "~4,'0d-~2,'0d-~2,'0dT~2,'0d:~2,'0d:~2,'0d"
            year month day hour minute second)))

(defun %current-commit (root)
  (handler-case
      (string-trim '(#\Space #\Tab #\Newline #\Return)
                   (uiop:run-program '("git" "rev-parse" "--short" "HEAD")
                                     :directory (uiop:native-namestring root)
                                     :output :string
                                     :error-output :string
                                     :ignore-error-status t))
    (error () "unknown")))

(defun %build-index (&key (root (project-root)))
  (let* ((*project-root* (uiop:ensure-directory-pathname root))
         (root *project-root*)
         (index (make-project-index
                 :root root
                 :commit (%current-commit root)
                 :generated (%timestamp))))
    (%register-asd-files root)
    (dolist (system (%local-systems root))
      (let* ((name (project-system-key (asdf:component-name system)))
             ; swallow-ok: 项目索引的 ASDF 元数据/来源签名/缓存写入回落；源文件不变
             (source (ignore-errors (asdf:system-source-file system)))
             (source-relative (and source (project-relative-path source :root root)))
             (layer (if source-relative
                        (project-layer-for-path source-relative)
                        "其他"))
             (external-p (or (eq layer :external) (%external-system-p name))))
        (unless (%test-system-p name)
          (let ((record
                  (make-project-system
                   :name name
                   :source-file source-relative
                   :directory (and source-relative (directory-namestring source-relative))
                   :layer (if external-p :external layer)
                   :description (%system-description system)
                   :deps (%system-deps system)
                   :loaded-p (%system-loaded-p name)
                   :external-p external-p)))
            (unless external-p
              (let ((files '()))
                (dolist (pathname (%system-files system))
                  (let ((relative (project-relative-path pathname :root root)))
                    (when (and relative (not (member relative files :test #'string=)))
                      (push relative files)
                      (unless (gethash relative (project-index-files index))
                        (setf (gethash relative (project-index-files index))
                              (%parse-file root relative name))))))
                (setf (project-system-files record) (sort files #'string<)
                      (project-system-component-count record) (length files))))
            (setf (gethash name (project-index-systems index)) record)
            (push record (project-index-system-list index))))))
    (setf (project-index-system-list index)
          (sort (project-index-system-list index) #'string<
                :key #'project-system-name))
    (setf (project-index-file-list index)
          (sort (loop for path being the hash-keys of (project-index-files index)
                        collect path)
                #'string<))
    (%finish-index index root)
    index))

(defun %finish-index (index root)
  "Derive package ownership, reverse importers and reverse system edges."
  (declare (ignore root))
  (let ((packages (project-index-packages index))
        (imported-by (make-hash-table :test #'equal))
        (dependents (make-hash-table :test #'equal)))
    ;; Package -> system.  A packages.lisp wins over incidental redefinitions.
    (dolist (path (project-index-file-list index))
      (let* ((file (gethash path (project-index-files index)))
             (system (project-file-system file)))
        (dolist (package (project-file-packages file))
          (let ((current (gethash package packages)))
            (when (or (null current)
                      (uiop:string-suffix-p path "packages.lisp"))
              (setf (gethash package packages) system))))))
    ;; Import edges, file to file: importers of a package depend on every file
    ;; that defines that package.
    (dolist (path (project-index-file-list index))
      (let ((file (gethash path (project-index-files index))))
        (dolist (package (project-file-imports file))
          (let ((owner (gethash package packages)))
            (when owner
              (dolist (owner-path (project-index-file-list index))
                (let ((owner-file (gethash owner-path (project-index-files index))))
                  (when (and (equal (project-file-system owner-file) owner)
                             (member package (project-file-packages owner-file)
                                     :test #'string=)
                             (not (string= owner-path path)))
                    (pushnew path (gethash owner-path imported-by)
                             :test #'string=)))))))))
    ;; Reverse ASDF edges over every record (external included).
    (dolist (system (project-index-system-list index))
      (dolist (dependency (project-system-deps system))
        (let ((target (gethash dependency (project-index-systems index))))
          (when (and target
                     (not (string= (project-system-name target)
                                   (project-system-name system))))
            (pushnew (project-system-name system)
                     (gethash (project-system-name target) dependents)
                     :test #'string=)))))
    (dolist (path (project-index-file-list index))
      (let ((file (gethash path (project-index-files index))))
        (setf (project-file-imported-by file)
              (sort (copy-list (gethash path imported-by)) #'string<))))
    (dolist (system (project-index-system-list index))
      (setf (project-system-dependents system)
            (sort (copy-list (gethash (project-system-name system) dependents))
                  #'string<)))
    index))

;;; ---------------------------------------------------------------------------
;;; Signature and persistent cache
;;; ---------------------------------------------------------------------------

(defun %signature-files (root)
  "Every source file whose content can change this index: .asd + code/**.lisp."
  (let ((files (append (%asd-files root)
                       (%walk-files (merge-pathnames "code/" root) "*.lisp"))))
    (sort (remove-duplicates files :test #'equal) #'string< :key #'namestring)))

(defun %source-signature (root)
  "Sorted (relative-path mtime size) list; the cache is valid while it matches."
  (loop for file in (%signature-files root)
        for relative = (project-relative-path file :root root)
        when relative
          collect (list relative
                        ; swallow-ok: 项目索引的 ASDF 元数据/来源签名/缓存写入回落；源文件不变
                        (or (ignore-errors (file-write-date file)) 0)
                        ; swallow-ok: 项目索引的 ASDF 元数据/来源签名/缓存写入回落；源文件不变
                        (or (ignore-errors
                             (with-open-file (stream file :element-type '(unsigned-byte 8))
                               (file-length stream)))
                            0))))

(defun %index-cache-path (root)
  (merge-pathnames "_eikonal-fasl/project-index.sexp" root))

(defun %read-sexp (path)
  (handler-case
      (with-open-file (stream path :direction :input :if-does-not-exist nil)
        (when stream
          (let ((*read-eval* nil)
                ;; All snapshot symbols are keywords; the package must still be
                ;; CL-USER so the literal NIL reads as CL:NIL, not :NIL.
                (*package* (find-package :cl-user)))
            (read stream nil nil))))
    (error () nil)))

(defun %index-data (index &key signature (definitions t) (layers t))
  "The snapshot plist.

SIGNATURE is only present in the process cache.  DEFINITIONS defaults to T for
that cache; the committed snapshot omits them (they are the bulk of the bytes,
and PROJECT-FIND-DEFINITION rebuilds them from the tree on demand).  LAYERS
defaults to T too; the snapshot omits the per-file copy because a file's layer
is its system's layer (or the path table, for the few files without one)."
  (append
   (list :format 1
         :generated (project-index-generated index)
         :commit (project-index-commit index))
   (when signature (list :signature signature))
   (list
    :systems (loop for system in (project-index-system-list index)
                   collect (list :name (project-system-name system)
                                 :layer (project-system-layer system)
                                 :directory (project-system-directory system)
                                 :source-file (project-system-source-file system)
                                 :description (project-system-description system)
                                 :deps (project-system-deps system)
                                 :external-p (project-system-external-p system)))
    :files (loop for path in (project-index-file-list index)
                 for file = (gethash path (project-index-files index))
                 collect (append
                          (list :path (project-file-path file)
                                :system (project-file-system file))
                          (when layers
                            (list :layer (project-file-layer file)))
                          (list :lines (project-file-lines file)
                                :purpose (project-file-purpose file)
                                :packages (project-file-packages file)
                                :imports (project-file-imports file))
                          (when definitions
                            (list :definitions
                                  (project-file-definitions file))))))))

(defun %write-index-cache (index)
  (let ((path (%index-cache-path (project-index-root index))))
    ; swallow-ok: 项目索引的 ASDF 元数据/来源签名/缓存写入回落；源文件不变
    (ignore-errors
      (ensure-directories-exist path)
      (with-open-file (stream path :direction :output :if-exists :supersede
                                   :if-does-not-exist :create)
        (let ((*print-pretty* nil)
              (*print-circle* nil)
              (*print-length* nil)
              (*print-level* nil))
          (prin1 (%index-data index :signature (%source-signature
                                                (project-index-root index)))
                 stream)
          (terpri stream))))))

(defun %system-from-data (entry)
  (make-project-system
   :name (getf entry :name)
   :layer (getf entry :layer)
   :directory (getf entry :directory)
   :source-file (getf entry :source-file)
   :description (getf entry :description)
   :deps (copy-list (getf entry :deps))
   :external-p (not (null (getf entry :external-p)))
   :loaded-p (%system-loaded-p (getf entry :name))))

(defun %file-from-data (entry)
  (make-project-file
   :path (getf entry :path)
   :name (project-stem (getf entry :path))
   :system (getf entry :system)
   :layer (or (getf entry :layer) (project-layer-for-path (getf entry :path)))
   :lines (or (getf entry :lines) 0)
   :purpose (getf entry :purpose)
   :packages (copy-list (getf entry :packages))
   :imports (copy-list (getf entry :imports))
   :definitions (copy-list (getf entry :definitions))))

(defun %index-from-data (data root)
  (let ((index (make-project-index
                :root (uiop:ensure-directory-pathname root)
                :commit (getf data :commit)
                :generated (getf data :generated))))
    (dolist (entry (getf data :systems))
      (let ((record (%system-from-data entry)))
        (setf (gethash (project-system-name record)
                       (project-index-systems index))
              record)
        (push record (project-index-system-list index))))
    (setf (project-index-system-list index)
          (sort (project-index-system-list index) #'string<
                :key #'project-system-name))
    (dolist (entry (getf data :files))
      (let ((record (%file-from-data entry)))
        (setf (gethash (project-file-path record)
                       (project-index-files index))
              record)))
    (setf (project-index-file-list index)
          (sort (loop for path being the hash-keys of (project-index-files index)
                        collect path)
                #'string<))
    ;; Reattach file lists to their owning systems.
    (dolist (path (project-index-file-list index))
      (let* ((file (gethash path (project-index-files index)))
             (system (gethash (project-file-system file)
                              (project-index-systems index))))
        (when system
          (push path (project-system-files system)))))
    (dolist (system (project-index-system-list index))
      (setf (project-system-files system)
            (sort (project-system-files system) #'string<)
            (project-system-component-count system)
            (length (project-system-files system))))
    (%finish-index index root)
    index))

(defun %load-index-cache (root)
  (let ((path (%index-cache-path root)))
    (when (probe-file path)
      (let ((data (%read-sexp path)))
        (when (and (listp data)
                   (eql (getf data :format) 1)
                   (equal (getf data :commit) (%current-commit root))
                   (equal (getf data :signature) (%source-signature root)))
          (handler-case (%index-from-data data root)
            (error () nil)))))))

;;; ---------------------------------------------------------------------------
;;; Public builder
;;; ---------------------------------------------------------------------------

(defparameter *project-index-cache* nil
  "The index built/looked up by this process; dropped by PROJECT-INDEX-REBUILD.")

(defparameter *project-index-root* nil
  "Root the cached index belongs to, so two checkouts cannot cross-talk.")

(defparameter *project-index-force-live* nil
  "Bind to T to bypass the persistent cache (snapshot generation does).")

(defun ensure-project-index (&key force)
  "The current index: process cache, else validated disk cache, else a scan."
  (let* ((root (uiop:ensure-directory-pathname (project-root)))
         (force (or force *project-index-force-live*)))
    (cond
      ((and (not force) *project-index-cache*
            (equal root *project-index-root*))
       *project-index-cache*)
      (t
       (let ((index (or (and (not force) (%load-index-cache root))
                        (%build-index :root root))))
         ; swallow-ok: 项目索引的 ASDF 元数据/来源签名/缓存写入回落；源文件不变
         (ignore-errors (%write-index-cache index))
         (setf *project-index-cache* index
               *project-index-root* root)
         index)))))

(defun project-index-rebuild ()
  "Drop the process/disk caches and build a fresh index."
  (setf *project-index-cache* nil
        *project-index-root* nil)
  (ensure-project-index :force t))

(defun project-index (&key force)
  "Internal accessor used by the query functions (see ENSURE-PROJECT-INDEX)."
  (ensure-project-index :force force))
