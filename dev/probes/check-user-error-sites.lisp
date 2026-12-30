;;; check-user-error-sites.lisp --- T4 real site drill (manual, not make test).
;;;
;;;   sbcl --non-interactive --load dev/probes/check-user-error-sites.lisp
;;;
;;; Unlike check-user-errors (contract only), this drives real failure sites:
;;; theme load, chat store write, image decode, eval failure, autosave write and
;;; package startup.  Package startup goes through RUN-PACKAGE-STARTUP (the
;;; production boundary) with one fake runtime descriptor, so no archive or
;;; network is needed.
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload (list "eikonal.editor" "eikonal.package") :silent t))
(handler-bind ((warning #'muffle-warning))
  (eikonal.theme:load-theme :eikonal-light))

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

(defun inbox-has-p (id)
  (some (lambda (error) (eq (eikonal.base:user-error-id error) id))
        (eikonal.base:user-error-inbox)))

(eikonal.base:clear-user-error-inbox)

;; 1. theme: real LOAD failure (a missing theme name is a no-op, so put a
;; deliberately failing theme file on the load path).
(defvar *theme-drill-dir*
  (merge-pathnames "t4-theme-drill/"
                   (uiop:pathname-directory-pathname *load-truename*)))

(let* ((dir (ensure-directories-exist *theme-drill-dir*))
       (path (merge-pathnames "drill-theme.lisp" dir)))
  (with-open-file (out path :direction :output :if-exists :supersede)
    (write-string "(error \"T4 theme drill\")" out))
  (let ((eikonal.theme::*theme-load-path* (list dir)))
    ;; The GUI startup path is what shows a banner; LOAD-THEME itself only
    ;; signals, so drive APPLY-THEME-FROM-ENVIRONMENT via EIKONAL_THEME.
    (sb-posix:setenv "EIKONAL_THEME" "drill" 1)
    (unwind-protect
         (handler-case (eikonal.editor.base::load-configured-theme)
           (error () nil))
      (sb-posix:unsetenv "EIKONAL_THEME"))))
(check "theme load failure records :theme/load" (inbox-has-p :theme/load))

;; 2. chat store: real write failure (/proc is not writable).
(handler-case
    (eikonal.chat::chat-store-write-value
     (list :version 2 :session nil) "/proc/eikonal-t4-drill.lisp")
  (error () nil))
(check "chat store failure records :chat/save" (inbox-has-p :chat/save))

;; 3. image: real decode failure (bad relative path, ready state).
(let ((eikonal.editor.chat:+chat-whale-apng-relative-path+
        "does-not-exist-t4-drill.png")
      (eikonal.editor.chat:*chat-whale-apng-state* :ready)
      (eikonal.editor.chat:*chat-whale-image-error-reported-p* nil))
  (ignore-errors
   (eikonal.editor.chat:chat-whale-animation eikonal.clim:+black+)))
(check "image decode failure records :image/load" (inbox-has-p :image/load))

;; 4. eval: a real failed eval result goes through PRESENT-EVAL-RESULT.
(let ((condition (handler-case (error "T4 eval drill") (error (c) c))))
  (ignore-errors
   (eikonal.editor.platform:present-eval-result
    '(error "T4 eval drill")
    (eikonal.editor.platform:%eval-failure condition :source :command))))
(check "failed eval records :eval" (inbox-has-p :eval))

;; 5. autosave: a real modified tree document, writing under /proc (unwritable).
(let* ((path #p"/proc/eikonal-t4-drill.eikon")
       (document (eikonal.file-io:make-tree-document
                  :nodes (list (eikonal.document:make-text-run "T4 autosave drill"))
                  :path path))
       (session (eikonal.base:make-document-session document :backend :tree)))
  (setf (eikonal.file-io::tree-document-force-modified-p document) t)
  (sb-posix:setenv "EIKONAL_AUTOSAVE_DIR" "/proc/eikonal-t4-autosave/" 1)
  (unwind-protect
       (let ((eikonal.editor.base::*autosave-revisions*
               (make-hash-table :test #'equal)))
         ;; The revision gate skips a document whose revision is already 0;
         ;; pretend the previous snapshot was revision 1 so the write runs.
         (setf (gethash (namestring path)
                        eikonal.editor.base::*autosave-revisions*)
               1)
         (handler-case (eikonal.editor.base::autosave-session session)
           (error () nil)))
    (sb-posix:unsetenv "EIKONAL_AUTOSAVE_DIR")))
(check "autosave write failure records :autosave" (inbox-has-p :autosave))

;; 6. package: a real auto-load failure through the production startup path.
;; Register a runtime descriptor whose ASDF system does not exist, select it,
;; and call RUN-PACKAGE-STARTUP; PACKAGE-STARTUP calls PACKAGE-AUTO-LOAD, whose
;; failure is recorded once as the user-visible :package/load by the boundary.
(let* ((name "t4-drill")
       (descriptor (eikonal.package::%make-package-desc
                    :name name
                    :systems (list "t4-drill-system")
                    :enabled-p t))
       (previous-auto-load (uiop:getenv "EIKONAL_PACKAGE_AUTO_LOAD")))
  (setf (gethash name eikonal.package::*runtime-packages*) descriptor)
  (unwind-protect
       (let ((eikonal.package::*package-selected-packages* (list name))
             (eikonal.package::*package-initialized-p* t)
             (eikonal.package::*package-auto-load-mode* :selected)
             (eikonal.package::*package-auto-load-state-loaded-p* t)
             (eikonal.package::*package-startup-done-p* nil))
         (if previous-auto-load
             (sb-posix:setenv "EIKONAL_PACKAGE_AUTO_LOAD" "selected" 1)
             (sb-posix:unsetenv "EIKONAL_PACKAGE_AUTO_LOAD"))
         (eikonal.editor.base::run-package-startup))
    (if previous-auto-load
        (sb-posix:setenv "EIKONAL_PACKAGE_AUTO_LOAD" previous-auto-load 1)
        (sb-posix:unsetenv "EIKONAL_PACKAGE_AUTO_LOAD"))
    (remhash name eikonal.package::*runtime-packages*)))
(check "package startup failure records exactly one :package/load"
       (and (inbox-has-p :package/load)
            (= 1 (count :package/load (eikonal.base:user-error-inbox)
                        :key #'eikonal.base:user-error-id))))

;; 30-minute simulation: one error every second for 1800s.  The inbox must stay
;; bounded and keep the newest first; this is the no-backlog invariant, not a
;; wall-clock 30-minute run.
(let ((start (get-internal-real-time)))
  (eikonal.base:clear-user-error-inbox)
  (dotimes (i 1800)
    (eikonal.base:present-user-error :chat/save :detail i :show nil))
  (let ((elapsed-ms (round (* 1000 (- (get-internal-real-time) start))
                           internal-time-units-per-second)))
    (check "30min/1800 errors stay bounded"
           (= 50 (length (eikonal.base:user-error-inbox))))
    (check "newest error is first"
           (string= "1799"
                    (eikonal.base:user-error-detail
                     (first (eikonal.base:user-error-inbox)))))
    (check "1800 errors under 2s" (< elapsed-ms 2000)
           (format nil "~dms" elapsed-ms))))

(eikonal.base:clear-user-error-inbox)
(ignore-errors (uiop:delete-directory-tree *theme-drill-dir* :validate t))
(finish "USER-ERROR-SITES")
