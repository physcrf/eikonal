;;; command-state.lisp --- command/keybinding registry provider (RG1).
;;;
;;; Captures the command metadata/source/visibility tables and every live CLIM
;;; command table (commands, command-line names, menus/keystrokes and
;;; inheritance links).  This is table state, not an unload: definitions of
;;; already-compiled callers, open buffers and ASDF systems are outside RG1.

(cl:in-package #:eikonal.editor.base)

(defun %command-state-hash-alist (table)
  (loop for key being the hash-keys of table using (hash-value value)
        collect (cons key (copy-tree value))))

(defun %command-state-refill-hash (table alist)
  (clrhash table)
  (dolist (pair alist)
    (setf (gethash (car pair) table) (cdr pair)))
  (values))

(defun %command-registry-snapshot ()
  (list
   :sources (%command-state-hash-alist *command-sources*)
   :visibility (%command-state-hash-alist *command-visibility*)
   :metadata (%command-state-hash-alist *command-metadata*)
   ;; CLIM owns the registry slots and menu-item classes; the public snapshot
   ;; covers *command-tables* plus every table's command/name/menu/inherit/
   ;; keystroke state (including tables reachable only through submenus).
   :command-tables (eikonal.clim:snapshot-command-tables)))

(defun %command-registry-restore (state)
  (%command-state-refill-hash *command-sources* (getf state :sources))
  (%command-state-refill-hash *command-visibility* (getf state :visibility))
  (%command-state-refill-hash *command-metadata* (getf state :metadata))
  (eikonal.clim:restore-command-tables (getf state :command-tables))
  (values))

(eval-when (:load-toplevel :execute)
  (eikonal.selfmod:selfmod-register-state-provider
   :command-registry
   :owner "eikonal.editor.base"
   :snapshot #'%command-registry-snapshot
   :restore #'%command-registry-restore))
