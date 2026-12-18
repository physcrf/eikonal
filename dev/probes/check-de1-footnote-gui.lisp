;;; check-de1-footnote-gui.lisp -- DE1.3 marker rendering probe.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-de1-footnote-gui.lisp
;;;
;;; Opens a page with a footnote reference.  The continuous view currently shows
;;; the derived superscript marker (the endnote area and body editor are the
;;; remaining DE1.3 work); the probe checks the marker number is derived and the
;;; screenshot has no missing glyphs.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames ".scratch/state-de1-footnote-gui/"
                                   (uiop:getcwd))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.eikon.generic" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defun probe-text (string)
  (eikonal.document:make-text-run string))

(defun probe-body ()
  (eikonal.document:make-simple-document
   :nodes (list
           (probe-text "The footnote body is stored in the footnote object. ")
           (eikonal.document:make-inline-object
            (eikonal.math:make-math-formula
             (eikonal.math:seq (eikonal.math:var "x") #\= 1)
             :style :inline))
           (eikonal.document:make-block
            :paragraph (list (probe-text "Second note paragraph."))))))

(defparameter *document-path*
  (format nil "/tmp/eikonal-de1-footnote-gui-~d.eikon" (random 1000000)))
(let* ((footnote (eikonal.eikon:make-footnote :body (probe-body)))
       (document
         (eikonal.eikon:make-eikon-document
          :fields (list (cons "title" "Footnote Marker"))
          :nodes (list
                  (eikonal.document:make-block
                   :heading (list (probe-text "Body Section"))
                   :attributes '(:heading-level 1))
                  (eikonal.document:make-block
                   :paragraph
                   (list (probe-text "Alpha ")
                         (eikonal.document:make-inline-object footnote)
                         (probe-text " omega.")))
                  (eikonal.document:make-block
                   :paragraph (list (probe-text "End."))))
          :style (eikonal.eikon:find-eikon-style "generic")
          :style-name "generic")))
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
(defvar *footnote-numbers* nil)
(defvar *footnote-display* nil)
(defvar *endnote-text* nil)
(defvar *main-text* nil)
(defvar *main-node-count* nil)
(defvar *missing* -1)
(defvar *shot* (namestring (merge-pathnames ".scratch/de1-footnote-gui.ppm"
                                            (uiop:getcwd))))
(defvar *shot-repaint* (namestring (merge-pathnames ".scratch/de1-footnote-gui-repaint.ppm"
                                                   (uiop:getcwd))))

(defun layout-text (layout)
  "Concatenate all text-box strings in LAYOUT, including nested block boxes."
  (let ((pieces '()))
    (labels ((walk (box)
               (cond
                 ((typep box 'eikonal.typesetting:text-box)
                  (push (eikonal.typesetting:text-box-string box) pieces))
                 ((typep box 'eikonal.typesetting:block-box)
                  (dolist (child (eikonal.typesetting:vbox-children box))
                    (walk child)))
                 ((typep box 'eikonal.typesetting:line-box)
                  (dolist (child (eikonal.typesetting:line-box-boxes box))
                    (walk child)))
                 ((typep box 'eikonal.typesetting:hbox)
                  (dolist (child (eikonal.typesetting:hbox-children box))
                    (walk child)))
                 (t nil))))
      (loop for line across (eikonal.typesetting:layout-lines layout)
            do (walk line)))
    (apply #'concatenate 'string (nreverse pieces))))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-de1-footnote :command-table global-table) ()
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
          ;; Force a retained-content repaint/replay path and capture it separately.
          (eikonal.clim:repaint-sheet pane (eikonal.clim:sheet-region pane))
          (eikonal.editor.platform::frame-screenshot frame :path cl-user::*shot-repaint*)
          (setf cl-user::*missing*
                (hash-table-count
                 eikonal.math.typesetting::*missing-math-glyph-warned*))
          (when document
            (let* ((footnotes
                     (remove-if-not
                      (lambda (object)
                        (typep object 'eikonal.eikon:footnote-object))
                      (eikonal.document:document-objects document)))
                   (layout (eikonal.editor.surface:document-surface-layout pane))
                   (endnotes
                     (eikonal.editor.surface::document-surface-endnotes-layout pane)))
              (setf cl-user::*footnote-numbers*
                    (mapcar #'eikonal.eikon:footnote-number footnotes)
                    cl-user::*footnote-display*
                    (mapcar #'eikonal.document:document-object-display-text
                            footnotes)
                    cl-user::*endnote-text*
                    (and endnotes (cl-user::layout-text endnotes))
                    cl-user::*main-text*
                    (and layout (cl-user::layout-text layout))
                    cl-user::*main-node-count*
                    (eikonal.document:document-node-count document))))))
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
              :name "eikonal de1 footnote gui probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until
                    (lambda ()
                      (and *frame*
                           (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-de1-footnote))
       (wait-until (lambda () (or *done* *error*)))
       (if *error*
           (check "脚注样张 GUI 探针没有报错" nil (princ-to-string *error*))
           (progn
             (check "脚注标记编号在排版时派生"
                    (equal *footnote-numbers* '(1))
                    (format nil "~s" *footnote-numbers*))
             (check "脚注标记显示文本为 [1]"
                    (equal *footnote-display* '("[1]"))
                    (format nil "~s" *footnote-display*))
             (check "文末注文区显示注文正文与块"
                    (and (search "[1] The footnote body is stored in the footnote object."
                                 *endnote-text*)
                         (search "Second note paragraph." *endnote-text*))
                    (format nil "endnotes=~s" *endnote-text*))
             (check "注文区不在正文文档节点里"
                    (and (eql *main-node-count* 3)
                         (not (search "The footnote body is stored in the footnote object."
                                      *main-text*))
                         (not (search "Second note paragraph." *main-text*)))
                    (format nil "nodes=~s main=~s" *main-node-count* *main-text*))
             (check "脚注样张没有缺字" (zerop *missing*)
                    (format nil "missing=~s" *missing*))
             (check "脚注样张截图已写入"
                    (and (probe-file *shot*)
                         (with-open-file (in *shot*
                                             :element-type '(unsigned-byte 8))
                           (plusp (file-length in))))
                    *shot*)
             (check "重绘后截图已写入"
                    (and (probe-file *shot-repaint*)
                         (with-open-file (in *shot-repaint*
                                             :element-type '(unsigned-byte 8))
                           (plusp (file-length in))))
                    *shot-repaint*))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ DE1-FOOTNOTE-GUI：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ DE1-FOOTNOTE-GUI-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ DE1-FOOTNOTE-GUI-FAILED~%") (uiop:quit 1)))
