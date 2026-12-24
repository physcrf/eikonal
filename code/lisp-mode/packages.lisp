;;; Package for the core-shipped host Common Lisp major mode.
(cl:defpackage #:eikonal.lisp-mode
  (:use #:common-lisp)
  (:local-nicknames
   (#:base #:eikonal.base)
   (#:edit #:eikonal.text.editing)
   (#:doc  #:eikonal.document)
   (#:theme #:eikonal.theme))
  (:export
   #:lisp-mode
   #:read-buffer-form
   #:buffer-package-from-text
   #:refresh-buffer-package
   #:source-form-index
   #:definition-name
   #:definition-operator-p
   #:%skip-trivia
   #:%skip-block-comment
   #:font-lock-buffer
   #:colorize-code-block-node
   ;; PAREDIT-MODE (AI Lisp edit policy; STRUCTURE.LISP + PAREDIT.LISP).
   #:paredit-mode
   #:paredit-unbalanced
   #:paredit-unbalanced-code
   #:paredit-unbalanced-report
   #:paredit-unbalanced-before-report
   #:paredit-unbalanced-operation
   #:paredit-unbalanced-label
   #:paredit-status
   #:delimiter-report
   #:delimiter-report-kind
   #:delimiter-report-offset
   #:delimiter-report-line
   #:delimiter-report-column
   #:delimiter-report-count
   #:delimiter-report-message
   #:lisp-delimiter-scan
   #:validate-lisp-edit-for-tool
   #:validate-lisp-form-for-tool))
