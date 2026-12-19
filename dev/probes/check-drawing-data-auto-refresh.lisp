;;; check-drawing-data-auto-refresh.lisp -- DD1.2 real-frame auto-refresh sample.
;;;
;;;   SDL_VIDEODRIVER=offscreen EIKONAL_AUTOSAVE=0 \
;;;     sbcl --non-interactive --disable-debugger \
;;;       --load dev/probes/check-drawing-data-auto-refresh.lisp
;;;
;;; Opens a page whose drawing reads a CSV, changes the CSV on disk while the
;;; editor frame is live and checks that the image data watch tick invalidates
;;; and redraws the drawing without touching the document revision.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames ".scratch/state-drawing-data-auto-refresh/"
                                   (uiop:getcwd))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(asdf:load-asd (merge-pathnames "../../code/eikon/eikonal.image.asd"
                                *load-truename*))
(asdf:load-asd (merge-pathnames "../../code/eikon/eikonal.eikon.generic.asd"
                                *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.eikon.generic" :silent t)
  (ql:quickload "eikonal.image" :silent t))

(defparameter *dir*
  (merge-pathnames "eikonal-data-auto-refresh/"
                   (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defun write-file (name text)
  (let ((path (merge-pathnames name *dir*)))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :if-does-not-exist :create
                              :external-format :utf-8)
      (write-string text out))
    path))

(defparameter *drawing-source*
  (format nil "(drawing :width 60 :height 40
     (data :id :p :path \"refresh.csv\" :format :csv
           :options (:header t :types ((\"x\" :number))))
     (for-each (row (rows :p))
       (circle :cx (expr (cell row \"x\")) :cy 20 :r 3 :fill \"#123456\")))"))
(write-file "refresh.csv" (format nil "x~%10~%"))
(defparameter *page-path*
  (write-file "refresh.eikon"
              (format nil "(preamble :version 1 :requires (\"eikonal.image\") :style :generic)~%(document~%  (drawing ~s))~%"
                      *drawing-source*)))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *opened* nil)
(defvar *captured* nil)
(defvar *object* nil)
(defvar *document* nil)
(defvar *revision* nil)
(defvar *revision-after* nil)
(defvar *initial-key* nil)
(defvar *key-after-tick* nil)
(defvar *final-key* nil)
(defvar *failure* nil)
(defvar *open-error* nil)
(defvar *capture-error* nil)

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-data-auto-refresh-open :command-table global-table) ()
  (setf cl-user::*open-error* nil cl-user::*opened* nil)
  (handler-case
      (progn
        (eikonal.editor.base::open-path (namestring cl-user::*page-path*))
        (let* ((frame eikonal.clim:*application-frame*)
               (pane (or (eikonal.editor.api:frame-main-surface-pane frame)
                         (eikonal.editor.api:editor-window frame)))
               (session (eikonal.editor.surface:document-surface-session pane))
               (document (eikonal.editor.api:session-document session))
               (object (find-if (lambda (object)
                                  (typep object 'eikonal.image:image-object))
                                (eikonal.document:document-objects document))))
          (setf cl-user::*object* object
                cl-user::*document* document
                cl-user::*revision* (eikonal.document:document-revision document))
          (eikonal.image:image-object-pattern object)
          (setf cl-user::*initial-key*
                (eikonal.image::%cache-key object))
          (eikonal.clim:redisplay-frame-panes frame :force-p t)))
    (error (condition) (setf cl-user::*open-error* condition)))
  (setf cl-user::*opened* t))

(define-internal-command (com-probe-data-auto-refresh-capture :command-table global-table) ()
  (setf cl-user::*capture-error* nil cl-user::*captured* nil)
  (handler-case
      (let ((object cl-user::*object*))
        (setf cl-user::*key-after-tick* (eikonal.image::%cache-key object))
        (eikonal.image:image-object-pattern object)
        (setf cl-user::*final-key* (eikonal.image::%cache-key object)
              cl-user::*failure* (eikonal.image:image-object-failure-reason object)
              cl-user::*revision-after*
              (eikonal.document:document-revision cl-user::*document*)))
    (error (condition) (setf cl-user::*capture-error* condition)))
  (setf cl-user::*captured* t))
(cl:in-package #:cl-user)

(defun wait-until (predicate &key (seconds 15))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "eikonal drawing data auto refresh probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until
                    (lambda ()
                      (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-data-auto-refresh-open))
       (wait-until (lambda () *opened*))
       (check "页面打开并读取初始数据"
              (and (null *open-error*)
                   *object*
                   *initial-key*)
              (format nil "key=~s error=~s" *initial-key* *open-error*))
       ;; Change the file on disk; the live frame's watch tick should sweep it.
       (write-file "refresh.csv" (format nil "x~%40~%"))
       (sleep 2.5)
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-data-auto-refresh-capture))
       (wait-until (lambda () *captured*))
       (check "watch tick 使依赖数据绘图失效并重新读取"
              (and (null *capture-error*)
                   *final-key*
                   (not (equal (nth 4 *final-key*) (nth 4 *initial-key*))))
              (format nil "before=~s after-tick=~s final=~s error=~s failure=~s"
                      *initial-key* *key-after-tick* *final-key*
                      *capture-error* *failure*))
       (check "数据刷新不改变文档 revision"
              (= *revision* *revision-after*)
              (format nil "~s -> ~s" *revision* *revision-after*)))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ DRAWING-DATA-AUTO-REFRESH：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ DRAWING-DATA-AUTO-REFRESH-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ DRAWING-DATA-AUTO-REFRESH-FAILED~%") (uiop:quit 1)))
