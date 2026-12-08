;;; check-image-revert.lisp --- U2 manual probe (not part of make test).
;;;
;;;   sbcl --non-interactive --load dev/probes/check-image-revert.lisp
;;;
;;; U2: revert-last-turn restores SOURCE and buffers; it must say what happened
;;; to the image:
;;;   - file not loaded             -> :no-image-change
;;;   - file loaded, default revert -> :reload-required, behavior still new
;;;   - revert :reload t            -> :reloaded, behavior is old again
;;;   - structural restored file    -> :restart-required, nothing installed
;;;
;;; Exits 0 with `@@@ IMAGE-REVERT-OK`, 1 otherwise.  Everything happens in a
;;; throw-away file under _eikonal-fasl/; the checkout's sources are untouched.
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defparameter *root*
  (uiop:pathname-parent-directory-pathname
   (uiop:pathname-parent-directory-pathname
    (uiop:pathname-directory-pathname *load-truename*))))
(defparameter *state* (merge-pathnames "_eikonal-fasl/u2-probe-state/" *root*))
(defparameter *workdir* (merge-pathnames "_eikonal-fasl/u2-probe-work/" *root*))
(ensure-directories-exist *state*)
(ensure-directories-exist *workdir*)

(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1"
      (uiop:getenv "EIKONAL_CORE") "0"
      (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload (list "eikonal.editor" "eikonal.package") :silent t))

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

(defun write-file-text (path text)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (write-string text out)))

(defun read-file-text (path)
  (with-open-file (in path :direction :input :external-format :utf-8)
    (with-output-to-string (out)
      (let ((chunk (make-array 4096 :element-type 'character)))
        (loop for count = (read-sequence chunk in)
              while (plusp count)
              do (write-string chunk out :end count))))))

(defun probe-fn (name)
  (let ((symbol (find-symbol (string-upcase name) :cl-user)))
    (and symbol (fboundp symbol) (symbol-function symbol))))

;;; A round: record the old text, write the new text, load it, leave the turn.
(defun run-turn (path old-text new-text &key (load t))
  (eikonal.editor.platform:begin-source-checkpoint-turn)
  (eikonal.editor.platform:record-source-checkpoint path)
  (write-file-text path new-text)
  (eikonal.editor.platform:end-source-checkpoint-turn)
  (when load
    (eikonal.editor.platform:%load-file-into-image path :require-repo t))
  (format t "~&probe: 写完并装载 ~a~%" path))

(unwind-protect
     (progn
       ;; ---------------------------------------------------------------
       ;; 1. Restored file was never loaded -> :NO-IMAGE-CHANGE
       ;; ---------------------------------------------------------------
       (let* ((path (merge-pathnames "u2-not-loaded.lisp" *workdir*))
              (old-text (format nil "(defun u2-not-loaded () :old)~%"))
              (new-text (format nil "(defun u2-not-loaded () :new)~%")))
         (write-file-text path old-text)
         (run-turn path old-text new-text :load nil)
         (let ((result (eikonal.editor.platform:%revert-last-turn)))
           (check "U2 未装载文件 restored 1" (eql 1 (getf result :restored)))
           (check "U2 未装载文件 :no-image-change"
                  (eq (getf result :image) :no-image-change)
                  (format nil "~s" (getf result :image)))
           (check "U2 未装载文件盘上回到旧文本"
                  (search ":old" (read-file-text path)))))

       ;; ---------------------------------------------------------------
       ;; 2. Default revert restores source but leaves the new definition
       ;; ---------------------------------------------------------------
       (let* ((path (merge-pathnames "u2-loaded.lisp" *workdir*))
              (old-text (format nil "(defun u2-loaded-probe () :old)~%"))
              (new-text (format nil "(defun u2-loaded-probe () :new)~%")))
         (write-file-text path old-text)
         (eikonal.editor.platform:%load-file-into-image path :require-repo t)
         (check "U2 装载后行为是旧的" (eq :old (funcall (probe-fn "u2-loaded-probe"))))
         (run-turn path old-text new-text)
         (check "U2 改后行为是新的" (eq :new (funcall (probe-fn "u2-loaded-probe"))))
         (let ((result (eikonal.editor.platform:%revert-last-turn)))
           (check "U2 默认回滚 restored 1" (eql 1 (getf result :restored)))
           (check "U2 默认回滚 :reload-required"
                  (eq (getf result :image) :reload-required)
                  (format nil "~s" (getf result :image)))
           (check "U2 默认回滚有 reason"
                  (stringp (getf result :reason)))
           (check "U2 默认回滚后 image 仍是新行为"
                  (eq :new (funcall (probe-fn "u2-loaded-probe"))))
           (check "U2 默认回滚后盘上是旧文本"
                  (search ":old" (read-file-text path)))))

       ;; ---------------------------------------------------------------
       ;; 3. Explicit reload restores source AND behavior
       ;; ---------------------------------------------------------------
       (let* ((path (merge-pathnames "u2-reload.lisp" *workdir*))
              (old-text (format nil "(defun u2-reload-probe () :old)~%"))
              (new-text (format nil "(defun u2-reload-probe () :new)~%")))
         (write-file-text path old-text)
         (eikonal.editor.platform:%load-file-into-image path :require-repo t)
         (run-turn path old-text new-text)
         (check "U2 reload 前行为是新的"
                (eq :new (funcall (probe-fn "u2-reload-probe"))))
         (let ((result (eikonal.editor.platform:%revert-last-turn :reload t)))
           (check "U2 reload :reloaded"
                  (eq (getf result :image) :reloaded)
                  (format nil "~s" (getf result :image)))
           (check "U2 reload 盘上恢复旧文本"
                  (search ":old" (read-file-text path)))
           (check "U2 reload 后行为回到旧的"
                  (eq :old (funcall (probe-fn "u2-reload-probe"))))
           (check "U2 reload 报告带了文件"
                  (member (namestring path) (getf result :reloaded-files) :test #'equal))))

       ;; ---------------------------------------------------------------
       ;; 4. Restored file contains a structural form -> refuse before loading
       ;; ---------------------------------------------------------------
       (let* ((path (merge-pathnames "u2-structural.lisp" *workdir*))
              (old-text (format nil "(defclass u2-structural-class () ())~%")))
         (write-file-text path old-text)
         ;; Simulate "this file is part of the live image" without evaluating a
         ;; class (the real path would be an ASDF system load; U5 tracks those).
         (eikonal.editor.platform:platform-note-image-load
          :file (namestring (uiop:probe-file* path)))
         (run-turn path old-text (format nil "(defun u2-structural () :new)~%") :load nil)
         (let ((result (eikonal.editor.platform:%revert-last-turn :reload t)))
           (check "U2 结构改动 :restart-required"
                  (eq (getf result :image) :restart-required)
                  (format nil "~s" (getf result :image)))
           (check "U2 结构改动有 reason"
                  (stringp (getf result :reason)))
           (check "U2 结构改动没有装一半"
                  (null (getf result :reloaded-files)))))
       )
  (ignore-errors (uiop:delete-directory-tree *workdir* :validate t))
  (ignore-errors (uiop:delete-directory-tree *state* :validate t)))

(finish "IMAGE-REVERT")
