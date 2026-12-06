;;; tasks/image.lisp --- AE1 image group.
(in-package #:eikonal.agent-eval)

(add-task
 (make-task
  :name "image-checkpoint" :group :image :needs :headless
  :call (lambda () (tool-call :lisp-checkpoint '()))
  :expect (lambda (row)
            (if (and (integerp (getf row :generation))
                     (member (getf row :cold-p) '(t nil))
                     (member (getf row :truncated) '(t nil))
                     (listp (getf row :recipe)))
                (values t nil)
                (values nil (format nil "~s" row))))))

(add-task
 (make-task
  :name "child-eval" :group :image :needs :headless
  :call (lambda ()
          (tool-call :eval-child (list :form "(+ 1 2)" :profile "workspace")))
  :expect (lambda (row)
            (if (and (eq (getf row :status) :ok)
                     (search "3" (getf row :printed)))
                (values t nil)
                (values nil (format nil "~s" row))))))

(add-task
 (make-task
  :name "child-replay-session" :group :image :needs :headless
  :call (lambda ()
          (tool-call :lisp-eval
                     (list :session-id "chat:ae1-replay"
                           :form "(in-package :cl-user)"))
          (tool-call :lisp-eval
                     (list :session-id "chat:ae1-replay"
                           :form "(defun ae1-probe-fn () :ae1-ok)"))
          (tool-call :eval-child
                     (list :form "(ae1-probe-fn)"
                           :profile "workspace"
                           :replay-session t :replay-limit 20
                           :session-id "chat:ae1-replay")))
  :expect (lambda (row)
            (let ((replay (getf row :replay)))
              (if (and (eq (getf row :status) :ok)
                       (search "AE1-OK" (or (getf row :printed) ""))
                       replay
                       (plusp (getf replay :count))
                       (zerop (getf replay :failed)))
                  (values t nil)
                  (values nil (format nil "~s" row)))))))

(add-task
 (make-task
  :name "child-core-replay-refused" :group :image :needs :headless
  :expect-error "REPLAY_NEEDS_WORKSPACE"
  :call (lambda ()
          (tool-call :eval-child
                     (list :form "(+ 1 2)" :profile "core"
                           :replay-session t
                           :session-id "chat:ae1-replay")))))

(add-task
 (make-task
  :name "child-class-isolation" :group :image :needs :headless
  :call (lambda ()
          (let ((child (tool-call :eval-child
                                  (list :form "(defclass ae1-child-only () ())"
                                        :profile "workspace"))))
            (let ((symbol (find-symbol "AE1-CHILD-ONLY" :cl-user)))
              (list :child child
                    :main-class (and symbol (find-class symbol nil))))))
  :expect (lambda (r)
            (if (and (eq (getf (getf r :child) :status) :ok)
                     (null (getf r :main-class)))
                (values t nil)
                (values nil (format nil "~s" r))))))

;;; --- IMG-01/02/03/04: frame eval, save+load, compile-load, snapshot --------

(add-task
 (make-task
  :name "frame-eval" :group :image :needs :editor
  :call (lambda ()
          (tool-call :lisp-eval
                     (list :form "(eikonal.editor.base::current-buffer)"
                           :thread :frame)))
  :expect (lambda (row)
            (if (and (eq (getf row :status) :ok)
                     (search "TEXT-BUFFER" (or (getf row :printed) "")))
                (values t nil)
                (values nil (format nil "~s" row))))))

(add-task
 (make-task
  :name "source-save-load" :group :image :needs :editor
  :setup (list (lambda ()
                 (setf *current-file*
                       (prepare-file "agent-save-load.lisp"
                                     "(defun agent-eval-save-load () :old)"))))
  :call (lambda ()
          (let* ((path (namestring *current-file*))
                 (outline (tool-call :lisp-source-outline (list :path path)))
                 (revision (getf outline :revision))
                 (row (tool-call :lisp-source-replace-form
                                 (list :path path
                                       :name "agent-eval-save-load"
                                       :revision revision
                                       :new-text "(defun agent-eval-save-load () :new)"
                                       :save t :load t)))
                 (symbol (find-symbol "AGENT-EVAL-SAVE-LOAD" :cl-user)))
            (list :row row
                  :disk (read-file *current-file*)
                  :value (and symbol (ignore-errors (funcall symbol))))))
  :expect (lambda (r)
            (let ((row (getf r :row)))
              (if (and (getf row :saved)
                       (eq (getf row :load-status) :ok)
                       (search ":new" (getf r :disk))
                       (eq (getf r :value) :new))
                  (values t nil)
                  (values nil (format nil "~s" r)))))))

(add-task
 (make-task
  :name "compile-load" :group :image :needs :editor
  :setup (list (lambda ()
                 (setf *current-file*
                       (prepare-file "agent-compile-load.lisp"
                                     "(defun agent-eval-compile-load () :ok)"))))
  :call (lambda ()
          (let ((row (tool-call :lisp-compile-load
                                (list :file (namestring *current-file*))))
                (symbol (find-symbol "AGENT-EVAL-COMPILE-LOAD" :cl-user)))
            (list :row row
                  :value (and symbol (ignore-errors (funcall symbol))))))
  :expect (lambda (r)
            (if (and (eq (getf (getf r :row) :status) :ok)
                     (getf (getf r :row) :loaded)
                     (eq (getf r :value) :ok))
                (values t nil)
                (values nil (format nil "~s" r))))))

(add-task
 (make-task
  :name "snapshot-png" :group :image :needs :editor
  :call (lambda ()
          (let* ((path (namestring (merge-pathnames "agent-shot.png" *state*)))
                 (row (tool-call :screenshot (list :path path :format :png)))
                 (bytes (with-open-file (in path :element-type '(unsigned-byte 8))
                          (let ((vector (make-array 8 :element-type '(unsigned-byte 8))))
                            (read-sequence vector in)
                            vector))))
            (list :row row :path path :signature bytes)))
  :expect (lambda (r)
            (let ((row (getf r :row)))
              (if (and (equalp (getf r :signature)
                               #(137 80 78 71 13 10 26 10))
                       (plusp (or (getf row :width) 0))
                       (plusp (or (getf row :height) 0))
                       (eq (getf row :format) :png))
                  (values t nil)
                  (values nil (format nil "~s" r)))))))

(add-task
 (make-task
  :name "structural-load-refused" :group :image :needs :editor
  :setup (list (lambda ()
                 (setf *current-file*
                       (prepare-file "agent-structural.lisp"
                                     "(defclass agent-eval-structural () ())"))))
  :expect-error "RUNTIME_COMPILE_REFUSED"
  :call (lambda ()
          (tool-call :lisp-load-file (list :file (namestring *current-file*))))))

(add-task
 (make-task
  :name "write-file-save-load" :group :image :needs :editor
  :setup (list (lambda ()
                 (setf *current-file*
                       (prepare-file "agent-write-file.lisp"
                                     (format nil "(defun ~a () :old-a)~%(defun ~a () :old-b)"
                                             'agent-eval-write-a
                                             'agent-eval-write-b)))))
  :call (lambda ()
          (let* ((path (namestring *current-file*))
                 (outline (tool-call :lisp-source-outline (list :path path)))
                 (revision (getf outline :revision))
                 (text (format nil "(defun ~a () :new-a)~%(defun ~a () :new-b)"
                               'agent-eval-write-a
                               'agent-eval-write-b))
                 (row (tool-call :lisp-source-write-file
                                 (list :path path :text text :revision revision
                                       :save t :load t)))
                 (a (find-symbol "AGENT-EVAL-WRITE-A" :cl-user))
                 (b (find-symbol "AGENT-EVAL-WRITE-B" :cl-user)))
            (list :row row
                  :disk (read-file *current-file*)
                  :a (and a (ignore-errors (funcall a)))
                  :b (and b (ignore-errors (funcall b))))))
  :expect (lambda (r)
            (let ((row (getf r :row)))
              (if (and (getf row :saved)
                       (eq (getf row :load-status) :ok)
                       (search ":new-b" (getf r :disk))
                       (eq (getf r :a) :new-a)
                       (eq (getf r :b) :new-b))
                  (values t nil)
                  (values nil (format nil "~s" r)))))))

(add-task
 (make-task
  :name "read-file-buffer" :group :image :needs :editor
  :setup (list (lambda ()
                 (setf *current-file*
                       (prepare-file "agent-read-file.lisp"
                                     "(defun agent-eval-read-file () :ok)"))))
  :call (lambda ()
          (tool-call :read-file (list :path (namestring *current-file*))))
  :expect (lambda (row)
            (if (and (eq (getf row :source) :buffer)
                     (search "agent-eval-read-file" (or (getf row :text) ""))
                     (integerp (getf row :revision)))
                (values t nil)
                (values nil (format nil "~s" row))))))

(add-task
 (make-task
  :name "stale-tracking" :group :image :needs :editor
  :setup (list (lambda ()
                 (setf *current-file*
                       (prepare-file "agent-stale.lisp"
                                     "(defun agent-eval-stale () :v1)"))))
  :call (lambda ()
          (let ((path (namestring *current-file*)))
            (tool-call :lisp-load-file (list :file path))
            (let ((before (tool-call :lisp-stale '())))
              (sleep 1.1)
              (with-open-file (out path :direction :output
                                        :if-exists :append
                                        :external-format :utf-8)
                (write-string (format nil "~%;; changed~%") out))
              (let ((after (tool-call :lisp-stale '())))
                (tool-call :lisp-load-file (list :file path))
                (list :before before
                      :after after
                      :reloaded (tool-call :lisp-stale '()))))))
  :expect (lambda (r)
            (if (and (null (getf r :before))
                     (find (namestring *current-file*) (getf r :after)
                           :key (lambda (row) (getf row :file))
                           :test #'string=)
                     (null (getf r :reloaded)))
                (values t nil)
                (values nil (format nil "~s" r))))))

;;; --- 2026-12-06 收口：load 只装这个 form、磁盘读、截图边界、frame 超时、image 测试 --

(add-task
 (make-task
  :name "replace-form-loads-only-form" :group :image :needs :editor
  :setup (list (lambda ()
                 (setf *current-file*
                       (prepare-file "agent-form-only.lisp"
                                     (format nil "(defparameter *agent-eval-form-only* :old)~%(defun agent-eval-form-only () :old)")))))
  :call (lambda ()
          (let* ((path (namestring *current-file*))
                 (probe (find-symbol "AGENT-EVAL-FORM-ONLY" :cl-user)))
            ;; Whole-file load first, then change the value the file's
            ;; DEFPARAMETER would reset.  A form-only load must leave it alone.
            (tool-call :lisp-load-file (list :file path))
            (setf (symbol-value (find-symbol "*AGENT-EVAL-FORM-ONLY*" :cl-user)) :set)
            (let* ((outline (tool-call :lisp-source-outline (list :path path)))
                   (revision (getf outline :revision))
                   (row (tool-call :lisp-source-replace-form
                                   (list :path path
                                         :name "agent-eval-form-only"
                                         :revision revision
                                         :new-text "(defun agent-eval-form-only () :new)"
                                         :save t :load t))))
              (list :row row
                    :forms (getf (getf row :load) :forms)
                    :value (symbol-value (find-symbol "*AGENT-EVAL-FORM-ONLY*" :cl-user))
                    :function (and probe (ignore-errors (funcall probe)))))))
  :teardown (list (lambda ()
                    (ignore-errors (fmakunbound (find-symbol "AGENT-EVAL-FORM-ONLY" :cl-user)))
                    (ignore-errors (makunbound (find-symbol "*AGENT-EVAL-FORM-ONLY*" :cl-user)))))
  :expect (lambda (r)
            (if (and (eq (getf (getf r :row) :load-status) :ok)
                     (eql (getf r :forms) 1)
                     (eq (getf r :value) :set)
                     (eq (getf r :function) :new))
                (values t nil)
                (values nil (format nil "~s" r))))))

(add-task
 (make-task
  :name "read-file-disk" :group :image :needs :editor
  :setup (list (lambda ()
                 (let ((path (merge-pathnames "agent-read-disk.lisp" *state*)))
                   (with-open-file (out path :direction :output
                                             :if-exists :supersede
                                             :external-format :utf-8)
                     (write-string "(defun agent-eval-read-disk () :disk)" out)
                     (terpri out))
                   (setf *current-file* path))))
  :call (lambda ()
          (tool-call :read-file (list :path (namestring *current-file*))))
  :expect (lambda (row)
            (if (and (eq (getf row :source) :disk)
                     (search "agent-eval-read-disk" (or (getf row :text) "")))
                (values t nil)
                (values nil (format nil "~s" row))))))

(add-task
 (make-task
  :name "read-file-disk-stale" :group :image :needs :editor
  :setup (list (lambda ()
                 (setf *current-file*
                       (prepare-file "agent-disk-stale.lisp"
                                     "(defun agent-eval-disk-stale () :v1)"))))
  :call (lambda ()
          ;; Buffer stays open and unchanged; the disk moves under it.
          (sleep 1.1)
          (with-open-file (out *current-file* :direction :output
                                            :if-exists :append
                                            :external-format :utf-8)
            (write-string ";; changed under the buffer" out)
            (terpri out))
          (tool-call :read-file (list :path (namestring *current-file*))))
  :expect (lambda (row)
            (if (and (eq (getf row :source) :buffer)
                     (getf row :disk-stale))
                (values t nil)
                (values nil (format nil "~s" row))))))

(add-task
 (make-task
  :name "read-file-outside-refused" :group :image :needs :editor
  :expect-error "RUNTIME_COMPILE_REFUSED"
  :call (lambda ()
          (tool-call :read-file (list :path "/etc/hostname")))))

(add-task
 (make-task
  :name "snapshot-outside-refused" :group :image :needs :editor
  :expect-error "截图只允许"
  :call (lambda ()
          (tool-call :screenshot (list :path "/tmp/agent-eval-evil.png")))))

(add-task
 (make-task
  :name "frame-eval-timeout" :group :image :needs :editor
  :call (lambda ()
          (let ((start (get-internal-real-time)))
            (list :row (tool-call :lisp-eval
                                  (list :form "(sleep 30)"
                                        :thread :frame
                                        :timeout 2))
                  :ms (round (* 1000.0 (/ (- (get-internal-real-time) start)
                                          internal-time-units-per-second))))))
  :expect (lambda (r)
            ;; The frame thread must come back at the cap (2s here), not stay
            ;; frozen for the form's own 30s.  The row may be the eval-timeout
            ;; failure or the handoff timeout, but it must be failed.
            (if (and (eq (getf (getf r :row) :status) :failed)
                     (< (getf r :ms) 10000))
                (values t nil)
                (values nil (format nil "~s" r))))))

(add-task
 (make-task
  :name "run-test-image" :group :image :needs :editor
  :call (lambda ()
          (tool-call :run-test-image (list :timeout 180)))
  :expect (lambda (row)
            (if (and (eq (getf row :status) :ok)
                     (>= (or (getf row :tests) 0) 300)
                     (zerop (or (getf row :failures) 1))
                     ;; The whole 382-line transcript must not come back.
                     (search "0 failures" (or (getf row :output) ""))
                     (< (length (or (getf row :output) "")) 2000))
                (values t nil)
                (values nil (format nil "~s" (list :status (getf row :status)
                                                    :tests (getf row :tests)
                                                    :failures (getf row :failures)
                                                    :output (getf row :output))))))))
