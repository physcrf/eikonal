;;; SCENARIO --- a ~150-line DSL for minimal editor bug reproductions (LD1.2).
;;;
;;; A scenario is a small, headless document script:
;;;
;;;   (with-editor-scenario (:name "undo-after-insert")
;;;     (insert "abc")
;;;     (undo)
;;;     (assert-document-text "abc")
;;;     (assert-undo-depth 0))
;;;
;;; `dev/repro/run.lisp` loads the file, so a failed assertion signals
;;; SCENARIO-FAILURE and the runner prints `@@@ 失败 [file] check`.  The DSL is
;;; deliberately not a test framework: no fixtures, no parallelism, no locks.
(cl:in-package #:cl-user)

(defpackage #:eikonal.repro
  (:use #:cl)
  (:shadow #:delete)
  (:export #:with-editor-scenario
           #:insert #:delete #:undo #:redo #:goto #:select #:call-command
           #:assert-document-text #:assert-node-count #:assert-undo-depth
           #:assert-no-condition
           #:snapshot #:compare-snapshot
           #:check #:scenario-failure #:scenario-failure-file
           #:scenario-failure-check #:scenario-failure-detail
           #:scenario-session #:scenario-document #:scenario-name))

(in-package #:eikonal.repro)

(define-condition scenario-failure (error)
  ((file :initarg :file :initform nil :reader scenario-failure-file)
   (check :initarg :check :initform nil :reader scenario-failure-check)
   (detail :initarg :detail :initform nil :reader scenario-failure-detail))
  (:report (lambda (condition stream)
             (format stream "场景失败 [~a] ~a~@[ — ~a~]"
                     (or (scenario-failure-file condition) "?")
                     (or (scenario-failure-check condition) "?")
                     (scenario-failure-detail condition)))))

(defvar *scenario-session* nil)
(defvar *scenario-document* nil)
(defvar *scenario-name* nil)
(defvar *scenario-file* nil)
(defvar *scenario-frame* nil)

(defun scenario-session () *scenario-session*)
(defun scenario-document () *scenario-document*)
(defun scenario-name () *scenario-name*)

(defun %scenario-file-name ()
  (or *scenario-file*
      (and (boundp '*load-truename*) *load-truename*
           (file-namestring *load-truename*))
      "scenario"))

(defun %fail (check &optional detail)
  (error 'scenario-failure
         :file (%scenario-file-name)
         :check check
         :detail detail))

(defun check (name ok &optional detail)
  "Record one check; signal on failure."
  (unless ok
    (%fail name detail))
  t)

;;; ---------------------------------------------------------------------------
;;; Context
;;; ---------------------------------------------------------------------------

(defun %make-scenario-session (&key text mode)
  (let ((buffer (eikonal.base:make-text-buffer-from-string (or text ""))))
    (eikonal.base:make-buffer-document-session
     buffer :mode (or mode (eikonal.base:find-mode 'eikonal.base:text-mode)))))

(defmacro with-editor-scenario ((&key name file text mode) &body body)
  "Run BODY against a fresh buffer session; signal SCENARIO-FAILURE on failure."
  `(let* ((*scenario-name* ,name)
          (*scenario-file* (or ,file
                              (and (boundp '*load-truename*)
                                   (file-namestring *load-truename*))
                              "scenario"))
          (*scenario-session* (%make-scenario-session :text ,text :mode ,mode))
          (*scenario-document* (eikonal.base:session-document *scenario-session*)))
     (declare (special *scenario-session* *scenario-document*
                       *scenario-name* *scenario-file*))
     (prog1 (progn ,@body)
       (format t "~&@@@ 通过 [~a] ~a~%" *scenario-file* *scenario-name*))))

(defun %caret ()
  (eikonal.base:view-state-caret (eikonal.base:session-view-state *scenario-session*)))

(defun %set-caret (position)
  (eikonal.base:session-set-caret *scenario-session* position))

(defun %normalize-caret ()
  "Keep the caret inside the preceding text run when it sits at a node boundary.

SESSION-EDIT leaves the caret after the inserted node (index N, offset 0); the
next backspace must see (N-1, LENGTH) to delete the last character."
  (let* ((caret (%caret))
         (index (eikonal.document:document-position-index caret))
         (offset (eikonal.document:document-position-offset caret)))
    (when (and (plusp index) (zerop offset))
      (let ((node (eikonal.document:document-node-at *scenario-document*
                                                    (1- index))))
        (when (eq (eikonal.document:node-kind node) :text)
          (%set-caret (eikonal.document:make-document-position
                          (1- index)
                          (length (eikonal.document:node-text node))))))))
  (%caret))

(defun %position (index offset)
  (eikonal.document:make-document-position index offset))

(defun %previous-position (position)
  "One gap before POSITION: inside a text run, or the previous node boundary."
  (let ((index (eikonal.document:document-position-index position))
        (offset (eikonal.document:document-position-offset position)))
    (cond
      ((plusp offset) (%position index (1- offset)))
      ((plusp index)
       (let ((node (eikonal.document:document-node-at *scenario-document* (1- index))))
         (%position (1- index)
                    (if (eq (eikonal.document:node-kind node) :text)
                        (length (eikonal.document:node-text node))
                        0))))
      (t position))))

;;; ---------------------------------------------------------------------------
;;; Operations
;;; ---------------------------------------------------------------------------

(defun insert (text)
  "Insert TEXT at the caret and leave the caret after it."
  (eikonal.base:session-edit *scenario-session* :insert-text
                     :nodes (list (eikonal.document:make-text-run text)))
  (eikonal.document:document-position-index (%normalize-caret)))

(defun delete (&optional (count 1))
  "Delete COUNT characters before the caret."
  (loop repeat count
        do (let ((end (%caret))
                 (start (%previous-position (%caret))))
             (eikonal.base:session-edit *scenario-session* :delete-text
                                        :range (eikonal.document:make-document-range
                                                start end))))
  (eikonal.document:document-position-index (%normalize-caret)))

(defun undo ()
  (eikonal.base:session-undo *scenario-session*)
  (%normalize-caret))

(defun redo ()
  (eikonal.base:session-redo *scenario-session*)
  (%normalize-caret))

(defun goto (index &optional (offset 0))
  "Move the caret to (INDEX, OFFSET)."
  (%set-caret (%position index offset))
  (%caret))

(defun select (start-index start-offset end-index end-offset)
  "Set the selection; the caret goes to its end."
  (let ((start (%position start-index start-offset))
        (end (%position end-index end-offset)))
    (setf (eikonal.base:view-state-selection (eikonal.base:session-view-state *scenario-session*))
          (eikonal.document:make-document-range start end))
    (%set-caret end)
    (eikonal.document:make-document-range start end)))

(defun call-command (name &rest args)
  "Run NAME through a frame when the scenario has one; else call it directly."
  (if *scenario-frame*
      (let* ((package (find-package "EIKONAL.EDITOR.BASE"))
             (symbol (and package (find-symbol "EXECUTE-COMMAND" package))))
        (unless (and symbol (fboundp symbol))
          (%fail 'call-command "场景带 frame，但 EIKONAL.EDITOR.BASE 没有加载"))
        (funcall symbol *scenario-frame* name :args args))
      (apply (symbol-function name) args)))

;;; ---------------------------------------------------------------------------
;;; Assertions
;;; ---------------------------------------------------------------------------

(defun assert-document-text (expected)
  (let ((actual (eikonal.document:document-plain-text *scenario-document*)))
    (check 'assert-document-text (equal expected actual)
           (format nil "期望 ~s，实际 ~s" expected actual))))

(defun assert-node-count (expected)
  (let ((actual (eikonal.document:document-node-count *scenario-document*)))
    (check 'assert-node-count (= expected actual)
           (format nil "期望 ~d，实际 ~d" expected actual))))

(defun assert-undo-depth (expected)
  (let ((actual (eikonal.document:document-undo-depth *scenario-document*)))
    (check 'assert-undo-depth (= expected actual)
           (format nil "期望 ~d，实际 ~d" expected actual))))

(defmacro assert-no-condition (&body body)
  "Run BODY; fail when it signals an ERROR."
  `(handler-case (progn ,@body (check 'assert-no-condition t))
     (error (condition)
       (check 'assert-no-condition nil (princ-to-string condition)))))

;;; ---------------------------------------------------------------------------
;;; Snapshots
;;; ---------------------------------------------------------------------------

(defun %snapshot-directory ()
  (merge-pathnames
   "snapshots/"
   (or (and (boundp '*load-truename*) *load-truename*
            (uiop:pathname-directory-pathname *load-truename*))
       (uiop:getcwd))))

(defun %snapshot-value ()
  (list :text (eikonal.document:document-plain-text *scenario-document*)
        :nodes (eikonal.document:document-node-count *scenario-document*)
        :kinds (loop for index below (eikonal.document:document-node-count *scenario-document*)
                     collect (eikonal.document:node-kind
                              (eikonal.document:document-node-at *scenario-document* index)))))

(defun snapshot (name)
  "Write the current document's stable shape under dev/repro/snapshots/NAME.sexp."
  (let* ((directory (%snapshot-directory))
         (path (merge-pathnames (format nil "~a.sexp" name) directory)))
    (ensure-directories-exist path)
    (with-open-file (out path :direction :output :if-exists :supersede
                              :external-format :utf-8)
      (let ((*print-pretty* t))
        (prin1 (%snapshot-value) out)
        (terpri out)))
    path))

(defun compare-snapshot (name)
  "Compare the current shape with the snapshot written by SNAPSHOT."
  (let* ((directory (%snapshot-directory))
         (path (merge-pathnames (format nil "~a.sexp" name) directory))
         (expected (with-open-file (in path :external-format :utf-8)
                     (read in)))
         (actual (%snapshot-value)))
    (check 'compare-snapshot (equal expected actual)
           (format nil "快照 ~a 不一致" name))))
