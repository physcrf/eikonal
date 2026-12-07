;;; EIKONAL.PAGE / EIKONAL.PLACEHOLDER 的包定义（PB1 Phase C）。
;;;
;;; 页面对象、页头、白名单/解释器、缺包空壳都归 page 系统；base 依赖它并
;;; re-export 自己的旧符号。
(cl:in-package #:common-lisp-user)
;;; package creates a temporary empty package, the reader retries, and the
;;; stub is deleted once the form has been read.  The observable placeholder is
;;; a PLACEHOLDER-OBJECT (see EIKONAL.DOCUMENT), not a reader trick.
(cl:defpackage #:eikonal.placeholder
  (:use #:common-lisp)
  (:export
   #:*stub-packages*
   #:placeholder-package-p
   #:ensure-placeholder-package
   #:call-with-placeholder-packages
   #:read-form-with-placeholders
   #:make-placeholder))
;;; EIKONAL.PAGE: the page vocabulary -- header, operator whitelist and the
;;; non-EVAL form interpreter.  It is its own package so the core's 415 base
;;; exports do not grow; packages register constructors with
;;; DEFINE-PAGE-OPERATOR at load time.
(cl:defpackage #:eikonal.page
  (:use #:common-lisp)
  (:local-nicknames
   (#:doc #:eikonal.document))
  (:import-from #:eikonal.conditions
                #:eikonal.error)
  (:export
   ;; Page object
   #:document
   #:make-document-page
   #:document-elements
   #:document-read-only-p
   #:document-use
   #:document-fields
   #:document-definitions
   #:document-pagedata
   ;; Header
   #:+page-format-version+
   #:page-header
   #:make-page-header
   #:page-header-version
   #:page-header-requires
   #:page-header-use
   #:page-header-read-only-p
   #:page-header-fields
   #:page-header-field
   #:page-header-body-start
   #:read-page-header
   #:read-page-header-from-string
   #:write-page-header
   ;; PF1.1: the first form is (preamble ...)
   #:preamble
   #:definitions
   #:pagedata
   #:definition
   #:data-ref
   #:page-preamble
   #:page-preamble-missing
   #:page-preamble-version
   #:page-preamble-requires
   #:page-preamble-read-only-p
   #:page-preamble-fields
   #:page-preamble-field
   #:read-page-preamble
   #:write-page-preamble
   #:write-page-pagedata
   ;; PF1.3: definitions and (definition NAME)
   #:page-definition-missing
   #:page-definition-missing-name
   #:page-definition-conflict
   #:page-definition-conflict-name
   #:eval-page-definitions
   #:copy-page-definition-value
   #:*page-definitions*
   ;; PF1.2: pagedata payloads and (data-ref NAME)
   #:page-data-missing
   #:page-data-missing-name
   #:base64-decode
   #:base64-encode
   #:eval-page-pagedata
   #:page-payload-reference
   #:*page-pagedata*
   #:*page-payload-collector*
   #:page-provider-declared-p
   ;; MC1d: page package / controlled import
   #:page-import-conflict
   #:page-import-conflict-name
   #:page-import-conflict-packages
   #:page-import-conflict-symbols
   #:find-page-provider-package
   #:make-page-package
   #:page-package-for-header
   #:*page-packages*
   ;; PF1.0: namespace = the declared providers' operator whitelist
   #:page-operator-conflict
   #:page-operator-conflict-name
   #:page-operator-conflict-providers
   #:page-operator-conflict-symbols
   #:make-page-namespace
   #:import-page-namespace-providers
   #:page-namespace-for-header
   ;; Whitelist and interpreter
   #:*page-strict*
   #:*page-requires*
   #:define-page-operator
   #:define-page-function
   #:page-operator-p
   #:page-operator-provider
   #:page-operator-entry
   #:eval-page-form
   #:eval-page-elements
   #:collect-page-providers
   #:page-form-providers
   #:page-form-source
   ;; Conditions
   #:page-error
   #:page-form-error
   #:page-form-error-form
   #:page-header-error
   #:page-header-missing
   #:page-version-unsupported
   #:page-version-unsupported-version
   #:page-provider-not-declared
   #:page-provider-not-declared-provider
   #:page-provider-not-declared-operator
   #:page-provider-not-declared-form
   #:page-operator-not-allowed
   #:page-operator-not-allowed-operator
   #:page-operator-not-allowed-form
   #:page-operator-not-registered
   #:page-operator-not-registered-operator
   #:too-many-placeholders
   #:*page-current-provider*
   #:*page-operators*
   #:block-page-element-p
   #:document-accepts-page-elements-p
   #:document-block-capable-p
   #:document-block-child-elements
   #:document-decoration-object
   #:document-decoration-presentation-p
   #:document-form
   #:document-form-equal
   #:document-from-page
   #:document-node-from-page-element
   #:document-node-page-elements
   #:document-nodes-from-page-elements
   #:document-of-buffer
   #:document-page-elements
   #:document-page-form
   #:document-page-incompatible
   #:document-page-incompatible-document
   #:document-page-incompatible-elements
   #:document-plain-value-p
   #:document-self-evaluating-p
   #:document-value-form
   #:element-form
   #:write-page-form
   #:ensure-document-accepts-page-elements
   #:fragment-document-elements
   #:literal-form
   #:literal-form-source
   #:make-block-page
   #:block-page
   #:make-literal-form
   #:page-elements-with-blocks-p
   #:text-run-elements
   #:too-many-placeholders-count
   ))
