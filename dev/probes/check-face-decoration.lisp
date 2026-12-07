;;; check-face-decoration.lisp --- V1 manual probe (not part of make test).
;;;
;;;   sbcl --non-interactive --load dev/probes/check-face-decoration.lisp
;;;
;;; isearch / font-lock / eval decorations write `(:face :isearch)` and friends,
;;; but `text-attributes-text-style` only understood :bold/:italic/:code/:image/
;;; :heading, so every `:face` was silently dropped.  V1 resolves `:face` in
;;; `clim-style-context`; this probe checks the resolved plist.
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

(defun context ()
  (eikonal.typesetting.clim::make-render-context
   :text-style (eikonal.clim:make-text-style :fix :roman 20)
   :ink (eikonal.clim:make-rgb-color 0.1 0.1 0.1)))

(defun resolve (attributes &key (base (context)))
  (eikonal.typesetting.clim:clim-style-context
   nil 0 0 attributes :stream nil :base-context base))

(defun same-style-p (a b)
  (and (eq (eikonal.clim:text-style-family a)
           (eikonal.clim:text-style-family b))
       (eq (eikonal.clim:text-style-face a)
           (eikonal.clim:text-style-face b))
       (= (eikonal.clim:text-style-size a)
          (eikonal.clim:text-style-size b))))

;;; isearch: the face carries only a background; the text style must stay base.
(let* ((base (context))
       (resolved (resolve '(:face :isearch) :base base)))
  (check "isearch face keeps the base text style"
         (same-style-p (getf resolved :text-style)
                       (eikonal.typesetting.clim:render-context-text-style base))
         (format nil "~s" (getf resolved :text-style)))
  (check "isearch face yields a background ink"
         (typep (getf resolved :background-ink) 'eikonal.clim:color)
         (format nil "~s" (getf resolved :background-ink)))
  (check "isearch background differs from the base background"
         (not (equal (getf resolved :background-ink)
                     (eikonal.typesetting.clim:render-context-background-ink base)))))

;;; Font-lock comment: foreground only.
(let* ((base (context))
       (resolved (resolve '(:face :lisp-comment) :base base)))
  (check "lisp-comment face yields a foreground ink"
         (typep (getf resolved :ink) 'eikonal.clim:color)
         (format nil "~s" (getf resolved :ink)))
  (check "lisp-comment ink differs from the base ink"
         (not (equal (getf resolved :ink)
                     (eikonal.typesetting.clim:render-context-ink base)))))

;;; :STRONG inherits :HEADING's bold face; it still resolves to a bold text style.
(let ((resolved (resolve '(:face :strong))))
  (check "bold face resolves to a bold text style"
         (eq (eikonal.clim:text-style-face (getf resolved :text-style)) :bold)
         (format nil "~s" (getf resolved :text-style))))

;;; Explicit attributes win over the face.
(let ((resolved (resolve (list :face :lisp-comment
                               :ink eikonal.clim:+red+))))
  (check "explicit :ink wins over the face ink"
         (eq (getf resolved :ink) eikonal.clim:+red+)
         (format nil "~s" (getf resolved :ink))))

;;; Unknown faces are ignored, not an error (and do not swallow other errors).
(let* ((base (context))
       (resolved (resolve '(:face :no-such-face) :base base)))
  (check "unknown face falls back to the base style"
         (same-style-p (getf resolved :text-style)
                       (eikonal.typesetting.clim:render-context-text-style base))
         (format nil "~s" (getf resolved :text-style)))
  (check "unknown face keeps the base ink"
         (equal (getf resolved :ink)
                (eikonal.typesetting.clim:render-context-ink base))
         (format nil "~s" (getf resolved :ink))))

(finish "FACE-DECORATION")
