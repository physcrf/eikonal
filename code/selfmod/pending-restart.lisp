;;; pending-restart.lisp --- first-class pending-restart state (SE1.2/SE1.7).

(in-package #:eikonal.selfmod)

(defvar *selfmod-pending-restart* nil
  "Whole-image pending-restart plist, or NIL.  Shared by all chat sessions.")

(defvar *selfmod-pending-restart-lock*
  (bt:make-lock "eikonal pending restart")
  "Guards the pending-restart state and its durable copy.")

(defvar *selfmod-agent-session-id* nil
  "Session key of the agent tool call currently running, or NIL.

Bound by the harness around editor tool execution so a structural refusal can
remember which session asked for the restart.")

(defun selfmod-pending-restart-file ()
  (merge-pathnames "pending-restart.sexp" (selfmod-audit-directory)))

(defun %write-pending-restart-file (state)
  (ensure-directories-exist (selfmod-pending-restart-file))
  (let ((file (selfmod-pending-restart-file))
        (temporary (merge-pathnames
                    (format nil ".pending-restart-~a.tmp" (random 1000000))
                    (selfmod-audit-directory))))
    (with-open-file (out temporary :direction :output :if-exists :supersede
                                  :if-does-not-exist :create
                                  :external-format :utf-8)
      (let ((*print-readably* t))
        (write state :stream out)
        (terpri out)))
    (uiop:rename-file-overwriting-target temporary file)
    file))

(defun selfmod-pending-restart-p ()
  (not (null (selfmod-pending-restart-state))))

(defun selfmod-pending-restart-state ()
  "Current pending-restart state plist (a copy), or NIL.

The state is global to the image: one session's structural change stops every
session, which is the whole-image rule in SE1 §3.5."
  (bt:with-lock-held (*selfmod-pending-restart-lock*)
    (copy-tree *selfmod-pending-restart*)))

(defun selfmod-request-pending-restart (reason &key operation target
                                                  image-id session-id validated
                                                  pending-verification)
  "Mark the whole image as pending a restart and persist the request.

A pending restart is a legitimate turn result, not a failure.  Repeated
requests merge their reasons; the first request keeps its :REQUESTED-AT."
  (let* ((now (get-universal-time))
         (reason (or (and (stringp reason)
                          (plusp (length reason))
                          reason)
                     "structural change requires a restart"))
         (state
           (bt:with-lock-held (*selfmod-pending-restart-lock*)
             (let ((existing *selfmod-pending-restart*))
               (if existing
                   (progn
                     (unless (member reason (getf existing :reasons)
                                     :test #'string=)
                       (setf (getf existing :reasons)
                             (append (getf existing :reasons) (list reason))))
                     (when operation
                       (pushnew operation (getf existing :operations)
                                :test #'equal))
                     (when target
                       (pushnew target (getf existing :targets) :test #'equal))
                     (when session-id
                       (pushnew session-id (getf existing :session-ids)
                                :test #'equal))
                     (dolist (item pending-verification)
                       (unless (member item (getf existing :pending-verification)
                                       :test #'equal)
                         (setf (getf existing :pending-verification)
                               (append (getf existing :pending-verification)
                                       (list item)))))
                     (setf (getf existing :last-requested-at) now)
                     (when validated
                       (setf (getf existing :validated) validated))
                     existing)
                   (setf *selfmod-pending-restart*
                         (list :pending t
                               :requested-at now
                               :last-requested-at now
                               :reasons (list reason)
                               :operations (and operation (list operation))
                               :targets (and target (list target))
                               :session-ids (and session-id (list session-id))
                               :pending-verification
                               (and pending-verification
                                    (copy-list pending-verification))
                               :image-id (or image-id :unknown)
                               :validated validated)))))))
    (handler-case (%write-pending-restart-file state)
      (error (condition)
        (warn "pending-restart 落盘失败：~a" condition)))
    (selfmod-record-audit
     (list :kind :pending-restart
           :initiator :agent
           :operation (or operation :restart)
           :target (or target :image)
           :reason reason
           :outcome :pending
           :session session-id))
    state))

(defun selfmod-clear-pending-restart ()
  "Clear the image's pending-restart state (a new image or owner reset)."
  (bt:with-lock-held (*selfmod-pending-restart-lock*)
    (let ((existing *selfmod-pending-restart*))
      (setf *selfmod-pending-restart* nil)
      ;; swallow-ok: best-effort restart cleanup or optional consumed-request scan
      (ignore-errors (when (probe-file (selfmod-pending-restart-file))
                       (delete-file (selfmod-pending-restart-file))))
      (when existing
        (selfmod-record-audit
         (list :kind :pending-restart-clear
               :initiator :owner
               :operation :restart
               :target :image
               :outcome :cleared)))
      existing)))


(defun selfmod-last-restart ()
  "The most recent supervisor-consumed restart request, or NIL.

The supervisor moves pending-restart.sexp to restart-request-<stamp>.sexp;
reading that file lets the new image tell the agent why it restarted and which
sessions were affected, without pretending the request is still pending.
"
  (let* ((directory (selfmod-audit-directory))
         (files (sort (remove-if-not
                       (lambda (file)
                         (let ((name (file-namestring file)))
                           (and (>= (length name) 15)
                                (string= name "restart-request-" :end1 16)
                                (string= name ".sexp" :start1 (- (length name) 5)))))
                       ;; swallow-ok: best-effort restart cleanup or optional consumed-request scan
                       (ignore-errors (directory (merge-pathnames "restart-request-*.sexp"
                                                                  directory))))
                      #'> :key (lambda (file) (or (file-write-date file) 0)))))
    (let ((file (first files)))
      (unless file
        ;; Older/simple supervisors write last-restart.sexp directly.  Prefer
        ;; the full consumed request file, but never lose the restart notice.
        (let ((fallback (merge-pathnames "last-restart.sexp" directory)))
          (when (probe-file fallback)
            (setf file fallback))))
      (when file
        (handler-case
            (with-open-file (in file :direction :input :external-format :utf-8)
              (let ((*read-eval* nil))
                (list :file (namestring file)
                      :request (read in nil nil))))
          (error () (list :file (namestring file) :request nil)))))))

(defun selfmod-last-restart-summary (&optional last)
  "Human-readable summary of LAST (or SELFMOD-LAST-RESTART), or NIL."
  (let* ((last (or last (selfmod-last-restart)))
         (request (getf last :request)))
    (when last
      (with-output-to-string (out)
        (format out "LAST-RESTART: ~a~%" (getf last :file))
        (when request
          (when (getf request :reasons)
            (format out "reasons: ~{~a~^, ~}~%" (getf request :reasons)))
          (when (getf request :operations)
            (format out "operations: ~{~a~^, ~}~%" (getf request :operations)))
          (when (getf request :targets)
            (format out "targets: ~{~a~^, ~}~%" (getf request :targets)))
          (when (getf request :session-ids)
            (format out "sessions: ~{~a~^, ~}~%" (getf request :session-ids)))
          (when (getf request :pending-verification)
            (format out "pending verification: ~{~s~^, ~}~%"
                    (getf request :pending-verification)))
          (when (getf request :validated)
            (format out "already validated: ~s~%" (getf request :validated)))
          (when (getf request :requested-at)
            (format out "requested: ~a~%" (getf request :requested-at)))
          (format out "next: this image was restarted by the supervisor; check the pending verification items above, then continue the interrupted work.~%"))))))

(defun selfmod-pending-restart-summary ()
  "Human-readable pending-restart notice, or NIL when there is none."
  (let ((state (selfmod-pending-restart-state)))
    (when state
      (with-output-to-string (out)
        (format out "PENDING-RESTART: structural change; stop testing this image.~%")
        (format out "requested: ~a~%" (getf state :requested-at))
        (format out "image: ~a~%" (getf state :image-id))
        (when (getf state :operations)
          (format out "operations: ~{~a~^, ~}~%" (getf state :operations)))
        (when (getf state :targets)
          (format out "targets: ~{~a~^, ~}~%" (getf state :targets)))
        (when (getf state :session-ids)
          (format out "sessions: ~{~a~^, ~}~%" (getf state :session-ids)))
        (when (getf state :pending-verification)
          (format out "pending verification: ~{~s~^, ~}~%"
                  (getf state :pending-verification)))
        (dolist (reason (getf state :reasons))
          (format out "reason: ~a~%" reason))
        (when (getf state :validated)
          (format out "already validated: ~s~%" (getf state :validated)))
        (format out "next: notify the user, restart, then resume verification in the new generation.~%")))))
