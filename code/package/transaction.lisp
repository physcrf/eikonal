;;; transaction.lisp --- SE1.4 package load/unload transactions and dev extensions.

(cl:in-package #:eikonal.package)

;;; ---------------------------------------------------------------------------
;;; Runtime snapshots
;;; ---------------------------------------------------------------------------

(defun %copy-runtime-table ()
  (let ((copy '()))
    (maphash (lambda (key value) (push (cons key value) copy))
             *runtime-packages*)
    copy))

(defun %descriptor-state (descriptor)
  (list :descriptor descriptor
        :status (package-desc-status descriptor)
        :error (package-desc-error descriptor)
        :loaded-p (package-desc-loaded-p descriptor)
        :enabled-p (package-desc-enabled-p descriptor)
        :hook-snapshots (package-desc-hook-snapshots descriptor)))

(defun %restore-descriptor-state (state)
  (let ((descriptor (getf state :descriptor)))
    (setf (package-desc-status descriptor) (getf state :status)
          (package-desc-error descriptor) (getf state :error)
          (package-desc-loaded-p descriptor) (getf state :loaded-p)
          (package-desc-enabled-p descriptor) (getf state :enabled-p)
          (package-desc-hook-snapshots descriptor)
          (getf state :hook-snapshots))
    descriptor))

(defun package-runtime-snapshot ()
  "Snapshot the runtime package table, descriptor states and capabilities.

This is the rollback point for SE1.4 extension transactions.  ASDF has no
unload, so code compiled/loaded by a failed attempt can remain in the image;
the snapshot restores what the package manager and capability catalog claim.
"
  (list :format 1
        :at (get-universal-time)
        :table (%copy-runtime-table)
        :states (mapcar #'%descriptor-state (all-runtime-packages))
        :capabilities (eikonal.selfmod:selfmod-capability-snapshot)))

(defun package-runtime-restore (snapshot)
  "Restore the runtime package table/descriptor states/capabilities."
  (clrhash *runtime-packages*)
  (dolist (pair (getf snapshot :table))
    (setf (gethash (car pair) *runtime-packages*) (cdr pair)))
  (dolist (state (getf snapshot :states))
    (%restore-descriptor-state state))
  (eikonal.selfmod:selfmod-restore-capabilities
   (getf snapshot :capabilities))
  snapshot)

(defun %snapshot-loaded-names (snapshot)
  (loop for state in (getf snapshot :states)
        when (getf state :loaded-p)
          collect (string-downcase
                   (package-desc-name (getf state :descriptor)))))

(defun package-transactional-load (name &key force)
  "Load NAME, rolling back package/capability state on failure.

Registrations added by a package that was not loaded in the snapshot are
retired before the snapshot is restored.  The source files and ASDF code are
never deleted."
  (let* ((snapshot (package-runtime-snapshot))
         (before (%snapshot-loaded-names snapshot)))
    (handler-case
        (load-package name :force force)
      (error (condition)
        (dolist (descriptor (all-runtime-packages))
          (let ((package-name (string-downcase
                               (package-desc-name descriptor))))
            (when (and (package-desc-loaded-p descriptor)
                       (not (member package-name before :test #'string=)))
              ; swallow-ok: 加载失败时退役已加载包的清理
              (ignore-errors (retire-package (package-desc-name descriptor))))))
        (package-runtime-restore snapshot)
        (error condition)))))

(defun package-transactional-unload (name &key force)
  "Unload NAME, restoring package/capability state when unload signals."
  (let ((snapshot (package-runtime-snapshot)))
    (handler-case
        (unload-package name :force force)
      (error (condition)
        (package-runtime-restore snapshot)
        (error condition)))))

;;; ---------------------------------------------------------------------------
;;; Development extension directory and promotion
;;; ---------------------------------------------------------------------------

(defun package-dev-directory ()
  "Directory for development extensions: EIKONAL_DEV_PACKAGES or
<state-dir>/dev-packages/.  Directories here are discovered like installed
packages but are marked as dev by PACKAGE-DEV-P."
  (let ((env (uiop:getenv "EIKONAL_DEV_PACKAGES")))
    (uiop:ensure-directory-pathname
     (if (and env (plusp (length env)))
         (uiop:parse-native-namestring env)
         (merge-pathnames "dev-packages/"
                          (eikonal.selfmod:selfmod-state-directory))))))

(defun package-dev-p (descriptor)
  "True when DESCRIPTOR's directory lives under the development directory."
  ; swallow-ok: 开发包目录/子路径探测回落
  (let ((directory (ignore-errors (package-desc-directory descriptor))))
    (and directory
         ; swallow-ok: 开发包目录/子路径探测回落
         (ignore-errors
           (uiop:subpathp (uiop:ensure-directory-pathname directory)
                          (package-dev-directory)))
         t)))

(defun %dev-promoted-directory ()
  (merge-pathnames "promoted/" (package-dev-directory)))

(defun package-promote (name &key force (load t))
  "Install a development extension NAME into the persistent package directory.

The source is copied by the normal package-install transaction; the dev
directory is then moved under dev-packages/promoted/ so a restart discovers the
installed copy, not the editable one.  LOAD T loads the installed package.
"
  (let* ((descriptor (find-runtime-package name :errorp t)))
    (unless (package-dev-p descriptor)
      (error "包 ~a 不是开发扩展（不在 ~a 下）。"
             (package-desc-name descriptor) (package-dev-directory)))
    (let* ((source-directory (package-desc-directory descriptor))
           (installed (package-install descriptor :force force))
           (promoted (merge-pathnames
                      (format nil "~a-~a/"
                              (package-desc-name descriptor)
                              (package-desc-version descriptor))
                      (%dev-promoted-directory))))
      (ensure-directories-exist promoted)
      (when (and source-directory
                 (uiop:directory-exists-p source-directory)
                 (not (equal (namestring
                              (uiop:ensure-directory-pathname source-directory))
                             (namestring
                              (uiop:ensure-directory-pathname promoted)))))
        ;; Promote must not leave the dev directory and installed copy in an
        ;; unexplained split; report rename failure to the command boundary.
        (handler-case
            ;; UIOP's rename helper only accepts file pathnames; promote moves a
            ;; directory, which SBCL's RENAME-FILE handles (including replacing
            ;; the empty target directory created above).
            (rename-file source-directory promoted)
          (error (condition)
            (error "PACKAGE_PROMOTE_FAILED: rename ~a -> ~a failed: ~a"
                   source-directory promoted condition))))
      (when load
        (load-package (package-desc-name installed)))
      installed)))
