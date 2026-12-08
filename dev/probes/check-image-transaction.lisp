;;; check-image-transaction.lisp --- IS1.0 manual probe (not a gate).
;;;
;;;   sbcl --non-interactive --load dev/probes/check-image-transaction.lisp
;;;
;;; Checks the IS1.0 transaction layer:
;;;   * one static rule: PLATFORM-NOTE-IMAGE-* is written only by
;;;     image-transaction.lisp (tool code goes through CALL-WITH-IMAGE-CHANGE);
;;;   * load-file / compile / eval results carry :CHANGE and the updated :IMAGE;
;;;   * CODE-GENERATION moves once per real change, not for a refused structure;
;;;   * RUN-TEST moves VERIFIED-GENERATION to the current generation and a later
;;;     load marks the image unverified.
;;;
;;; Exits 0 with `@@@ IMAGE-TRANSACTION-OK`, 1 otherwise.  It writes only under
;;; _eikonal-fasl/is1-probe/ and removes that directory before exiting.
(cl:in-package #:cl-user)

(require :sb-posix)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defparameter *root*
  (uiop:pathname-parent-directory-pathname
   (uiop:pathname-parent-directory-pathname
    (uiop:pathname-directory-pathname *load-truename*))))
(defparameter *work* (merge-pathnames "_eikonal-fasl/is1-probe/" *root*))
(ensure-directories-exist *work*)

(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1"
      (uiop:getenv "EIKONAL_CORE") "0"
      (uiop:getenv "EIKONAL_STATE_DIR") (namestring (merge-pathnames "state/" *work*)))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "FAIL ~a~@[~%  ~a~]~%" name detail)))

(defun write-text (path text)
  (ensure-directories-exist path)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (write-string text out)))

(defun lisp-files-under (dir)
  (let ((files (directory (merge-pathnames "*.lisp" dir))))
    (dolist (sub (uiop:subdirectories dir))
      (setf files (append files (lisp-files-under sub))))
    files))

(defun note-writers (file)
  "Count PLATFORM-NOTE-IMAGE- occurrences in FILE outside comments/strings... no:
just raw occurrences; the probe excludes the two allowed files by name."
  (let ((text (uiop:read-file-string file))
        (count 0)
        (position 0))
    (loop for hit = (search "platform-note-image-" text :start2 position)
          while hit
          do (incf count)
             (setf position (+ hit 1)))
    count))

