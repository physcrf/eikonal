;;; check-math-mnsymbol-gui.lisp -- MF1: mode formulas in an offscreen editor frame.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-math-mnsymbol-gui.lisp
;;;
;;; Builds a page-valid .eikon document with a CM formula and three mode formulas
;;; (simple/big-op, fence/radical/alphabet/prime, composite/fallback), opens it in
;;; an offscreen editor frame, and screenshots the pane.  The formulas are written
;;; with the public :mnsymbol-p attribute, so this also exercises page load in the
;;; real editor rather than only in the document codec.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames ".scratch/state-mf1-mnsymbol-gui/"
                                   (uiop:getcwd))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defun mode-math (source)
  (eikonal.math:math (eikonal.math:latex-string->node source) :mnsymbol-p t))

(defparameter *document-path*
  (format nil "/tmp/eikonal-mf1-mnsymbol-gui-~d.eikon" (random 1000000)))
(let* ((common-source
        "a+b=c,\\ \\sum_{i=1}^{n} a_i,\\ \\int_0^1 f(x)\\,dx")
       (fence-source
        "\\left(\\frac{a}{b}\\right),\\ \\bigl[x\\bigr],\\ \\sqrt{\\frac{a}{b}},\\ \\mathcal{A}+\\mathcal{K},\\ x'")
       (composite-source
        "a\\neq b,\\ a\\cdots b,\\ a\\mapsto b,\\ a\\longmapsto b,\\ \\iint f,\\ a\\lesssim b")
       (cm-formula (eikonal.math:math (eikonal.math:latex-string->node common-source)))
       (mode-formula-1 (mode-math common-source))
       (mode-formula-2 (mode-math fence-source))
       (mode-formula-3 (mode-math composite-source))
       (document
         (eikonal.eikon:make-eikon-document
          :nodes (list (eikonal.document:make-text-run "CM: ")
                       (eikonal.document:make-inline-object cm-formula)
                       (eikonal.document:make-line-break)
                       (eikonal.document:make-text-run "Mode: ")
                       (eikonal.document:make-inline-object mode-formula-1)
                       (eikonal.document:make-line-break)
                       (eikonal.document:make-inline-object mode-formula-2)
                       (eikonal.document:make-line-break)
                       (eikonal.document:make-inline-object mode-formula-3)))))
  (eikonal.eikon:eikon-document-save document *document-path*))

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
(defvar *mode-formulas* 0)
(defvar *cm-formulas* 0)
(defvar *missing* -1)
(defvar *shot* (namestring (merge-pathnames ".scratch/mf1-mnsymbol-gui.ppm"
                                            (uiop:getcwd))))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-mf1-mnsymbol :command-table global-table) ()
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
                (hash-table-count
                 eikonal.math.typesetting::*missing-math-glyph-warned*))
          (when document
            (loop for i below (eikonal.document:document-node-count document)
                  for node = (eikonal.document:document-node-at document i)
                  when (and (eq (eikonal.document:node-kind node) :inline-object)
                            (typep (eikonal.document:node-object node)
                                   'eikonal.math:formula))
                    do (incf cl-user::*formulas*)
                       (if (eikonal.math::formula-mnsymbol-p
                            (eikonal.document:node-object node))
                           (incf cl-user::*mode-formulas*)
                           (incf cl-user::*cm-formulas*))))))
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
              :name "eikonal mf1 mnsymbol gui probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until
                    (lambda ()
                      (and *frame*
                           (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (check "页面文件含 mode 公式的 :mnsymbol-p t"
              (search ":mnsymbol-p t"
                      (uiop:read-file-string *document-path*)))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-mf1-mnsymbol))
       (wait-until (lambda () (or *done* *error*)))
       (if *error*
           (check "模式样张 GUI 探针没有报错" nil (princ-to-string *error*))
           (progn
             (check "模式样张解析出 4 个公式" (eql *formulas* 4)
                    (format nil "formulas=~s" *formulas*))
             (check "模式样张有 3 个模式公式与 1 个 CM 公式"
                    (and (eql *mode-formulas* 3)
                         (eql *cm-formulas* 1))
                    (format nil "mode=~s cm=~s"
                            *mode-formulas* *cm-formulas*))
             (check "模式样张没有缺字" (zerop *missing*)
                    (format nil "missing=~s" *missing*))
             (check "模式样张截图已写入"
                    (and (probe-file *shot*)
                         (with-open-file (in *shot*
                                             :element-type '(unsigned-byte 8))
                           (plusp (file-length in))))
                    *shot*))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ MF1-MNSYMBOL-GUI：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ MF1-MNSYMBOL-GUI-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ MF1-MNSYMBOL-GUI-FAILED~%") (uiop:quit 1)))
