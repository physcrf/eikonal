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

(defvar *is1-checks* 0)
(defvar *is1-failures* 0)

(defun is1-check (name ok &optional detail)
  (incf *is1-checks*)
  (unless ok
    (incf *is1-failures*)
    (format t "FAIL ~a~@[~%  ~a~]~%" name detail)))

(defun is1-write-text (path text)
  (ensure-directories-exist path)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (write-string text out)))

(defun is1-lisp-files-under (dir)
  (let ((files (directory (merge-pathnames "*.lisp" dir))))
    (dolist (sub (uiop:subdirectories dir))
      (setf files (append files (is1-lisp-files-under sub))))
    files))

(defun is1-note-writers (file)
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
  (dolist (file (is1-lisp-files-under (merge-pathnames "code/" *root*)))
    (let ((name (namestring file)))
      (unless (or (search "image-transaction.lisp" name)
                  (search "platform-packages.lisp" name))
        (when (plusp (is1-note-writers file))
          (push name offenders)))))
  (is1-check "IS1.0 one writer: PLATFORM-NOTE-IMAGE-* only in image-transaction.lisp"
         (null offenders)
         (format nil "~{~a~^, ~}" offenders)))

;;; ---------------------------------------------------------------------------
;;; 2. LOAD-FILE: one change + one code generation
;;; ---------------------------------------------------------------------------
(let* ((path (merge-pathnames "probe-a.lisp" *work*))
       (before (eikonal.editor.platform:platform-image-code-generation))
       (history-before (length (eikonal.editor.platform:platform-image-changes))))
  (is1-write-text path (format nil "(defun is1-probe-a () :a)~%"))
  (let* ((row (eikonal.editor.platform:%load-file-into-image path :require-repo t))
         (change (getf row :change))
         (after (eikonal.editor.platform:platform-image-code-generation)))
    (is1-check "IS1.0 load-file answers :change" (consp change) (format nil "~s" row))
    (is1-check "IS1.0 load-file change :kind" (eq (getf change :kind) :load-file)
           (format nil "~s" change))
    (is1-check "IS1.0 load-file change :status" (eq (getf change :status) :ok))
    (is1-check "IS1.0 load-file change :source is the file"
           (equal (getf change :source) (namestring path)))
    (is1-check "IS1.0 load-file moves code-generation by one"
           (= after (1+ before)) (format nil "~d -> ~d" before after))
    (is1-check "IS1.0 load-file change :generation is the new generation"
           (= (getf change :generation) after))
    (is1-check "IS1.0 load-file result :image carries code-generation"
           (= (getf (getf row :image) :code-generation) after))
    (is1-check "IS1.0 load-file records one finished change"
           (= (length (eikonal.editor.platform:platform-image-changes))
              (1+ history-before)))
    (is1-check "IS1.0 loaded definition is live" (eq :a (funcall 'is1-probe-a)))))

;;; ---------------------------------------------------------------------------
;;; 3. COMPILE: a mutation change, same single generation
;;; ---------------------------------------------------------------------------
(let* ((before (eikonal.editor.platform:platform-image-code-generation))
       (row (eikonal.editor.platform:platform-lisp-compile
             "(defun is1-probe-b () :b)"))
       (change (getf row :change))
       (after (eikonal.editor.platform:platform-image-code-generation)))
  (is1-check "IS1.0 compile answers :change :compile"
         (and (consp change) (eq (getf change :kind) :compile))
         (format nil "~s" change))
  (is1-check "IS1.0 compile change target" (equal (getf change :target) "IS1-PROBE-B"))
  (is1-check "IS1.0 compile moves code-generation by one" (= after (1+ before)))
  (is1-check "IS1.0 compiled definition is live" (eq :b (funcall 'is1-probe-b))))

;;; ---------------------------------------------------------------------------
;;; 4. EVAL: a definition is a change; a plain form is drift only
;;; ---------------------------------------------------------------------------
(let* ((before (eikonal.editor.platform:platform-image-code-generation))
       (result (eikonal.editor.platform:eval-form
                '(defun is1-probe-c () :c)
                :thread :worker :caller :agent))
       (change (eikonal.editor.platform::eval-result-change result))
       (after (eikonal.editor.platform:platform-image-code-generation)))
  (is1-check "IS1.0 eval result carries :change" (consp change) (format nil "~s" change))
  (is1-check "IS1.0 eval change :kind :eval" (eq (getf change :kind) :eval))
  (is1-check "IS1.0 eval change :target" (equal (getf change :target) "IS1-PROBE-C"))
  (is1-check "IS1.0 eval moves code-generation by one" (= after (1+ before)))
  (is1-check "IS1.0 eval wire plist carries :change"
         (consp (getf (eikonal.editor.platform:eval-result-plist result) :change))))

(let* ((before (eikonal.editor.platform:platform-image-code-generation))
       (result (eikonal.editor.platform:eval-form '(+ 1 2)
                                                  :thread :worker :caller :agent))
       (change (eikonal.editor.platform::eval-result-change result))
       (after (eikonal.editor.platform:platform-image-code-generation)))
  (is1-check "IS1.0 plain eval change has no target" (null (getf change :target)))
  (is1-check "IS1.0 plain eval does not move code-generation" (= after before)))

;;; ---------------------------------------------------------------------------
;;; 5. A refused structure is not a change: no code generation, no history row
;;; ---------------------------------------------------------------------------
(let* ((path (merge-pathnames "probe-structural.lisp" *work*))
       (before (eikonal.editor.platform:platform-image-code-generation))
       (history-before (length (eikonal.editor.platform:platform-image-changes)))
       (refused nil))
  (is1-write-text path (format nil "(defclass is1-probe-class () ())~%"))
  (handler-case (eikonal.editor.platform:%load-file-into-image path :require-repo t)
    (eikonal.editor.platform:load-restart-required (condition)
      (setf refused (princ-to-string condition))))
  (is1-check "IS1.0 structural load is refused" (stringp refused))
  (is1-check "IS1.0 refused structure leaves code-generation alone"
         (= (eikonal.editor.platform:platform-image-code-generation) before))
  (is1-check "IS1.0 refused structure records no change"
         (= (length (eikonal.editor.platform:platform-image-changes))
            history-before)))

;;; ---------------------------------------------------------------------------
;;; 6. RUN-TEST verifies the current generation; a later load un-verifies it
;;; ---------------------------------------------------------------------------
(let ((row (eikonal.editor.platform:platform-run-test-image)))
  (is1-check "IS1.0 run-test answers :change" (consp (getf row :change)))
  (is1-check "IS1.0 run-test change :kind :run-test"
         (eq (getf (getf row :change) :kind) :run-test))
  (is1-check "IS1.0 run-test green" (eq (getf row :status) :ok)
         (format nil "~s" (getf row :status)))
  (is1-check "IS1.0 run-test verifies the current code generation"
         (and (eikonal.editor.platform:platform-image-verified-generation)
              (= (eikonal.editor.platform:platform-image-verified-generation)
                 (eikonal.editor.platform:platform-image-code-generation))))
  (is1-check "IS1.0 image is verified after a green run-test"
         (null (eikonal.editor.platform:platform-image-unverified-p))))

(let ((path (merge-pathnames "probe-d.lisp" *work*)))
  (is1-write-text path (format nil "(defun is1-probe-d () :d)~%"))
  (eikonal.editor.platform:%load-file-into-image path :require-repo t)
  (is1-check "IS1.0 a load after run-test marks the image unverified"
         (eikonal.editor.platform:platform-image-unverified-p))
  (is1-check "IS1.0 verified generation is cleared by the load"
         (null (eikonal.editor.platform:platform-image-verified-generation))))

;;; ---------------------------------------------------------------------------
;;; 7. IS1.1: the single reader honors IN-PACKAGE and doc: local nicknames
;;; ---------------------------------------------------------------------------
(let* ((path (merge-pathnames "probe-doc.lisp" *work*))
       (before (eikonal.editor.platform:platform-image-code-generation)))
  (is1-write-text path
                  (concatenate 'string
                               "(cl:in-package #:eikonal.editor.surface)"
                               (string #\Newline)
                               "(defun is1-probe-doc-nickname () (doc:document-nodes nil))"
                               (string #\Newline)))
  (let* ((unit (eikonal.editor.platform:read-source-unit path))
         (forms (eikonal.editor.platform:source-unit-forms unit))
         (packages (mapcar (lambda (entry)
                             (eikonal.editor.platform:source-unit-form-package entry))
                           forms)))
    (is1-check "IS1.1 reader records the package per form"
           (and (= (length forms) 2)
                (eq (first packages) (find-package :cl-user))
                (eq (second packages) (find-package :eikonal.editor.surface)))
           (format nil "~s" packages)))
  (let* ((row (eikonal.editor.platform:%load-file-into-image path :require-repo t))
         (change (getf row :change))
         (symbol (find-symbol "IS1-PROBE-DOC-NICKNAME"
                              "EIKONAL.EDITOR.SURFACE")))
    (is1-check "IS1.1 doc: file loads (two forms)" (eql (getf row :forms) 2)
           (format nil "~s" row))
    (is1-check "IS1.1 doc: definition is live" (and symbol (fboundp symbol)))
    (is1-check "IS1.1 doc: load records a :load-file change"
           (eq (getf change :kind) :load-file))
    (is1-check "IS1.1 doc: load moves code-generation"
           (> (eikonal.editor.platform:platform-image-code-generation) before))
    (when symbol (fmakunbound symbol))))

;; A file that switches to a package that does not exist yet cannot be read
;; past that point: restart-required, no half-evaluated defun.
(let* ((path (merge-pathnames "probe-missing-package.lisp" *work*))
       (before (eikonal.editor.platform:platform-image-code-generation))
       (refused nil))
  (is1-write-text path
              (format nil "(cl:in-package #:is1-no-such-package)~%(defun is1-probe-bad () nil)~%"))
  (handler-case (eikonal.editor.platform:%load-file-into-image path :require-repo t)
    (eikonal.editor.platform:load-restart-required (condition)
      (setf refused (princ-to-string condition))))
  (is1-check "IS1.1 missing IN-PACKAGE is restart-required" (stringp refused))
  (is1-check "IS1.1 missing IN-PACKAGE moves no generation"
         (= before (eikonal.editor.platform:platform-image-code-generation)))
  (is1-check "IS1.1 missing IN-PACKAGE never evaluates the defun"
         (null (find-symbol "IS1-PROBE-BAD" "CL-USER"))))

;;; ---------------------------------------------------------------------------
;;; 8. IMAGE-STATUS exposes the new fields
;;; ---------------------------------------------------------------------------
(let ((status (eikonal.editor.platform:image-status)))
  (is1-check "IS1.0 image-status has :code-generation"
         (integerp (getf status :code-generation)))
  (is1-check "IS1.0 image-status has :verified-generation"
         (member :verified-generation status))
  (is1-check "IS1.0 image-status has :unverified-p"
         (member :unverified-p status))
  (is1-check "IS1.0 image-status has :last-change"
         (consp (getf status :last-change))))

;;; ---------------------------------------------------------------------------
;;; 9. IS1.2: literal LOAD inside lisp-eval is accounted; quoted/dynamic differ
;;; ---------------------------------------------------------------------------
(let ((load (eikonal.editor.platform:scan-eval-effect '(load "a.lisp")))
      (quoted (eikonal.editor.platform:scan-eval-effect '(quote (load "a.lisp"))))
      (system (eikonal.editor.platform:scan-eval-effect '(asdf:load-system :eikonal.test)))
      (dynamic (eikonal.editor.platform:scan-eval-effect '(load path))))
  (is1-check "IS1.2 scan finds a literal LOAD"
         (equal (getf load :loads) '((:operator "LOAD" :file "a.lisp")))
         (format nil "~s" load))
  (is1-check "IS1.2 scan ignores a quoted LOAD"
         (and (null (getf quoted :loads))
              (null (getf quoted :dynamic-load-p))))
  (is1-check "IS1.2 scan finds a literal LOAD-SYSTEM"
         (equal (getf system :systems) '("EIKONAL.TEST"))
         (format nil "~s" system))
  (is1-check "IS1.2 scan marks a dynamic target"
         (getf dynamic :dynamic-load-p))
  (let ((definition (eikonal.editor.platform:scan-eval-effect
                     '(defun is1-scan-f () (load "not-run.lisp")))))
    (is1-check "IS1.2 scan does not count a LOAD inside a definition body"
           (and (null (getf definition :loads))
                (equal (getf definition :definitions) '("IS1-SCAN-F")))
           (format nil "~s" definition)))
  (let ((initform (eikonal.editor.platform:scan-eval-effect
                   '(defparameter *is1-scan-x* (load "p.lisp")))))
    (is1-check "IS1.2 scan counts a DEFPARAMETER initform LOAD"
           (equal (getf initform :loads) '((:operator "LOAD" :file "p.lisp")))
           (format nil "~s" initform))))

(let* ((target (merge-pathnames "probe-eval-load.lisp" *work*))
       (before (eikonal.editor.platform:platform-image-code-generation)))
  (is1-write-text target (format nil "(defun is1-probe-eval-load () :loaded)~%"))
  (let* ((result (eikonal.editor.platform:eval-form
                  (list 'load (namestring target))
                  :thread :worker :caller :agent))
         (change (eikonal.editor.platform::eval-result-change result))
         (after (eikonal.editor.platform:platform-image-code-generation)))
    (is1-check "IS1.2 lisp-eval (load ...) succeeds"
           (eq (eikonal.editor.platform::eval-result-status result) :ok)
           (format nil "~s" (eikonal.editor.platform:eval-result-plist result)))
    (is1-check "IS1.2 lisp-eval (load ...) moves code-generation"
           (= after (1+ before)) (format nil "~d -> ~d" before after))
    (is1-check "IS1.2 lisp-eval (load ...) change records a :load effect"
           (find-if (lambda (effect)
                      (and (eq (first effect) :load)
                           (equal (third effect) (namestring target))))
                    (getf change :effects))
           (format nil "~s" change))
    (is1-check "IS1.2 image-status lists the eval-loaded file"
           (find-if (lambda (row)
                      (and (eq (getf row :kind) :file)
                           (equal (getf row :name) (namestring target))))
                    (getf (eikonal.editor.platform:image-status) :loaded)))
    (is1-check "IS1.2 the eval-loaded definition is live"
           (fboundp 'is1-probe-eval-load))))

(let* ((before (eikonal.editor.platform:platform-image-code-generation))
       (result (eikonal.editor.platform:eval-form
                '(quote (load "/nonexistent-is1.lisp"))
                :thread :worker :caller :agent))
       (after (eikonal.editor.platform:platform-image-code-generation)))
  (is1-check "IS1.2 quoted LOAD does not move code-generation" (= after before))
  (is1-check "IS1.2 quoted LOAD records no load effect"
         (null (find-if (lambda (effect) (eq (first effect) :load))
                        (getf (eikonal.editor.platform::eval-result-change result)
                              :effects)))))

(eikonal.editor.platform:eval-form
 '(load (car (list "/nonexistent-is1-dynamic.lisp")))
 :thread :worker :caller :agent)
(let ((suspect (getf (eikonal.editor.platform:platform-image-state) :suspect)))
  (is1-check "IS1.2 dynamic LOAD target sets suspect"
         (and suspect (search "动态" (getf suspect :reason)))
         (format nil "~s" suspect)))

;;; ---------------------------------------------------------------------------
;;; 10. IS1.3: a failing run-test must not verify the generation
;;; ---------------------------------------------------------------------------
(let* ((name 'eikonal.test:run-all)
       (original (and (fboundp name) (symbol-function name))))
  (is1-check "IS1.3 run-all is fbound (probe can force a failure)"
         (not (null original)))
  (when original
    (unwind-protect
         (progn
           (setf (symbol-function name)
                 (lambda () (error "IS1 forced run-test failure")))
           (let ((row (eikonal.editor.platform:platform-run-test-image)))
             (is1-check "IS1.3 failed run-test reports :failed"
                    (eq (getf row :status) :failed)
                    (format nil "~s" (getf row :status)))
             (is1-check "IS1.3 failed run-test does not verify the generation"
                    (null (eikonal.editor.platform:platform-image-verified-generation)))
             (is1-check "IS1.3 failed run-test leaves the image unverified"
                    (eikonal.editor.platform:platform-image-unverified-p))))
      (setf (symbol-function name) original))))

;;; ---------------------------------------------------------------------------
;;; 11. IS1.4: revert restores source through the single reader and clears
;;; verified; an eval-only turn is explicitly :restart-required.
;;; ---------------------------------------------------------------------------
(let* ((path (merge-pathnames "probe-revert.lisp" *work*))
       (old-text "(defun is1-revert-probe () :old)~%")
       (new-text "(defun is1-revert-probe () :new)~%"))
  (is1-write-text path (format nil old-text))
  (eikonal.editor.platform:%load-file-into-image path :require-repo t)
  (eikonal.editor.platform:begin-source-checkpoint-turn)
  (eikonal.editor.platform:record-source-checkpoint
   path :form-index 0 :package "CL-USER" :before old-text :after new-text
   :kind :replace-form)
  (is1-write-text path (format nil new-text))
  (eikonal.editor.platform:%load-file-into-image path :require-repo t)
  (is1-check "IS1.4 new definition is live" (eq :new (funcall 'is1-revert-probe)))
  (eikonal.editor.platform:platform-image-mark-verified)
  (let ((result (eikonal.editor.platform:%revert-last-turn :reload t)))
    (is1-check "IS1.4 revert reload reports :reloaded"
           (eq (getf result :image) :reloaded) (format nil "~s" result))
    (is1-check "IS1.4 revert reload restores the old behavior"
           (eq :old (funcall 'is1-revert-probe)))
    (is1-check "IS1.4 revert reports the recorded edit"
           (eql (getf result :edits) 1) (format nil "~s" (getf result :edits)))
    (is1-check "IS1.4 revert clears the verified generation"
           (null (eikonal.editor.platform:platform-image-verified-generation))))
  (fmakunbound 'is1-revert-probe))

;; reload without RELOAD T: source restored, image says :reload-required,
;; verified is cleared, old behavior only after a reload.
(let* ((path (merge-pathnames "probe-revert-2.lisp" *work*))
       (old-text "(defun is1-revert-probe2 () :old)~%")
       (new-text "(defun is1-revert-probe2 () :new)~%"))
  (is1-write-text path (format nil old-text))
  (eikonal.editor.platform:%load-file-into-image path :require-repo t)
  (eikonal.editor.platform:begin-source-checkpoint-turn)
  (eikonal.editor.platform:record-source-checkpoint
   path :form-index 0 :package "CL-USER" :before old-text :after new-text
   :kind :replace-form)
  (is1-write-text path (format nil new-text))
  (eikonal.editor.platform:%load-file-into-image path :require-repo t)
  (eikonal.editor.platform:platform-image-mark-verified)
  (let ((result (eikonal.editor.platform:%revert-last-turn :reload nil)))
    (is1-check "IS1.4 revert without reload reports :reload-required"
           (eq (getf result :image) :reload-required) (format nil "~s" result))
    (is1-check "IS1.4 revert without reload clears verified"
           (null (eikonal.editor.platform:platform-image-verified-generation)))
    (is1-check "IS1.4 revert without reload leaves the new behavior live"
           (eq :new (funcall 'is1-revert-probe2))))
  ;; The file on disk now holds OLD text: one manual load restores the behavior.
  (eikonal.editor.platform:%load-file-into-image path :require-repo t)
  (is1-check "IS1.4 reloading the restored file returns the old behavior"
         (eq :old (funcall 'is1-revert-probe2)))
  (fmakunbound 'is1-revert-probe2))

;; An eval-only turn has no source file to restore: :restart-required, not a
;; fake "restored nothing" success.
(eikonal.editor.platform:begin-source-checkpoint-turn)
(eikonal.editor.platform:eval-form
 '(defun is1-revert-eval-only () :new)
 :thread :worker :caller :agent)
(let ((result (eikonal.editor.platform:%revert-last-turn :reload t)))
  (is1-check "IS1.4 eval-only turn revert is :restart-required"
         (eq (getf result :image) :restart-required) (format nil "~s" result))
  (is1-check "IS1.4 eval-only turn revert says why"
         (and (stringp (getf result :reason))
              (search "eval" (getf result :reason) :test #'char-equal))
         (format nil "~s" (getf result :reason)))
  (is1-check "IS1.4 eval-only definition is still live"
         (fboundp 'is1-revert-eval-only)))

;;; ---------------------------------------------------------------------------
;;; 12. IS1.5: one root predicate + EIKONAL_DEV_ROOTS
;;; ---------------------------------------------------------------------------
(let* ((dev-root (merge-pathnames "is1-dev-root/" (uiop:temporary-directory)))
       (path (merge-pathnames "probe-dev-root.lisp" dev-root))
       (old-env (uiop:getenv "EIKONAL_DEV_ROOTS"))
       (before (eikonal.editor.platform:platform-image-code-generation)))
  (ensure-directories-exist path)
  (is1-write-text path (format nil "(defun is1-probe-dev-root () :dev)~%"))
  (unwind-protect
       (progn
         (setf (uiop:getenv "EIKONAL_DEV_ROOTS") (namestring dev-root))
         (is1-check "IS1.5 EIKONAL_DEV_ROOTS parses"
                (member (namestring dev-root)
                        (mapcar #'namestring
                                (eikonal.editor.platform:image-dev-roots))
                        :test #'equal))
         (is1-check "IS1.5 dev-root file is inside the source root"
                (eikonal.editor.platform:image-source-root-p path))
         (let ((row (eikonal.editor.platform:%load-file-into-image path :require-repo t)))
           (is1-check "IS1.5 a file under EIKONAL_DEV_ROOTS loads"
                  (and (eql (getf row :forms) 1)
                       (equal (getf row :file) (namestring path)))
                  (format nil "~s" row))
           (is1-check "IS1.5 the dev-root definition is live"
                  (fboundp 'is1-probe-dev-root)))
         (is1-check "IS1.5 the dev-root load moved code-generation"
                (> (eikonal.editor.platform:platform-image-code-generation) before))
         ;; Without the env the same path is outside every root.
         (setf (uiop:getenv "EIKONAL_DEV_ROOTS") "")
         (is1-check "IS1.5 without the env the dev-root file is outside"
                (null (eikonal.editor.platform:image-source-root-p path)))
         (let ((refused nil))
           (handler-case (eikonal.editor.platform:%load-file-into-image path :require-repo t)
             (error (condition) (setf refused (princ-to-string condition))))
           (is1-check "IS1.5 load refuses a path outside every root"
                  (and refused (search "RUNTIME_COMPILE_REFUSED" refused)))))
    (setf (uiop:getenv "EIKONAL_DEV_ROOTS") (or old-env ""))
    (ignore-errors (uiop:delete-directory-tree dev-root :validate t))))

(ignore-errors (uiop:delete-directory-tree *work* :validate t))

(format t "~%~d checks, ~d failures~%" *is1-checks* *is1-failures*)
(if (zerop *is1-failures*)
    (progn (format t "@@@ IMAGE-TRANSACTION-OK~%") (uiop:quit 0))
    (progn (format t "@@@ IMAGE-TRANSACTION-FAILED~%") (uiop:quit 1)))
