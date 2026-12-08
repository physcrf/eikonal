;;; check-image-write-lock.lisp --- U3 manual probe (not part of make test).
;;;
;;;   sbcl --non-interactive --load dev/probes/check-image-write-lock.lisp
;;;
;;; U3: one recursive world write lock for live image mutations.
;;;   - nested acquisition works and unwinds to depth 0;
;;;   - a waiter that cannot get it in time gets IMAGE_BUSY (retryable),
;;;     including the frame path where the eval layer turns it into a failed
;;;     result with code IMAGE_BUSY;
;;;   - 8 threads x 20 defuns do not interleave, the generation is monotonic,
;;;     and p50/p95 wait time is reported;
;;;   - an error inside the lock releases it.
;;;
;;; Exits 0 with `@@@ IMAGE-WRITE-LOCK-OK`, 1 otherwise.
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defparameter *state* (merge-pathnames "_eikonal-fasl/u3-probe-state/"
                                       (uiop:pathname-parent-directory-pathname
                                        (uiop:pathname-parent-directory-pathname
                                         (uiop:pathname-directory-pathname
                                          *load-truename*)))))
(ensure-directories-exist *state*)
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
  "Call (or read, for *special*) a symbol in BASE, falling back to PLATFORM.

GP1 moved the image write lock / eval results from EIKONAL.EDITOR.BASE to
EIKONAL.EDITOR.PLATFORM; the probe keeps its short BASE spelling and resolves
the symbol in either package so it is not coupled to the split."
  (let ((symbol (string-upcase (symbol-name name))))
    (if (and (null args) (char= #\* (char symbol 0)))
        `(symbol-value (or (find-symbol ,symbol "EIKONAL.EDITOR.PLATFORM")
                           (find-symbol ,symbol "EIKONAL.EDITOR.BASE")))
        `(funcall (symbol-function
                   (or (find-symbol ,symbol "EIKONAL.EDITOR.PLATFORM")
                       (find-symbol ,symbol "EIKONAL.EDITOR.BASE")))
                  ,@args))))

(defun now-ms ()
  (round (* 1000 (/ (get-internal-real-time) internal-time-units-per-second))))

(defun wait-until (predicate)
  (loop repeat 2000
        when (funcall predicate) return t
        do (sleep 0.002)
        finally (return nil)))

;;; --- recursion ------------------------------------------------------------
(let ((inner nil)
      (depth-after nil))
  (setf inner (base call-with-image-write
                    (lambda ()
                      (base call-with-image-write
                            (lambda () :nested)))))
  (setf depth-after (base *platform-image-write-depth*))
  (check "U3 nested lock returns" (eq inner :nested))
  (check "U3 depth back to 0" (eql 0 depth-after))
  (check "U3 owner cleared" (null (base platform-image-write-owner))))

;;; --- timeout -> IMAGE_BUSY, then retry succeeds ---------------------------
(let* ((held nil)
       (release nil)
       (holder
         (sb-thread:make-thread
          (lambda ()
            (base call-with-image-write
                  (lambda ()
                    (setf held t)
                    (loop until release do (sleep 0.005)))))
          :name "u3-holder")))
  (wait-until (lambda () held))
  (let ((condition
          (handler-case
              (progn (base call-with-image-write (lambda () :should-not-run)
                           :timeout 0.05)
                     nil)
            (error (caught) caught))))
    (check "U3 timeout signals an error" (not (null condition)))
    (check "U3 timeout is IMAGE_BUSY"
           (typep condition 'eikonal.editor.platform:image-busy)
           (format nil "~a" condition))
    (check "U3 message says IMAGE_BUSY"
           (search "IMAGE_BUSY" (princ-to-string condition))))
  (setf release t)
  (sb-thread:join-thread holder)
  (check "U3 retry after release succeeds"
         (eq (base call-with-image-write (lambda () :retried) :timeout 0.5)
             :retried))
  (setf release t))

;;; --- eval-form converts a busy lock into a failed result ------------------
(let* ((held nil)
       (release nil)
       (holder
         (sb-thread:make-thread
          (lambda ()
            (base call-with-image-write
                  (lambda ()
                    (setf held t)
                    (loop until release do (sleep 0.005)))))
          :name "u3-eval-holder")))
  (wait-until (lambda () held))
  (let* ((eikonal.editor.platform:*platform-image-write-timeout* 0.05)
         (result (base eval-form '(+ 1 2) :thread :worker :caller :agent
                                          :timeout 2))
         (code (getf (base %eval-condition-plist
                           (base eval-result-condition result))
                     :code)))
    (check "U3 busy eval is a failed result"
           (eq (base eval-result-status result) :failed))
    (check "U3 busy eval code IMAGE_BUSY"
           (equal code "IMAGE_BUSY")
           (format nil "~s" code)))
  (setf release t)
  (sb-thread:join-thread holder))

;;; --- error inside the lock releases it ------------------------------------
(let ((condition
        (handler-case
            (progn (base call-with-image-write
                         (lambda () (error "u3 deliberate error")))
                   nil)
          (error (caught) caught))))
  (check "U3 error propagates" (not (null condition)))
  (check "U3 lock released after error"
         (eq (base call-with-image-write (lambda () :after-error) :timeout 0.2)
             :after-error)))

;;; --- 8 threads x 20 defuns: no interleaving, monotonic generation, p50/p95
(let* ((threads 8)
       (per-thread 20)
       (log '())
       (log-lock (bt:make-lock "u3 probe log"))
       (waits '())
       (interleaved 0)
       (start-mutation (base platform-image-state))
       (start-generation (getf start-mutation :mutation-generation))
       (workers
         (loop for id below threads
               collect (let ((id id))
                         (sb-thread:make-thread
                          (lambda ()
                          (dotimes (i per-thread)
                            (let ((before (now-ms)))
                              (base call-with-image-write
                                    (lambda ()
                                      (push (- (now-ms) before) waits)
                                      (let* ((form (read-from-string
                                                    (format nil
                                                            "(defun u3-lock-probe-~d-~d () ~d)"
                                                            id i id)))
                                             (name (second form))
                                             (before-length
                                               (bt:with-lock-held (log-lock)
                                                 (length log))))
                                        ;; Hold the lock across a sleep: an
                                        ;; interleaving writer would push in
                                        ;; between and change the length.
                                        (sleep 0.0005)
                                        (eval form)
                                        (base platform-note-image-mutation
                                              :eval (symbol-name name))
                                        (bt:with-lock-held (log-lock)
                                          (when (/= before-length (length log))
                                            (incf interleaved))
                                          (push (list id i) log))))))
                            ;; Let another thread get a turn between writes.
                            (sleep 0.001)))
                          :name (format nil "u3-worker-~d" id))))))
  (dolist (worker workers)
    (sb-thread:join-thread worker))
  (let* ((sorted (sort (copy-list waits) #'<))
         (n (length sorted))
         (p50 (nth (min (1- n) (floor (* n 0.50))) sorted))
         (p95 (nth (min (1- n) (floor (* n 0.95))) sorted))
         (end-mutation (base platform-image-state))
         (end-generation (getf end-mutation :mutation-generation)))
    (check "U3 all defuns ran" (eql (* threads per-thread) n)
           (format nil "~d" n))
    (check "U3 no interleaved writers" (zerop interleaved)
           (format nil "~d" interleaved))
    (check "U3 mutation generation is monotonic"
           (= end-generation (+ start-generation (* threads per-thread)))
           (format nil "~d -> ~d" start-generation end-generation))
    (check "U3 every defun is live"
           (every (lambda (id)
                    (every (lambda (i)
                             (fboundp (intern (format nil "U3-LOCK-PROBE-~d-~d" id i)
                                              :cl-user)))
                           (loop for i below per-thread collect i)))
                  (loop for id below threads collect id)))
    (format t "~&@@@ U3 lock wait p50=~dms p95=~dms（~d 次写入）~%"
            p50 p95 n)))

(finish "IMAGE-WRITE-LOCK")
