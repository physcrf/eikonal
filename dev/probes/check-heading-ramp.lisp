;;; check-heading-ramp.lisp --- T2 manual probe (not part of make test).
;;;
;;;   sbcl --non-interactive --load dev/probes/check-heading-ramp.lisp
;;;
;;; The document ramp is 1.50/1.30/1.15 and the chat ramp is 1.15/1.08/1.04;
;;; both are selected by :MESSAGE.  This checks the actual text styles the
;;; typesetter will use, not just the token table.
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

(defun heading-style (level &key message)
  (eikonal.typesetting.clim::text-attributes-text-style
   (append (list :heading-level level)
           (when message '(:message 0)))
   (eikonal.typesetting.clim::make-render-context
    :text-style (eikonal.clim:make-text-style :fix :roman 20))
   nil))

(defun size (level &key message)
  (eikonal.clim:text-style-size (heading-style level :message message)))

(check "doc H1 ratio 1.50" (= 30 (size 1)))
(check "doc H2 ratio 1.30" (= 26 (size 2)))
(check "doc H3 ratio 1.15" (= 23 (size 3)))
(check "doc H1 > H2 > H3 > body" (> (size 1) (size 2) (size 3) 20))
(check "chat H1 stays 1.15" (= 23 (size 1 :message t)))
(check "chat H2 stays 1.08" (= 22 (size 2 :message t)))
(check "chat is smaller than doc at H1" (< (size 1 :message t) (size 1)))
(check "chat H1 > chat H2 > body" (> (size 1 :message t) (size 2 :message t) 20))

(finish "HEADING-RAMP")
