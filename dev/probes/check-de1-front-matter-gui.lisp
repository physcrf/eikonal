;;; check-de1-front-matter-gui.lisp -- DE1.2: title-band subtitle and keywords.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-de1-front-matter-gui.lisp
;;;
;;; Opens a page with a preamble title/subtitle and an editable :keywords block.
;;; The title band is a projection (no title-page block, so it is visible); the
;;; screenshot shows the title band subtitle and the generated 关键词 prefix.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames ".scratch/state-de1-front-matter-gui/"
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

(defparameter *document-path*
  (format nil "/tmp/eikonal-de1-front-matter-gui-~d.eikon" (random 1000000)))
(let* ((document
         (eikonal.eikon:make-eikon-document
          :fields (list (cons "title" "Front Matter Title")
                        (cons "subtitle" "A Subtitle for the Band"))
          :nodes (list (eikonal.document:make-block
                        :keywords (list (probe-text "alpha, beta, gamma")))
                       (eikonal.document:make-block
                        :abstract (list (probe-text "A short abstract.")))
                       (eikonal.document:make-block
                        :heading (list (probe-text "Body Section"))
                        :attributes '(:heading-level 1))
                       (probe-text "Body text."))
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
(defvar *band-title* nil)
(defvar *band-lines* nil)
(defvar *keywords-text* nil)
(defvar *missing* -1)
(defvar *shot* (namestring (merge-pathnames ".scratch/de1-front-matter-gui.ppm"
                                            (uiop:getcwd))))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-de1-front-matter :command-table global-table) ()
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
          (multiple-value-bind (title style ascent descent height lines step)
              (eikonal.editor.surface::document-surface-title-band pane)
            (declare (ignore style ascent descent height step))
            (setf cl-user::*band-title* title
                  cl-user::*band-lines* (mapcar #'car lines)))
          (when document
            (loop for i below (eikonal.document:document-node-count document)
                  for node = (eikonal.document:document-node-at document i)
                  when (and (typep node 'eikonal.document:block)
                            (eq (eikonal.document:node-block-kind node) :keywords))
                    do (setf cl-user::*keywords-text*
                             (eikonal.document:node-plain-text node))))))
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
              :name "eikonal de1 front matter gui probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until
                    (lambda ()
                      (and *frame*
                           (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-de1-front-matter))
       (wait-until (lambda () (or *done* *error*)))
       (if *error*
           (check "文前样张 GUI 探针没有报错" nil (princ-to-string *error*))
           (progn
             (check "标题带返回标题并画出副标题行"
                    (and (equal *band-title* "Front Matter Title")
                         (some (lambda (line)
                                 (search "A Subtitle for the Band" line))
                               *band-lines*))
                    (format nil "title=~s lines=~s"
                            *band-title* *band-lines*))
             (check "关键词块保留作者内容"
                    (equal *keywords-text* "alpha, beta, gamma")
                    (format nil "~s" *keywords-text*))
             (check "文前样张没有缺字" (zerop *missing*)
                    (format nil "missing=~s" *missing*))
             (check "文前样张截图已写入"
                    (and (probe-file *shot*)
                         (with-open-file (in *shot*
                                             :element-type '(unsigned-byte 8))
                           (plusp (file-length in))))
                    *shot*))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ DE1-FRONT-MATTER-GUI：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ DE1-FRONT-MATTER-GUI-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ DE1-FRONT-MATTER-GUI-FAILED~%") (uiop:quit 1)))
