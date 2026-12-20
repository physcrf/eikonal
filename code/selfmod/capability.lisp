;;; capability.lisp --- capability registry and approval file (SE1.3/SE1.4).
;;;
;;; A capability is data: id, type, provider, version, status, permissions,
;;; agent-tools, description.  Packages register their declared capabilities on
;;; load and unregister them on unload/rollback; the core tool registry itself
;;; is untouched here, so a capability that is declared is not yet a tool the
;;; model can call.  SELFMOD-AGENT-TOOL-AUTHORIZED-P is the adapter hook the
;;; harness uses to keep an unapproved new tool out of the call path.

(in-package #:eikonal.selfmod)

(defvar *selfmod-capabilities* (make-hash-table :test #'equal)
  "Normalized capability id (lowercase string) -> capability plist.")

(defvar *selfmod-capability-lock*
  (bt:make-lock "eikonal capability registry"))

(defvar *selfmod-approvals-cache* nil
  "(:mtime N :approvals PLIST) for the owner approval file.")

(defun %capability-key (id)
  (string-downcase
   (etypecase id
     (string id)
     (symbol (symbol-name id))
     (keyword (symbol-name id))
     (character (string id)))))

(defun %string-list (value)
  (cond ((null value) '())
        ((listp value) (mapcar (lambda (item) (string item)) value))
        (t (list (string value)))))

(defun selfmod-register-capability (spec &key provider version source)
  "Register capability SPEC (plist or id); returns the normalized plist.

SPEC normally has :ID, :TYPE, :PROVIDER, :VERSION, :PERMISSIONS and
:AGENT-TOOLS.  The registry is in-memory and is synchronized with package
load/unload by the package system."
  (let* ((spec (if (listp spec) spec (list :id spec)))
         (id (or (getf spec :id) (getf spec :name)
                 (error "SELFMOD_CAPABILITY: capability 缺少 :ID")))
         (key (%capability-key id))
         (record (list :id key
                       :type (or (getf spec :type) :capability)
                       :provider (or provider (getf spec :provider) :unknown)
                       :version (or version (getf spec :version))
                       :status (or (getf spec :status) :loaded)
                       :permissions (%string-list
                                     (or (getf spec :permissions) '()))
                       :agent-tools (%string-list
                                     (or (getf spec :agent-tools) '()))
                       :description (or (getf spec :description)
                                        (getf spec :summary))
                       :source (or source (getf spec :source))
                       :declared (getf spec :declared)
                       :entry (getf spec :entry)
                       ;; Keep the raw declaration: the harness tool bridge
                       ;; needs :function/:parameters without a second schema.
                       :spec spec)))
    (bt:with-lock-held (*selfmod-capability-lock*)
      (setf (gethash key *selfmod-capabilities*) record))
    record))

(defun selfmod-unregister-capability (id)
  "Remove capability ID; true when it existed."
  (bt:with-lock-held (*selfmod-capability-lock*)
    (let ((present (nth-value 1 (gethash (%capability-key id)
                                         *selfmod-capabilities*))))
      (remhash (%capability-key id) *selfmod-capabilities*)
      present)))

(defun selfmod-find-capability (id)
  (bt:with-lock-held (*selfmod-capability-lock*)
    (copy-list (gethash (%capability-key id) *selfmod-capabilities*))))

(defun selfmod-list-capabilities (&key provider status type)
  "All capabilities, optionally filtered by provider/status/type."
  (bt:with-lock-held (*selfmod-capability-lock*)
    (let ((rows (loop for record being the hash-values of *selfmod-capabilities*
                      collect (copy-list record))))
      (setf rows
            (sort rows #'string-lessp
                  :key (lambda (record)
                         (format nil "~a" (getf record :id)))))
      (remove-if-not
       (lambda (record)
         (and (or (null provider)
                  (string-equal (string provider)
                                (string (getf record :provider))))
              (or (null status)
                  (eq status (getf record :status)))
              (or (null type)
                  (eq type (getf record :type)))))
       rows))))

(defun selfmod-clear-capabilities ()
  "Forget every capability (tests / teardown)."
  (bt:with-lock-held (*selfmod-capability-lock*)
    (clrhash *selfmod-capabilities*))
  t)


(defun selfmod-capability-snapshot ()
  "A copy of the current capability registry for transaction rollback."
  (selfmod-list-capabilities))

(defun selfmod-restore-capabilities (snapshot)
  "Replace the capability registry with SNAPSHOT (a list of capability plists)."
  (selfmod-clear-capabilities)
  (dolist (capability snapshot)
    (selfmod-register-capability capability))
  snapshot)

(defun selfmod-capability-p (thing)
  (and (listp thing)
       (member :id thing :test #'eq)
       (member :provider thing :test #'eq)
       t))

(defun selfmod-capability-id (capability) (getf capability :id))
(defun selfmod-capability-provider (capability) (getf capability :provider))
(defun selfmod-capability-type (capability) (getf capability :type))
(defun selfmod-capability-status (capability) (getf capability :status))
(defun selfmod-capability-agent-tools (capability) (getf capability :agent-tools))
(defun selfmod-capability-permissions (capability) (getf capability :permissions))
(defun selfmod-capability-version (capability) (getf capability :version))
(defun selfmod-capability-description (capability) (getf capability :description))

(defvar *selfmod-capability-hooks* '()
  "Callbacks run after package capability registration/unregistration.

Each callback receives (ACTION PACKAGE-NAME) where ACTION is :LOAD or :UNLOAD.
The harness registers its capability->tool bridge here; the core stays free of
a harness dependency.")

(defun selfmod-add-capability-hook (function &key (front nil))
  "Register FUNCTION for package capability lifecycle (load/unload)."
  (check-type function function)
  (bt:with-lock-held (*selfmod-capability-lock*)
    (setf *selfmod-capability-hooks*
          (if front
              (cons function (remove function *selfmod-capability-hooks* :test #'eq))
              (append (remove function *selfmod-capability-hooks* :test #'eq)
                      (list function)))))
  function)

(defun %selfmod-run-capability-hooks (action name)
  (let ((hooks (copy-list *selfmod-capability-hooks*)))
    (dolist (hook hooks)
      (handler-case (funcall hook action name)
        (error (condition)
          (warn "selfmod capability hook ~a failed: ~a" hook condition))))))

(defun selfmod-register-package-capabilities
    (name capabilities &key version source permissions agent-tools)
  "Register the capabilities declared by runtime package NAME.

CAPABILITIES is the raw list from :CAPABILITIES in eikonal-package.sexp.  A
package-level capability is always recorded, so CAPABILITIES can at least show
loaded packages even when a package declares no sub-capabilities."
  (let ((provider (string-downcase (string name))))
    (dolist (spec capabilities)
      (let* ((spec (if (listp spec) spec (list :id spec)))
             (id (or (getf spec :id)
                     (format nil "~a:~a" provider
                             (or (getf spec :type) :capability))))
             (merged (append spec
                             (list :id id
                                   :provider provider
                                   :permissions
                                   (or (getf spec :permissions)
                                       (%string-list permissions))
                                   :agent-tools
                                   (or (getf spec :agent-tools)
                                       (%string-list agent-tools))))))
        (selfmod-register-capability merged
                                     :provider provider
                                     :version version
                                     :source source)))
    (selfmod-register-capability
     (list :id (format nil "package:~a" provider)
           :type :package
           :provider provider
           :version version
           :permissions (%string-list permissions)
           :agent-tools (%string-list agent-tools)
           :description (format nil "runtime package ~a" provider)
           :source source)
     :provider provider
     :version version
     :source source)
    (%selfmod-run-capability-hooks :load provider)))

(defun selfmod-unregister-package-capabilities (name)
  "Remove every capability provided by package NAME."
  (let ((provider (string-downcase (string name)))
        (count 0))
    (bt:with-lock-held (*selfmod-capability-lock*)
      (let ((keys '()))
        (loop for key being the hash-keys of *selfmod-capabilities*
              using (hash-value record)
              when (string= provider (string (getf record :provider)))
                do (push key keys))
        (dolist (key keys)
          (remhash key *selfmod-capabilities*)
          (incf count))))
    (%selfmod-run-capability-hooks :unload provider)
    count))

(defun selfmod-package-capabilities (name)
  (selfmod-list-capabilities :provider (string-downcase (string name))))

;;; ---------------------------------------------------------------------------
;;; Owner approval of new agent-visible tools
;;; ---------------------------------------------------------------------------

(defun %read-approvals-file ()
  (let ((file (selfmod-approval-file)))
    (when (probe-file file)
      (handler-case
          (with-open-file (in file :direction :input :external-format :utf-8)
            (let ((*read-eval* nil))
              (read in nil nil)))
        (error () nil)))))

(defun selfmod-approvals ()
  "Owner approval plist: (:format 1 :tools (\"name\" ...))."
  (let* ((file (selfmod-approval-file))
         ; swallow-ok: 审批文件 mtime 是可选元数据；不改变审批内容
         (mtime (ignore-errors (file-write-date file)))
         (cached *selfmod-approvals-cache*))
    (if (and cached
             (equal (getf cached :path) (namestring file))
             (eql (getf cached :mtime) mtime))
        (getf cached :approvals)
        (let ((value (or (%read-approvals-file)
                         (list :format 1 :tools '()))))
          (setf *selfmod-approvals-cache*
                (list :path (namestring file) :mtime mtime :approvals value))
          value))))

(defun selfmod-tool-approved-p (tool)
  "True when the owner approved agent-visible tool TOOL."
  (member (string-downcase (string tool))
          (mapcar (lambda (name) (string-downcase (string name)))
                  (getf (selfmod-approvals) :tools))
          :test #'string=))

(defun selfmod-approve-tool (tool &key (approved t) (actor :owner))
  "Owner action: add or remove TOOL from the approval file.

Returns the new approvals plist.  This is a normal Lisp function for the owner
(publish path / REPL); it is not registered as an agent tool."
  (declare (ignore actor))
  (let* ((current (copy-list (selfmod-approvals)))
         (tools (getf current :tools))
         (key (string-downcase (string tool))))
    (setf (getf current :tools)
          (if approved
              (remove-duplicates (cons key (mapcar (lambda (name) (string-downcase (string name)))
                                                   tools))
                                 :test #'string=)
              (remove key (mapcar (lambda (name) (string-downcase (string name))) tools)
                      :test #'string=)))
    (setf (getf current :format) 1)
    (let ((file (selfmod-approval-file)))
      (ensure-directories-exist file)
      (with-open-file (out file :direction :output :if-exists :supersede
                              :if-does-not-exist :create
                              :external-format :utf-8)
        (let ((*print-readably* t))
          (write current :stream out)
          (terpri out)))
      (setf *selfmod-approvals-cache*
            (list :path (namestring file)
                  ; swallow-ok: 审批文件 mtime 是可选元数据；不改变批准决定
                  :mtime (ignore-errors (file-write-date file))
                  :approvals current)))
    current))

(defun selfmod-agent-tool-names ()
  "Every tool names declared by a loaded capability."
  (remove-duplicates
   (loop for capability in (selfmod-list-capabilities)
         append (selfmod-capability-agent-tools capability))
   :test #'string-equal))

(defun selfmod-agent-tool-authorized-p (tool)
  "Is agent-visible TOOL allowed to be called?

Tools not declared by any capability are unaffected (the core tool registry
still owns them).  A tool declared by a loaded extension requires an owner
approval entry; an unapproved tool is reported as not authorized so the gate
can refuse/hide it rather than silently exposing a new capability."
  (let ((declaring
          (remove-if-not
           (lambda (capability)
             (member (string tool)
                     (selfmod-capability-agent-tools capability)
                     :test #'string-equal))
           (selfmod-list-capabilities))))
    (if (null declaring)
        t
        (and (selfmod-tool-approved-p tool) t))))
