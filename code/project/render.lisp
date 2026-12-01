;;; Snapshot rendering and the one-line human summary.
;;;
;;; The snapshot is a committed sexp projection of the index, for readers that
;;; cannot run Lisp (reviewers, external agents).  A file is one line, ordering
;;; is sorted, and :GENERATED/:COMMIT are the only volatile fields.  The cache
;;; in _eikonal-fasl/ uses the same data plus :SIGNATURE.
(cl:in-package #:eikonal.project)

(defun %print-snapshot (data stream)
  "Write DATA as one entry per line so diffs stay reviewable."
  (let ((*print-pretty* nil)
        (*print-circle* nil)
        (*print-length* nil)
        (*print-level* nil))
    (format stream "(:format ~d~% :generated ~s~% :commit ~s~%"
            (getf data :format)
            (getf data :generated)
            (getf data :commit))
    (when (getf data :signature)
      (format stream " :signature (~{~s~^ ~})~%" (getf data :signature)))
    (format stream " :systems (")
    (loop for entry in (getf data :systems)
          for index from 0
          do (when (plusp index) (terpri stream))
             (prin1 entry stream))
    (format stream ")~% :files (")
    (loop for entry in (getf data :files)
          for index from 0
          do (when (plusp index) (terpri stream))
             (prin1 entry stream))
    (format stream "))~%")))

(defun project-snapshot (&key (force t))
  "The snapshot plist.  FORCE defaults to T: callers ask for a snapshot to
compare against the tree, so a stale process cache must not answer."
  (let ((index (ensure-project-index :force force)))
    (%index-data index :definitions nil :layers nil)))

(defun project-snapshot-string (&key (force t))
  "The snapshot as text, one system/file per line."
  (with-output-to-string (stream)
    (%print-snapshot (project-snapshot :force force) stream)))

(defun project-snapshot-write (path &key (root (project-root)))
  "Build a fresh index and write the snapshot to PATH (relative to ROOT)."
  (let* ((*project-index-force-live* t)
         (data (project-snapshot :force t))
         (target (if (uiop:absolute-pathname-p
                      (uiop:parse-native-namestring (project-path-string path)))
                     (uiop:parse-native-namestring (project-path-string path))
                     (merge-pathnames (project-path-string path)
                                      (uiop:ensure-directory-pathname root)))))
    (ensure-directories-exist target)
    (with-open-file (stream target :direction :output :if-exists :supersede
                                   :if-does-not-exist :create
                                   :external-format :utf-8)
      (%print-snapshot data stream))
    (values target data)))

(defun %snapshot-entry-map (entries key)
  (let ((table (make-hash-table :test #'equal)))
    (dolist (entry entries)
      (setf (gethash (getf entry key) table) entry))
    table))

(defun %snapshot-differences (current previous key label)
  "Human-readable added/removed/changed lines for one snapshot section."
  (let ((changes '())
        (current-map (%snapshot-entry-map current key))
        (previous-map (%snapshot-entry-map previous key)))
    (maphash (lambda (name entry)
               (let ((old (gethash name previous-map)))
                 (cond ((null old) (push (format nil "新增 ~a ~a" label name) changes))
                       ((not (equal entry old))
                        (push (format nil "变更 ~a ~a" label name) changes)))))
             current-map)
    (maphash (lambda (name entry)
               (declare (ignore entry))
               (unless (gethash name current-map)
                 (push (format nil "删除 ~a ~a" label name) changes)))
             previous-map)
    (sort changes #'string<)))

(defun %snapshot-diff (current previous)
  (let ((changes '()))
    (unless (eql (getf current :format) (getf previous :format))
      (push "变更快照格式" changes))
    (setf changes (append (%snapshot-differences
                           (getf current :systems) (getf previous :systems)
                           :name "系统")
                          changes))
    (setf changes (append (%snapshot-differences
                           (getf current :files) (getf previous :files)
                           :path "文件")
                          changes))
    (sort (remove-duplicates changes :test #'string=) #'string<)))

(defun project-snapshot-check (path &key (root (project-root)))
  "Compare a fresh index with the committed snapshot at PATH.

VALUES(ok-p, changes).  :GENERATED and :COMMIT are ignored; everything that
describes a system or a file must match.  A missing/unreadable snapshot is a
drift with a one-line explanation."
  (let* ((*project-index-force-live* t)
         (current (project-snapshot :force t))
         (target (if (uiop:absolute-pathname-p
                      (uiop:parse-native-namestring (project-path-string path)))
                     (uiop:parse-native-namestring (project-path-string path))
                     (merge-pathnames (project-path-string path)
                                      (uiop:ensure-directory-pathname root))))
         (previous (%read-sexp target)))
    (cond
      ((null previous)
       (values nil (list (format nil "快照缺失或不可读：~a（跑 make index）"
                                 (project-path-string path)))
               current))
      ((not (eql (getf previous :format) 1))
       (values nil (list "快照格式不是 :format 1（跑 make index）") current))
      (t
       (let ((changes (%snapshot-diff current previous)))
         (values (null changes) changes current))))))

(defun project-line (path &key (root (project-root)))
  "One-line human summary for PATH: path, system, layer, lines and purpose."
  (let* ((relative (project-relative-path path :root root))
         (index (ensure-project-index))
         (file (and relative (gethash relative (project-index-files index)))))
    (unless file
      (project-fail :file-not-found "没有索引到文件 ~a" (project-path-string path)))
    (format nil "~a · ~a · ~a · ~d 行~@[ · ~a~]"
            (project-file-path file)
            (project-file-system file)
            (if (eq (project-file-layer file) :external)
                "external"
                (project-file-layer file))
            (project-file-lines file)
            (project-file-purpose file))))
