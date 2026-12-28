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

(defun selfmod-restart-ready-file ()
  "Marker: the current agent turn has finished and the image is safe to restart."
  (merge-pathnames "restart-ready.sexp" (selfmod-audit-directory)))

(defun selfmod-restart-continuation-file ()
  "One-shot record written at shutdown: pending request plus autosave cutoff."
  (merge-pathnames "restart-continuation.sexp" (selfmod-audit-directory)))

(defun %write-selfmod-sexp-file (file state)
  "Write STATE to FILE atomically as one readable sexp."
  (ensure-directories-exist file)
  (let ((temporary (merge-pathnames
                    (format nil ".~a-~a.tmp"
                            (pathname-name file) (random 1000000))
                    (selfmod-audit-directory))))
    (with-open-file (out temporary :direction :output :if-exists :supersede
                                  :if-does-not-exist :create
                                  :external-format :utf-8)
      (let ((*print-readably* t))
        (write state :stream out)
        (terpri out)))
    (uiop:rename-file-overwriting-target temporary file)
    file))

(defun %write-pending-restart-file (state)
  (%write-selfmod-sexp-file (selfmod-pending-restart-file) state))

(defun %read-selfmod-sexp-file (file)
  (when (probe-file file)
    (handler-case
        (with-open-file (in file :direction :input :external-format :utf-8)
          (let ((*read-eval* nil))
            (values (read in nil nil) t)))
      (error () (values nil nil)))))

(defun selfmod-restart-ready-p ()
  (probe-file (selfmod-restart-ready-file)))

