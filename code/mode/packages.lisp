;;; EIKONAL.MODE：钩子与定义来源（PB1 Phase C 的第二块）。
;;;
;;; 这里先搬 HOOKS/SOURCE；MODE 类与 mode 状态仍在 EIKONAL.BASE，后续再搬。
(cl:defpackage #:eikonal.mode
  (:use #:common-lisp)
  (:export
   #:hook
   #:hook-p
   #:hook-name
   #:hook-documentation
   #:hook-entries
   #:hook-local-entries
   #:hook-functions
   #:define-hook
   #:register-hook
   #:find-hook
   #:all-hooks
   #:add-hook
   #:remove-hook
   #:clear-hook
   #:run-hook
   #:run-hook-for-buffer
   #:before-read-hook
   #:after-read-hook
   #:before-save-hook
   #:after-save-hook
   #:buffer-closed-hook
   #:after-command-hook
   #:definition-source
   #:source-location-p
   #:source-location-string
   ))
