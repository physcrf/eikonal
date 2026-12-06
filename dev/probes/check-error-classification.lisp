;;; check-error-classification.lisp --- S1 manual probe (not part of make test).
;;;
;;;   sbcl --non-interactive --load dev/probes/check-error-classification.lisp
;;;
;;; Checks that dev/error-sites.sexp is a complete, readable inventory and that
;;; a noted error still lands in the inbox with a queryable context.  It does not
;;; require the inventory to be fully classified: :unknown is allowed, and the
;;; trace runner prints those for the author.
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defparameter *root*
  (uiop:pathname-parent-directory-pathname
   (uiop:pathname-parent-directory-pathname
    (uiop:pathname-directory-pathname *load-truename*))))
(defparameter *inventory* (merge-pathnames "dev/error-sites.sexp" *root*))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "~&@@@ 失败 ~a~@[  ~a~]~%" name detail))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun finish (tag)
  (format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
  (if (zerop *failures*)
      (progn (format t "~&@@@ ~a-OK~%" tag) (uiop:quit 0))
      (progn (format t "~&@@@ ~a-FAILED~%" tag) (uiop:quit 1))))

(check "inventory exists" (not (null (probe-file *inventory*))))
(let* ((data (with-open-file (in *inventory* :direction :input
                                              :external-format :utf-8)
               (let ((*read-eval* nil)) (read in nil nil))))
       (sites (getf data :sites))
       (noted (remove-if-not (lambda (site)
                               (string= (getf site :kind) "with-noted-errors"))
                             sites))
       (optional (remove-if-not (lambda (site)
                                  (eq (getf site :category) :optional))
                                sites))
       (review (remove-if-not (lambda (site) (getf site :review)) sites)))
  (check "inventory has 677 with-noted-errors sites"
         (>= (length noted) 677) (format nil "~d" (length noted)))
  (check "inventory has ignore-errors sites"
         (some (lambda (site) (string= (getf site :kind) "ignore-errors")) sites))
  (check "every site has file/line/kind/category"
         (every (lambda (site)
                  (and (stringp (getf site :file))
                       (integerp (getf site :line))
                       (stringp (getf site :kind))
                       (member (getf site :category)
                               '(:optional :unknown :bug))))
                sites))
  (check "optional sites are marked" (plusp (length optional))
         (format nil "~d" (length optional)))
  (check "exactly ten :review sites" (= 10 (length review))
         (format nil "~d" (length review)))
  (check "swallow-ok sites are marked"
         (some (lambda (site) (getf site :swallow-ok)) sites)))

;; The inbox keeps a context/message even without the classifier.
(eikonal.conditions:clear-error-inbox)
(eikonal.conditions:with-noted-errors ("u1-probe-unclassified")
  (error "u1 deliberate noted error"))
(let ((inbox (eikonal.conditions:error-inbox)))
  (check "noted error reaches the inbox" (eql 1 (length inbox)))
  (check "inbox entry has a context and message"
         (and (search "u1-probe-unclassified" (getf (first inbox) :context))
              (search "u1 deliberate" (getf (first inbox) :message))))
  (check "noted-error-last agrees"
         (search "u1 deliberate" (getf (eikonal.conditions:noted-error-last) :message))))

(eikonal.conditions:clear-error-inbox)
(finish "ERROR-CLASSIFICATION")
