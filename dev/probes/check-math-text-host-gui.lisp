;;; check-math-text-host-gui.lisp --- MF2.2: the real frame paints \text in the host face.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-math-text-host-gui.lisp
;;;
;;; Opens a temporary .eikon document whose display formula contains \text,
;;; screenshots the frame with *TEXT-HOST-FONT-P* on and off, and compares the
;;; images.  The material change is the formula's \text glyphs, so a nonzero
;;; diff is the GUI proof that the document surface follows the host text face.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames ".scratch/state-mf2-text-host-gui/"
                                   (uiop:getcwd))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defparameter *document-path*
  (format nil "/tmp/eikonal-mf2-text-host-gui-~d.eikon" (random 1000000)))
(with-open-file (out *document-path* :direction :output :if-exists :supersede
                     :external-format :utf-8)
  (format out "(preamble :version 1 :requires (\"eikonal.math\") :title \"Host text\")~%(document \"Host text: \" (eikonal.math:math (eikonal.math:seq #\\x #\\= (eikonal.math:text \"Hi 2026!\")) :style :display))~%"))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *done* nil)
(defvar *error* nil)
(defvar *formulas* 0)
(defvar *default-host* nil)
(defvar *shot-on* (namestring (merge-pathnames ".scratch/mf2-text-host-gui-on.ppm" (uiop:getcwd))))
(defvar *shot-off* (namestring (merge-pathnames ".scratch/mf2-text-host-gui-off.ppm" (uiop:getcwd))))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-text-host :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*done* nil)
  (handler-case
      (progn
        (eikonal.editor.base::open-path cl-user::*document-path*)
        (let* ((frame eikonal.clim:*application-frame*)
               (pane (or (eikonal.editor.api:frame-main-surface-pane frame)
                         (eikonal.editor.api:editor-window frame))))
          (setf cl-user::*default-host* eikonal.math::*text-host-font-p*)
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
          (eikonal.editor.platform::frame-screenshot frame :path cl-user::*shot-on*)
          (setf eikonal.math::*text-host-font-p* nil)
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
          (eikonal.editor.platform::frame-screenshot frame :path cl-user::*shot-off*)
          (setf eikonal.math::*text-host-font-p* t)
          (let* ((session (eikonal.editor.surface:document-surface-session pane))
                 (document (and session (eikonal.editor.api:session-document session))))
            (setf cl-user::*formulas*
                  (loop for i below (if document (eikonal.document:document-node-count document) 0)
                        for node = (and document (eikonal.document:document-node-at document i))
                        when (and (eq (eikonal.document:node-kind node) :inline-object)
                                  (typep (eikonal.document:node-object node)
                                         'eikonal.math:formula))
                          count t)))))
    (error (condition) (setf cl-user::*error* condition)))
  (setf cl-user::*done* t))
(cl:in-package #:cl-user)

(defun wait-until (predicate &key (seconds 15))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))
(defun pixel-diff (a b)
  (let* ((out (uiop:run-program
               (list "compare" "-metric" "AE" a b "null:")
               :output :string :error-output :output :ignore-error-status t))
         (text (string-trim '(#\Space #\Tab #\Newline) out)))
    (parse-integer (subseq text 0 (or (position #\Space text) (length text))))))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "eikonal text host probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-text-host))
       (wait-until (lambda () (or *done* *error*)))
       (if *error*
           (check "\\text host text GUI 探针没有报错" nil (princ-to-string *error*))
           (progn
             (check "\\text 默认跟随宿主" (eq *default-host* t))
             (check "打开的文档里有公式" (eql *formulas* 1)
                    (format nil "formulas=~s" *formulas*))
             (let ((diff (pixel-diff *shot-on* *shot-off*)))
               (check "GUI 切换 host 字体后公式像素发生变化（>50）"
                      (> diff 50)
                      (format nil "diff=~s on=~a off=~a" diff *shot-on* *shot-off*))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ TEXT-HOST-GUI：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ TEXT-HOST-GUI-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ TEXT-HOST-GUI-FAILED~%") (uiop:quit 1)))
