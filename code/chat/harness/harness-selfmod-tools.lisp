;;; HARNESS-SELFMOD-TOOLS --- SE1.4 capability -> harness tool bridge.
;;;
;;; A package capability may declare :AGENT-TOOLS plus a :FUNCTION designator in
;;; its raw manifest plist.  This file registers a harness tool definition for
;;; each such declaration, gated by:
;;;   * the owner approval file (SELFMOD-TOOL-APPROVED-P), and
;;;   * the self-development action spaces only (:runtime-dev,
;;;     :runtime-dev-lite, :standard, :repair).
;;; Package load/unload events re-sync the registrations; the disposer returned
;;; by tool-runtime-register removes a tool from the live registry on unload.

(cl:in-package #:eikonal.chat.harness)

(defvar *selfmod-tool-bridge-lock*
  (bt:make-lock "eikonal selfmod tool bridge"))

(defvar *selfmod-tool-contexts* (make-hash-table :test #'eq)
  "ctx -> (registry . name->disposer) for active harness trees.")

(defvar *selfmod-capability-hook-installed* nil
  "The selfmod capability hook is process-global and installed once.")

(defun %selfmod-call-in-package (package-name symbol-name &rest args)
  (let* ((package (find-package package-name))
         (symbol (and package
                      (find-symbol (string-upcase symbol-name) package))))
    (when (and symbol (fboundp symbol))
      (apply (symbol-function symbol) args))))

(defun %selfmod-tool-register (registry ctx definition when)
  (let* ((package (find-package "EIKONAL.HARNESS.NATIVE.TOOLS"))
         (symbol (and package (find-symbol "TOOL-RUNTIME-REGISTER" package))))
    (unless (and symbol (fboundp symbol))
      (error "CAPABILITY_TOOL_BRIDGE: harness tool runtime is not loaded"))
    (funcall (symbol-function symbol)
             registry ctx definition (list :when when))))

(defun %selfmod-tool-get (registry name)
  (let* ((package (find-package "EIKONAL.HARNESS.NATIVE.TOOLS"))
         (symbol (and package (find-symbol "TOOL-RUNTIME-GET" package))))
    (when (and symbol (fboundp symbol))
      (funcall (symbol-function symbol) registry name))))

(defun %selfmod-resolve-function (designator)
  "Resolve a package:name designator to a callable function, or NIL."
  (cond
    ((functionp designator) designator)
    ((symbolp designator) (and (fboundp designator) (symbol-function designator)))
    ((stringp designator)
     (let* ((raw (string-upcase (string-trim " " designator)))
            (colon (position #\: raw :from-end t)))
       (if colon
           (let* ((package-name (subseq raw 0 colon))
                  (symbol-name (subseq raw (1+ colon)))
                  (package (find-package package-name))
                  (symbol (and package (find-symbol symbol-name package))))
             (and symbol (fboundp symbol) (symbol-function symbol)))
           (let* ((package (find-package "CL-USER"))
                  (symbol (and package (find-symbol raw package))))
             (and symbol (fboundp symbol) (symbol-function symbol))))))
    (t nil)))

(defun %selfmod-capability-tool-visible-p (name)
  "Owner approval + a self-development action space decides visibility."
  (lambda (context)
    (let ((agent (getf context :agent)))
      (and agent
           (member (agent-action-space-mode agent)
                   '(:runtime-dev :runtime-dev-lite :standard :repair)
                   :test #'eq)
           (eikonal.selfmod:selfmod-agent-tool-authorized-p name)))))

(defun %selfmod-capability-tool-definition (name capability spec)
  "Harness definition for capability tool NAME, or NIL without a function."
  (let ((function-name (getf spec :function)))
    (when (and function-name (%selfmod-resolve-function function-name))
      (let ((description
              (or (getf spec :description) (getf capability :description)
                  (format nil "Agent tool ~a from capability ~a"
                          name (getf capability :id))))
            (parameters (or (getf spec :parameters)
                            eikonal.harness.util.json:+empty-object+))
            (pass-arguments (getf spec :pass-arguments)))
        (%editor-tool
         (string name)
         description
         parameters
         (lambda (args exec)
           (declare (ignore exec))
           (let ((function (%selfmod-resolve-function function-name)))
             (unless function
               (error "CAPABILITY_TOOL_UNAVAILABLE: ~a is no longer defined." function-name))
             (let ((value (if pass-arguments
                              (funcall function args)
                              (funcall function))))
               (list "text"
                     (cond
                       ((and (listp value) (stringp (first value))) value)
                       ((stringp value) value)
                       (t (format nil "~s" value))))))))))))

(defun %selfmod-desired-capability-tools ()
  "name -> (capability spec) for every declared agent tool with a :function."
  (let ((desired (make-hash-table :test #'equal)))
    (dolist (capability (eikonal.selfmod:selfmod-list-capabilities))
      (let* ((spec (getf capability :spec))
             (function (and spec (getf spec :function))))
        (when function
          (dolist (name (getf capability :agent-tools))
            (setf (gethash (string name) desired)
                  (list capability spec))))))
    desired))

(defun %selfmod-sync-capability-tools (&optional (action nil) (package nil))
  "Reconcile harness tool registrations with the capability registry."
  (declare (ignore action package))
  (bt:with-lock-held (*selfmod-tool-bridge-lock*)
    (let ((desired (%selfmod-desired-capability-tools)))
      (maphash
       (lambda (ctx entry)
         (let* ((registry (car entry))
                (table (cdr entry))
                (remove '()))
           (maphash (lambda (name disposer)
                      (declare (ignore disposer))
                      (unless (gethash name desired)
                        (push name remove)))
                    table)
           (dolist (name remove)
             (let ((disposer (gethash name table)))
               (when (functionp disposer)
                 ; swallow-ok: 同步能力工具时清理旧 disposer
                 (ignore-errors (funcall disposer)))
               (remhash name table)))
           (maphash
            (lambda (name info)
              (unless (gethash name table)
                (destructuring-bind (capability spec) info
                  (let ((definition
                          (%selfmod-capability-tool-definition
                           name capability spec)))
                    (when definition
                      (if (%selfmod-tool-get registry name)
                          (warn "能力工具 ~a 与已注册工具同名；跳过注册" name)
                          (let ((disposer
                                  (%selfmod-tool-register
                                   registry ctx definition
                                   (%selfmod-capability-tool-visible-p name))))
                            (setf (gethash name table) disposer)
                            (eikonal.selfmod:selfmod-record-audit
                             (list :kind :capability-tool-register
                                   :initiator :agent :operation :tool-register
                                   :target name
                                   :entry (getf capability :id)
                                   :outcome :registered)))))))))
            desired)))
       *selfmod-tool-contexts*)))
  t)

(defun %selfmod-install-tool-bridge (ctx registry)
  "Attach CTX/REGISTRY to the capability bridge and sync current packages.

Called from %INSTALL-EDITOR-TOOLS after the built-in platform tools are
registered.  Package loads/unloads after that arrive through the selfmod hook.
"
  (when (and ctx registry)
    (bt:with-lock-held (*selfmod-tool-bridge-lock*)
      (unless (gethash ctx *selfmod-tool-contexts*)
        (setf (gethash ctx *selfmod-tool-contexts*)
              (cons registry (make-hash-table :test #'equal)))))
    (unless *selfmod-capability-hook-installed*
      (setf *selfmod-capability-hook-installed* t)
      (eikonal.selfmod:selfmod-add-capability-hook
       #'%selfmod-sync-capability-tools))
    (%selfmod-sync-capability-tools))
  t)
