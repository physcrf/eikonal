;;; Records, path normalization, the explicit layer table and bounded-list
;;; helpers for EIKONAL.PROJECT.
;;;
;;; The records are structs, not a CLOS hierarchy: this is a read-only projection
;;; of ASDF plus file heads, and every field is either copied from ASDF or parsed
;;; once.  The layer table is deliberately explicit (path prefix -> layer); it
;;; never guesses from file contents and is kept in sync with
;;; documentation/systems.md by hand when a directory moves.
(cl:in-package #:eikonal.project)

;;; ---------------------------------------------------------------------------
;;; Errors
;;; ---------------------------------------------------------------------------

(define-condition project-error (eikonal.conditions:eikonal.error)
  ((code :initarg :code :initform :project-error :reader project-error-code)
   (detail :initarg :detail :initform nil :reader project-error-detail))
  (:documentation
   "A project query refused: unknown system/file/definition, bad path, or a
snapshot that does not match the tree.  Inherits EIKONAL.ERROR so callers can
tell an expected refusal from a programming error.")
  (:report
   (lambda (condition stream)
     (format stream "project ~(~a~): ~a"
             (project-error-code condition)
             (or (project-error-detail condition) "no detail")))))

(defun project-fail (code control &rest arguments)
  "Signal a PROJECT-ERROR with CODE and a formatted DETAIL."
  (error 'project-error
         :code code
         :detail (apply #'format nil control arguments)))

;;; ---------------------------------------------------------------------------
;;; Records
;;; ---------------------------------------------------------------------------

(defstruct (project-system (:constructor make-project-system))
  "One ASDF system.  FILES is a list of relative path strings; DEPENDENTS is
filled in after every system has been read (ASDF only knows the forward edge)."
  (name "" :type string)
  (source-file nil)
  (directory nil)
  (layer "其他")
  (description nil)
  (deps '())
  (dependents '())
  (files '())
  (component-count 0)
  (loaded-p nil)
  (external-p nil)
  (test-p nil))

(defstruct (project-file (:constructor make-project-file))
  "One component file.  PACKAGES are the home packages defined in it; IMPORTS
are the packages its DEFPACKAGE imports from (the supplement to ASDF edges).
IMPORTED-BY is derived once the whole index exists."
  (path "" :type string)
  (name "" :type string)
  (system nil)
  (layer "其他")
  (purpose nil)
  (packages '())
  (imports '())
  (imported-by '())
  (definitions '())
  (lines 0)
  (package-line nil)
  (external-p nil))

(defstruct (project-index (:constructor make-project-index))
  "The in-process projection.  SYSTEM-LIST preserves the build order; SYSTEMS
is a hash keyed by lower-case system name."
  (root nil)
  (commit nil)
  (generated nil)
  (systems (make-hash-table :test #'equal))
  (system-list '())
  (files (make-hash-table :test #'equal))
  (file-list '())
  (packages (make-hash-table :test #'equal))
  (signature nil))

;;; ---------------------------------------------------------------------------
;;; Paths and names
;;; ---------------------------------------------------------------------------

(defparameter *project-root* nil
  "Checkout root of the index currently being built; bound by the builder.")

(defun project-root ()
  "The checkout root of the current index, or the one EIKONAL.PROJECT lives in."
  (or *project-root*
      (let* ((source (asdf:system-source-directory
                      (asdf:find-system "eikonal.project")))
             (code (uiop:pathname-parent-directory-pathname source)))
        (uiop:pathname-parent-directory-pathname code))))

(defun project-path-string (path)
  "PATH as a forward-slash namestring (no directory operation)."
  (substitute #\/ #\\
              (etypecase path
                (string path)
                (pathname (uiop:native-namestring path)))))

(defun project-relative-path (path &key root)
  "PATH relative to ROOT when it is inside it; NIL when it escapes the tree.
Accepts relative strings (resolved against ROOT) and absolute pathnames."
  (let* ((root (uiop:ensure-directory-pathname (or root (project-root))))
         (pathname (etypecase path
                     (pathname path)
                     (string (uiop:parse-native-namestring path))))
         (absolute (if (uiop:absolute-pathname-p pathname)
                       pathname
                       (merge-pathnames pathname root))))
    (when (uiop:subpathp absolute root)
      (let ((relative (uiop:native-namestring
                       (uiop:enough-pathname absolute root))))
        (substitute #\/ #\\ relative)))))

(defun project-stem (path)
  "File stem of PATH: \"code/base/object.lisp\" -> \"object\"."
  (let* ((name (file-namestring (uiop:parse-native-namestring path)))
         (stem (pathname-name (pathname name))))
    (or stem name)))

(defun project-name-equal (left right)
  "Case-insensitive comparison used for system, file and definition names."
  (and (stringp left) (stringp right) (string-equal left right)))

(defun project-system-key (name)
  "Normalize a system designator to the down-cased string ASDF uses as a key."
  (string-downcase
   (etypecase name
     (string name)
     (symbol (symbol-name name)))))

(defun project-symbol-name (text)
  "Last colon segment of a token: \"#:foo\" / \"cl:defun\" -> \"FOO\"/\"DEFUN\"."
  (let* ((text (string text))
         (colon (position #\: text :from-end t)))
    (string-upcase (if colon (subseq text (1+ colon)) text))))

(defun project-keyword-name (text)
  "Clause/token text as an upper-case keyword name without the leading colon."
  (project-symbol-name text))

;;; ---------------------------------------------------------------------------
;;; Layers
;;; ---------------------------------------------------------------------------

(defparameter +project-layers+
  '(;; More specific prefixes first: buffer/storage before buffer, clim-esa/base
    ;; before clim-esa, typesetting/clim before typesetting.
    ("code/conditions/" . "条件")
    ("code/document/" . "document")
    ("code/buffer/storage/" . "存储与编辑协议")
    ("code/buffer/" . "存储与编辑协议")
    ("code/page/" . "存储与编辑协议")
    ("code/mode/" . "存储与编辑协议")
    ("code/file-io/" . "存储与编辑协议")
    ("code/base/" . "编辑内核")
    ("code/gui/clim-esa/base/" . "GUI 工具箱")
    ("code/gui/clim-esa/" . "应用")
    ("code/typesetting/clim/" . "排版绘制")
    ("code/typesetting/" . "排版")
    ("code/chat/" . "聊天")
    ("code/fold/" . "折叠")
    ("code/theme/" . "主题")
    ("code/rich-text/" . "内容样式")
    ;; SM1：M-x 增强选择器是 core 组件，随 editor 的应用层加载。
    ("code/smex/" . "应用")
    ("code/presentation/" . "presentation")
    ("code/lisp-mode/" . "宿主 Lisp 模式")
    ("code/package/" . "包系统")
    ("code/api/" . "公共 API")
    ;; The query tool itself: a dev-only system, not a runtime layer.
    ("code/project/" . "工具")
    ;; Vendored trees: boundary only, never indexed for file metadata.
    ("esclados/" . :external)
    ("text-editing/" . :external)
    ("utilities/" . :external))
  "Explicit directory-prefix table, and the single source of layer facts.

A prefix with :EXTERNAL marks a vendored tree that participates in dependency
boundaries but not in the file index.  `documentation/systems.md` and
`documentation/project-index.sexp` are both generated from this table by
`dev/tools/gen-project-index.lisp`; there is no second copy to keep in sync.")

(defun project-layer-names ()
  "Layer names in display order: first appearance in +PROJECT-LAYERS+.

External prefixes are skipped; the first appearance of 存储与编辑协议 is the
buffer/storage entry, which is what puts that layer below 编辑内核 in the
architecture stack."
  (let ((seen '()))
    (dolist (pair +project-layers+ (nreverse seen))
      (let ((layer (cdr pair)))
        (when (and (stringp layer)
                   (not (member layer seen :test #'equal)))
          (push layer seen))))))

(defun project-layer-for-path (path)
  "Layer of PATH by prefix; :EXTERNAL for vendored trees; \"其他\" otherwise."
  (let ((path (project-path-string path)))
    (loop for (prefix . layer) in +project-layers+
          when (uiop:string-prefix-p prefix path)
            return layer
          finally (return "其他"))))

(defun project-external-path-p (path)
  "True when PATH belongs to a vendored tree that the index must not describe."
  (eq (project-layer-for-path path) :external))

;;; ---------------------------------------------------------------------------
;;; ASDF dependency designators
;;; ---------------------------------------------------------------------------

(defun project-dependency-name (designator)
  "The system name inside one :DEPENDS-ON entry.

Handles strings, symbols, (:version \"foo\" \"1.0\") and
(:feature :sbcl \"foo\").  Returns NIL for entries this index cannot model
(:require, features that are not a system)."
  (typecase designator
    (string designator)
    (symbol (string-downcase (symbol-name designator)))
    (cons
     (case (first designator)
       (:version (project-dependency-name (second designator)))
       (:feature (project-dependency-name (third designator)))
       (otherwise nil)))
    (t nil)))

;;; ---------------------------------------------------------------------------
;;; Bounded results
;;; ---------------------------------------------------------------------------

(defun project-take (items limit)
  "VALUES(kept, total, truncated-p) for ITEMS with LIMIT (NIL = no limit)."
  (let ((total (length items)))
    (if (and limit (integerp limit) (< limit total))
        (values (subseq items 0 (max 0 limit)) total t)
        (values items total nil))))

(defun project-json-boolean (value)
  "NIL when VALUE is NIL, T otherwise; keeps printed plists readable."
  (and value t))
