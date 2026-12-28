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

(defun %command-table-raw-menu-keystrokes (table)
  "All menu items reachable from TABLE, paired with their current keystroke.

Includes nested :menu sub-tables so a keystroke removed from an existing item
can be put back.  The item objects are saved by identity."
  (let ((items '()))
    (labels ((walk-table (command-table)
               (dolist (item (slot-value command-table
                                         'eikonal.clim.internals::menu))
                 (when (typep item 'eikonal.clim.internals::%menu-item)
                   (push (cons item
                               (eikonal.clim.internals::command-menu-item-keystroke item))
                         items))
                 (when (and (eq (eikonal.clim:command-menu-item-type item)
                                :menu)
                            (typep (eikonal.clim:command-menu-item-value item)
                                   'eikonal.clim:command-table))
                   (walk-table
                    (eikonal.clim:command-menu-item-value item))))))
      (walk-table table))
    items))

(defun %command-table-state (table)
  (list :table table
        :commands
        (%command-state-hash-alist
         (slot-value table 'eikonal.clim.internals::commands))
        :command-line-names
        (%command-state-hash-alist
         (slot-value table 'eikonal.clim.internals::command-line-names))
        :menu (copy-list (slot-value table 'eikonal.clim.internals::menu))
        :inherit-from
        (copy-list (slot-value table 'eikonal.clim.internals::inherit-from))
        :inherit-menu
        (slot-value table 'eikonal.clim.internals::inherit-menu)
        :keystrokes (%command-table-raw-menu-keystrokes table)))

(defun %command-registry-snapshot ()
  (list
   :sources (%command-state-hash-alist *command-sources*)
   :visibility (%command-state-hash-alist *command-visibility*)
   :metadata (%command-state-hash-alist *command-metadata*)
   :tables
   (%command-state-hash-alist eikonal.clim.internals::*command-tables*)
   :table-states
   (loop for table being the hash-values of
         eikonal.clim.internals::*command-tables*
         when (typep table 'eikonal.clim:standard-command-table)
           collect (%command-table-state table))))

(defun %command-registry-restore (state)
  (%command-state-refill-hash *command-sources* (getf state :sources))
  (%command-state-refill-hash *command-visibility* (getf state :visibility))
  (%command-state-refill-hash *command-metadata* (getf state :metadata))
  (%command-state-refill-hash eikonal.clim.internals::*command-tables*
                              (getf state :tables))
  (dolist (saved (getf state :table-states))
    (let* ((table (getf saved :table))
           (commands
             (slot-value table 'eikonal.clim.internals::commands))
           (command-line-names
             (slot-value table 'eikonal.clim.internals::command-line-names)))
      (%command-state-refill-hash commands (getf saved :commands))
      (%command-state-refill-hash command-line-names
                                  (getf saved :command-line-names))
      (setf (slot-value table 'eikonal.clim.internals::menu)
            (getf saved :menu)
            (slot-value table 'eikonal.clim.internals::inherit-from)
            (getf saved :inherit-from)
            (slot-value table 'eikonal.clim.internals::inherit-menu)
            (getf saved :inherit-menu))
      (dolist (pair (getf saved :keystrokes))
        (handler-case
            (setf (eikonal.clim.internals::command-menu-item-keystroke (car pair))
                  (cdr pair))
          (error () nil)))))
  (handler-case
      (eikonal.clim.internals::invalidate-translator-caches)
    (error () nil))
  (values))

(eval-when (:load-toplevel :execute)
  (eikonal.selfmod:selfmod-register-state-provider
   :command-registry
   :owner "eikonal.editor.base"
   :snapshot #'%command-registry-snapshot
   :restore #'%command-registry-restore))
