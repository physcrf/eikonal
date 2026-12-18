;;; check-math-render-gui.lisp --- MF2.5: representative formulas in the real frame.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-math-render-gui.lisp
;;;
;;; Opens a page-valid .eikon document with MSAM/MSBM (\mathbb, \lesssim),
;;; fractions, bold Greek and \text, renders it in an offscreen editor frame,
;;; and screenshots the pane.  The screenshot is the visual acceptance artefact;
;;; the checks also assert that all four formula objects were created and that
;;; none of their glyphs fell back to a missing-glyph box.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames ".scratch/state-mf2-render-gui/"
                                   (uiop:getcwd))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defparameter *document-path*
  (format nil "/tmp/eikonal-mf2-render-gui-~d.eikon" (random 1000000)))
(with-open-file (out *document-path* :direction :output :if-exists :supersede
                     :external-format :utf-8)
  (format out "~a~%~a~%~a~%~a~%~a~%~a~%~a~%"
          "(preamble :version 1 :requires (\"eikonal.math\") :title \"MF2 sample\")"
          "(document"
          "\"MF2 formula sample:\" :line"
          "(eikonal.math:math (eikonal.math:seq (eikonal.math:mathbb #\\R) #\\≲ 1) :style :display) :line"
          "(eikonal.math:math (eikonal.math:seq #\\x #\\= (eikonal.math:frac (eikonal.math:seq #\\n #\\( #\\n #\\+ 1 #\\)) 2)) :style :display) :line"
          "(eikonal.math:math (eikonal.math:seq (eikonal.math:bm #\\ξ) #\\= #\\V (eikonal.math:bm #\\Ψ)) :style :display) :line"
          "(eikonal.math:math (eikonal.math:text \"Hi 2026!\") :style :display))"))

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
(defvar *missing* -1)
(defvar *shot* (namestring (merge-pathnames ".scratch/mf2-render-gui.ppm" (uiop:getcwd))))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-mf2-render :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*done* nil)
  (handler-case
      (progn
        (eikonal.editor.base::open-path cl-user::*document-path*)
        (let* ((frame eikonal.clim:*application-frame*)
               (pane (or (eikonal.editor.api:frame-main-surface-pane frame)
                         (eikonal.editor.api:editor-window frame)))
               (session (eikonal.editor.surface:document-surface-session pane))
               (document (and session (eikonal.editor.api:session-document session))))
          (clrhash eikonal.math.typesetting::*missing-math-glyph-warned*)
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
          (eikonal.editor.platform::frame-screenshot frame :path cl-user::*shot*)
          (setf cl-user::*missing*
                (hash-table-count eikonal.math.typesetting::*missing-math-glyph-warned*))
          (setf cl-user::*formulas*
                (loop for i below (if document (eikonal.document:document-node-count document) 0)
                      for node = (and document (eikonal.document:document-node-at document i))
                      when (and (eq (eikonal.document:node-kind node) :inline-object)
                                (typep (eikonal.document:node-object node)
                                       'eikonal.math:formula))
                        count t))))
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
              :name "eikonal mf2 render probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame* '(eikonal.editor.base::com-probe-mf2-render))
       (wait-until (lambda () (or *done* *error*)))
       (if *error*
           (check "MF2 样张 GUI 探针没有报错" nil (princ-to-string *error*))
           (progn
             (check "样张解析出 4 个公式" (eql *formulas* 4)
                    (format nil "formulas=~s" *formulas*))
             (check "样张公式没有缺字" (zerop *missing*)
                    (format nil "missing=~s" *missing*))
             (check "样张截图已写入"
                    (and (probe-file *shot*)
                         (with-open-file (in *shot* :element-type '(unsigned-byte 8))
                           (plusp (file-length in))))
                    *shot*))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ MF2-RENDER-GUI：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ MF2-RENDER-GUI-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ MF2-RENDER-GUI-FAILED~%") (uiop:quit 1)))
