;;; check-eikon-captions-gui.lisp -- DE1.1: captions and table headers in an
;;; offscreen editor frame.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-eikon-captions-gui.lisp
;;;
;;; Builds a page with a figure caption, a table with a caption and two header
;;; rows, and a code block with a caption; opens it in an offscreen editor and
;;; screenshots the pane.  Captions are editable :CAPTION child blocks.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames ".scratch/state-de1-captions-gui/"
                                   (uiop:getcwd))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.eikon.generic" :silent t)
  (ql:quickload "eikonal.math" :silent t)
  (ql:quickload "eikonal.image" :silent t))

(defun probe-text (string)
  (eikonal.document:make-text-run string))
(defun probe-caption (string)
  (eikonal.document:make-block :caption (list (probe-text string))))
(defun probe-cell (string)
  (eikonal.document:make-block :table-cell (list (probe-text string))))
(defun probe-row (&rest texts)
  (eikonal.document:make-block :table-row (mapcar #'probe-cell texts)))

(defparameter *document-path*
  (format nil "/tmp/eikonal-de1-captions-gui-~d.eikon" (random 1000000)))
(let* ((fixture (namestring
                 (merge-pathnames "code/eikon/tests/fixtures/static.png"
                                  (uiop:getcwd))))
       (image (eikonal.image:make-image fixture))
       (figure (eikonal.document:make-block
                :figure
                (list (eikonal.document:make-inline-object image)
                      (probe-caption "Figure caption"))
                :attributes '(:label "fig/cap")))
       (table (eikonal.document:make-block
               :table
               (list (probe-caption "Table caption")
                     (probe-row "Head 1" "Head 2" "Head 3")
                     (probe-row "Head A" "Head B" "Head C")
                     (probe-row "Data 1" "Data 2" "Data 3"))
               :attributes '(:label "tab/cap" :header-rows 2)))
       (code (eikonal.document:make-block
              :code
              (list (probe-caption "Code caption")
                    (probe-text "(defun hello (name)")
                    (eikonal.document:make-line-break)
                    (probe-text "  (format t \"hi ~a\" name)))"))
              :attributes '(:label "code/cap" :language "lisp")))
       (document
         (eikonal.eikon:make-eikon-document
          :nodes (list (probe-text "DE1 captions and table header rows")
                       (eikonal.document:make-line-break)
                       figure
                       (eikonal.document:make-line-break)
                       table
                       (eikonal.document:make-line-break)
                       code)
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
(defvar *caption-count* -1)
(defvar *header-rows* -1)
(defvar *caption-kinds-ok* nil)
(defvar *missing* -1)
(defvar *shot* (namestring (merge-pathnames ".scratch/de1-captions-gui.ppm"
                                            (uiop:getcwd))))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-de1-captions :command-table global-table) ()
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
            (let ((captions '())
                  (header-rows nil))
              (loop for i below (eikonal.document:document-node-count document)
                    for node = (eikonal.document:document-node-at document i)
                    when (and (eq (eikonal.document:node-kind node) :block)
                              (member (eikonal.document:node-block-kind node)
                                      '(:figure :table :code) :test #'eq))
                      do (let ((caption
                                 (eikonal.document::block-caption-node node)))
                           (when caption (push caption captions))
                           (when (eq (eikonal.document:node-block-kind node) :table)
                             (setf header-rows
                                   (eikonal.document::table-header-rows node)))))
              (setf cl-user::*caption-count* (length captions)
                    cl-user::*header-rows* header-rows
                    cl-user::*caption-kinds-ok*
                    (every (lambda (caption)
                             (eq (eikonal.document:node-block-kind caption)
                                 :caption))
                           captions))))))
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
              :name "eikonal de1 captions gui probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until
                    (lambda ()
                      (and *frame*
                           (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-de1-captions))
       (wait-until (lambda () (or *done* *error*)))
       (if *error*
           (check "题注样张 GUI 探针没有报错" nil (princ-to-string *error*))
           (progn
             (check "题注样张解析出 3 个题注块" (eql *caption-count* 3)
                    (format nil "captions=~s" *caption-count*))
             (check "题注块都是规范 :CAPTION" *caption-kinds-ok*)
             (check "题注样张表格保留 :header-rows 2"
                    (eql *header-rows* 2)
                    (format nil "header-rows=~s" *header-rows*))
             (check "题注样张没有缺字" (zerop *missing*)
                    (format nil "missing=~s" *missing*))
             (check "题注样张截图已写入"
                    (and (probe-file *shot*)
                         (with-open-file (in *shot*
                                             :element-type '(unsigned-byte 8))
                           (plusp (file-length in))))
                    *shot*))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ DE1-CAPTIONS-GUI：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ DE1-CAPTIONS-GUI-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ DE1-CAPTIONS-GUI-FAILED~%") (uiop:quit 1)))
