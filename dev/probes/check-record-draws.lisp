;;; check-record-draws.lisp --- CG1.3: record path actually paints.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-record-draws.lisp

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0) (defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defparameter *doc* (format nil "/tmp/eikonal-record-draw-~d.md" (random 1000000)))
(defparameter *blank* (format nil "/tmp/eikonal-record-blank-~d.md" (random 1000000)))
(with-open-file (o *doc* :direction :output :if-exists :supersede)
  (format o "# Record draw~%~%visible text~%~%```lisp~%(+ 1 2)~%```~%"))
(with-open-file (o *blank* :direction :output :if-exists :supersede)
  (format o "x~%"))

(defvar *frame* nil) (defvar *process* nil) (defvar *out* nil) (defvar *error* nil)
(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))
(defun shot (path)
  (eikonal.editor.platform::frame-screenshot *frame* :path path :format :png))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-record-draws :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*out* nil)
  (handler-case
      (progn
        (eikonal.editor.base::open-path cl-user::*doc*)
        (sleep 0.2)
        (eikonal.editor.surface:document-surface-refresh eikonal.clim:*application-frame*)
        (cl-user::shot "/home/crf/.quicklisp/local-projects/.scratch/rec-a.png")
        (eikonal.editor.base::open-path cl-user::*blank*)
        (sleep 0.2)
        (eikonal.editor.surface:document-surface-refresh eikonal.clim:*application-frame*)
        (cl-user::shot "/home/crf/.quicklisp/local-projects/.scratch/rec-blank.png")
        (eikonal.editor.base::open-path cl-user::*doc*)
        (sleep 0.2)
        (eikonal.editor.surface:document-surface-refresh eikonal.clim:*application-frame*)
        (cl-user::shot "/home/crf/.quicklisp/local-projects/.scratch/rec-b.png")
        (setf cl-user::*out* t))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(defun pixel-diff (a b)
  (let* ((out (uiop:run-program (list "compare" "-metric" "AE" a b "null:")
                                :output :string :error-output :output
                                :ignore-error-status t))
         (text (string-trim '(#\Space #\Tab #\Newline) out)))
    (parse-integer (subseq text 0 (or (position #\Space text) (length text))))))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "record draw probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-record-draws))
       (wait-until (lambda () (or *out* *error*)) :seconds 8)
       (if *error*
           (check "record draw 探测无错误" nil (princ-to-string *error*))
           (let ((ab (pixel-diff "/home/crf/.quicklisp/local-projects/.scratch/rec-a.png"
                                 "/home/crf/.quicklisp/local-projects/.scratch/rec-b.png"))
                 (blank-b (pixel-diff "/home/crf/.quicklisp/local-projects/.scratch/rec-blank.png"
                                      "/home/crf/.quicklisp/local-projects/.scratch/rec-b.png")))
             (check "重新打开后 record 路径画面与首次一致（AE≤3000）"
                    (<= ab 3000) (format nil "AE=~s" ab))
             (check "record 路径画面不是空白（与 blank 不同）"
                    (> blank-b 1000) (format nil "blank-diff=~s" blank-b)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (delete-file *doc*))
  (ignore-errors (delete-file *blank*)))

(format t "~&@@@ RECORD-DRAWS：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ RECORD-DRAWS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ RECORD-DRAWS-FAILED~%") (uiop:quit 1)))
