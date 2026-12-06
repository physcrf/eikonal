;;; eval-child.lisp --- one-shot child image for EVAL-FORM (:CHILD).
;;;
;;; The parent writes a request plist to EIKONAL_EVAL_REQUEST and waits for a
;;; response plist at EIKONAL_EVAL_RESPONSE.  The child never shares memory with
;;; the editor: it either loads the workspace (eikonal.editor) or stays a bare
;;; CL image.  Everything it prints to stdout/stderr is diagnostic only; the
;;; structured answer is the response file.
(cl:in-package #:cl-user)

(defun env (name)
  (let ((value (sb-ext:posix-getenv name)))
    (and value (plusp (length value)) value)))

(defun read-request (path)
  (with-open-file (in path :direction :input :external-format :utf-8)
    (let ((*read-eval* nil))
      (read in nil nil))))

(defun write-response (path plist)
  (when path
    (with-open-file (out path :direction :output :if-exists :supersede
                              :external-format :utf-8)
      (let ((*print-circle* t)
            (*print-readably* t)
            (*print-pretty* nil))
        (write plist :stream out)
        (terpri out)))))

(defun condition-plist (condition)
  (when condition
    (list :class (string-downcase
                  (symbol-name (class-name (class-of condition))))
          :message (princ-to-string condition)
          :code "EVAL_FAILED")))

(defun child-image (profile)
  "U0 image identity for a child that did not load eikonal.editor.

A bare :CORE child has no IMAGE-IDENTITY; answer the same field names so a
parent result always has boot/load/mut/drift to read.  A workspace child gets
the real identity from %EVAL-IMAGE and this is not used."
  (list :boot-mode :source
        :image-id "child-image"
        :root nil
        :profile profile
        :target-profile profile
        :source-hash :unknown
        :core-exists-p nil
        :core-stale-p :unknown
        :core-stale-reason "bare child has no checkout identity"
        :load-generation 0
        :mutation-generation 1
        :drift :evals
        :suspect nil
        :recipe-truncated-p nil
        :loaded nil
        :generation 0
        :cold-p nil
        :loaded-systems nil
        :loaded-files nil))

;;; RP1 A2: the bare :CORE child has no eikonal.editor, so it carries its own
;;; structured frames/restarts instead of borrowing EVAL-BACKTRACE.

(defun probe (thunk)
  (handler-case (funcall thunk) (error () nil)))

(defun debug-frame-plist (frame index)
  (let ((debug-fun (probe (lambda () (sb-di:frame-debug-fun frame))))
        (location (probe (lambda () (sb-di:frame-code-location frame)))))
    (list :index index
          :function (and debug-fun
                         (probe (lambda ()
                                  (princ-to-string
                                   (sb-di:debug-fun-name debug-fun)))))
          :source (and location
                       (not (sb-di:code-location-unknown-p location))
                       (probe (lambda ()
                                (sb-di:debug-source-namestring
                                 (sb-di:code-location-debug-source location)))))
          :line nil
          :form (and location
                     (not (sb-di:code-location-unknown-p location))
                     (probe (lambda ()
                              (sb-di:code-location-form-number location)))))))

(defun child-backtrace (&key (limit 20))
  (handler-case
      (let ((frames '())
            (frame (sb-di:top-frame)))
        (dotimes (index limit (nreverse frames))
          (unless frame
            (return (nreverse frames)))
          (push (debug-frame-plist frame index) frames)
          (setf frame (probe (lambda () (sb-di:frame-down frame))))))
    (error () nil)))

(defun child-restarts (condition)
  (let ((seen '()) (result '()))
    (dolist (restart (probe (lambda () (compute-restarts condition))))
      (let ((raw (probe (lambda () (restart-name restart)))))
        (when raw
          (let ((name (if (keywordp raw)
                          raw
                          (intern (symbol-name raw) :keyword))))
            (unless (member name seen :test #'eq)
              (push name seen)
              (push (list :name name
                          :label (string-capitalize (symbol-name name))
                          :description (princ-to-string restart))
                    result))))))
    (nreverse result)))

(defun find-child-restart (designator condition)
  (let ((wanted (string designator)))
    (find-if (lambda (restart)
               (let ((name (probe (lambda () (restart-name restart)))))
                 (and name (string-equal wanted (symbol-name name)))))
             (probe (lambda () (compute-restarts condition))))))

(defun basic-eval (form package restart)
  "Bare-CL fallback for :PROFILE :CORE; the workspace path reuses EVAL-FORM."
  (let ((start (get-internal-real-time))
        (condition nil)
        (restarts nil)
        (backtrace nil)
        (invoked nil)
        (values nil)
        (output ""))
    (handler-case
        (handler-bind ((error (lambda (caught)
                                (unless condition
                                  (setf condition caught
                                        restarts (child-restarts caught)
                                        backtrace (child-backtrace))
                                  (when restart
                                    (let ((found (find-child-restart restart caught)))
                                      (when found
                                        (setf invoked t)
                                        (invoke-restart found))))))))
          (setf output
                (with-output-to-string (stream)
                  (let ((*standard-output* stream)
                        (*error-output* stream)
                        (*package* package))
                    (setf values (multiple-value-list (eval form)))))))
      (error (caught)
        (unless condition
          (setf condition caught))
        (setf invoked nil)))
    (list :status (if (and condition (not invoked)) :failed :ok)
          :values (mapcar (lambda (value) (format nil "~s" value)) values)
          :printed (if values
                       (format nil "~{~a~^~%~}"
                               (mapcar (lambda (value) (format nil "~s" value))
                                       values))
                       "")
          :output output
          :condition (condition-plist condition)
          :restarts restarts
          :backtrace backtrace
          :warnings nil
          :image (list :generation 0 :core-id nil :source-hash nil
                       :stale nil :profile :core :loaded-systems nil)
          :duration-ms (round (* 1000 (/ (- (get-internal-real-time) start)
                                         internal-time-units-per-second)))
          :source :child)))

(defun replay-child-forms (forms package stop-on-error eval-form result-plist)
  "Evaluate replay FORMS oldest first; answer the child's :REPLAY plist.

U6: each FORM may be a (:package NAME :form TEXT) plist; the child binds that
entry's own package before reading, so an unqualified form recorded in package A
does not land in B just because the session moved on.  A missing package is
skipped as :MISSING-PACKAGE, not replayed into the wrong place.  Plain strings
(the old protocol) still work and use the session package.  Reading is
*READ-EVAL* NIL, as for every child form; a read failure is a replay failure,
not an image crash."
  (let ((results '())
        (failed 0)
        (skipped 0)
        (current package))
    (dolist (item forms)
      (let* ((text (if (consp item) (getf item :form) item))
             (entry-package (and (consp item) (getf item :package)))
             (missing-package
               (and (stringp entry-package)
                    (plusp (length entry-package))
                    (null (find-package entry-package))))
             (form nil)
             (read-error nil))
        (cond
          (missing-package
           (incf skipped)
           (push (list :form text :status :skipped
                       :package entry-package
                       :reason :missing-package)
                 results))
          (t
           (let ((start-package (or (and entry-package
                                         (find-package entry-package))
                                    current)))
             (handler-case
                 (let ((*package* start-package)
                       (*read-eval* nil))
                   (setf form (read-from-string text)))
               (error (condition)
                 (setf read-error (princ-to-string condition))))
             (if read-error
                 (progn
                   (push (list :form text :status :failed
                               :package entry-package
                               :condition (list :message read-error))
                         results)
                   (incf failed)
                   (when stop-on-error
                     (return)))
                 (let* ((result (funcall eval-form form
                                         :source :child
                                         :caller :agent
                                         :package start-package
                                         :thread :worker))
                        (plist (funcall result-plist result))
                        (status (getf plist :status)))
                   (push (list :form text
                               :status status
                               :package entry-package
                               :printed (getf plist :printed)
                               :condition (getf plist :condition))
                         results)
                   (let ((next (getf plist :package)))
                     (when next
                       (setf current (or (find-package next) current))))
                   (unless (eq status :ok)
                     (incf failed)
                     (when stop-on-error
                       (return))))))))))
    (list :count (length results)
          :failed failed
          :skipped skipped
          :stop-on-error (and stop-on-error t)
          :results (nreverse results))))

(defun replay-failure-response (replay)
  "A failed child answer that still carries the replay summary."
  (list :status :failed
        :values nil
        :printed ""
        :output ""
        :condition (list :class "replay-failed"
                         :message "child replay failed; target form not evaluated"
                         :code "REPLAY_FAILED")
        :restarts nil
        :backtrace nil
        :warnings nil
        :image (child-image :child)
        :duration-ms 0
        :source :child
        :replay replay))

(defun run (request-path response-path)
  (let* ((request (and request-path (read-request request-path)))
         (form-text (getf request :form-text))
         (package-name (getf request :package))
         (restart (getf request :restart))
         (replay-forms (getf request :replay-forms))
         (replay-package (getf request :replay-package))
         (replay-stop-on-error (getf request :replay-stop-on-error))
         (profile (or (getf request :profile) :workspace)))
    (when (eq profile :workspace)
      (load (merge-pathnames "child-bootstrap.lisp" *load-truename*))
      (handler-bind ((warning #'muffle-warning))
        (ql:quickload "eikonal.editor" :silent t))
      ;; U0: this process is a child image, not the editor.  The flag lives in
      ;; eikonal.editor.base so %EVAL-IMAGE labels its result correctly.
      (let* ((base (find-package '#:eikonal.editor.base))
             (symbol (and base (find-symbol "*PLATFORM-IMAGE-PROFILE*" base))))
        (when (and symbol (boundp symbol))
          (setf (symbol-value symbol) :child))))
    ;; Resolve the package only after the workspace exists; a fresh child has
    ;; no EIKONAL.* packages before QUICKLOAD.
    (let* ((target-package (or (find-package package-name) *package*))
           (*package* target-package)
           (*read-eval* nil)
           (form (read-from-string form-text))
           (editor (find-package '#:eikonal.editor.base)))
      (if editor
          (let* ((eval-form (symbol-function (find-symbol "EVAL-FORM" editor)))
                 (result-plist (symbol-function
                                (find-symbol "EVAL-RESULT-PLIST" editor)))
                 (replay (when (and replay-forms (plusp (length replay-forms)))
                           (replay-child-forms
                            replay-forms
                            (or (and replay-package (find-package replay-package))
                                target-package)
                            replay-stop-on-error
                            eval-form result-plist))))
            (if (and replay
                     (plusp (getf replay :failed))
                     replay-stop-on-error)
                (write-response response-path (replay-failure-response replay))
                (let* ((result (funcall eval-form form
                                        :source :child
                                        :caller :agent
                                        :package target-package
                                        :thread :worker
                                        :restart restart))
                       (plist (funcall result-plist result)))
                  ;; The plist already has :REPLAY (NIL); replace the value
                  ;; instead of appending a second key.
                  (when replay
                    (setf (getf plist :replay) replay))
                  (write-response response-path plist))))
          (write-response response-path (basic-eval form target-package restart))))))

(let* ((request-path (env "EIKONAL_EVAL_REQUEST"))
       (response-path (env "EIKONAL_EVAL_RESPONSE")))
  (handler-case
      (run request-path response-path)
    (error (condition)
      (write-response
       response-path
       (list :status :failed
             :values nil
             :printed ""
             :output ""
             :condition (condition-plist condition)
             :restarts nil
             :backtrace (child-backtrace)
             :warnings nil
             :image (child-image :child)
             :duration-ms 0
             :source :child)))))
(sb-ext:quit :unix-status 0)
