;;; check-image-self-dev.lisp --- IS1.6 headless self-development slice.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-image-self-dev.lisp
;;;
;;; One loop over the parts of the real turn that do not need the GUI window:
;;;
;;;   write file → load (old) → checkpoint turn → write + load the replaced
;;;   form → behaviour is new → run-test {mode:"image"} green (verified =
;;;   code-generation) → revert-last-turn :reload t → behaviour is old,
;;;   verified cleared.
;;;
;;; The file lives under a /tmp EIKONAL_DEV_ROOTS entry, so the load also
;;; exercises the IS1.5 root predicate.  Not a gate.
;;;
;;; The window half (lisp-source replace-form → save/load) is NOT covered here:
;;; its frame handoff currently times out in this environment
;;; (`编辑器在 5 秒内没有完成这次读取`), and the older TR1 source-loop probe
;;; fails at the same point.  That is a GUI-thread regression to fix separately;
;;; this probe stays honest about what it exercises.
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1"
      (uiop:getenv "EIKONAL_AGENT_SOURCE_WRITE") "1"
      (uiop:getenv "EIKONAL_CORE") "0"
      (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames "eikonal-image-self-dev/"
                                   (uiop:temporary-directory))))

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(defparameter *dev-root*
  (merge-pathnames "eikonal-image-self-dev-files/" (uiop:temporary-directory)))
(setf (uiop:getenv "EIKONAL_DEV_ROOTS") (namestring *dev-root*))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "~&FAIL ~a~@[  ~a~]~%" name detail)))

(defun write-text (path text)
  (eikonal.file-io:call-with-atomic-output-file
   path (lambda (out) (write-string text out))))

(let* ((path (merge-pathnames "self-dev.lisp" *dev-root*))
       (old-text (format nil "(defun is1-self-dev () :old)~%"))
       (new-text "(defun is1-self-dev () :new)"))
  (ensure-directories-exist path)
  (write-text path old-text)
  (unwind-protect
       (progn
         (eikonal.editor.platform:%load-file-into-image path :require-repo t)
         (check "IS1.6 old definition is live" (eq :old (funcall 'is1-self-dev)))
         (eikonal.editor.platform:begin-source-checkpoint-turn)
         (eikonal.editor.platform:record-source-checkpoint
          path :form-index 0 :package "CL-USER"
          :before old-text :after new-text :kind :replace-form)
         ;; What replace-form load:true writes and loads: the file now holds the
         ;; new form, and only that form is loaded into the image.
         (write-text path new-text)
         (let* ((before (eikonal.editor.platform:platform-image-code-generation))
                (load (eikonal.editor.platform:%load-form-into-image
                       new-text path :package "CL-USER")))
           (check "IS1.6 replaced form loads"
                  (and (getf load :change)
                       (eq (getf (getf load :change) :kind) :load-form))
                  (format nil "~s" load))
           (check "IS1.6 loading the replaced form moves code-generation"
                  (> (eikonal.editor.platform:platform-image-code-generation)
                     before))
           (check "IS1.6 new behaviour is live" (eq :new (funcall 'is1-self-dev))))
         (let ((row (eikonal.editor.platform:platform-run-test-image)))
           (check "IS1.6 run-test is green"
                  (eq (getf row :status) :ok)
                  (format nil "~s" (getf row :status)))
           (check "IS1.6 green run-test verifies the code generation"
                  (and (eikonal.editor.platform:platform-image-verified-generation)
                       (= (eikonal.editor.platform:platform-image-verified-generation)
                          (eikonal.editor.platform:platform-image-code-generation))))
           (check "IS1.6 image is verified after the green test"
                  (null (eikonal.editor.platform:platform-image-unverified-p))))
         (let ((reverted (eikonal.editor.platform:%revert-last-turn :reload t)))
           (check "IS1.6 revert reports :reloaded"
                  (eq (getf reverted :image) :reloaded)
                  (format nil "~s" reverted))
           (check "IS1.6 revert records the replaced form"
                  (eql (getf reverted :edits) 1)
                  (format nil "~s" (getf reverted :edits)))
           (check "IS1.6 old behaviour is back" (eq :old (funcall 'is1-self-dev)))
           (check "IS1.6 revert clears verified"
                  (null (eikonal.editor.platform:platform-image-verified-generation)))
           (check "IS1.6 image-status says unverified"
                  (eikonal.editor.platform:platform-image-unverified-p))))
    (ignore-errors (uiop:delete-directory-tree *dev-root* :validate t))
    (ignore-errors (uiop:delete-directory-tree
                    (merge-pathnames "eikonal-image-self-dev/"
                                     (uiop:temporary-directory))
                    :validate t))))

(format t "~&@@@ IMAGE-SELF-DEV checks=~d failures=~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
