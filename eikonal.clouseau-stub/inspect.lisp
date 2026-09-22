(cl:in-package #:eikonal.clouseau)

(defun inspect (object &key &allow-other-keys)
  "Report OBJECT to *TRACE-OUTPUT*.

This local McCLIM fork is trimmed and ships no inspector at all (upstream
Clouseau lives in Apps/Clouseau and does not compile against it), so this
stand-in gives Second-Climacs' debug commands something useful to do: it
prints the class and the printed representation of the object.  The keyword
arguments accepted by the real Clouseau (NEW-PROCESS and friends) are
accepted and ignored, so callers need no changes."
  (let ((*print-circle* t)
        (*print-lines* 40)
        (*print-level* 20))
    (format *trace-output*
            "~&~%;;; eikonal.clouseau:inspect (stub)~%;;; class: ~s~%;;; value: ~s~%"
            (class-of object)
            object)
    (finish-output *trace-output*)
    object))
