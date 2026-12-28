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

(defparameter *selfmod-protocol-catalog*
  '((:name "EIKONAL.DOCUMENT:DOCUMENT-OBJECT-KIND"
     :package "EIKONAL.DOCUMENT" :symbol "DOCUMENT-OBJECT-KIND"
     :owner "eikonal.document"
     :purpose "Classify a document object into a kind registered by its plugin.")
    (:name "EIKONAL.DOCUMENT:DOCUMENT-OBJECT-PLAIN-TEXT"
     :package "EIKONAL.DOCUMENT" :symbol "DOCUMENT-OBJECT-PLAIN-TEXT"
     :owner "eikonal.document"
     :purpose "Plain-text projection of a document object (clipboard, search, export).")
    (:name "EIKONAL.DOCUMENT:DOCUMENT-OBJECT-DETAILS"
     :package "EIKONAL.DOCUMENT" :symbol "DOCUMENT-OBJECT-DETAILS"
     :owner "eikonal.document"
     :purpose "Extra inspection fields merged into a node's document-object details.")
    (:name "EIKONAL.DOCUMENT:EDIT-DOCUMENT-OBJECT"
     :package "EIKONAL.DOCUMENT" :symbol "EDIT-DOCUMENT-OBJECT"
     :owner "eikonal.document"
     :purpose "Enter a plugin object's inline editor from a click or command.")
    (:name "EIKONAL.DOCUMENT:INLINE-OBJECT-SLICE"
     :package "EIKONAL.DOCUMENT" :symbol "INLINE-OBJECT-SLICE"
     :owner "eikonal.document"
     :purpose "Cut a plugin inline object at internal endpoints for document edits.")
    (:name "EIKONAL.EDITOR.BASE:INLINE-OBJECT-METRICS"
     :package "EIKONAL.EDITOR.BASE" :symbol "INLINE-OBJECT-METRICS"
     :owner "eikonal.editor.base"
     :purpose "Measure an inline object's display box for layout.")
    (:name "EIKONAL.EDITOR.BASE:INLINE-OBJECT-TYPESET-BOX"
     :package "EIKONAL.EDITOR.BASE" :symbol "INLINE-OBJECT-TYPESET-BOX"
     :owner "eikonal.editor.base"
     :purpose "Build a fixed-size typeset box for an inline object.")
    (:name "EIKONAL.EDITOR.BASE:DRAW-INLINE-OBJECT"
     :package "EIKONAL.EDITOR.BASE" :symbol "DRAW-INLINE-OBJECT"
     :owner "eikonal.editor.base"
     :purpose "Draw an inline object at a layout position.")
    (:name "EIKONAL.EDITOR.BASE:INLINE-OBJECT-CLICK"
     :package "EIKONAL.EDITOR.BASE" :symbol "INLINE-OBJECT-CLICK"
     :owner "eikonal.editor.base"
     :purpose "Map a click inside an inline object to plugin editing.")
    (:name "EIKONAL.EDITOR.BASE:INLINE-OBJECT-INSERT-CHARACTER"
     :package "EIKONAL.EDITOR.BASE" :symbol "INLINE-OBJECT-INSERT-CHARACTER"
     :owner "eikonal.editor.base"
     :purpose "Let an inline object consume a typed character before the buffer does.")
    (:name "EIKONAL.EDITOR.BASE:INLINE-OBJECT-DELETE"
     :package "EIKONAL.EDITOR.BASE" :symbol "INLINE-OBJECT-DELETE"
     :owner "eikonal.editor.base"
     :purpose "Let an inline object consume Backspace/Delete before the buffer does.")
    (:name "EIKONAL.EDITOR.BASE:INLINE-OBJECT-CARET-P"
     :package "EIKONAL.EDITOR.BASE" :symbol "INLINE-OBJECT-CARET-P"
     :owner "eikonal.editor.base"
     :purpose "Say whether the object draws its own caret (suppressing the surface block).")
    (:name "EIKONAL.EDITOR.BASE:INLINE-OBJECT-POSITION-AT"
     :package "EIKONAL.EDITOR.BASE" :symbol "INLINE-OBJECT-POSITION-AT"
     :owner "eikonal.editor.base"
     :purpose "Map a local point inside an inline object to its internal caret position.")
    (:name "EIKONAL.MODE:MODE-PARSE-DOCUMENT"
     :package "EIKONAL.MODE" :symbol "MODE-PARSE-DOCUMENT"
     :owner "eikonal.mode"
     :purpose "Parse a mode's file format into a document.")
    (:name "EIKONAL.MODE:MODE-SERIALIZE-DOCUMENT"
     :package "EIKONAL.MODE" :symbol "MODE-SERIALIZE-DOCUMENT"
     :owner "eikonal.mode"
     :purpose "Serialize a document back into the mode's file format.")
    (:name "EIKONAL.MODE:MODE-ENTER"
     :package "EIKONAL.MODE" :symbol "MODE-ENTER"
     :owner "eikonal.mode"
     :purpose "Set up per-buffer mode state when a mode becomes active.")
    (:name "EIKONAL.MODE:MODE-LEAVE"
     :package "EIKONAL.MODE" :symbol "MODE-LEAVE"
     :owner "eikonal.mode"
     :purpose "Tear down per-buffer mode state when a mode is left."))
  "Explicit catalog of core generic functions meant as stable extension surfaces.

This is maintained code metadata, not an automatic registry: add an entry only
when extension authors are expected to depend on that generic.  The live
self-model reports each entry as available or unavailable with a reason.")

(defun selfmod-protocol-catalog ()
  "The protocol catalog with each entry resolved against the live image."
  (loop for entry in *selfmod-protocol-catalog*
        for package-name = (getf entry :package)
        for symbol-name = (getf entry :symbol)
        for package = (and package-name (find-package package-name))
        for symbol = (and package (find-symbol symbol-name package))
        for function = (and symbol (fboundp symbol) (symbol-function symbol))
        collect
        (append (list :name (getf entry :name)
                      :package package-name
                      :symbol symbol-name
                      :owner (getf entry :owner)
                      :purpose (getf entry :purpose)
                      :status (cond
                                ((null package) :unavailable)
                                ((null symbol) :unavailable)
                                ((not (typep function 'generic-function))
                                 :unavailable)
                                (t :available))
                      :reason (cond
                                ((null package) "package-not-loaded")
                                ((null symbol) "symbol-not-found")
                                ((not (typep function 'generic-function))
                                 "not-a-generic-function")
                                (t nil))
                      :exported
                      (and symbol
                           (eq (nth-value 1 (find-symbol symbol-name package))
                               :external)))
                nil)))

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
          :protocols (selfmod-protocol-catalog)
          :state-providers (selfmod-list-state-providers)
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
                (length (getf extension-points :platform-providers))
                :protocols (length (getf extension-points :protocols))
                :state-providers
                (length (getf extension-points :state-providers)))
          :provenance (selfmod-provenance))))
