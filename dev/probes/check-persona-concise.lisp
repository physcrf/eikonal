;;; check-persona-concise.lisp --- every chat persona asks for concise output.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-persona-concise.lisp
;;;
;;; User 2026-12-16: all identities should require concision, not paste code,
;;; full page forms, diffs or long command output.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(defparameter *probe-root*
  (merge-pathnames (format nil "eikonal-persona-concise-~d-~d/"
                           (get-universal-time) (random 1000000))
                   (uiop:temporary-directory)))
(ensure-directories-exist (merge-pathnames "state/" *probe-root*))
(ensure-directories-exist (merge-pathnames "tmp/" *probe-root*))
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames "state/" *probe-root*))
      (uiop:getenv "TMPDIR")
      (namestring (merge-pathnames "tmp/" *probe-root*)))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(let* ((names (remove "auto" (eikonal.chat:chat-persona-names)
                      :test #'string=))
       (bad '()))
  (check "找到全部非 auto 身份"
         (and (plusp (length names))
              (notany (lambda (name)
                        (eq :unknown (eikonal.chat:chat-persona-from-name name)))
                      names))
         (format nil "names=~s" names))
  (dolist (name names)
    (let* ((key (eikonal.chat:chat-persona-from-name name))
           (prefix (and (keywordp key)
                        (eikonal.chat:chat-persona-prefix key)))
           (ok (and prefix
                    (search "Output style: concise." prefix)
                    (search "paste source code" prefix)
                    (not (search "Put the complete" prefix)))))
      (unless ok (push name bad))
      (check (format nil "~a：要求简洁且不贴代码" name) ok)))
  (check "所有身份都通过" (null bad) (format nil "bad=~s" bad)))
(let ((document eikonal.chat.harness::+document-persona-prefix+))
  (check "document 档默认 persona 也要求简洁"
         (and (stringp document)
              (search "Output style:" document)
              (search "concise" document)
              (search "do not paste source code" document))))

(format t "~&@@@ PERSONA-CONCISE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(ignore-errors (uiop:delete-directory-tree *probe-root* :validate t))
(if (zerop *failures*)
    (progn (format t "~&@@@ PERSONA-CONCISE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ PERSONA-CONCISE-FAILED~%") (uiop:quit 1)))
