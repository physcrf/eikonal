;;; The command table DOCUMENT-EDITOR uses, exposed as a function so a package
;;; can build a transient child table (math's formula editor) without guessing
;;; at the table's symbol or re-binding every document key.
(cl:in-package #:eikonal.editor.surface)

(defun document-editor-command-table ()
  "The command table DOCUMENT-EDITOR uses, or NIL when it is not loaded yet.

A package that wants a transient table for an object inside a document surface
inherits this one instead of guessing at its name or re-binding every document
key.  NIL lets the caller fall back to GLOBAL-TABLE when the editor core is not
present (headless package tests)."
  (eikonal.clim:find-command-table 'document-editor :errorp nil))

