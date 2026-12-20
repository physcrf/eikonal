;;; self-model.lisp --- lisp-inspect self snapshot, extension points and provenance.
;;;
;;; Everything here reads the live image through symbol lookup.  eikonal.selfmod
;;; must not depend on the editor, package or harness systems: the core build
;;; loads it before those systems exist, and a cold child may load it alone.

(in-package #:eikonal.selfmod)

(defun %symbol (package-name symbol-name)
  (let ((package (find-package package-name)))
    (and package (find-symbol (string-upcase symbol-name) package))))

(defun %call0 (package-name symbol-name)
  "Call zero-argument FUNCTION when it exists; otherwise NIL."
  (let ((symbol (%symbol package-name symbol-name)))
    (when (and symbol (fboundp symbol))
      (funcall symbol))))

(defun %bound-value (package-name symbol-name)
  (let ((symbol (%symbol package-name symbol-name)))
    (when (and symbol (boundp symbol))
      (symbol-value symbol))))

(defun %mode-name-string (mode)
  ;; swallow-ok: optional live introspection provider; failure yields NIL or an empty list
  (let ((name (ignore-errors (%call1 "EIKONAL.MODE" "MODE-NAME" mode))))
    (if name (string name) (format nil "~a" mode))))

(defun %call1 (package-name symbol-name arg)
  (let ((symbol (%symbol package-name symbol-name)))
    (when (and symbol (fboundp symbol))
      (funcall symbol arg))))

(defun %hook-name-string (hook)
  ;; swallow-ok: optional live introspection provider; failure yields NIL or an empty list
  (let ((name (ignore-errors (%call1 "EIKONAL.MODE" "HOOK-NAME" hook))))
    (if name (string name) (format nil "~a" hook))))

(defun %limited-list (list limit)
  (if (> (length list) limit)
      (subseq list 0 limit)
      list))

(defun selfmod-extension-points ()
  "The stable extension surfaces currently present in the live image.

The report lists registries by kind; it is data for an agent deciding where a
new capability belongs, not a permission to modify the boundary."
  ;; swallow-ok: optional live introspection provider; failure yields NIL or an empty list
  (let ((modes (ignore-errors
                 (mapcar (lambda (mode)
                           (list :name (%mode-name-string mode)
                                 ;; swallow-ok: optional live introspection provider; failure yields NIL or an empty list
                                 :minor (ignore-errors
                                          (let ((symbol (%symbol "EIKONAL.MODE" "MINOR-MODE-P")))
                                            (and symbol (fboundp symbol)
                                                 (funcall symbol mode))))
                                 ;; swallow-ok: optional live introspection provider; failure yields NIL or an empty list
                                 :source (ignore-errors
                                           (let* ((source (%symbol "EIKONAL.MODE" "MODE-SOURCE"))
                                                  (maker (and source (fboundp source))))
                                             (declare (ignore maker))
                                             nil))))
                         ;; swallow-ok: optional live introspection provider; failure yields NIL or an empty list
                         (ignore-errors (%call0 "EIKONAL.MODE" "ALL-REGISTERED-MODES")))))
        ;; swallow-ok: optional live introspection provider; failure yields NIL or an empty list
        (hooks (ignore-errors
                 (mapcar #'%hook-name-string
                         (%call0 "EIKONAL.MODE" "ALL-HOOKS"))))
        ;; swallow-ok: optional live introspection provider; failure yields NIL or an empty list
        (file-types (ignore-errors
                      (let ((value (%bound-value "EIKONAL.BASE"
                                                 "*FILE-TYPE-ASSOCIATIONS*")))
                        (when (listp value)
                          (mapcar (lambda (pair) (string (car pair))) value)))))
        ;; swallow-ok: optional live introspection provider; failure yields NIL or an empty list
        (file-names (ignore-errors
                      (let ((value (%bound-value "EIKONAL.BASE"
                                                 "*FILE-NAME-ASSOCIATIONS*")))
                        (when (listp value)
                          (mapcar (lambda (pair) (string (car pair))) value)))))
        ;; swallow-ok: optional live introspection provider; failure yields NIL or an empty list
        (interpreters (ignore-errors
                        (let ((value (%bound-value "EIKONAL.BASE"
                                                   "*INTERPRETER-ASSOCIATIONS*")))
                          (when (listp value)
                            (mapcar (lambda (pair) (string (car pair))) value)))))
        ;; swallow-ok: optional live introspection provider; failure yields NIL or an empty list
        (commands (ignore-errors
                    (mapcar (lambda (pair)
                              (list :name (string (car pair))
                                    :agent-callable
                                    (getf (cdr pair) :agent-callable)
                                    :safety (getf (cdr pair) :safety)))
                            (%call0 "EIKONAL.EDITOR.BASE" "ALL-COMMAND-METADATA"))))
        ;; swallow-ok: optional live introspection provider; failure yields NIL or an empty list
        (object-kinds (ignore-errors
                        (append
                         (copy-list (%bound-value "EIKONAL.DOCUMENT"
                                                  "*BUILTIN-DOCUMENT-OBJECT-KINDS*"))
                         (mapcar #'car
                                 (%bound-value "EIKONAL.DOCUMENT"
                                               "*REGISTERED-DOCUMENT-OBJECT-KINDS*")))))
        ;; swallow-ok: optional live introspection provider; failure yields NIL or an empty list
        (resolvers (ignore-errors
                     (let ((table (%bound-value "EIKONAL.DOCUMENT"
                                                "*INLINE-RESOLVERS*")))
                       (when table
                         (loop for key being the hash-keys of table collect key)))))
        ;; swallow-ok: optional live introspection provider; failure yields NIL or an empty list
        (providers (ignore-errors
                     (let ((table (%bound-value "EIKONAL.EDITOR.PLATFORM"
                                                "*PLATFORM-PROVIDERS*")))
                       (when table
                         (loop for key being the hash-keys of table collect key)))))
        ;; swallow-ok: optional live introspection provider; failure yields NIL or an empty list
        (api-version (ignore-errors
                       (%call0 "EIKONAL.PACKAGE" "RUNTIME-API-VERSION"))))
    (list :api-version api-version
          :modes (or modes '())
          :hooks (or hooks '())
          :file-types (or file-types '())
          :file-names (or file-names '())
          :interpreters (or interpreters '())
          :commands (or commands '())
          :object-kinds (or object-kinds '())
          :inline-resolvers (or resolvers '())
          :platform-providers (or providers '())
          :bounded t)))

;;; ---------------------------------------------------------------------------
;;; Provenance
;;; ---------------------------------------------------------------------------

(defun %git-line (root args)
  (handler-case
      (string-trim
       '(#\Space #\Tab #\Newline #\Return)
       (uiop:run-program (cons "git" (cons "-C" (cons (namestring root) args)))
                         :output '(:string :stripped t)
                         :error-output :string
                         :ignore-error-status t))
    (error () "")))

(defun selfmod-provenance ()
  "Per-checkout provenance: HEAD, dirty state and the live source hash.

The source hash comes from the platform cache when available (it only becomes a
value after an explicit image-status); :UNKNOWN is kept honest otherwise.
"
  ;; swallow-ok: optional live introspection provider; failure yields NIL or an empty list
  (let ((image (ignore-errors (%call0 "EIKONAL.EDITOR.PLATFORM" "IMAGE-IDENTITY")))
        ;; swallow-ok: optional live introspection provider; failure yields NIL or an empty list
        (core-meta (ignore-errors (%bound-value "EIKONAL.EDITOR.PLATFORM"
                                                "*IMAGE-CORE-INPUTS-CACHE*"))))
    (declare (ignore core-meta))
    (list
     :checkouts
     (loop for (name . root) in (selfmod-checkout-roots)
           collect (let* ((head (%git-line root '("rev-parse" "HEAD")))
                          (status (%git-line root '("status" "--porcelain")))
                          (dirty-lines
                            (if (zerop (length status))
                                0
                                (length (uiop:split-string status
                                                           :separator '(#\Newline))))))
                     (list :name name
                           :root (namestring root)
                           :head head
                           :dirty (plusp dirty-lines)
                           :dirty-count dirty-lines)))
     ;; swallow-ok: optional live introspection provider; failure yields NIL or an empty list
     :source-hash (or (ignore-errors (getf image :source-hash)) :unknown)
     :fasl-directory
     (let ((root (selfmod-checkout-root "eikonal")))
       (namestring (merge-pathnames "_eikonal-fasl/" root)))
     :image (or image :unavailable))))

(defun selfmod-provenance-text ()
  "One bounded, human-readable provenance block for probe/test output."
  (let ((provenance (selfmod-provenance)))
    (with-output-to-string (out)
      (format out "provenance: source-hash ~a~%"
              (getf provenance :source-hash))
      (dolist (checkout (getf provenance :checkouts))
        (format out "  ~a HEAD ~a dirty ~a~@[ (~a files)~]~%"
                (getf checkout :name)
                (getf checkout :head)
                (if (getf checkout :dirty) "yes" "no")
                (and (getf checkout :dirty)
                     (getf checkout :dirty-count))))
      (let ((image (getf provenance :image)))
        (when (and (listp image) (getf image :image-id))
          (format out "  image ~a ~a profile ~a~%"
                  (getf image :image-id)
                  (getf image :boot-mode)
                  (getf image :profile)))))))

;;; ---------------------------------------------------------------------------
;;; Compact self snapshot
;;; ---------------------------------------------------------------------------

(defun %count-by-status (capabilities)
  (let ((counts (make-hash-table :test #'eq)))
    (dolist (capability capabilities)
      (incf (gethash (getf capability :status) counts 0)))
    (loop for status being the hash-keys of counts
          collect (cons status (gethash status counts)))))

(defun selfmod-self-snapshot ()
  "A compact self model for the agent: identity, pending restart, capabilities,
extension-point counts, manifest summary and provenance.  Detailed queries stay
in the separate lisp-inspect ops."
  (let* ((manifest (selfmod-manifest))
         (capabilities (selfmod-list-capabilities))
         (extension-points (selfmod-extension-points))
         ;; swallow-ok: optional live introspection provider; failure yields NIL or an empty list
         (image (ignore-errors (%call0 "EIKONAL.EDITOR.PLATFORM" "IMAGE-IDENTITY")))
         (pending (selfmod-pending-restart-state))
         (last-restart (selfmod-last-restart)))
    (list :manifest (list :path (selfmod-manifest-source)
                          :owner (getf manifest :owner)
                          :boundary-count (length (getf manifest :boundary))
                          :tcb-count (length (getf manifest :tcb))
                          :capability-matrix (getf manifest :capability-matrix)
                          :privileged-capabilities
                          (getf manifest :privileged-capabilities))
          :image (or image :unavailable)
          :pending-restart pending
          :last-restart last-restart
          :last-restart-summary
          (and last-restart (selfmod-last-restart-summary last-restart))
          :loop-summary (selfmod-loop-summary-text)
          :capabilities (list :count (length capabilities)
                              :by-status (%count-by-status capabilities)
                              :providers
                              (remove-duplicates
                               (mapcar (lambda (capability)
                                         (getf capability :provider))
                                       capabilities)
                               :test #'string-equal)
                              :agent-tools (selfmod-agent-tool-names)
                              :unapproved-agent-tools
                              (remove-if #'selfmod-tool-approved-p
                                         (selfmod-agent-tool-names)))
          :extension-points
          (list :api-version (getf extension-points :api-version)
                :modes (length (getf extension-points :modes))
                :hooks (length (getf extension-points :hooks))
                :file-types (length (getf extension-points :file-types))
                :commands (length (getf extension-points :commands))
                :object-kinds (length (getf extension-points :object-kinds))
                :inline-resolvers (length (getf extension-points :inline-resolvers))
                :platform-providers
                (length (getf extension-points :platform-providers)))
          :provenance (selfmod-provenance))))
