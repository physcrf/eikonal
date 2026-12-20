;;; The query surface: every answer is a plist, plural answers are bounded and
;;; carry :TOTAL/:TRUNCATED.  No query returns file bodies; definitions are
;;; name/kind/line/signature only.
(cl:in-package #:eikonal.project)

;;; ---------------------------------------------------------------------------
;;; Row helpers
;;; ---------------------------------------------------------------------------

(defun %system-record (name)
  (let* ((key (project-system-key name))
         (system (gethash key (project-index-systems (ensure-project-index)))))
    (or system
        (project-fail :system-not-found "没有系统 ~a" name))))

(defun %file-record (path &key root)
  (let* ((root (or root (project-root)))
         (relative (project-relative-path path :root root))
         (index (ensure-project-index))
         (file (and relative (gethash relative (project-index-files index)))))
    (if file
        file
        (project-fail :file-not-found "没有索引到文件 ~a" (project-path-string path)))))

(defun %system-row (system)
  (list :name (project-system-name system)
        :layer (project-system-layer system)
        :directory (project-system-directory system)
        :source-file (project-system-source-file system)
        :description (project-system-description system)
        :files (project-system-component-count system)
        :deps (project-system-deps system)
        :dependents (project-system-dependents system)
        :loaded-p (project-system-loaded-p system)
        :external-p (project-system-external-p system)))

(defun %file-summary (file)
  (list :name (project-file-name file)
        :path (project-file-path file)
        :system (project-file-system file)
        :layer (project-file-layer file)
        :lines (project-file-lines file)
        :purpose (project-file-purpose file)
        :definitions (length (project-file-definitions file))))

(defun %file-row (file)
  (list :path (project-file-path file)
        :name (project-file-name file)
        :system (project-file-system file)
        :layer (project-file-layer file)
        :lines (project-file-lines file)
        :purpose (project-file-purpose file)
        :packages (project-file-packages file)
        :imports (project-file-imports file)
        :imported-by (project-file-imported-by file)
        :package-line (project-file-package-line file)
        :definitions (project-file-definitions file)
        :external-p (project-file-external-p file)))

(defun %layer-matches-p (wanted actual)
  (cond ((null wanted) t)
        ((keywordp wanted) (eq wanted actual))
        (t (equal (string wanted) actual))))

;;; ---------------------------------------------------------------------------
;;; Systems
;;; ---------------------------------------------------------------------------

(defun project-systems (&key layer (loaded nil loaded-p) include-external (limit 20))
  "List systems with layer, file count, deps/dependents and load state.

LAYER filters by the explicit layer name (or :EXTERNAL).  LOADED, when supplied,
keeps only systems whose loaded state matches.  Vendored systems are omitted
unless INCLUDE-EXTERNAL is true.  Returns
(:TOTAL n :TRUNCATED p :SYSTEMS (row ...))."
  (let* ((index (ensure-project-index))
         (systems
           (loop for system in (project-index-system-list index)
                 when (or include-external
                          (not (project-system-external-p system)))
                   when (%layer-matches-p layer (project-system-layer system))
                     when (or (not loaded-p)
                              (eq (and (project-system-loaded-p system) t)
                                  (and loaded t)))
                       collect (%system-row system))))
    (multiple-value-bind (rows total truncated)
        (project-take systems limit)
      (list :total total :truncated truncated :systems rows))))

(defun project-system (name &key (limit 20))
  "One system: source file, deps, reverse deps and its component files."
  (let* ((system (%system-record name))
         (index (ensure-project-index))
         (files (loop for path in (project-system-files system)
                      for file = (gethash path (project-index-files index))
                      when file collect (%file-summary file))))
    (multiple-value-bind (kept total truncated)
        (project-take files limit)
      (list :name (project-system-name system)
            :layer (project-system-layer system)
            :directory (project-system-directory system)
            :source-file (project-system-source-file system)
            :description (project-system-description system)
            :component-count (project-system-component-count system)
            :deps (project-system-deps system)
            :dependents (project-system-dependents system)
            :loaded-p (project-system-loaded-p system)
            :external-p (project-system-external-p system)
            :files kept
            :file-total total
            :files-truncated truncated))))

;;; ---------------------------------------------------------------------------
;;; Files and definitions
;;; ---------------------------------------------------------------------------

(defun project-file (path &key (root (project-root)))
  "One component file: system, layer, purpose, packages, imports, definitions."
  (unless path
    (project-fail :file-not-found "PROJECT-FILE 需要一个路径"))
  (%file-row (%file-record path :root root)))

(defun %definition-matches-p (definition name)
  (let ((defined (getf definition :name)))
    (and defined (string-equal defined name))))

(defun project-find-definition (name &key (limit 20))
  "The first definition called NAME, with path/line/kind/system/signature.

Names are compared case-insensitively; a package prefix is ignored.  The row
also carries :COUNT, the total number of files defining the name."
  (declare (ignore limit))
  (let* ((wanted (project-symbol-name name))
         (index (ensure-project-index))
         (matches '()))
    (dolist (path (project-index-file-list index))
      (let ((file (gethash path (project-index-files index))))
        (dolist (definition (project-file-definitions file))
          (when (%definition-matches-p definition wanted)
            (push (list :name (getf definition :name)
                        :kind (getf definition :kind)
                        :path path
                        :line (getf definition :line)
                        :system (project-file-system file)
                        :signature (getf definition :signature))
                  matches)))))
    (setf matches
          (sort matches (lambda (left right)
                          (if (string= (getf left :path) (getf right :path))
                              (< (getf left :line) (getf right :line))
                              (string< (getf left :path) (getf right :path))))))
    (if matches
        (let ((first (copy-list (first matches))))
          (setf (getf first :count) (length matches))
          (setf (getf first :total) (length matches)
                (getf first :truncated) nil)
          first)
        (project-fail :definition-not-found "没有定义 ~a" name))))

(defun %wildcard-match-p (pattern text)
  "Case-insensitive glob with * and ?; no wildcard means a substring match."
  (let ((pattern (string pattern))
        (text (string text)))
    (if (and (not (position #\* pattern))
             (not (position #\? pattern)))
        (not (null (search (string-downcase pattern) (string-downcase text))))
        (labels ((match (pattern-index text-index)
                   (cond
                     ((>= pattern-index (length pattern))
                      (>= text-index (length text)))
                     ((char= (char pattern pattern-index) #\*)
                      (or (match (1+ pattern-index) text-index)
                          (and (< text-index (length text))
                               (match pattern-index (1+ text-index)))))
                     ((char= (char pattern pattern-index) #\?)
                      (and (< text-index (length text))
                           (match (1+ pattern-index) (1+ text-index))))
                     (t
                      (and (< text-index (length text))
                           (char-equal (char pattern pattern-index)
                                       (char text text-index))
                           (match (1+ pattern-index) (1+ text-index)))))))
          (match 0 0)))))

(defun project-search (pattern &key (limit 20))
  "Search definition names, file paths and system names; no file bodies.

Returns (:TOTAL n :TRUNCATED p :MATCHES ((:kind :name :path :line) ...))."
  (let* ((index (ensure-project-index))
         (matches '()))
    (dolist (path (project-index-file-list index))
      (let ((file (gethash path (project-index-files index))))
        (when (%wildcard-match-p pattern path)
          (push (list :kind :file :name (project-file-name file)
                      :path path :line nil :system (project-file-system file))
                matches))
        (dolist (definition (project-file-definitions file))
          (when (%wildcard-match-p pattern (getf definition :name))
            (push (list :kind (getf definition :kind)
                        :name (getf definition :name)
                        :path path
                        :line (getf definition :line)
                        :system (project-file-system file))
                  matches)))))
    (dolist (system (project-index-system-list index))
      (when (%wildcard-match-p pattern (project-system-name system))
        (push (list :kind :system :name (project-system-name system)
                    :path (project-system-source-file system)
                    :line nil :system (project-system-name system))
              matches)))
    (setf matches
          (sort matches (lambda (left right)
                          (let ((left-path (or (getf left :path) ""))
                                (right-path (or (getf right :path) "")))
                            (if (string= left-path right-path)
                                (< (or (getf left :line) 0)
                                   (or (getf right :line) 0))
                                (string< left-path right-path))))))
    (multiple-value-bind (kept total truncated)
        (project-take matches limit)
      (list :total total :truncated truncated :matches kept))))

;;; ---------------------------------------------------------------------------
;;; Reverse dependencies
;;; ---------------------------------------------------------------------------

(defun %system-dependents-files (system)
  "Files outside SYSTEM that import one of its packages."
  (let* ((index (ensure-project-index))
         (system-name (project-system-name system))
         (packages (loop for package being the hash-keys
                           of (project-index-packages index)
                         using (hash-value owner)
                         when (string-equal owner system-name)
                           collect package))
         (rows '())
         (seen (make-hash-table :test #'equal)))
    (dolist (path (project-index-file-list index))
      (let ((file (gethash path (project-index-files index))))
        (unless (string-equal (project-file-system file) system-name)
          (let ((imported (intersection packages (project-file-imports file)
                                        :test #'string-equal)))
            (when (and imported (not (gethash path seen)))
              (setf (gethash path seen) t)
              (let ((importer (%file-system-record (project-file-system file))))
                (push (list :path path
                            :system (project-file-system file)
                            :package (first (sort imported #'string<))
                            :declared-p (and importer
                                             (member system-name
                                                     (project-system-deps importer)
                                                     :test #'string-equal)
                                             t))
                      rows)))))))
    (sort rows (lambda (left right)
                 (string< (getf left :path) (getf right :path))))))

(defun %file-system-record (name)
  (gethash (project-system-key name)
           (project-index-systems (ensure-project-index))))

(defun %declared-dependents (paths target-system)
  "Annotate file paths with whether the importer's ASDF deps declare TARGET."
  (let ((rows '()))
    (dolist (path (sort (remove-duplicates paths :test #'string=) #'string<))
      (let* ((index (ensure-project-index))
             (file (gethash path (project-index-files index)))
             (system (and file (%file-system-record (project-file-system file)))))
        (push (list :path path
                    :system (and file (project-file-system file))
                    :declared-p (and system
                                     (or (string-equal (project-file-system file)
                                                       target-system)
                                         (member target-system
                                                 (project-system-deps system)
                                                 :test #'string-equal))
                                     t))
              rows)))
    (nreverse rows)))

(defun project-dependents (target &key (limit 20))
  "Who depends on TARGET (a system name or a file path).

:SYSTEMS is the reverse ASDF edge; :FILES is the DEFPACKAGE :IMPORT-FROM edge
with :DECLARED-P saying whether the importing system declares the dependency in
:DEPENDS-ON."
  (let* ((index (ensure-project-index))
         (as-system (gethash (project-system-key target)
                             (project-index-systems index)))
         ; swallow-ok: 项目依赖/组件查询回落；索引数据不变
         (as-file (ignore-errors (%file-record target)))
         (mode (cond (as-system :system) (as-file :file)
                     (t (project-fail :target-not-found
                                      "既不是系统也不是已索引文件：~a" target)))))
    (if (eq mode :system)
        (let ((files (%system-dependents-files as-system)))
          (multiple-value-bind (kept total truncated)
              (project-take files limit)
            (list :target (project-system-name as-system)
                  :systems (project-system-dependents as-system)
                  :files kept
                  :total total
                  :truncated truncated)))
        (let* ((target-system (project-file-system as-file))
               (system (%file-system-record target-system))
               (files (%declared-dependents (project-file-imported-by as-file)
                                            target-system)))
          (multiple-value-bind (kept total truncated)
              (project-take files limit)
            (list :target (project-file-path as-file)
                  :systems (and system (project-system-dependents system))
                  :files kept
                  :total total
                  :truncated truncated))))))

;;; ---------------------------------------------------------------------------
;;; Load closure
;;; ---------------------------------------------------------------------------

(defun %operation-designator (operation)
  (cond ((null operation) 'asdf:load-op)
        ((symbolp operation)
         (if (keywordp operation)
             (intern (string-upcase (symbol-name operation)) :asdf)
             operation))
        (t (intern (string-upcase (string operation)) :asdf))))

(defun %component-path (component root)
  ; swallow-ok: 项目依赖/组件查询回落；索引数据不变
  (let* ((pathname (ignore-errors (asdf:component-pathname component)))
         (relative (and pathname (project-relative-path pathname :root root))))
    (if pathname
        (or relative (project-path-string pathname))
        nil)))

(defun project-closure (target &key (operation 'asdf:load-op) (limit 200))
  "The ASDF components needed to perform OPERATION on TARGET.

Uses ASDF:REQUIRED-COMPONENTS, not a second dependency walker.  Paths under the
checkout are relative; sibling-checkout components stay absolute and are marked
external.  Returns (:TARGET :OPERATION :COMPONENTS :TOTAL :TRUNCATED)."
  (let* ((system (%system-record target))
         (name (project-system-name system))
         ; swallow-ok: 项目依赖/组件查询回落；索引数据不变
         (asdf-system (ignore-errors (asdf:find-system name nil)))
         (operation (%operation-designator operation))
         (index (ensure-project-index))
         (root (project-index-root index)))
    (unless asdf-system
      (project-fail :system-not-found "ASDF 里找不到系统 ~a" name))
    (handler-case
        (let* ((components (asdf:required-components
                            asdf-system :goal-operation operation))
               (rows
                 (loop for component in components
                       for type = (cond ((typep component 'asdf:system) :system)
                                        ((typep component 'asdf:cl-source-file) :file)
                                        (t :module))
                       for path = (%component-path component root)
                       collect (list :name (string-downcase
                                            (string (asdf:component-name component)))
                                     :type type
                                     :path path
                                     :external (and path
                                                    (uiop:absolute-pathname-p
                                                     (uiop:parse-native-namestring path))
                                                    t)))))
          (multiple-value-bind (kept total truncated)
              (project-take rows limit)
            (list :target name
                  :operation (intern (string-upcase (symbol-name operation))
                                     :keyword)
                  :components kept
                  :total total
                  :truncated truncated)))
      (error (condition)
        (project-fail :closure-failed "系统 ~a 的 ~a 闭包失败：~a"
                      name operation condition)))))

;;; ---------------------------------------------------------------------------
;;; One dispatcher for the platform tool
;;; ---------------------------------------------------------------------------

(defun %query-kind (kind)
  (let ((name (string-upcase (string kind))))
    (intern (substitute #\- #\_ name) :keyword)))

(defun project-query (kind &key system path symbol pattern limit
                           (operation 'asdf:load-op) layer loaded
                           include-external)
  "String/keyword dispatcher used by the editor's :PROJECT platform query.

Kinds: SYSTEMS, SYSTEM, FILE, FIND-DEFINITION, SEARCH, DEPENDENTS, CLOSURE,
CHECK.  All arguments are optional except the one the kind needs; errors are
PROJECT-ERRORs (the platform wrapper turns them into structured results)."
  (case (%query-kind kind)
    (:systems
     (project-systems :layer layer :loaded loaded
                      :include-external include-external
                      :limit (if (null limit) 20 limit)))
    (:system (project-system system :limit (if (null limit) 20 limit)))
    (:file (project-file (or path system)))
    (:find-definition
     (project-find-definition (or symbol path)
                              :limit (if (null limit) 20 limit)))
    (:search
     (project-search (or pattern symbol path) :limit (if (null limit) 20 limit)))
    (:dependents
     (project-dependents (or system path)
                         :limit (if (null limit) 20 limit)))
    (:closure
     (project-closure system :operation operation
                      :limit (if (null limit) 200 limit)))
    (:check (project-check))
    (otherwise
     (project-fail :unknown-query "未知的 project 查询：~a" kind))))
