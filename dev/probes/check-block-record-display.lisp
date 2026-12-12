;;; check-block-record-display.lisp --- CG1.3: display creates block records.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-block-record-display.lisp
;;;
;;; Opens a Markdown file with a fenced code block, enables the opt-in
;;; *RECORD-BLOCK-BOXES* switch, forces a redisplay and counts
;;; TYPESET-BLOCK-RECORD instances in the pane's output history.  The switch is
;;; turned off again; default painting is untouched.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.markdown" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *result* nil)
(defvar *ids* nil)
(defvar *cvs* nil)
(defvar *error* nil)

(defparameter *document-path*
  (format nil "/tmp/eikonal-block-record-~d.md" (random 1000000)))

(with-open-file (out *document-path* :direction :output :if-exists :supersede)
  (format out "# Block record probe~%~%```lisp~%(+ 1 2)~%```~%~%tail~%"))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-block-record-display :command-table global-table) ()
  (setf cl-user::*result* nil
        cl-user::*error* nil)
  (handler-case
      (progn
        (eikonal.editor.base::open-path cl-user::*document-path*)
        (let ((pane (eikonal.editor.api:editor-window eikonal.clim:*application-frame*)))
          (setf eikonal.typesetting.clim:*record-block-boxes* t)
          (unwind-protect
               (eikonal.clim:redisplay-frame-pane
                eikonal.clim:*application-frame* pane :force-p t)
            (setf eikonal.typesetting.clim:*record-block-boxes* nil))
          (setf eikonal.typesetting.clim:*record-block-boxes* t)
          (unwind-protect
               (eikonal.clim:redisplay-frame-pane
                eikonal.clim:*application-frame* pane :force-p t)
            (setf eikonal.typesetting.clim:*record-block-boxes* nil))
          (let ((count 0)
                (ids 0)
                (cvs '()))
            ;; CG4.1 retained content 把一帧包进 content record，块记录嵌在
            ;; 它的子树里；只映射 history 的子节点看不到（探针 2026-12-12 红）。
            (labels ((walk (record)
                       (eikonal.clim:map-over-output-records
                        (lambda (child)
                          (when (typep child
                                       'eikonal.typesetting.clim:typeset-block-record)
                            (incf count)
                            (when (eikonal.typesetting.clim:typeset-block-record-unique-id
                                   child)
                              (incf ids))
                            (push (eikonal.typesetting.clim:typeset-block-record-cache-value
                                   child)
                                  cvs))
                          (walk child))
                        record)))
              (walk (eikonal.clim:stream-output-history pane)))
            (setf cl-user::*ids* ids
                  cl-user::*cvs* (nreverse cvs))
            (eikonal.editor.platform::frame-screenshot
             eikonal.clim:*application-frame*
             :path "/home/crf/.quicklisp/local-projects/.scratch/block-record.png")
            (setf cl-user::*result* count))))
    (error (condition)
      (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(defun wait-until (predicate &key (seconds 15))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "eikonal block record display probe"))
       (check "块记录默认开启" eikonal.typesetting.clim:*record-block-boxes*)
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-block-record-display))
       (wait-until (lambda () (or *result* *error*)))
       (if *error*
           (check "块记录 display 探针没有报错" nil (princ-to-string *error*))
           (progn
             (check "display 为块盒创建 TYPESET-BLOCK-RECORD"
                    (and (integerp *result*) (plusp *result*))
                    (format nil "count=~s" *result*))
             (check "块记录带 block path 作 unique-id"
                    (and (integerp *ids*) (plusp *ids*))
                    (format nil "ids=~s" *ids*))
             (check "块记录带 block-key cache-value"
                    (and *cvs*
                         ;; CG4.1 之后 cache key 从 5 元组长了 font-key/
                         ;; node-count 两项；前两项仍是 revision/epoch。
                         (every (lambda (cv)
                                  (and (>= (length cv) 5)
                                       (first cv) (second cv)))
                                *cvs*)
                         (equal (first *cvs*) (second *cvs*)))
                    (format nil "first=~s" (first *cvs*))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (delete-file *document-path*)))

(format t "~&@@@ block record display：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ BLOCK-RECORD-DISPLAY-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ BLOCK-RECORD-DISPLAY-FAILED~%") (uiop:quit 1)))
