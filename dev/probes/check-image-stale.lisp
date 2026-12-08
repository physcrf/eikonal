;;; check-image-stale.lisp --- U5 manual probe (not part of make test).
;;;
;;;   sbcl --non-interactive --load dev/probes/check-image-stale.lisp
;;;
;;; U5: stale is three separate questions, answered by content hashes:
;;;   - :core-stale-p / :core-stale-reason (core inputs vs worktree, missing core);
;;;   - :image-drift (live image, from U1);
;;;   - :files-stale (loaded files/components whose bytes changed).
;;;
;;; Checks: same-second rewrite is caught; rewriting the same bytes is not stale;
;;; a missing loaded file is :missing; a system load records its .lisp components;
;;; deleting the core (renamed for the probe) is reported as stale, not fresh.
;;;
;;; Exits 0 with `@@@ IMAGE-STALE-OK`, 1 otherwise.
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defparameter *root*
  (uiop:pathname-parent-directory-pathname
   (uiop:pathname-parent-directory-pathname
    (uiop:pathname-directory-pathname *load-truename*))))
(defparameter *state* (merge-pathnames "_eikonal-fasl/u5-probe-state/" *root*))
(defparameter *work* (merge-pathnames "_eikonal-fasl/u5-probe-work/" *root*))
(ensure-directories-exist *state*)
(ensure-directories-exist *work*)
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1"
      (uiop:getenv "EIKONAL_CORE") "0"
      (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*))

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

(defmacro base (name &rest args)
  (let ((symbol (string-upcase (symbol-name name))))
    (if (and (null args) (char= #\* (char symbol 0)))
        `(symbol-value (or (find-symbol ,symbol "EIKONAL.EDITOR.PLATFORM")
                           (find-symbol ,symbol "EIKONAL.EDITOR.BASE")))
        `(funcall (symbol-function
                   (or (find-symbol ,symbol "EIKONAL.EDITOR.PLATFORM")
                       (find-symbol ,symbol "EIKONAL.EDITOR.BASE")))
                  ,@args))))

(defun text-line (text)
  (concatenate 'string text (string #\Newline)))

(defun write-text (path text)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (write-string text out)))

(defun stale-row (files path)
  (find (namestring path) files :test #'equal :key (lambda (row) (getf row :file))))

(unwind-protect
     (progn
       ;; --- image-status shape and cheap cache --------------------------
       (let* ((status (base image-status))
              (again (base image-status)))
         (check "U5 :core-stale-p is boolean"
                (member (getf status :core-stale-p) '(t nil)))
         (check "U5 :core-stale-reason is nil or string"
                (or (null (getf status :core-stale-reason))
                    (stringp (getf status :core-stale-reason))))
         (check "U5 :files-stale is a list"
                (listp (getf status :files-stale)))
         (check "U5 :core-inputs-hash is hex"
                (and (stringp (getf status :current-core-inputs-hash))
                     (plusp (length (getf status :current-core-inputs-hash)))))
         (check "U5 identity and drift still present"
                (and (getf status :image-drift)
                     (stringp (getf status :image-id))))
         (check "U5 core-inputs hash is stable across calls"
                (equal (getf status :current-core-inputs-hash)
                       (getf again :current-core-inputs-hash)))
         (check "U5 :core-built-dirty is separate from stale"
                (member (getf status :core-built-dirty) '(t nil))))

       ;; --- same-second rewrite and same-bytes rewrite -------------------
       (let* ((path (merge-pathnames "u5-same-second.lisp" *work*))
              (old (text-line "(defun u5-same-second () :old)"))
              (new (text-line "(defun u5-same-second () :new)")))
         (write-text path old)
         (base %load-file-into-image path :require-repo t)
         ;; No sleep: mtime stays in the same second on most filesystems.
         (write-text path new)
         (let ((row (stale-row (base platform-image-stale-files) path)))
           (check "U5 same-second rewrite is :stale"
                  (and row (eq (getf row :status) :stale))
                  (format nil "~s" row))
           (check "U5 stale row carries both hashes"
                  (and row
                       (stringp (getf row :loaded-hash))
                       (stringp (getf row :current-hash))
                       (not (equal (getf row :loaded-hash)
                                   (getf row :current-hash))))))
         ;; Same bytes again: touched but not changed -> not stale.
         (write-text path old)
         (check "U5 same-bytes rewrite is not stale"
                (null (stale-row (base platform-image-stale-files) path))))

       ;; --- missing file -------------------------------------------------
       (let ((path (merge-pathnames "u5-missing.lisp" *work*)))
         (write-text path (text-line "(defun u5-missing () :gone)"))
         (base %load-file-into-image path :require-repo t)
         (delete-file path)
         (let ((row (stale-row (base platform-image-stale-files) path)))
           (check "U5 deleted loaded file is :missing"
                  (and row (eq (getf row :status) :missing))
                  (format nil "~s" row))))

       ;; --- system components -------------------------------------------
       (let* ((sysdir (merge-pathnames "u5-temp-system/" *work*))
              (asd (merge-pathnames "u5-temp.asd" sysdir))
              (a (merge-pathnames "a.lisp" sysdir))
              (b (merge-pathnames "b.lisp" sysdir)))
         (ensure-directories-exist asd)
         (write-text asd (text-line "(defsystem \"u5-temp\" :serial t :components ((:file \"a\") (:file \"b\")))"))
         (write-text a (text-line "(defun u5-temp-a () :a)"))
         (write-text b (text-line "(defun u5-temp-b () :b)"))
         (asdf:load-asd asd :name "u5-temp")
         (asdf:load-system "u5-temp")
         (base platform-note-image-load :system "u5-temp")
         (let ((names (base platform-image-loaded-file-names)))
           (check "U5 system load records component a"
                  (member (namestring a) names :test #'equal)
                  (format nil "~s" (remove-if-not
                                    (lambda (name) (search "u5-temp" name))
                                    names)))
           (check "U5 system load records component b"
                  (member (namestring b) names :test #'equal)))
         (write-text a (text-line "(defun u5-temp-a () :changed)"))
         (let ((row (stale-row (base platform-image-stale-files) a)))
           (check "U5 changed system component is :stale"
                  (and row (eq (getf row :status) :stale))
                  (format nil "~s" row)))
         (check "U5 unchanged system component b is not stale"
                (null (stale-row (base platform-image-stale-files) b)))
         (ignore-errors (uiop:delete-directory-tree sysdir :validate t)))

       ;; --- core missing must not look fresh ----------------------------
       (let* ((core (merge-pathnames "_eikonal-fasl/eikonal.core" *root*))
              (backup (merge-pathnames "_eikonal-fasl/eikonal.core.u5-bak" *root*))
              (had-core (probe-file core))
              (status nil))
         (when had-core
           (uiop:rename-file-overwriting-target core backup))
         (unwind-protect
              (progn
                (setf status (base image-status))
                (check "U5 missing core is stale"
                       (eq (getf status :core-stale-p) t)
                       (format nil "~s" (getf status :core-stale-p)))
                (check "U5 missing core reason says so"
                       (search "core 不存在" (or (getf status :core-stale-reason) ""))
                       (format nil "~s" (getf status :core-stale-reason))))
           (when had-core
             (uiop:rename-file-overwriting-target backup core)
             (check "U5 core restored after probe" (not (null (probe-file core))))))))
  (ignore-errors (uiop:delete-directory-tree *work* :validate t)))

(finish "IMAGE-STALE")
