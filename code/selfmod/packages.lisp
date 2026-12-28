;;; EIKONAL.SELFMOD --- self-modification boundary, audit, pending restart,
;;; capabilities and live-image self model (SE1).
;;;
;;; This system is deliberately below the editor/package layers: platform-write
;;; and eikonal.package depend on it, while the harness reaches the reports by
;;; symbol lookup.  It never opens a window and never starts a child process.
(cl:defpackage #:eikonal.selfmod
  (:use #:common-lisp)
  (:export
   ;; Manifest
   #:selfmod-manifest
   #:selfmod-manifest-path
   #:selfmod-manifest-source
   #:selfmod-reload-manifest
   #:selfmod-owner
   #:selfmod-boundary-entries
   #:selfmod-tcb-entries
   #:selfmod-capability-matrix
   #:selfmod-privileged-capabilities
   #:selfmod-whitelist
   #:selfmod-update-path
   #:selfmod-rollback-path
   #:selfmod-checkout-roots
   #:selfmod-checkout-root
   #:selfmod-workspace-root
   #:selfmod-protected-path-p
   #:selfmod-protected-path-entry
   #:selfmod-protected-package-p
   #:selfmod-protected-symbol-p
   #:selfmod-boundary-violation
   #:selfmod-boundary-violation-target
   #:selfmod-boundary-violation-entry
   #:selfmod-boundary-violation-operation
   #:selfmod-check-path
   #:selfmod-check-form
   #:selfmod-check-form-string
   #:selfmod-check-source-unit
   #:selfmod-check-system
   ;; Audit and modification records
   #:selfmod-state-directory
   #:*selfmod-agent-operation*
   #:selfmod-audit-directory
   #:selfmod-audit-file
   #:selfmod-record-audit
   #:selfmod-read-audit
   #:selfmod-record-modification
   #:selfmod-modification-log
   #:selfmod-modification-file
   #:selfmod-loop-log-file
   #:selfmod-record-loop-event
   #:selfmod-loop-log
   #:selfmod-loop-summary
   #:selfmod-loop-summary-text
   ;; Pending restart
   #:selfmod-pending-restart-state
   #:selfmod-pending-restart-p
   #:selfmod-request-pending-restart
   #:selfmod-clear-pending-restart
   #:selfmod-pending-restart-summary
   #:selfmod-last-restart
   #:selfmod-last-restart-summary
   #:selfmod-pending-restart-file
   #:selfmod-restart-ready-file
   #:selfmod-restart-ready-p
   #:selfmod-mark-restart-ready
   #:selfmod-clear-restart-ready
   #:selfmod-auto-restart-enabled-p
   #:selfmod-restart-continuation-file
   #:selfmod-write-restart-continuation
   #:selfmod-read-restart-continuation
   #:selfmod-clear-restart-continuation
   #:selfmod-take-restart-continuation
   #:selfmod-consume-stale-pending-restart
   #:selfmod-boot-reconcile-restart-state
   #:*selfmod-agent-session-id*
   ;; Capability registry
   #:selfmod-register-capability
   #:selfmod-unregister-capability
   #:selfmod-find-capability
   #:selfmod-list-capabilities
   #:selfmod-clear-capabilities
   #:selfmod-capability-snapshot
   #:selfmod-restore-capabilities
   #:selfmod-capability-p
   #:selfmod-capability-id
   #:selfmod-capability-provider
   #:selfmod-capability-type
   #:selfmod-capability-status
   #:selfmod-capability-agent-tools
   #:selfmod-capability-permissions
   #:selfmod-capability-version
   #:selfmod-capability-description
   #:selfmod-register-package-capabilities
   #:selfmod-unregister-package-capabilities
   #:selfmod-package-capabilities
   #:selfmod-add-capability-hook
   #:selfmod-agent-tool-names
   #:selfmod-agent-tool-authorized-p
   #:selfmod-approve-tool
   #:selfmod-tool-approved-p
   #:selfmod-approval-file
   #:selfmod-approvals
   ;; Self model / extension points / provenance
   #:selfmod-extension-points
   #:selfmod-protocol-catalog
   #:selfmod-self-snapshot
   #:selfmod-provenance
   #:selfmod-provenance-text
   ;; Registry state providers (RG1)
   #:selfmod-state-snapshot-error
   #:selfmod-state-snapshot-error-provider-id
   #:selfmod-state-snapshot-error-cause
   #:selfmod-state-provider-p
   #:selfmod-state-provider-id
   #:selfmod-state-provider-owner
   #:selfmod-state-provider-snapshot
   #:selfmod-state-provider-restore
   #:selfmod-register-state-provider
   #:selfmod-unregister-state-provider
   #:selfmod-list-state-providers
   #:selfmod-state-snapshot-p
   #:selfmod-state-snapshot-entries
   #:selfmod-state-snapshot-taken-at
   #:selfmod-state-snapshot-generation
   #:selfmod-snapshot-live-state
   #:selfmod-restore-live-state
   #:selfmod-state-coverage
   ;; Definition snapshots (SE1.6)
   #:selfmod-snapshot-definition
   #:selfmod-restore-definition
   #:selfmod-definition-snapshot-p
   #:selfmod-definition-snapshot-name
   #:selfmod-definition-coverage))
