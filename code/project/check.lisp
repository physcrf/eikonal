;;; PROJECT-CHECK: report-only consistency checks between ASDF and the sources.
;;;
;;; It never fixes anything.  The four sections are deliberately separate:
;;;   :undeclared-imports  a DEFPACKAGE :IMPORT-FROM whose system is not a
;;;                        direct :DEPENDS-ON (ASDF would hide the edge behind a
;;;                        transitive dependency until a load order changes);
;;;   :description-drift   a component :DESCRIPTION that disagrees with the
;;;                        file head (the head is the default truth);
;;;   :external-touched    an indexed file under a vendored tree (must be empty);
;;;   :missing-header      code/**.lisp without a ;;; first line (informational).
;;;
;;; OK-P covers the first three; a missing header is a style report, not a red
;;; build, matching the task's "only report, don't red" rule.
(cl:in-package #:eikonal.project)

(defun %system-component-objects (system)
  "Every CL source component of SYSTEM, recursively."
  (let ((components '()))
    (labels ((walk (component)
               (cond
                 ((typep component 'asdf:cl-source-file)
                  (push component components))
                 (t
                  (dolist (child (asdf:component-children component))
                    (walk child))))))
      (walk system))
    (nreverse components)))

(defun %declared-dependency-p (system name)
  (and (member name (project-system-deps system) :test #'string-equal) t))

(defun %file-package-line (index path)
  (let ((file (gethash path (project-index-files index))))
    (and file (project-file-package-line file))))

(defun %check-undeclared-imports (index)
  (let ((reports '()))
    (dolist (path (project-index-file-list index))
      (let* ((file (gethash path (project-index-files index)))
             (system-name (project-file-system file))
             (system (gethash system-name (project-index-systems index))))
        (when system
          (dolist (package (project-file-imports file))
            (let ((owner (gethash package (project-index-packages index))))
              (when (and owner
                         (not (string-equal owner system-name))
                         (gethash owner (project-index-systems index))
                         (not (project-system-external-p
                               (gethash owner (project-index-systems index))))
                         (not (%declared-dependency-p system owner)))
                (push (list :path path
                            :file-system system-name
                            :package package
                            :system owner
                            :declared-p nil
                            :line (%file-package-line index path)
                            :suggestion
                            (format nil "把 ~a 加进 ~a 的 :depends-on"
                                    owner system-name))
                      reports)))))))
    (sort reports (lambda (left right)
                    (string< (getf left :path) (getf right :path))))))

(defun %check-description-drift (index)
  (let ((reports '()))
    (dolist (system (project-index-system-list index))
      (unless (project-system-external-p system)
        ; swallow-ok: 项目描述/声明的可选元数据查询回落
        (let ((source (ignore-errors
                       (asdf:find-system (project-system-name system) nil))))
          (when source
            (dolist (component (%system-component-objects source))
              ; swallow-ok: 项目描述/声明的可选元数据查询回落
              (let ((declared (ignore-errors
                               (asdf/component:component-description component))))
                (when (and (stringp declared)
                           (plusp (length (string-trim '(#\Space #\Tab) declared))))
                  (let* ((pathname (asdf:component-pathname component))
                         (relative (and pathname
                                        (project-relative-path
                                         pathname :root (project-index-root index))))
                         (file (and relative
                                    (gethash relative (project-index-files index)))))
                    (when (and file
                               (not (string= (string-trim '(#\Space #\Tab) declared)
                                             (string-trim '(#\Space #\Tab)
                                                          (or (project-file-purpose file)
                                                              "")))))
                      (push (list :path relative
                                  :system (project-system-name system)
                                  :declared declared
                                  :purpose (project-file-purpose file))
                            reports))))))))))
    (sort reports (lambda (left right)
                    (string< (getf left :path) (getf right :path))))))

(defun %check-external-touched (index)
  (let ((reports '()))
    (dolist (path (project-index-file-list index))
      (when (or (eq (project-layer-for-path path) :external)
                (project-external-path-p path))
        (push (list :path path) reports)))
    (sort reports (lambda (left right)
                    (string< (getf left :path) (getf right :path))))))

(defun %file-header-p (pathname)
  "True when the first non-blank line starts with ;;; (three or more)."
  (handler-case
      (with-open-file (stream pathname :direction :input
                                       :external-format :utf-8
                                       :if-does-not-exist nil)
        (when stream
          (loop for line = (read-line stream nil nil)
                while line
                do (let ((trimmed (string-trim '(#\Space #\Tab #\Return) line)))
                     (cond
                       ((zerop (length trimmed)) nil)
                       ((and (>= (length trimmed) 3)
                             (string= trimmed ";;;" :end1 3))
                        (return t))
                       (t (return nil)))))))
    (error () nil)))

(defun %check-missing-headers (index)
  "Every code/**.lisp whose first non-blank line is not a ;;; header."
  (let ((root (project-index-root index))
        (reports '()))
    (dolist (pathname (%walk-files (merge-pathnames "code/" root) "*.lisp"))
      (let ((relative (project-relative-path pathname :root root)))
        (when (and relative (not (%file-header-p pathname)))
          (push (list :path relative
                      :reason "没有 ;;; 文件头"
                      :suggestion "在文件第一行写 ;;; <用途>")
                reports))))
    (sort reports (lambda (left right)
                    (string< (getf left :path) (getf right :path))))))

(defun project-check ()
  "Report-only consistency check.  Returns a plist with the four sections,
:OK-P, and the counts the index saw.

:OK-P covers :UNDECLARED-IMPORTS, :DESCRIPTION-DRIFT and
:EXTERNAL-TOUCHED.  :MISSING-HEADER is informational."
  (let* ((index (ensure-project-index))
         (undeclared (%check-undeclared-imports index))
         (drift (%check-description-drift index))
         (external (%check-external-touched index))
         (missing (%check-missing-headers index)))
    (list :ok-p (and (null undeclared) (null drift) (null external))
          :undeclared-imports undeclared
          :description-drift drift
          :external-touched external
          :missing-header missing
          :system-count (count-if-not #'project-system-external-p
                                      (project-index-system-list index))
          :external-system-count (count-if #'project-system-external-p
                                           (project-index-system-list index))
          :file-count (length (project-index-file-list index)))))
