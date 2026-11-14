;;;; harness-eval-batch.lisp --- the EVAL-BATCH tool (LV1 V1)
;;;;
;;;; One approval covers 1-20 live forms and the answer keeps one trimmed result
;;;; per form.  The tool lives here rather than in HARNESS-TOOL-REGISTRATION so
;;;; that file stays under the 800-line budget; it depends on %EDITOR-TOOL and
;;;; %PLATFORM-ARG-VALUE, both loaded before this component.

(in-package #:eikonal.chat.harness)

(defun %eval-batch-tool-text (row)
  "The model-facing text for one EVAL-BATCH result.

The full EVAL-RESULT plist repeats the image and duration for every form; the
batch's own :BATCH already carries them, so each line keeps only the facts a
caller acts on."
  (with-output-to-string (out)
    (let ((*print-circle* t)
          (*print-length* 50)
          (*print-level* 10))
      (format out "~a~%" (getf row :status))
      (prin1 (list :status (getf row :status)
                   :batch (loop for entry in (getf row :batch)
                                collect (list :form (getf entry :form)
                                              :status (getf entry :status)
                                              :printed (getf entry :printed)
                                              :condition (getf entry :condition)
                                              :restarts (getf entry :restarts))))
             out))))

(defun eval-batch-tool ()
  "The EVAL-BATCH tool definition: one approval, 1-20 forms, per-form results."
  (%editor-tool
   "eval-batch"
   (format nil "Evaluate 1-20 forms in this image, in order, under one ~
approval. Returns the overall status and one trimmed result per form ~
(form/status/printed/condition/restarts). Only enabled when the deployment ~
sets EIKONAL_AGENT_RUNTIME_WRITE.")
   (list "forms"
         (list "type" "array" "required" t
               "description" "Forms to evaluate, in order (1-20 strings)."
               "items" (list "type" "string"))
         "package"
         (list "type" "string"
               "description" "Package for reading/evaluating (default CL-USER).")
         "timeout"
         (list "type" "integer"
               "description" "Seconds per form (default 15)."))
   (lambda (args exec)
     (multiple-value-bind (timeout present)
         (%platform-arg-value args "timeout")
       (let ((row (%platform-query
                   :eval-batch
                   (list :forms (%editor-arg args "forms")
                         :package (%editor-arg args "package")
                         :timeout (and present timeout)
                         :approval (live-write-approval-kind exec))
                   exec)))
         (list "text" (%eval-batch-tool-text row)))))))
