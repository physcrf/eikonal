;;; manifest.lisp --- the checked-in boundary/TCB manifest and path/symbol checks.
;;;
;;; The manifest lives at <eikonal checkout>/dev/self-modification.sexp so the
;;; owner can review and update it as ordinary repository text.  It is read as
;;; data (*READ-EVAL* NIL) and cached by file write date.  Nothing here grants
;;; write permission; this module only decides what is protected and reports
;;; what the owner declared.

(in-package #:eikonal.selfmod)

(defparameter *selfmod-manifest-cache* nil
  "(:mtime N :path P :manifest PLIST) for the last read manifest.")

(defun selfmod-checkout-root (&optional (name "eikonal"))
  "Root directory of checkout NAME (eikonal / eikonal.harness / eikonal.clim)."
  (let ((name (string-downcase (string name))))
    (if (string= name "eikonal")
        (uiop:pathname-parent-directory-pathname
         (uiop:pathname-parent-directory-pathname
          (asdf:system-source-directory "eikonal.selfmod")))
        (let ((entry (find name (getf (selfmod-manifest) :checkouts)
                           :key (lambda (item)
                                  (string-downcase (string (getf item :name))))
                           :test #'string=)))
          (unless entry
            (error "未知 checkout：~a" name))
          (merge-pathnames
           (uiop:ensure-directory-pathname
            (uiop:parse-native-namestring (getf entry :relative)))
           (selfmod-workspace-root))))))

(defun selfmod-checkout-roots ()
  "Alist (checkout-name . directory) for every checkout in the manifest."
  (let ((manifest (selfmod-manifest))
        (workspace (selfmod-workspace-root))
        (roots (list (cons "eikonal" (selfmod-checkout-root "eikonal")))))
    (dolist (entry (getf manifest :checkouts))
      (let ((name (string-downcase (string (getf entry :name)))))
        (unless (string= name "eikonal")
          (push (cons name
                      (merge-pathnames
                       (uiop:ensure-directory-pathname
                        (uiop:parse-native-namestring (getf entry :relative)))
                       workspace))
                roots))))
    (sort roots #'string< :key #'car)))

(defun selfmod-workspace-root ()
  "The workspace root that contains the sibling checkouts.

EIKONAL_WORKSPACE is what run-probe sets for a detached worktree (the real
sibling checkouts live in the workspace even when the worktree is elsewhere).
Otherwise the parent of this checkout is the workspace."
  (let ((env (uiop:getenv "EIKONAL_WORKSPACE")))
    (if (and env (plusp (length env)))
        (uiop:ensure-directory-pathname (uiop:parse-native-namestring env))
        (uiop:pathname-parent-directory-pathname
         (selfmod-checkout-root "eikonal")))))

(defun selfmod-manifest-path ()
  "Path of dev/self-modification.sexp in the eikonal checkout."
  (merge-pathnames "dev/self-modification.sexp"
                   (uiop:ensure-directory-pathname
                    (selfmod-checkout-root "eikonal"))))

(defun %read-manifest (path)
  (with-open-file (in path :direction :input :external-format :utf-8)
    (let ((*read-eval* nil)
          (*package* (find-package :keyword)))
      (let ((form (read in nil :eof)))
        (when (eq form :eof)
          (error "自修改清单是空的：~a" path))
        (let ((trailing (read in nil :eof)))
          (when (not (eq trailing :eof))
            (error "自修改清单只能有一个顶层形式：~a" path)))
        (unless (and (listp form) (evenp (length form)))
          (error "自修改清单必须是 plist：~a" path))
        (unless (eql (getf form :format) 1)
          (error "自修改清单格式不是 1：~a" path))
        form))))

(defun selfmod-reload-manifest ()
  "Drop the cached manifest; returns the freshly read one."
  (setf *selfmod-manifest-cache* nil)
  (selfmod-manifest))

(defun selfmod-manifest ()
  "The current boundary/TCB manifest plist."
  (let* ((path (selfmod-manifest-path))
         ; swallow-ok: manifest 文件 mtime 是可选元数据；不改变 manifest 内容
         (mtime (ignore-errors (file-write-date path)))
         (cached *selfmod-manifest-cache*))
    (if (and cached
             (equal (getf cached :path) (namestring path))
             (eql (getf cached :mtime) mtime))
        (getf cached :manifest)
        (let ((manifest (%read-manifest path)))
          (setf *selfmod-manifest-cache*
                (list :path (namestring path) :mtime mtime
                      :manifest manifest))
          manifest))))

(defun selfmod-manifest-source ()
  "Where the active manifest was read from."
  (namestring (selfmod-manifest-path)))

(defun selfmod-owner ()
  (getf (selfmod-manifest) :owner))

(defun selfmod-boundary-entries ()
  (getf (selfmod-manifest) :boundary))

(defun selfmod-tcb-entries ()
  (getf (selfmod-manifest) :tcb))

(defun selfmod-capability-matrix ()
  (getf (selfmod-manifest) :capability-matrix))

(defun selfmod-privileged-capabilities ()
  (getf (selfmod-manifest) :privileged-capabilities))

(defun selfmod-whitelist ()
  (getf (selfmod-manifest) :whitelist))

(defun selfmod-update-path ()
  (getf (selfmod-manifest) :update-path))

(defun selfmod-rollback-path ()
  (getf (selfmod-manifest) :rollback-path))

;;; ---------------------------------------------------------------------------
;;; Path protection
;;; ---------------------------------------------------------------------------

(defun %absolute-pathname (path)
  (let* ((pn (etypecase path
               (pathname path)
               (string (uiop:parse-native-namestring path)))))
    (if (uiop:absolute-pathname-p pn)
        pn
        (merge-pathnames pn (uiop:getcwd)))))

(defun %canonical-pathname (path)
  "TRUENAME when it exists, otherwise the absolute lexical pathname."
  (let ((absolute (%absolute-pathname path)))
    ; swallow-ok: manifest 路径 truename 解析回落 lexical path
    (or (ignore-errors (truename absolute))
        absolute)))

(defun %checkout-root-for-entry (checkout)
  "Checkout root for a manifest path; the special name HOME maps to the home dir."
  (if (string-equal (string checkout) "home")
      (user-homedir-pathname)
      (selfmod-checkout-root checkout)))

(defun %entry-file (checkout relative)
  (merge-pathnames (uiop:parse-native-namestring relative)
                   (%checkout-root-for-entry checkout)))

(defun %entry-directory (checkout relative)
  (let ((directory (uiop:ensure-directory-pathname
                    (merge-pathnames (uiop:parse-native-namestring relative)
                                     (%checkout-root-for-entry checkout)))))
    ; swallow-ok: manifest 条目目录 truename 解析回落 lexical path
    (or (ignore-errors (truename directory)) directory)))

(defun %namestring-prefix-p (prefix path)
  (let ((p (namestring prefix))
        (s (namestring path)))
    (and (<= (length p) (length s))
         (string= p s :end2 (length p)))))

(defun %path-protected-by-entry-p (path entry)
  "True when canonical PATH is a protected file or inside a protected dir."
  (let ((canonical (%canonical-pathname path))
        (found nil))
    (dolist (spec (getf entry :files))
      (let ((file (%canonical-pathname
                   (%entry-file (first spec) (second spec)))))
        (when (equal (namestring canonical) (namestring file))
          (setf found t))))
    (unless found
      (dolist (spec (getf entry :directories))
        (let ((directory (%entry-directory (first spec) (second spec))))
          (when (%namestring-prefix-p directory canonical)
            (setf found t)))))
    found))

(defun selfmod-protected-path-entry (path)
  "The boundary entry protecting PATH, or NIL."
  (dolist (entry (selfmod-boundary-entries))
    (when (and (or (member :no-agent-write (getf entry :protect) :test #'eq)
                   (member :no-agent-write (getf entry :protect) :test #'equal)
                   (eq (getf entry :kind) :boundary))
               (%path-protected-by-entry-p path entry))
      (return-from selfmod-protected-path-entry entry)))
  nil)

(defun selfmod-protected-path-p (path)
  "True when PATH is in the no-agent-write boundary."
  (and (selfmod-protected-path-entry path) t))

;;; ---------------------------------------------------------------------------
;;; Package / symbol protection
;;; ---------------------------------------------------------------------------

(defun %designator-name (designator)
  "Package NAME or symbol designator as an uppercase string, without a package prefix."
  (etypecase designator
    (package (package-name designator))
    (symbol (symbol-name designator))
    (string
     (let* ((raw (string-upcase designator))
            (raw (if (and (>= (length raw) 2)
                          (string= raw "#:" :end2 2))
                     (subseq raw 2)
                     raw))
            (colon (position #\: raw :from-end t)))
       (if colon (subseq raw (1+ colon)) raw)))))

(defun %protected-package-names ()
  "Protected package names from every boundary entry."
  (loop for entry in (selfmod-boundary-entries)
        append (mapcar (lambda (name) (string-upcase (string name)))
                       (getf entry :packages))))

(defun selfmod-protected-package-p (designator)
  "True when package DESIGNATOR is part of the no-agent-write boundary."
  (let ((name (%designator-name designator)))
    (and (member name (%protected-package-names) :test #'string=) t)))

(defun %protected-symbol-specs ()
  "((PACKAGE-NAME . SYMBOL-NAME) ...) from every boundary entry."
  (loop for entry in (selfmod-boundary-entries)
        append (loop for spec in (getf entry :symbols)
                     collect (cons (string-upcase (string (first spec)))
                                   (string-upcase (string (second spec)))))))

(defun %protected-symbol-specs-for-entry (entry)
  (loop for spec in (getf entry :symbols)
        collect (cons (string-upcase (string (first spec)))
                      (string-upcase (string (second spec))))))

(defun selfmod-protected-symbol-p (designator)
  "True when SYMBOL DESIGNATOR names a boundary symbol or lives in a
protected package."
  (let ((symbol (cond ((symbolp designator) designator)
                      ((stringp designator)
                       (let* ((raw (string-upcase designator))
                              (colon (position #\: raw :from-end t)))
                         (if colon
                             (let* ((package-name
                                      (subseq raw 0 colon))
                                    (symbol-name
                                      (subseq raw (1+ colon))))
                               (unless (plusp (length package-name))
                                 (return-from selfmod-protected-symbol-p nil))
                               (let* ((package (find-package package-name))
                                      (found (and package
                                                  (find-symbol symbol-name package))))
                                 (and found (selfmod-protected-symbol-p found))))
                             (let* ((package (find-package (package-name *package*)))
                                    (found (and package
                                                (find-symbol raw package))))
                               (and found (selfmod-protected-symbol-p found))))))
                      (t nil))))
    (cond
      ((null symbol) nil)
      ((and (symbol-package symbol)
            (selfmod-protected-package-p (symbol-package symbol)))
       t)
      (t
       (let ((package (and (symbol-package symbol)
                           (string-upcase (package-name (symbol-package symbol)))))
             (name (string-upcase (symbol-name symbol))))
         (and package
              (member (cons package name) (%protected-symbol-specs)
                      :test #'equalp)
              t))))))

(defun %protected-target (thing)
  "A printable target for an audit/violation: name, path or symbol."
  (typecase thing
    (pathname (namestring thing))
    (symbol (if (symbol-package thing)
                (format nil "~a:~a" (package-name (symbol-package thing))
                        (symbol-name thing))
                (symbol-name thing)))
    (t (princ-to-string thing))))

(defun %violation (target entry operation kind)
  "Record the denial and signal the boundary condition."
  (let* ((reason (format nil "~a 是未授权修改：~a（~a）"
                         operation (%protected-target target)
                         (or (getf entry :id) kind)))
         (entry-record (selfmod-record-audit
                        (list :kind :boundary-denial
                              :initiator :agent
                              :operation operation
                              :target (%protected-target target)
                              :entry (getf entry :id)
                              :outcome :denied
                              :reason reason))))
    (declare (ignore entry-record))
    (error 'selfmod-boundary-violation
           :target target
           :entry entry
           :operation operation
           :message reason)))

(define-condition selfmod-boundary-violation (error)
  ((target :initarg :target :reader selfmod-boundary-violation-target)
   (entry :initarg :entry :reader selfmod-boundary-violation-entry)
   (operation :initarg :operation :reader selfmod-boundary-violation-operation)
   (message :initarg :message :initform nil :reader %violation-message))
  (:report (lambda (condition stream)
             (format stream "SELFMOD_BOUNDARY: ~a"
                     (or (%violation-message condition)
                         (selfmod-boundary-violation-operation condition))))))

(defun selfmod-check-path (path &key (operation :write)
                                      (initiator :agent)
                                      (audit nil))
  "Signal SELFMOD_BOUNDARY when PATH is protected for an agent operation.

INITIATOR :OWNER is the owner's controlled publish path; :AGENT is every
tool/live-image write, regardless of who asked for it.  AUDIT T also records a
successful check so a control can be traced across restarts."
  (let ((entry (selfmod-protected-path-entry path)))
    (when (and entry (not (eq initiator :owner)))
      (%violation path entry operation :path))
    (when (and audit (null entry))
      (selfmod-record-audit (list :kind :boundary-check
                                  :initiator initiator
                                  :operation operation
                                  :target (%protected-target path)
                                  :outcome :allowed)))
    path))

(defun %unquote (thing)
  (if (and (consp thing) (eq (car thing) 'quote))
      (second thing)
      thing))

(defun %definition-name (form)
  "The symbol (or (SETF SYMBOL)) DEFINITION FORM defines, if any."
  (let ((operator (and (consp form) (symbolp (car form))
                       (string-upcase (symbol-name (car form))))))
    (cond
      ((member operator '("DEFUN" "DEFMACRO" "DEFGENERIC" "DEFTYPE"
                          "DEFCLASS" "DEFSTRUCT" "DEFVAR" "DEFPARAMETER"
                          "DEFCONSTANT" "DEFINE-COMMAND" "DEFMETHOD")
               :test #'string=)
       (second form))
      ((string= operator "DEFINE-USER-COMMAND")
       (let ((name (second form)))
         (if (and (consp name) (symbolp (first name)))
             (first name)
             name)))
      ((string= operator "DEFPACKAGE")
       (second form))
      (t nil))))

(defun %unprotected-name-p (name)
  "True when NAME is a symbol that is not protected (and not a string package)."
  (and (symbolp name)
       (not (selfmod-protected-symbol-p name))))

(defun %check-form-recursive (form hits)
  "Collect protected definition/setf targets in FORM."
  (when (consp form)
    (let ((operator (and (symbolp (car form))
                         (string-upcase (symbol-name (car form))))))
      (cond
        ((member operator '("QUOTE" "FUNCTION" "GO" "DECLARE")
                 :test #'string=)
         nil)
        (t
         (let ((name (%definition-name form)))
           (when (and name
                      (or (and (symbolp name)
                               (selfmod-protected-symbol-p name))
                          (and (stringp name)
                               (selfmod-protected-package-p name))
                          (and (consp name)
                               (symbolp (second name))
                               (selfmod-protected-symbol-p (second name)))))
             (push (list :form form :target name :kind :definition) hits)))
         (when (string= operator "SETF")
           (dolist (pair (rest form))
             (when (and (consp pair)
                        (symbolp (car pair))
                        (member (string-upcase (symbol-name (car pair)))
                                '("FDEFINITION" "SYMBOL-FUNCTION"
                                  "MACRO-FUNCTION" "SYMBOL-VALUE"
                                  "FUNCTION" "MACRO")
                                :test #'string=))
               (let ((target (%unquote (second pair))))
                 (when (and (symbolp target)
                            (selfmod-protected-symbol-p target))
                   (push (list :form form :target target :kind :setf) hits))))))
         (when (and (string= operator "SETQ"))
           (loop for (variable value) on (rest form) by #'cddr
                 when (and (symbolp variable)
                           (selfmod-protected-symbol-p variable))
                   do (push (list :form form :target variable :kind :setq) hits)))
         (when (and operator
                    (member operator '("FMAKUNBOUND" "UNINTERN")
                            :test #'string=))
           (dolist (argument (rest form))
             (let ((target (%unquote argument)))
               (when (and (symbolp target)
                          (selfmod-protected-symbol-p target))
                 (push (list :form form :target target :kind :unbind) hits)))))
         ;; Recurse into subforms so EVAL-WHEN / PROGN / LET bodies are covered.
         (dolist (sub (rest form))
           (%check-form-recursive sub hits))))))
  hits)

(defun selfmod-check-form (form &key (operation :eval) (initiator :agent))
  "Signal SELFMOD_BOUNDARY when FORM defines or rebinds a protected symbol.

This is a static check; it cannot prove what a computed (INTERN ...) call will
do.  Its purpose is to stop the ordinary paths and leave a visible denial.
"
  (when (eq initiator :owner)
    (return-from selfmod-check-form form))
  (let ((hits (%check-form-recursive form '())))
    (when hits
      (let* ((hit (first hits))
             (target (getf hit :target))
             (entry (or (find-if
                         (lambda (entry)
                           (or (and (symbolp target)
                                    (member (string-upcase
                                             (package-name (or (symbol-package target) *package*)))
                                            (mapcar (lambda (name) (string-upcase (string name)))
                                                    (getf entry :packages))
                                            :test #'string=))
                               (and (symbolp target)
                                    (member (cons (string-upcase (package-name (or (symbol-package target) *package*)))
                                                  (string-upcase (symbol-name target)))
                                            (%protected-symbol-specs-for-entry entry)
                                            :test #'equalp))
                               (and (stringp target)
                                    (member (string-upcase target)
                                            (mapcar (lambda (name) (string-upcase (string name)))
                                                    (getf entry :packages))
                                            :test #'string=))))
                         (selfmod-boundary-entries))
                        (first (selfmod-boundary-entries))))
        (%violation target entry operation (getf hit :kind)))))
  form))

(defun selfmod-check-form-string (text &key (package "*PACKAGE*")
                                           (operation :eval)
                                           (initiator :agent))
  "Read every form in TEXT (with *READ-EVAL* NIL) and check each one."
  (let* ((target (cond ((packagep package) package)
                       ((stringp package) (find-package package))
                       ((symbolp package) (find-package package))
                       (t nil)))
         (*package* (or target *package*))
         (*read-eval* nil))
    (with-input-from-string (in text)
      (loop for form = (read in nil :eof)
            until (eq form :eof)
            do (selfmod-check-form form :operation operation
                                        :initiator initiator))))
  text)

(defun selfmod-check-source-unit (unit &key (initiator :agent))
  "Check every top-level form of a platform source-unit.

The unit may be a list of (form . package) pairs or a struct known to the
platform; this function takes a list of forms instead when called from the
platform layer (see platform-write.lisp)."
  (dolist (form unit)
    (selfmod-check-form form :operation :load :initiator initiator))
  unit)

(defun selfmod-check-system (system &key (initiator :agent))
  "Signal when SYSTEM\'s own .asd file is on the protected boundary.

Reloading an already-installed core system whose unmodified source includes a
boundary component is allowed: the source write path is what is protected.
Loading a system whose definition file itself is boundary configuration is not.
"
  (let* ((system (asdf:find-system system nil))
         ; swallow-ok: ASDF system-source-file 探测回流；系统检查仍用已有注册信息
         (source (and system (ignore-errors (asdf:system-source-file system)))))
    (when source
      (selfmod-check-path source :operation :load-system :initiator initiator)))
  system)