;;; ---------------------------------------------------------------------------
;;; 1. One writer: the note functions only live in the transaction layer
;;; ---------------------------------------------------------------------------
(let ((offenders '()))
  (dolist (file (lisp-files-under (merge-pathnames "code/" *root*)))
    (let ((name (namestring file)))
      (unless (or (search "image-transaction.lisp" name)
                  (search "platform-packages.lisp" name))
        (when (plusp (note-writers file))
          (push name offenders)))))
  (check "IS1.0 one writer: PLATFORM-NOTE-IMAGE-* only in image-transaction.lisp"
         (null offenders)
         (format nil "~{~a~^, ~}" offenders)))

;;; ---------------------------------------------------------------------------
;;; 2. LOAD-FILE: one change + one code generation
;;; ---------------------------------------------------------------------------
(let* ((path (merge-pathnames "probe-a.lisp" *work*))
       (before (eikonal.editor.platform:platform-image-code-generation))
       (history-before (length (eikonal.editor.platform:platform-image-changes))))
  (write-text path (format nil "(defun is1-probe-a () :a)~%"))
  (let* ((row (eikonal.editor.platform:%load-file-into-image path :require-repo t))
         (change (getf row :change))
         (after (eikonal.editor.platform:platform-image-code-generation)))
    (check "IS1.0 load-file answers :change" (consp change) (format nil "~s" row))
    (check "IS1.0 load-file change :kind" (eq (getf change :kind) :load-file)
           (format nil "~s" change))
    (check "IS1.0 load-file change :status" (eq (getf change :status) :ok))
    (check "IS1.0 load-file change :source is the file"
           (equal (getf change :source) (namestring path)))
    (check "IS1.0 load-file moves code-generation by one"
           (= after (1+ before)) (format nil "~d -> ~d" before after))
    (check "IS1.0 load-file change :generation is the new generation"
           (= (getf change :generation) after))
    (check "IS1.0 load-file result :image carries code-generation"
           (= (getf (getf row :image) :code-generation) after))
    (check "IS1.0 load-file records one finished change"
           (= (length (eikonal.editor.platform:platform-image-changes))
              (1+ history-before)))
    (check "IS1.0 loaded definition is live" (eq :a (funcall 'is1-probe-a)))))

;;; ---------------------------------------------------------------------------
;;; 3. COMPILE: a mutation change, same single generation
;;; ---------------------------------------------------------------------------
(let* ((before (eikonal.editor.platform:platform-image-code-generation))
       (row (eikonal.editor.platform:platform-lisp-compile
             "(defun is1-probe-b () :b)"))
       (change (getf row :change))
       (after (eikonal.editor.platform:platform-image-code-generation)))
  (check "IS1.0 compile answers :change :compile"
         (and (consp change) (eq (getf change :kind) :compile))
         (format nil "~s" change))
  (check "IS1.0 compile change target" (equal (getf change :target) "IS1-PROBE-B"))
  (check "IS1.0 compile moves code-generation by one" (= after (1+ before)))
  (check "IS1.0 compiled definition is live" (eq :b (funcall 'is1-probe-b))))

;;; ---------------------------------------------------------------------------
;;; 4. EVAL: a definition is a change; a plain form is drift only
;;; ---------------------------------------------------------------------------
(let* ((before (eikonal.editor.platform:platform-image-code-generation))
       (result (eikonal.editor.platform:eval-form
                '(defun is1-probe-c () :c)
                :thread :worker :caller :agent))
       (change (eikonal.editor.platform::eval-result-change result))
       (after (eikonal.editor.platform:platform-image-code-generation)))
  (check "IS1.0 eval result carries :change" (consp change) (format nil "~s" change))
  (check "IS1.0 eval change :kind :eval" (eq (getf change :kind) :eval))
  (check "IS1.0 eval change :target" (equal (getf change :target) "IS1-PROBE-C"))
  (check "IS1.0 eval moves code-generation by one" (= after (1+ before)))
  (check "IS1.0 eval wire plist carries :change"
         (consp (getf (eikonal.editor.platform:eval-result-plist result) :change))))

(let* ((before (eikonal.editor.platform:platform-image-code-generation))
       (result (eikonal.editor.platform:eval-form '(+ 1 2)
                                                  :thread :worker :caller :agent))
       (change (eikonal.editor.platform::eval-result-change result))
       (after (eikonal.editor.platform:platform-image-code-generation)))
  (check "IS1.0 plain eval change has no target" (null (getf change :target)))
  (check "IS1.0 plain eval does not move code-generation" (= after before)))

;;; ---------------------------------------------------------------------------
;;; 5. A refused structure is not a change: no code generation, no history row
;;; ---------------------------------------------------------------------------
(let* ((path (merge-pathnames "probe-structural.lisp" *work*))
       (before (eikonal.editor.platform:platform-image-code-generation))
       (history-before (length (eikonal.editor.platform:platform-image-changes)))
       (refused nil))
  (write-text path (format nil "(defclass is1-probe-class () ())~%"))
  (handler-case (eikonal.editor.platform:%load-file-into-image path :require-repo t)
    (eikonal.editor.platform:load-restart-required (condition)
      (setf refused (princ-to-string condition))))
  (check "IS1.0 structural load is refused" (stringp refused))
  (check "IS1.0 refused structure leaves code-generation alone"
         (= (eikonal.editor.platform:platform-image-code-generation) before))
  (check "IS1.0 refused structure records no change"
         (= (length (eikonal.editor.platform:platform-image-changes))
            history-before)))

;;; ---------------------------------------------------------------------------
;;; 6. RUN-TEST verifies the current generation; a later load un-verifies it
;;; ---------------------------------------------------------------------------
(let ((row (eikonal.editor.platform:platform-run-test-image)))
  (check "IS1.0 run-test answers :change" (consp (getf row :change)))
  (check "IS1.0 run-test change :kind :run-test"
         (eq (getf (getf row :change) :kind) :run-test))
  (check "IS1.0 run-test green" (eq (getf row :status) :ok)
         (format nil "~s" (getf row :status)))
  (check "IS1.0 run-test verifies the current code generation"
         (and (eikonal.editor.platform:platform-image-verified-generation)
              (= (eikonal.editor.platform:platform-image-verified-generation)
                 (eikonal.editor.platform:platform-image-code-generation))))
  (check "IS1.0 image is verified after a green run-test"
         (null (eikonal.editor.platform:platform-image-unverified-p))))

(let ((path (merge-pathnames "probe-d.lisp" *work*)))
  (write-text path (format nil "(defun is1-probe-d () :d)~%"))
  (eikonal.editor.platform:%load-file-into-image path :require-repo t)
  (check "IS1.0 a load after run-test marks the image unverified"
         (eikonal.editor.platform:platform-image-unverified-p))
  (check "IS1.0 verified generation is cleared by the load"
         (null (eikonal.editor.platform:platform-image-verified-generation))))

;;; ---------------------------------------------------------------------------
;;; 7. IMAGE-STATUS exposes the new fields
;;; ---------------------------------------------------------------------------
(let ((status (eikonal.editor.platform:image-status)))
  (check "IS1.0 image-status has :code-generation"
         (integerp (getf status :code-generation)))
  (check "IS1.0 image-status has :verified-generation"
         (member :verified-generation status))
  (check "IS1.0 image-status has :unverified-p"
         (member :unverified-p status))
  (check "IS1.0 image-status has :last-change"
         (consp (getf status :last-change))))

(ignore-errors (uiop:delete-directory-tree *work* :validate t))

(format t "~%~d checks, ~d failures~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "@@@ IMAGE-TRANSACTION-OK~%") (uiop:quit 0))
    (progn (format t "@@@ IMAGE-TRANSACTION-FAILED~%") (uiop:quit 1)))
