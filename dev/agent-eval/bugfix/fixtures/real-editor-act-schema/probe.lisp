;;; check-editor-act-schema.lisp --- the merged editor-act schema only requires op.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-editor-act-schema.lisp
;;;
;;; Regression: editor-act appends editor-finish's parameters to its union schema.
;;; Those fields are required for verify-run, but editor-finish used to mark them
;;; "required" in the shared list, so every edit/snapshot/input call was refused
;;; for missing bug/kind/probe_* (2026-12-15 document eval).  The merged schema
;;; keeps the fields visible but only op is required; the wrapped tool still
;;; enforces its own required fields when verify-run is selected.
(cl:in-package #:cl-user)
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))

(defun required-fields (spec)
  (loop for (name value) on spec by #'cddr
        when (loop for (key item) on value by #'cddr
                   thereis (and (stringp key) (string-equal key "required")))
          collect name))

(defun spec-has-field-p (spec field)
  (loop for tail on spec by #'cddr
        thereis (and (stringp (car tail)) (string-equal (car tail) field))))

(let* ((spec eikonal.chat.harness::+editor-act-parameter-spec+)
       (required (required-fields spec))
       (finish-fields '("bug" "kind" "level" "reproduced" "before" "after"
                        "probe_name" "probe_parent" "probe_head"))
       (missing (remove-if (lambda (field) (spec-has-field-p spec field))
                           finish-fields)))
  (format t "~&@@@ required=~s missing=~s~%" required missing)
  (if (and (equal required '("op")) (null missing))
      (progn (format t "~&@@@ EDITOR-ACT-SCHEMA-OK~%") (uiop:quit 0))
      (progn (format t "~&@@@ EDITOR-ACT-SCHEMA-FAILED~%") (uiop:quit 1))))
