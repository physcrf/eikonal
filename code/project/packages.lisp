;;; EIKONAL.PROJECT: the query-side view of the ASDF tree and its files.
;;;
;;; Only COMMON-LISP plus EIKONAL.CONDITIONS (for the error root).  It must stay
;;; loadable in an image with no editor and no CLIM: the editor is a consumer,
;;; not a dependency.  ASDF/UIOP are used fully qualified because they are the
;;; build system this package reads, not a library it links into the core.
(cl:defpackage #:eikonal.project
  (:use #:common-lisp)
  (:export
   ;; Error vocabulary.
   #:project-error
   #:project-error-code
   #:project-error-detail
   ;; Queries (all return plists; plural queries carry :total/:truncated).
   #:project-layer-names
   #:project-systems
   #:project-system
   #:project-file
   #:project-find-definition
   #:project-search
   #:project-dependents
   #:project-closure
   #:project-check
   #:project-query
   ;; Snapshot: committed sexp, generator --write/--check, one-line summary.
   #:project-snapshot
   #:project-snapshot-string
   #:project-snapshot-write
   #:project-snapshot-check
   #:project-line
   ;; Tests/bench hooks.
   #:project-index-rebuild
   #:project-root))
