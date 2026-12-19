;;; check-self-modification.lisp --- SE1.1-SE1.6 headless checks.
;;;
;;;   sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-self-modification.lisp
;;;
;;; Manual probe, not a gate.  It uses a temporary state/dev/package directory
;;; so a run never touches the author's ~/.eikonal.d.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defvar *state*
  (merge-pathnames (format nil "eikonal-se1-~d-~d/"
                           (get-universal-time) (random 1000000))
                   (uiop:temporary-directory)))
(defvar *dev-root* (merge-pathnames "dev-packages/" *state*))
(defvar *packages-root* (merge-pathnames "packages/" *state*))
(defvar *old-state-env* (uiop:getenv "EIKONAL_STATE_DIR"))
(defvar *old-dev-env* (uiop:getenv "EIKONAL_DEV_PACKAGES"))
(defvar *old-package-directory* nil)

(ensure-directories-exist (merge-pathnames "dummy" *state*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*)
      (uiop:getenv "EIKONAL_DEV_PACKAGES") (namestring *dev-root*))

;; Load before any function body is read: the probe names the eikonal.selfmod /
;; eikonal.package symbols below.
(handler-bind ((warning #'muffle-warning))
  (dolist (system '("eikonal.selfmod" "eikonal.editor" "eikonal.api"
                    "eikonal.package" "eikonal.chat.harness"))
    (asdf:load-system system)))
(setf *old-package-directory* eikonal.package:*package-directory*
      eikonal.package:*package-directory* *packages-root*)

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun signals-p (thunk)
  (handler-case (progn (funcall thunk) nil)
    (error () t)))

