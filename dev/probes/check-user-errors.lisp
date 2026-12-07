;;; check-user-errors.lisp --- T4 manual probe (not part of make test).
;;;
;;;   sbcl --non-interactive --load dev/probes/check-user-errors.lisp
;;;
;;; Every one of the six known faces has a Chinese summary first, a detail line
;;; with the raw condition, one action, and a stable id in the inbox.  The probe
;;; calls the contract directly (headless); the real UI banner is the same
;;; PRESENT-USER-ERROR path.
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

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

(defparameter *ids* '(:chat/save :autosave :package/load :theme/load
                      :eval :image/load))

(eikonal.base:clear-user-error-inbox)
(check "empty inbox" (zerop (length (eikonal.base:user-error-inbox))))
(dolist (id *ids*)
  (let* ((error (eikonal.base:present-user-error
                 id :detail "raw-condition-text" :show nil))
         (text (eikonal.base:user-error-text error))
         (first-line (first (uiop:split-string text :separator '(#\Newline))))
         (plist (eikonal.base:user-error-plist error)))
    (check (format nil "~a has catalog summary" id)
           (and (stringp first-line)
                (plusp (length first-line))
                (not (search "raw-condition" first-line))))
    (check (format nil "~a keeps the raw detail" id)
           (search "raw-condition-text" text))
    (check (format nil "~a has an action" id)
           (and (getf plist :action) (stringp (getf plist :action))))
    (check (format nil "~a inbox id matches" id)
           (eq (getf plist :id) id))
    (check (format nil "~a has an S1 category" id)
           (member (getf plist :category) '(:optional :bug :unknown)))))

(let* ((error (first (eikonal.base:user-error-inbox)))
       (text (eikonal.editor.base::user-error-report-text error)))
  (check "report text has id" (search "id:" text))
  (check "report text has summary" (search "summary:" text))
  (check "report text has detail" (search "raw-condition-text" text))
  (check "report text has action" (search "action:" text))
  (check "report text has category" (search "category:" text)))
(check "inbox holds all six" (= 6 (length (eikonal.base:user-error-inbox))))
(check "clear inbox" (eql 6 (eikonal.base:clear-user-error-inbox)))

;; A duplicate id is still one stable contract; no de-dup is promised here,
;; only boundedness.
(dotimes (i 60)
  (eikonal.base:present-user-error :chat/save :detail i :show nil))
(check "inbox is bounded at 50" (<= (length (eikonal.base:user-error-inbox)) 50))

(eikonal.base:clear-user-error-inbox)
(finish "USER-ERRORS")
