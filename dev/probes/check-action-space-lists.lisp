;;; check-action-space-lists.lisp --- 2026-12-05: action-space allow lists.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-action-space-lists.lisp
;;;
;;; The long-task audit found `editor-present` registered since 2026-11-26 but
;;; absent from every allow list, so `action-space-deny` folded it into the deny
;;; set in every mode: a dead tool.  These assertions pin the lists (and each
;;; mode's documented count) so the next merge cannot silently drop a name.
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

(defun sorted (names)
  (sort (copy-list names) #'string<))

(let* ((editor-read (allowed :editor-read))
       (editor-act (allowed :editor-act))
       (runtime-read (allowed :runtime-read))
       (runtime-dev (allowed :runtime-dev))
       (lite (allowed :runtime-dev-lite))
       (standard (allowed :standard))
       (repair (allowed :repair))
       (document (allowed :document))
       (modes (list (cons :editor-read editor-read)
                    (cons :editor-act editor-act)
                    (cons :runtime-read runtime-read)
                    (cons :standard standard)
                    (cons :runtime-dev runtime-dev)
                    (cons :runtime-dev-lite lite)
                    (cons :repair repair)
                    (cons :document document))))
  ;; No mode repeats a name.  The count is whatever the mode table says --
  ;; do not hand-copy it here again.
  (dolist (entry modes)
    (probe-check (list (car entry) :distinct)
                 (= (length (cdr entry)) (length (distinct (cdr entry))))
                 (format nil "~d names (~d distinct)"
                         (length (cdr entry)) (length (distinct (cdr entry))))))
  ;; The allowed set must equal its declared composition, so a stale
  ;; hand-written "21" cannot drift from harness-mode.lisp again.
  (probe-check :editor-act-composition
               (equal (sorted editor-act)
                      (sorted (distinct (append editor-read
                                                eikonal.chat.harness::+action-space-editor-act-extra-tools+))))
               (format nil "~d names" (length editor-act)))
  (probe-check :runtime-read-composition
               (equal (sorted runtime-read)
                      (sorted (distinct (append editor-read
                                                eikonal.chat.harness::+action-space-runtime-read-extra-tools+))))
               (format nil "~d names" (length runtime-read)))
  (probe-check :runtime-dev-composition
               (equal (sorted runtime-dev)
                      (sorted (distinct (append
                                                editor-act runtime-read
                                                eikonal.chat.harness::+action-space-runtime-dev-extra-tools+))))
               (format nil "~d names" (length runtime-dev)))
  (probe-check :runtime-dev-lite-composition
               (equal (sorted lite)
                      (sorted (distinct (append
                                                eikonal.chat.harness::+action-space-lite-editor-tools+
                                                eikonal.chat.harness::+action-space-lite-runtime-read-tools+
                                                eikonal.chat.harness::+action-space-lite-runtime-dev-tools+))))
               (format nil "~d names" (length lite)))
  (probe-check :standard-composition
               (equal (sorted standard)
                      (sorted (distinct
                               eikonal.chat.harness::+action-space-standard-tools+)))
               (format nil "~d names" (length standard)))
  (probe-check :standard-keeps-lisp-and-daily-surface
               (equal (sorted standard) (sorted lite))
               (format nil "standard=~s" standard))
  (probe-check :repair-composition
               (equal (sorted repair)
                      (sorted (distinct
                               eikonal.chat.harness::+action-space-repair-tools+)))
               (format nil "~d names" (length repair)))
  (probe-check :document-composition
               (equal (sorted document)
                      (sorted (distinct
                               eikonal.chat.harness::+action-space-document-tools+)))
               (format nil "~d names" (length document)))
  ;; editor-present must be visible everywhere (it only presents chat blocks).
  (dolist (mode '(:editor-read :editor-act :runtime-read :standard :runtime-dev
                  :runtime-dev-lite :repair))
    (probe-check (list mode :editor-present)
                 (member "editor-present" (allowed mode) :test #'equal)
                 (format nil "~s" (allowed mode))))
  ;; lite stays a subset of the full dev surface.
  (probe-check :lite-subset-of-runtime-dev
               (every (lambda (name) (member name runtime-dev :test #'equal)) lite)
               (format nil "lite=~s" lite)))

(format t "~&@@@ ACTION-SPACE-LISTS ~:[FAILED (~d)~;OK~]~%"
        (zerop *probe-failures*) *probe-failures*)
(uiop:quit (if (zerop *probe-failures*) 0 1))