(defun copy-extension ()
  (let ((source (merge-pathnames "dev/extensions/se1-sample/"
                                 (eikonal.selfmod:selfmod-checkout-root "eikonal")))
        (target (merge-pathnames "se1-sample/" *dev-root*)))
    (ensure-directories-exist (merge-pathnames "dummy" target))
    (dolist (name '("eikonal-package.sexp" "eikonal.se1.sample.asd" "sample.lisp"))
      (uiop:copy-file (merge-pathnames name source)
                      (merge-pathnames name target)))
    target))

(defun protected-symbol-form ()
  (list 'defun (intern "SE1-PROBE-PROTECTED" :eikonal.selfmod) '() nil))

(defun write-broken-extension ()
  "Write a dev extension that fails at load; the transaction must roll back."
  (let ((target (merge-pathnames "se1-broken/" *dev-root*)))
    (ensure-directories-exist (merge-pathnames "dummy" target))
    (with-open-file (out (merge-pathnames "eikonal-package.sexp" target)
                         :direction :output :if-exists :supersede
                         :external-format :utf-8)
      (write-string
       "(:name \"se1-broken\" :version \"1.0.0\" :api-version 15 :systems (\"eikonal.se1.broken\") :entry-system \"eikonal.se1.broken\" :capabilities ((:id :se1-broken-command :type :command :agent-tools (\"se1-broken-tool\"))))\n"
       out))
    (with-open-file (out (merge-pathnames "eikonal.se1.broken.asd" target)
                         :direction :output :if-exists :supersede
                         :external-format :utf-8)
      (write-string
       "(defsystem \"eikonal.se1.broken\" :depends-on (\"eikonal.api\") :components ((:file \"sample\")))\n"
       out))
    (with-open-file (out (merge-pathnames "sample.lisp" target)
                         :direction :output :if-exists :supersede
                         :external-format :utf-8)
      (write-string "(error \"SE1 broken extension fixture\")\n" out))
    target))

(defun clean-up ()
  (setf eikonal.package:*package-directory* *old-package-directory*)
  (if *old-state-env*
      (setf (uiop:getenv "EIKONAL_STATE_DIR") *old-state-env*)
      (sb-posix:unsetenv "EIKONAL_STATE_DIR"))
  (if *old-dev-env*
      (setf (uiop:getenv "EIKONAL_DEV_PACKAGES") *old-dev-env*)
      (sb-posix:unsetenv "EIKONAL_DEV_PACKAGES"))
  (ignore-errors (uiop:delete-directory-tree *state* :validate t)))

(unwind-protect
     (progn
       ;; SE1.1 manifest and guards
       (check "manifest owner is the author"
              (string= (eikonal.selfmod:selfmod-owner) "author"))
       (check "manifest lists boundary, TCB and capability matrix"
              (and (>= (length (eikonal.selfmod:selfmod-boundary-entries)) 5)
                   (>= (length (eikonal.selfmod:selfmod-tcb-entries)) 3)
                   (>= (length (eikonal.selfmod:selfmod-capability-matrix)) 8)
                   (>= (length (eikonal.selfmod:selfmod-privileged-capabilities)) 6)))
       (let ((platform-write (merge-pathnames
                              "code/gui/clim-esa/platform-write.lisp"
                              (eikonal.selfmod:selfmod-checkout-root "eikonal")))
             (ordinary (merge-pathnames "documentation/permissions.md"
                                        (eikonal.selfmod:selfmod-checkout-root "eikonal"))))
         (check "boundary file is protected"
                (eikonal.selfmod:selfmod-protected-path-p platform-write))
         (check "ordinary doc is not protected"
                (not (eikonal.selfmod:selfmod-protected-path-p ordinary)))
         (check "tool write of boundary is refused"
                (signals-p (lambda ()
                             (eikonal.selfmod:selfmod-check-path
                              platform-write :operation :write-source))))
         (check "protected package is recognised"
                (eikonal.selfmod:selfmod-protected-package-p "EIKONAL.PACKAGE"))
         (check "protected symbol is recognised"
                (eikonal.selfmod:selfmod-protected-symbol-p
                 (intern "SELFMOD-CHECK-PATH" :eikonal.selfmod)))
         (check "definition of protected package is refused"
                (signals-p (lambda ()
                             (eikonal.selfmod:selfmod-check-form
                              (protected-symbol-form)))))
         (check "ordinary definition is allowed"
                (not (signals-p (lambda ()
                                  (eikonal.selfmod:selfmod-check-form
                                   '(defun cl-user::se1-probe-ordinary ()
                                      :ok))))))
         (check "setf of protected symbol is refused"
                (signals-p
                 (lambda ()
                   (eikonal.selfmod:selfmod-check-form
                    (list 'setf
                          (list 'fdefinition
                                (list 'quote
                                      (intern "SELFMOD-CHECK-PATH"
                                              :eikonal.selfmod)))
                          '(lambda () nil))))))
         (check "denial was audited"
                (some (lambda (entry)
                        (eq (getf entry :outcome) :denied))
                      (eikonal.selfmod:selfmod-read-audit :limit 50)))
         (check "owner controlled publish path is allowed"
                (not (signals-p (lambda ()
                                  (eikonal.selfmod:selfmod-check-path
                                   platform-write :operation :owner-publish
                                   :initiator :owner)))))
         (check "harness write argument gate sees the protected path"
                (equal (namestring platform-write)
                       (eikonal.chat.harness::%selfmod-protected-arg-p
                        (list "file_path" (namestring platform-write)))))
         (let* ((fake-execute
                  (lambda (name arguments)
                    (eikonal.harness.native.tools::%make-execution
                     :call-id (list :call name)
                     :name name
                     :agent nil
                     :arguments arguments)))
                (blocked
                  (eikonal.chat.harness::%selfmod-boundary-gate
                   (funcall fake-execute "write"
                            (list "file_path" (namestring platform-write)))
                   (lambda () :next)))
                (allowed
                  (eikonal.chat.harness::%selfmod-boundary-gate
                   (funcall fake-execute "write"
                            (list "file_path" (namestring ordinary)))
                   (lambda () :next))))
           (check "boundary gate denies a protected write"
                  (eq (getf blocked :kind) :deny))
           (check "boundary gate lets an ordinary write through"
                  (eq allowed :next))))

       ;; SE1.2 pending restart and provenance
       (check "three checkout roots"
              (= 3 (length (eikonal.selfmod:selfmod-checkout-roots))))
       (check "provenance states every checkout HEAD"
              (every (lambda (entry)
                       (getf entry :head))
                     (getf (eikonal.selfmod:selfmod-provenance) :checkouts)))
       (check "pending restart starts clear"
              (not (eikonal.selfmod:selfmod-pending-restart-p)))
       (eikonal.selfmod:selfmod-request-pending-restart
        "SE1 probe structural change" :operation :structure
        :target "se1-probe" :session-id "probe-session")
       (check "pending restart is first-class"
              (and (eikonal.selfmod:selfmod-pending-restart-p)
                   (search "PENDING-RESTART"
                           (eikonal.selfmod:selfmod-pending-restart-summary))
                   (probe-file (eikonal.selfmod:selfmod-pending-restart-file))))
       (let ((verdict (multiple-value-list
                       (eikonal.chat.harness::%editor-finish-verdict
                        (list "bug" "se1-probe" "kind" "pure" "level" "L1")))))
         (check "finish treats pending-restart as a legal terminal"
                (and (eq (first verdict) :pending-restart)
                     (search "FINISH: PENDING-RESTART" (fourth verdict)))))
       (eikonal.selfmod:selfmod-clear-pending-restart)
       (check "pending restart clears"
              (not (eikonal.selfmod:selfmod-pending-restart-p)))

       ;; SE1.6 definition snapshots
       (defun se1-probe-fn (x) (+ x 1))
       (let ((snapshot (eikonal.selfmod:selfmod-snapshot-definition
                        'se1-probe-fn)))
         (setf (symbol-function 'se1-probe-fn)
               (lambda (x) (+ x 100)))
         (eikonal.selfmod:selfmod-restore-definition snapshot)
         (check "definition snapshot restores the old function"
                (= (se1-probe-fn 1) 2)))
       (defgeneric se1-probe-gf (x))
       (defmethod se1-probe-gf ((x integer)) :old)
       (let ((snapshot (eikonal.selfmod:selfmod-snapshot-definition
                        'se1-probe-gf)))
         (defmethod se1-probe-gf ((x integer)) :new)
         (defmethod se1-probe-gf ((x string)) :string)
         (eikonal.selfmod:selfmod-restore-definition snapshot)
         (check "generic method snapshot restores old methods"
                (and (eq (se1-probe-gf 1) :old)
                     (signals-p (lambda () (se1-probe-gf "x"))))))

       ;; SE1.3/1.4 capability registry and approval
       (eikonal.selfmod:selfmod-register-package-capabilities
        "se1-probe-package"
        '((:id :se1-probe-command
               :type :command
               :description "probe capability"
               :permissions (:read-source)
               :agent-tools ("se1-probe-tool")))
        :version "1.0.0" :source "probe")
       (check "package capabilities are registered"
              (and (eikonal.selfmod:selfmod-find-capability :se1-probe-command)
                   (eikonal.selfmod:selfmod-find-capability
                    "package:se1-probe-package")))
       (check "new agent tool starts unauthorized"
              (not (eikonal.selfmod:selfmod-agent-tool-authorized-p
                    "se1-probe-tool")))
       (eikonal.selfmod:selfmod-approve-tool "se1-probe-tool")
       (check "owner approval authorizes the tool"
              (eikonal.selfmod:selfmod-agent-tool-authorized-p "se1-probe-tool"))
       (check "capability text is renderable"
              (search "se1-probe-command"
                      (eikonal.chat.harness::%capabilities-text)))
       (eikonal.selfmod:selfmod-unregister-package-capabilities
        "se1-probe-package")
       (check "package unregister removes its capabilities"
              (null (eikonal.selfmod:selfmod-package-capabilities
                     "se1-probe-package")))

       ;; SE1.3 extension points and self snapshot
       (let ((points (eikonal.selfmod:selfmod-extension-points))
             (self (eikonal.selfmod:selfmod-self-snapshot)))
         (check "extension points come from the live image"
                (and (plusp (length (getf points :modes)))
                     (plusp (length (getf points :hooks)))
                     (plusp (length (getf points :commands)))))
         (check "self snapshot includes manifest and provenance"
                (and (getf (getf self :manifest) :owner)
                     (getf self :provenance))))

       (check "lisp-inspect exposes the self-model ops"
              (every (lambda (op)
                       (assoc op eikonal.chat.harness::+lisp-inspect-ops+
                              :test #'string=))
                     '("capabilities" "extension-points" "self")))

       ;; SE1.4/1.5 dev extension load, unload, promote
       (copy-extension)
       (let ((found (eikonal.package:discover-packages
                     :directories (list *dev-root*))))
         (check "sample dev extension is discovered"
                (find "se1-sample" found :key #'eikonal.package:package-desc-name
                      :test #'string=)))
       (eikonal.package:package-transactional-load "se1-sample")
       (check "sample extension loads"
              (eikonal.package:package-loaded-p "se1-sample"))
       (check "sample capability is in the catalog"
              (and (eikonal.selfmod:selfmod-find-capability
                    :se1-sample-command)
                   (search "se1-sample-command"
                           (eikonal.chat.harness::%capabilities-text))))
       (let* ((capability (eikonal.selfmod:selfmod-find-capability
                           :se1-sample-command))
              (definition
                (eikonal.chat.harness::%selfmod-capability-tool-definition
                 "se1-sample-tool" capability (getf capability :spec)))
              (visible
                (eikonal.chat.harness::%selfmod-capability-tool-visible-p
                 "se1-sample-tool"))
              (fake-agent (gensym "SE1-AGENT")))
         (check "capability tool has a harness definition"
                (and definition
                     (equal "se1-sample-tool"
                            (nth-value
                             0 (eikonal.harness.util.json:json-object-field
                                definition "name")))))
         (setf (gethash fake-agent
                        eikonal.chat.harness::*agent-action-spaces*)
               (list :mode :runtime-dev))
         (check "unapproved capability tool is hidden"
                (not (funcall visible (list :agent fake-agent))))
         (eikonal.selfmod:selfmod-approve-tool "se1-sample-tool")
         (check "approved capability tool is visible"
                (funcall visible (list :agent fake-agent)))
         (remhash fake-agent eikonal.chat.harness::*agent-action-spaces*))
       (eikonal.package:package-transactional-unload "se1-sample")
       (check "sample extension unload removes capabilities"
              (and (not (eikonal.package:package-loaded-p "se1-sample"))
                   (null (eikonal.selfmod:selfmod-find-capability
                          :se1-sample-command))))
       (write-broken-extension)
       (eikonal.package:discover-packages :directories (list *dev-root*))
       (let ((failed nil))
         (handler-case
             (eikonal.package:package-transactional-load "se1-broken")
           (error () (setf failed t)))
         (check "broken extension load fails and rolls package state back"
                (and failed
                     (not (eikonal.package:package-loaded-p "se1-broken"))
                     (null (eikonal.selfmod:selfmod-find-capability
                            :se1-broken-command)))))
       (let ((descriptor (eikonal.package:find-runtime-package "se1-sample")))
         (check "dev extension is marked as dev"
                (eikonal.package:package-dev-p descriptor)))
       (eikonal.package:enable-package "se1-sample")
       (let ((installed (eikonal.package:package-promote "se1-sample"
                                                        :force t :load nil)))
         (check "dev extension promotes to installed"
                (and (eikonal.package:package-installed-p "se1-sample")
                     (not (eikonal.package:package-dev-p installed))))
         (eikonal.package:load-package "se1-sample")
         (check "promoted extension loads and keeps its capability"
                (and (eikonal.package:package-loaded-p "se1-sample")
                     (eikonal.selfmod:selfmod-find-capability
                      :se1-sample-command)))))
  (clean-up))

(format t "~&@@@ SE1 checks: ~d, failures: ~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
