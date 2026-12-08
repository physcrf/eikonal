;;; appearance/packages.lisp — 命名 face 与外观协议的包定义。
(cl:defpackage #:eikonal.appearance
  (:use #:common-lisp)
  (:import-from #:eikonal.conditions
                #:eikonal-user-error)
  (:export
   #:defsetting
   #:setting-name
   #:setting-default
   #:setting-type
   #:setting-scope
   #:setting-doc
   #:find-setting
   #:app-value
   #:app-value-resolved
   #:resolve-app-spec
   #:set-setting
   #:set-theme-appearance
   #:theme-appearance-values
   #:*theme-appearance-values*
   #:setting-value
   #:apply-appearance
   #:appearance-stamp
   #:appearance-snapshot
   #:with-appearance
   #:*appearance-overrides*
   #:*appearance-read-environment*
   #:*appearance-problems*
   #:*appearance-apply-hook*
   #:appearance-value-invalid
   #:appearance-value-invalid-setting
   #:appearance-value-invalid-value
   #:appearance-value-invalid-expected
   #:describe-appearance))
