;;; check-de2-display-visual.lisp -- DE2 real-frame visual sample.
;;;
;;;   SDL_VIDEODRIVER=offscreen EIKONAL_AUTOSAVE=0 \
;;;     sbcl --non-interactive --disable-debugger --load dev/probes/check-de2-display-visual.lisp
;;;
;;; Opens a page with styled heading, list marker, display equation, caption
;;; prefix, cross-reference and footnote reference/text markers; checks the
;;; frame renders without an error or missing math glyph and captures a shot.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames ".scratch/state-de2-display-visual/"
                                   (uiop:getcwd))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.eikon.generic" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defparameter *document-path*
  (format nil "/tmp/eikonal-de2-display-visual-~d.eikon" (random 1000000)))
(defparameter *shot*
  (namestring (merge-pathnames ".scratch/de2-display-visual.ppm"
                               (uiop:getcwd))))
(with-open-file (out *document-path* :direction :output
                     :if-exists :supersede :if-does-not-exist :create
                     :external-format :utf-8)
  (write-string
   "(preamble :version 1 :requires (\"eikonal.eikon\" \"eikonal.math\") :style :generic
 :functions ((:heading-label
              (lambda (ctx) (list (make-text-run \"H \" :attributes '(:bold t)))))
             (:list-marker
              (lambda (ctx) (list (make-text-run \"L \" :attributes '(:bold t)))))
             (:equation-label
              (lambda (ctx) (list (make-text-run \"E\" :attributes '(:bold t)))))
             (:caption-prefix
              (lambda (ctx) (list (make-text-run \"C\" :attributes '(:bold t)))))
             (:reference-label
              (lambda (ctx)
                (list (make-text-run \"R\" :attributes '(:bold t))
                      (make-text-run \"1\"))))
             (:footnote-marker
              (lambda (ctx)
                (if (eql (getf ctx :mode) :reference)
                    (list (make-text-run \"M\" :attributes '(:bold t)))
                    (list (make-text-run \"[M]\" :attributes '(:bold t))))))))
(document
 (block :heading (list \"Target\") :attributes (list :heading-level 1 :label \"sec\"))
 (block :paragraph (list \"See \" (xref \"sec\") \" and \" (footnote (document \"note\")) \".\"))
 (block :list-item (list \"Item\") :attributes (list :marker \"1.\"))
 (math (seq \"x\"))
 (block :code (list (block :caption (list \"Cap\")) \"line\") :attributes (list :label \"code/x\")))"
   out))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *done* nil)
(defvar *error* nil)
(defvar *missing* -1)
(defvar *node-count* -1)

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-de2-display-visual :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*done* nil)
  (handler-case
      (progn
        (eikonal.editor.base::open-path cl-user::*document-path*)
        (let* ((frame eikonal.clim:*application-frame*)
               (pane (or (eikonal.editor.api:frame-main-surface-pane frame)
                         (eikonal.editor.api:editor-window frame)))
               (session (eikonal.editor.surface:document-surface-session pane))
               (document (eikonal.editor.api:session-document session)))
          (clrhash eikonal.math.typesetting::*missing-math-glyph-warned*)
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
          (setf cl-user::*missing*
                (hash-table-count
                 eikonal.math.typesetting::*missing-math-glyph-warned*))
          (setf cl-user::*node-count*
                (and document
                     (eikonal.document:document-node-count document)))
          (eikonal.editor.platform::frame-screenshot
           frame :path cl-user::*shot*)))
    (error (condition) (setf cl-user::*error* condition)))
  (setf cl-user::*done* t))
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
              :name "eikonal de2 display visual probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until
                    (lambda ()
                      (and *frame*
                           (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-de2-display-visual))
       (wait-until (lambda () (or *done* *error*)))
       (if *error*
           (check "展示样式样张没有报错" nil (princ-to-string *error*))
           (progn
             (check "展示样式样张页面节点数"
                    (eql *node-count* 5)
                    (format nil "nodes=~s" *node-count*))
             (check "展示样式样张没有缺字"
                    (zerop *missing*)
                    (format nil "missing=~s" *missing*))
             (check "展示样式样张截图已写入"
                    (and (probe-file *shot*)
                         (with-open-file (in *shot*
                                             :element-type '(unsigned-byte 8))
                           (plusp (file-length in))))
                    *shot*))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ DE2-DISPLAY-VISUAL：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ DE2-DISPLAY-VISUAL-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ DE2-DISPLAY-VISUAL-FAILED~%") (uiop:quit 1)))
