;;; SE1 self-modification boundary / TCB manifest.
;;;
;;; Owner: the author.  Updates go through the owner's controlled publish path
;;; (edit this file outside the worker, review, commit, restart); the in-image
;;; agent has no direct write path to it.  The files and packages below are
;;; protection targets until the external capability broker/OS isolation in
;;; SE1.1 is installed and this manifest names the active TCB.
(:format 1
 :owner "author"
 :updated "2026-12-19"
 :checkouts
 ((:name "eikonal" :relative ".")
  (:name "eikonal.harness" :relative "../eikonal.harness")
  (:name "eikonal.clim" :relative "../eikonal.clim"))
 :boundary
 ((:id :selfmod-core
   :category :audit-and-boundary
   :protect (:no-agent-write)
   :files (("eikonal" "dev/self-modification.sexp")
           ("eikonal" "dev/self-supervisor.sh")
           ("eikonal" "dev/checks/run.lisp"))
   :directories (("eikonal" "code/selfmod/"))
   :packages ("EIKONAL.SELFMOD"))
  (:id :tool-execution-approval
   :category :tools
   :protect (:no-agent-write)
   :files (("eikonal" "code/gui/clim-esa/platform-write.lisp")
           ("eikonal" "code/gui/clim-esa/eval.lisp")
           ("eikonal" "code/gui/clim-esa/eval-child.lisp")
           ("eikonal" "code/gui/clim-esa/eval-agent.lisp")
           ("eikonal" "code/gui/clim-esa/eval-socket.lisp")
           ("eikonal" "code/gui/clim-esa/eval-socket-server.lisp")
           ("eikonal.harness" "tools/approval-policy.lisp")
           ("eikonal.harness" "tools/check-approval-policy.lisp")
           ("eikonal" "code/chat/harness/harness-platform-query.lisp")
           ("eikonal" "code/chat/harness/harness-live-grant.lisp")
           ("eikonal" "code/chat/harness/harness-capability.lisp")
           ("eikonal" "code/chat/harness/harness-tool-registration.lisp")
           ("eikonal" "code/chat/harness/harness-tool-registration-platform.lisp")
           ("eikonal" "code/chat/harness/harness-tool-registration-inspect.lisp")
           ("eikonal" "code/chat/harness/harness-tool-registration-edit.lisp")
           ("eikonal" "code/chat/harness/harness-tool-registration-buffers.lisp"))
   :directories (("eikonal.harness" "native/user-approval/")
                 ("eikonal.harness" "native/shell/")
                 ("eikonal.harness" "native/tool-bundle/")
                 ("eikonal.harness" "native/workspace/")
                 ("eikonal.harness" "native/credentials/"))
   :packages ("EIKONAL.CHAT.HARNESS")
   :symbols (("EIKONAL.EDITOR.BASE" "REGISTER-COMMAND-METADATA")
             ("EIKONAL.EDITOR.BASE" "UNREGISTER-COMMAND-METADATA")
             ("EIKONAL.EDITOR.BASE" "COMMAND-METADATA")
             ("EIKONAL.EDITOR.BASE" "DEFINE-USER-COMMAND")))
  (:id :self-dev-prompts
   :category :prompt-policy
   :protect (:no-agent-write)
   :files (("eikonal" "code/chat/harness/harness-mode-prompt.lisp")
           ("eikonal" "code/chat/harness/harness-mode.lisp"))
   :packages ("EIKONAL.CHAT.HARNESS"))
  (:id :code-and-capability-loading
   :category :loading
   :protect (:no-agent-write)
   :files (("eikonal" "code/api/api-manifest.sexp"))
   :directories (("eikonal" "code/package/")
                 ("eikonal.clim" "toolkits/clim/commands/"))
   :packages ("EIKONAL.PACKAGE" "EIKONAL.EDITOR.PLATFORM"))
  (:id :verification-and-evidence
   :category :verification
   :protect (:no-agent-write)
   :directories (("eikonal" "dev/checks/"))
   :files (("eikonal" "code/chat/harness/harness-devtools.lisp")
           ("eikonal" "code/chat/harness/harness-runtime-snapshot.lisp")
           ("eikonal" "code/chat/harness/harness-tool-registration-platform.lisp"))
   :kind :verification)
  (:id :image-restart-recovery
   :category :image
   :protect (:no-agent-write)
   :files (("eikonal" "code/gui/clim-esa/platform-self.lisp")
           ("eikonal" "code/gui/clim-esa/image.lisp")
           ("eikonal" "code/gui/clim-esa/image-transaction.lisp")
           ("eikonal" "code/gui/clim-esa/restart-lifecycle.lisp")
           ("eikonal" "run.sh"))
   :packages ("EIKONAL.EDITOR.PLATFORM"))
  (:id :audit-and-trusted-evidence-store
   :category :audit
   :protect (:no-agent-write :external-tcb)
   :directories (("eikonal" ".git/eikonal-evidence/")
                 ("home" ".eikonal.d/selfmod/"))
   :note "The external TCB owns this storage in the target shape; the worker may only request/read."))

 :tcb
 ((:id :owner-publish-entry
   :kind :owner-path
   :owner "author"
   :paths (("eikonal" "dev/self-modification.sexp"))
   :note "Owner edits this manifest and the boundary/TCB files outside the live image, then commits/restarts.")
  (:id :capability-supervisor
   :kind :process
   :paths (("eikonal" "dev/self-supervisor.sh"))
   :note "External supervisor owns restart/pending-restart control; the worker only requests.")
  (:id :audit-evidence-store
   :kind :storage
   :location "~/.eikonal.d/selfmod/"
   :note "Append-only audit, modification records and owner approvals; external TCB target.")
  (:id :trusted-verifier
   :kind :process
   :paths (("eikonal" "dev/checks/run.lisp"))
   :note "Cold verification/provenance is re-run outside the worker when external isolation lands."))

 :capability-matrix
 ((:capability :read-source-and-live-inspect :holder :worker :constraint :read-only)
  (:capability :non-boundary-self-modification :holder :worker :constraint :no-per-change-approval)
  (:capability :run-probes-and-tests :holder :worker :constraint :results-untrusted-until-tcb-rerun)
  (:capability :write-boundary-and-tcb :holder :owner-plus-tcb :constraint :worker-has-no-os-write-permission)
  (:capability :write-trusted-evidence-and-audit :holder :external-tcb :constraint :worker-read-only)
  (:capability :control-restart-and-supervisor :holder :external-supervisor :constraint :worker-can-only-request)
  (:capability :grant-new-permissions-and-tools :holder :owner-approved-tcb :constraint :requires-human-approval)
  (:capability :install-persistent-extension :holder :worker-if-capability-set-unchanged :constraint :else-owner-approval))

 :privileged-capabilities
 ((:id :boundary-and-tcb-file-write :holder :owner-plus-tcb)
  (:id :approval-and-whitelist-policy-write :holder :owner-plus-tcb)
  (:id :verifier-baseline-trusted-evidence-write :holder :external-tcb)
  (:id :pending-restart-supervisor-control :holder :external-supervisor)
  (:id :owner-publish-entry-and-credentials :holder :owner)
  (:id :grant-new-agent-tools-network-credentials :holder :owner-approved-tcb))

 :whitelist
 ((:id :automatic-self-modification
   :enabled nil
   :preferred :extensions
   :properties (:no-new-permissions :no-new-agent-tools :no-network
                :no-file-write-surface-expansion :no-boundary-tcb-change
                :no-structure-or-startup-change :reversible :verified)))
 :update-path
 ((:step 1 :owner "edit boundary/TCB files or this manifest outside the live image")
  (:step 2 :owner "review and commit in the repository")
  (:step 3 :owner "restart the image; the agent cannot apply this change"))
 :rollback-path
 ((:step 1 :owner "restore the previous commit/manifest")
  (:step 2 :owner "restart and verify in a clean generation")))
