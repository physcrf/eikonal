;;; check-action-space-lists.lisp --- 2026-12-05: action-space allow lists.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-action-space-lists.lisp
;;;
;;; The long-task audit found `editor-present` registered since 2026-11-26 but
;;; absent from every allow list, so `action-space-deny` folded it into the deny
;;; set in every mode: a dead tool.  These assertions pin the lists (and the
;;; five documented counts) so the next merge cannot silently drop a name.
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *probe-failures* 0)

(defun probe-check (name ok &optional detail)
  (format t "~&~:[FAIL~;ok  ~] ~a~@[ — ~a~]~%" ok name detail)
  (unless ok (incf *probe-failures*)))

(defun allowed (mode)
  (eikonal.chat.harness::action-space-allowed-tools mode))

(defun distinct (names)
  (remove-duplicates names :test #'equal))

(let ((counts '((:editor-read . 2)
                (:editor-act . 3)
                (:runtime-read . 13)
                (:runtime-dev . 21)
                (:runtime-dev-lite . 7))))
  (dolist (entry counts)
    (let* ((mode (car entry))
           (expected (cdr entry))
           (names (allowed mode)))
      (probe-check mode
                   (and (= (length names) expected)
                        (= (length (distinct names)) expected))
                   (format nil "expected ~d, got ~d (~d distinct): ~s"
                           expected (length names) (length (distinct names))
                           names))))
  ;; editor-present must be visible everywhere (it only presents chat blocks).
  (dolist (mode '(:editor-read :editor-act :runtime-read :runtime-dev
                  :runtime-dev-lite))
    (probe-check (list mode :editor-present)
                 (member "editor-present" (allowed mode) :test #'equal)
                 (format nil "~s" (allowed mode))))
  ;; lite stays a subset of the full dev surface.
  (let ((lite (allowed :runtime-dev-lite))
        (full (allowed :runtime-dev)))
    (probe-check :lite-subset-of-runtime-dev
                 (every (lambda (name) (member name full :test #'equal)) lite)
                 (format nil "lite=~s" lite))))

(format t "~&@@@ ACTION-SPACE-LISTS ~:[FAILED (~d)~;OK~]~%"
        (zerop *probe-failures*) *probe-failures*)
(uiop:quit (if (zerop *probe-failures*) 0 1))
