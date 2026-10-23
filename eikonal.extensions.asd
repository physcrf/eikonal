;;;; Extensions
;;;;
;;;; The core editor (EIKONAL.EDITOR) is language-neutral: it ships the
;;;; fundamental view and the generic editing command tables, and it depends on
;;;; no syntax analyzer.  Everything language-specific is an extension.
;;;;
;;;; An extension now has two halves:
;;;;
;;;;   1. its own ASDF system, somewhere under CODE/, that brings its own view,
;;;;      mode, object classes or file-type associations along;
;;;;   2. a manifest file, EIKONAL-PLUGIN.SEXP, inside the plugin directory:
;;;;      name, version, api version, systems, modes, file types, hooks.
;;;;
;;;; The manifest is what M-x / the audit can enumerate; loading still goes
;;;; through ASDF.  A system that is not declared here is still buildable on its
;;;; own: (asdf:load-system "my-extension").  A declared extension can be loaded
;;;; on demand with (eikonal.extensions:load-plugin "math") — or all at once
;;;; with LOAD-DEFAULT-EXTENSIONS.
;;;;
;;;; The default list is deliberately EMPTY: MATH and RICH-TEXT are display
;;;; support that only some users want, so they are discovered but not loaded
;;;; unless asked for.
;;;;
;;;;   (asdf:load-system "eikonal.editor")        ; the core editor
;;;;   (asdf:load-system "eikonal.extensions")  ; discovery + loader
;;;;   (eikonal.extensions:load-plugin "math")
;;;;   (eikonal.editor.base:eikonal)

(defsystem "eikonal.extensions"
  :description "Plugin manifest, discovery and on-demand loader for eikonal"
  :depends-on ("eikonal.base"
               ;; The loader is the only place that talks to ASDF; the base
               ;; registry stays a pure data structure.
               "asdf")
  :serial t
  :components ((:file "code/plugin-manager/packages")
               (:file "code/plugin-manager/manifest")
               (:file "code/plugin-manager/registry")))
