;;; eikonal.display --- pure display functions and registered slots.
(cl:in-package #:cl-user)

(defpackage #:eikonal.display
  (:use #:common-lisp)
  (:export
   ;; Conditions
   #:display-error #:display-error-message
   #:display-syntax-error #:display-unknown-function
   #:display-type-error #:display-budget-exceeded
   #:display-format-error #:display-helper-error #:display-slot-error
   #:display-budget-exceeded-limit
   ;; Budgets and execution
   #:display-budget #:make-display-budget
   #:display-budget-max-steps #:display-budget-max-depth
   #:display-budget-max-string-length #:display-budget-max-nodes
   #:display-environment #:make-display-environment
   #:display-eval #:display-call #:display-call-form #:display-format
   #:display-pure-value-p
   ;; System pure helpers
   #:display-helper #:display-helper-name #:display-helper-owner
   #:register-display-helper #:find-display-helper
   #:unregister-display-helper
   ;; Pure object constructor registry
   #:display-object-constructor #:display-object-constructor-name
   #:register-display-object-constructor
   #:find-display-object-constructor
   #:unregister-display-object-constructor
   ;; Displayable block-kind registry
   #:display-block-kind #:display-block-kind-name
   #:register-display-block-kind #:find-display-block-kind
   #:unregister-display-block-kind
   ;; Generated document-value output validation
   #:display-output-valid-p
   ;; Slots
   #:display-slot #:display-slot-field
   #:make-display-slot-field
   #:display-snapshot #:display-snapshot-p #:display-snapshot-plist
   #:make-display-snapshot
   #:display-slot-field-name #:display-slot-field-type
   #:display-slot-field-revision
   #:display-slot-name #:display-slot-owner
   #:display-slot-contract-version #:display-slot-context-schema
   #:display-slot-output-type #:display-slot-default
   #:display-slot-input-revisions #:display-slot-cache-dependencies
   #:register-display-slot #:find-display-slot
   #:unregister-display-slot #:list-display-slots))