(defun selfmod-auto-restart-enabled-p ()
  "True unless the user disabled supervisor auto restarts.

`EIKONAL_SELFMOD_AUTO_RESTART` 取 0/false/no/off 时关闭：结构改动仍会记录
pending-restart，但 agent 回合结束时不写 restart-ready，supervisor 不会自动
重启；等用户在方便时手动重启。配置文件里可写
(setf (uiop:getenv \"EIKONAL_SELFMOD_AUTO_RESTART\") \"0\")。
"
  (let ((value (uiop:getenv "EIKONAL_SELFMOD_AUTO_RESTART")))
    (not (and value
              (member (string-downcase
                       (string-trim '(#\Space #\Tab #\Newline #\Return) value))
                      '("0" "false" "no" "off")
                      :test #'string=)))))

(defun selfmod-clear-restart-ready ()
  "Remove the ready marker.  Best effort; a missing marker is normal."
  ; swallow-ok: best-effort removal of a stale marker; the next turn clears it again
  (ignore-errors
    (when (probe-file (selfmod-restart-ready-file))
      (delete-file (selfmod-restart-ready-file))))
  t)

(defun selfmod-mark-restart-ready (&key session-id)
  "Write the restart-ready marker when this image has a pending restart.
The harness calls this after the agent turn that requested the restart has
finished, so the supervisor does not kill the worker mid-turn.  With
EIKONAL_SELFMOD_AUTO_RESTART disabled, leave the request pending for the user
instead of writing the marker."
  (unless (selfmod-auto-restart-enabled-p)
    (when (selfmod-pending-restart-p)
      (selfmod-record-audit
       (list :kind :restart-ready-suppressed
             :initiator :user
             :operation :restart
             :target :image
             :reason "EIKONAL_SELFMOD_AUTO_RESTART disabled"
             :outcome :waiting-for-user
             :session (or session-id *selfmod-agent-session-id*))))
    (return-from selfmod-mark-restart-ready nil))
  (let ((state (selfmod-pending-restart-state)))
    (when state
      (let ((record (list :format 1 :ready t :at (get-universal-time)
                          :session-id (or session-id
                                          *selfmod-agent-session-id*)
                          :request state)))
        (handler-case
            (progn
              (%write-selfmod-sexp-file (selfmod-restart-ready-file) record)
              (selfmod-record-audit
               (list :kind :restart-ready
                     :initiator :agent
                     :operation :restart
                     :target :image
                     :outcome :ready
                     :session (or session-id *selfmod-agent-session-id*)))
              record)
          (error (condition)
            (selfmod-record-audit
             (list :kind :restart-ready
                   :initiator :agent
                   :operation :restart
                   :target :image
                   :outcome :failed
                   :reason (princ-to-string condition)
                   :session (or session-id *selfmod-agent-session-id*)))
            (error "restart-ready 落盘失败：~a" condition)))))))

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
  ;; A new request invalidates any earlier ready marker: the agent is working
  ;; again and the supervisor must wait for the next finished turn.
  (selfmod-clear-restart-ready)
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
      (selfmod-clear-restart-ready)
      (when existing
        (selfmod-record-audit
         (list :kind :pending-restart-clear
               :initiator :owner
               :operation :restart
               :target :image
               :outcome :cleared)))
      existing)))


(defun selfmod-write-restart-continuation (&key autosave-count image-id)
  "Record the shutdown request and autosave cutoff for the next image.
Written by the worker before a supervisor-initiated TERM or a manual restart;
the next image reads it once for continuation and recovery."
  (let ((record (list :format 1
                      :at (get-universal-time)
                      :request (selfmod-pending-restart-state)
                      :autosave-count autosave-count
                      :image-id image-id)))
    (handler-case
        (%write-selfmod-sexp-file (selfmod-restart-continuation-file) record)
      (error (condition)
        (warn "restart-continuation 落盘失败：~a" condition)))
    record))

(defun selfmod-read-restart-continuation ()
  "Read the one-shot shutdown record, if there is one."
  (multiple-value-bind (record present)
      (%read-selfmod-sexp-file (selfmod-restart-continuation-file))
    (when present record)))

(defun selfmod-clear-restart-continuation ()
  ; swallow-ok: best-effort one-shot record cleanup; already consumed records are harmless leftovers
  (ignore-errors
    (when (probe-file (selfmod-restart-continuation-file))
      (delete-file (selfmod-restart-continuation-file))))
  t)

(defun selfmod-take-restart-continuation ()
  "Read and delete the shutdown record; NIL when there is none."
  (let ((record (selfmod-read-restart-continuation)))
    (when record
      (selfmod-clear-restart-continuation))
    record))

(defun selfmod-consume-stale-pending-restart ()
  "Treat a leftover pending request at boot as a consumed restart.
The supervisor does this normally; an unsupervised manual restart has no
supervisor, so the new image does it.  The request is moved to a
restart-request-<stamp> file and copied to last-restart, keeping the pending
verification available instead of leaving a phantom restart that would fire
on the next supervisor start."
  (let ((pending (selfmod-pending-restart-file)))
    (when (probe-file pending)
      (multiple-value-bind (state present)
          (%read-selfmod-sexp-file pending)
        (let* ((stamp (format nil "~a-~a" (get-universal-time)
                              (random 1000000)))
               (consumed (merge-pathnames
                          (format nil "restart-request-~a.sexp" stamp)
                          (selfmod-audit-directory)))
               (last (merge-pathnames "last-restart.sexp"
                                      (selfmod-audit-directory))))
          (ensure-directories-exist consumed)
          (with-open-file (out consumed :direction :output
                                          :if-exists :supersede
                                          :if-does-not-exist :create
                                          :external-format :utf-8)
            (let ((*print-readably* t))
              (when present (write state :stream out))
              (terpri out)))
          (handler-case (uiop:copy-file consumed last)
            (error (condition)
              (warn "last-restart 复制失败：~a" condition)))
          ; swallow-ok: stale pending record cleanup after it was consumed; failed deletion does not change the current state
          (ignore-errors (delete-file pending))
          (bt:with-lock-held (*selfmod-pending-restart-lock*)
            (setf *selfmod-pending-restart* nil))
          (selfmod-clear-restart-ready)
          (selfmod-record-audit
           (list :kind :pending-restart-consumed-stale
                 :initiator :owner
                 :operation :restart
                 :target :image
                 :outcome :consumed
                 :session (and present (getf state :session-ids))))
          (when present state))))))

(defun selfmod-boot-reconcile-restart-state ()
  "Startup reconciliation: consume a manual restart's pending request and drop
a stale ready marker.  Under the supervisor the worker must NOT consume pending
itself; that would race the supervisor and lose the restart request."
  (let ((supervised (equal (uiop:getenv "EIKONAL_SUPERVISED") "1")))
    (selfmod-clear-restart-ready)
    (unless supervised
      (selfmod-consume-stale-pending-restart))
    t))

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
        (unless (selfmod-auto-restart-enabled-p)
          (format out "auto-restart: disabled; wait for the user to restart manually.~%"))
        (format out "next: notify the user, restart, then resume verification in the new generation.~%")))))
