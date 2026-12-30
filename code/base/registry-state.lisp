;;; registry-state.lisp --- authoritative registry state providers (RG1).
;;;
;;; These providers capture only global registration tables owned by the base
;;; systems: modes, hooks, file-type associations, document formats, page
;;; writers/normalizers/definitions/commands and document-object registries.
;;; Buffer-local state, caches and CLOS class layouts are deliberately absent.

(cl:in-package #:eikonal.base)

(defun %registry-hash-alist (table)
  "A stable restore list for TABLE; values are copied as tree structure."
  (loop for key being the hash-keys of table using (hash-value value)
        collect (cons key (copy-tree value))))

(defun %registry-refill-hash (table alist)
  (clrhash table)
  (dolist (pair alist)
    (setf (gethash (car pair) table) (cdr pair)))
  (values))

;;; ---------------------------------------------------------------------------
;;; Mode registry
;;; ---------------------------------------------------------------------------

(defun %instance-bound-slots (object)
  "Bound slot name/value pairs of OBJECT, so in-place reinitialization can roll back."
  (loop for slot in (sb-mop:class-slots (class-of object))
        for name = (sb-mop:slot-definition-name slot)
        when (slot-boundp object name)
          collect (cons name (slot-value object name))))

(defun %restore-instance-slots (object saved)
  (dolist (pair saved)
    (setf (slot-value object (car pair)) (cdr pair)))
  (values))

(defun %mode-registry-snapshot ()
  (list :modes (%registry-hash-alist eikonal.mode:*modes*)
        :counter eikonal.mode:*mode-definition-counter*
        :mode-states
        (loop for mode being the hash-values of eikonal.mode:*modes*
              collect (list :mode mode
                            :slots (%instance-bound-slots mode)))))

(defun %mode-registry-restore (state)
  (%registry-refill-hash eikonal.mode:*modes* (getf state :modes))
  (setf eikonal.mode:*mode-definition-counter* (getf state :counter))
  (dolist (saved (getf state :mode-states))
    (%restore-instance-slots (getf saved :mode) (getf saved :slots)))
  (values))

;;; ---------------------------------------------------------------------------
;;; Hook registry (global entries only; buffer-local layers stay with buffers)
;;; ---------------------------------------------------------------------------

(defun %hook-registry-snapshot ()
  (list
   :hooks (%registry-hash-alist eikonal.mode:*hooks*)
   :states
   (loop for hook being the hash-values of eikonal.mode:*hooks*
         collect (list :hook hook
                       :documentation (eikonal.mode:hook-documentation hook)
                       :signature (eikonal.mode:hook-signature hook)
                       :entries (copy-tree (eikonal.mode:hook-entries hook))))))

(defun %hook-registry-restore (state)
  (%registry-refill-hash eikonal.mode:*hooks* (getf state :hooks))
  (dolist (saved (getf state :states))
    (let ((hook (getf saved :hook)))
      (setf (eikonal.mode:hook-documentation hook) (getf saved :documentation)
            (eikonal.mode:hook-signature hook) (getf saved :signature)
            (eikonal.mode:hook-entries hook) (getf saved :entries))))
  (values))

;;; ---------------------------------------------------------------------------
;;; File-type / interpreter associations
;;; ---------------------------------------------------------------------------

(defun %file-type-registry-snapshot ()
  (list :file-names (copy-tree *file-name-associations*)
        :file-types (copy-tree *file-type-associations*)
        :interpreters (copy-tree *interpreter-associations*)
        :file-openers (copy-tree *file-opener-associations*)))

(defun %file-type-registry-restore (state)
  (setf *file-name-associations* (getf state :file-names)
        *file-type-associations* (getf state :file-types)
        *interpreter-associations* (getf state :interpreters)
        *file-opener-associations* (getf state :file-openers))
  (values))

;;; ---------------------------------------------------------------------------
;;; Document format registry
;;; ---------------------------------------------------------------------------

(defun %document-format-registry-snapshot ()
  (list :document-formats (copy-tree eikonal.file-io:*document-formats*)
        :file-formats (copy-tree eikonal.file-io:*file-formats*)))

(defun %document-format-registry-restore (state)
  (setf eikonal.file-io:*document-formats* (getf state :document-formats)
        eikonal.file-io:*file-formats* (getf state :file-formats))
  (values))

;;; ---------------------------------------------------------------------------
;;; Page registries
;;; ---------------------------------------------------------------------------

(defun %page-registry-snapshot ()
  (list
   :block-writers
   (%registry-hash-alist eikonal.page::*block-page-form-writers*)
   :normalizers (copy-tree eikonal.page::*page-element-normalizers*)
   :definitions (%registry-hash-alist eikonal.page::*page-definitions*)
   :commands (%registry-hash-alist eikonal.page::*page-commands*)))

(defun %page-registry-restore (state)
  (%registry-refill-hash eikonal.page::*block-page-form-writers*
                         (getf state :block-writers))
  (setf eikonal.page::*page-element-normalizers*
        (getf state :normalizers))
  (%registry-refill-hash eikonal.page::*page-definitions*
                         (getf state :definitions))
  (%registry-refill-hash eikonal.page::*page-commands*
                         (getf state :commands))
  (values))

;;; ---------------------------------------------------------------------------
;;; Document object / inline resolver registries
;;; ---------------------------------------------------------------------------

(defun %document-object-registry-snapshot ()
  (list
   :kinds (copy-tree eikonal.document::*registered-document-object-kinds*)
   :documentation
   (%registry-hash-alist eikonal.document::*document-object-kind-documentation*)
   :capabilities
   (%registry-hash-alist eikonal.document::*document-object-kind-capabilities*)
   :resolvers (%registry-hash-alist eikonal.document::*inline-resolvers*)))

(defun %document-object-registry-restore (state)
  (setf eikonal.document::*registered-document-object-kinds*
        (getf state :kinds))
  (%registry-refill-hash eikonal.document::*document-object-kind-documentation*
                         (getf state :documentation))
  (%registry-refill-hash eikonal.document::*document-object-kind-capabilities*
                         (getf state :capabilities))
  (%registry-refill-hash eikonal.document::*inline-resolvers*
                         (getf state :resolvers))
  (values))

(eval-when (:load-toplevel :execute)
  (eikonal.selfmod:selfmod-register-state-provider
   :mode-registry
   :owner "eikonal.mode"
   :snapshot #'%mode-registry-snapshot
   :restore #'%mode-registry-restore)
  (eikonal.selfmod:selfmod-register-state-provider
   :hook-registry
   :owner "eikonal.mode"
   :snapshot #'%hook-registry-snapshot
   :restore #'%hook-registry-restore)
  (eikonal.selfmod:selfmod-register-state-provider
   :file-type-registry
   :owner "eikonal.base"
   :snapshot #'%file-type-registry-snapshot
   :restore #'%file-type-registry-restore)
  (eikonal.selfmod:selfmod-register-state-provider
   :document-format-registry
   :owner "eikonal.file-io"
   :snapshot #'%document-format-registry-snapshot
   :restore #'%document-format-registry-restore)
  (eikonal.selfmod:selfmod-register-state-provider
   :page-registry
   :owner "eikonal.page"
   :snapshot #'%page-registry-snapshot
   :restore #'%page-registry-restore)
  (eikonal.selfmod:selfmod-register-state-provider
   :document-object-registry
   :owner "eikonal.document"
   :snapshot #'%document-object-registry-snapshot
   :restore #'%document-object-registry-restore))
