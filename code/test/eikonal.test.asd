;;;; eikonal.test --- run the project gate from ASDF.
;;;;
;;;; (asdf:test-system "eikonal.editor") and (asdf:test-system "eikonal.test")
;;;; both run dev/check-all.sh --full.  The audits intentionally run in fresh
;;;; SBCL processes (see dev/audits/*.lisp), so this is a thin wrapper, not a
;;;; FiveAM suite re-implemented in the current image.
(defsystem "eikonal.test"
  :license "BSD"
  :description "Run the eikonal gate (74 headless audits; 77 check scripts) from ASDF"
  :depends-on ("eikonal.editor")
  :perform (test-op (operation component)
             (declare (ignore operation component))
             (let* ((here (asdf:system-source-directory "eikonal.test"))
                    (repo (uiop:pathname-parent-directory-pathname
                           (uiop:pathname-parent-directory-pathname here)))
                    (script (merge-pathnames "dev/check-all.sh" repo)))
               (uiop:run-program (list "bash" (namestring script) "--full")
                                 :directory (namestring repo)
                                 :output t
                                 :error-output t))))
