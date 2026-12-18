;;; check-de1-footnote-edit.lisp -- DE1.3 object-edit body session probe.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-de1-footnote-edit.lisp
;;;
;;; Enters a footnote body as an object-edit session, edits it with the body
;;; session's own undo/redo, exits, verifies the main-document object edit and
;;; its undo/redo, and checks the main document stays the same shape.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames ".scratch/state-de1-footnote-edit/"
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
  (eikonal.eikon:make-eikon-document
   :nodes (list (probe-text "Initial footnote body."))))

(defparameter *document-path*
  (format nil "/tmp/eikonal-de1-footnote-edit-~d.eikon" (random 1000000)))
(defparameter *shot*
  (namestring (merge-pathnames ".scratch/de1-footnote-edit.ppm"
                               (uiop:getcwd))))
(defparameter *saved-path*
  (format nil "/tmp/eikonal-de1-footnote-edit-saved-~d.eikon"
          (random 1000000)))
(let* ((footnote (eikonal.eikon:make-footnote :body (probe-body)))
       (document
         (eikonal.eikon:make-eikon-document
          :fields (list (cons "title" "Footnote Edit"))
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
(defvar *results* nil)

(defun run-footnote-edit-probe (frame)
  (let* ((pane (or (eikonal.editor.api:frame-main-surface-pane frame)
                   (eikonal.editor.api:editor-window frame)))
         (main-session (eikonal.editor.surface:document-surface-session pane))
         (main-document (eikonal.editor.api:session-document main-session))
         (footnote (first (remove-if-not
                           (lambda (object)
                             (typep object 'eikonal.eikon:footnote-object))
                           (eikonal.document:document-objects main-document))))
         (initial (eikonal.document:document-object-plain-text footnote))
         (node-count (eikonal.document:document-node-count main-document))
         (undo-depth-before (eikonal.document:document-undo-depth main-document))
         (results (list :entered nil :style-eq nil :body-undo nil
                        :body-redo nil :exit-session nil :main-undo nil
                        :main-redo nil :initial initial)))
    (let ((path (eikonal.document:document-object-path main-document footnote)))
      (when path
        (eikonal.base:session-set-caret
         main-session (eikonal.document:make-document-position-path path 0))))
    (setf (getf results :object-at)
          (eq (eikonal.eikon::eikon-inline-object-at-position
               main-document
               (eikonal.editor.api:view-state-caret
                (eikonal.editor.api:session-view-state main-session)))
              footnote))
    (eikonal.document:edit-document-object footnote)
    (let* ((body-session (eikonal.editor.api:current-document-session))
           (body (eikonal.editor.api:session-document body-session))
           (session-now (eikonal.editor.surface:document-surface-session
                         (or (eikonal.editor.api:frame-main-surface-pane frame)
                             (eikonal.editor.api:editor-window frame)))))
      (setf (getf results :entered)
            (and (not (eq body-session main-session))
                 (eq body-session session-now)
                 (typep body 'eikonal.eikon:eikon-document))
            (getf results :body) body
            (getf results :style-eq)
            (eq (eikonal.eikon:eikon-document-style main-document)
                (eikonal.eikon:eikon-document-style body)))
      (flet ((insert (text)
               (let ((position (eikonal.document:document-end-position body)))
                 (eikonal.editor.api:session-edit
                  body-session :insert-text
                  :range (eikonal.document:make-document-range position position)
                  :nodes text))))
        (insert " [first edit]")
        (setf (getf results :body-after-first)
              (eikonal.document:document-plain-text body))
        (setf (getf results :body-undo)
              (eikonal.editor.api:session-undo body-session)
              (getf results :body-after-undo)
              (eikonal.document:document-plain-text body))
        (setf (getf results :body-redo)
              (eikonal.editor.api:session-redo body-session)
              (getf results :body-after-redo)
              (eikonal.document:document-plain-text body))
        (insert " [second edit]")
        (let ((position (eikonal.document:document-end-position body)))
          (eikonal.editor.api:session-edit
           body-session :insert-object
           :range (eikonal.document:make-document-range position position)
           :nodes (list (eikonal.document:make-inline-object
                         (eikonal.math:math (eikonal.math:seq 'x #\= 2))))))
        (setf (getf results :edited)
              (eikonal.document:document-plain-text body)
              (getf results :formula-inserted)
              (not (null (eikonal.document:document-objects
                          body :type 'eikonal.math:formula)))))
      (eikonal.editor.api:refresh-current-pane frame)
      (let ((pane (or (eikonal.editor.api:frame-main-surface-pane frame)
                      (eikonal.editor.api:editor-window frame))))
        (when pane
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))
      (eikonal.editor.platform::frame-screenshot frame :path *shot*)
      (eikonal.eikon::eikon-exit-footnote-body-edit)
      (let* ((exit-session (eikonal.editor.api:current-document-session))
             (after-exit (eikonal.document:document-plain-text body)))
        (setf (getf results :exit-session) (eq exit-session main-session)
              (getf results :main-node-count) node-count
              (getf results :main-node-count-after)
              (eikonal.document:document-node-count main-document)
              (getf results :main-undo-depth)
              (eikonal.document:document-undo-depth main-document)
              (getf results :main-undo-depth-before) undo-depth-before
              (getf results :main-modified)
              (eikonal.base:tree-document-modified-p main-document)
              (getf results :active-after-exit)
              (eikonal.eikon::eikon-in-footnote-body-edit-p)
              (getf results :main-undo)
              (eikonal.editor.api:session-undo main-session)
              (getf results :body-after-main-undo)
              (eikonal.document:document-plain-text body)
              (getf results :formula-after-main-undo)
              (not (null (eikonal.document:document-objects
                          body :type 'eikonal.math:formula)))
              (getf results :main-redo)
              (eikonal.editor.api:session-redo main-session)
              (getf results :body-after-main-redo)
              (eikonal.document:document-plain-text body)
              (getf results :formula-after-main-redo)
              (not (null (eikonal.document:document-objects
                          body :type 'eikonal.math:formula))))
        (eikonal.eikon:eikon-document-save main-document *saved-path*)
        (let* ((reloaded (eikonal.eikon:eikon-document-load *saved-path*))
               (reloaded-footnote
                 (first (remove-if-not
                         (lambda (object)
                           (typep object 'eikonal.eikon:footnote-object))
                         (eikonal.document:document-objects reloaded))))
               (reloaded-endnotes
                 (eikonal.document:document-display-endnotes reloaded)))
          (setf (getf results :reloaded-body-text)
                (and reloaded-footnote
                     (eikonal.document:document-object-plain-text
                      reloaded-footnote))
                (getf results :reloaded-formula-p)
                (and reloaded-footnote
                     (not (null (eikonal.document:document-objects
                                 (eikonal.eikon:footnote-body reloaded-footnote)
                                 :type 'eikonal.math:formula))))
                (getf results :reloaded-endnotes-text)
                (and reloaded-endnotes
                     (eikonal.document:document-plain-text reloaded-endnotes))))))
    results))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-de1-footnote-edit :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*done* nil cl-user::*results* nil)
  (handler-case
      (progn
        (eikonal.editor.base::open-path cl-user::*document-path*)
        ;; The command loop may hold a transaction on the pre-open *scratch*
        ;; buffer; the probe is one command, so suspend that outer transaction
        ;; while the body object-edit and its main-document object-edit run.
        (eikonal.document:call-with-document-transaction-suspended
         (lambda ()
           (setf cl-user::*results*
                 (cl-user::run-footnote-edit-probe
                  eikonal.clim:*application-frame*)))))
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
              :name "eikonal de1 footnote edit gui probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until
                    (lambda ()
                      (and *frame*
                           (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-de1-footnote-edit))
       (wait-until (lambda () (or *done* *error*)))
       (if *error*
           (check "脚注正文编辑探针没有报错" nil (princ-to-string *error*))
           (let ((r *results*))
             (check "进入独立正文 session 且跟随主文档样式"
                    (and (getf r :entered) (getf r :style-eq))
                    (format nil "~s" r))
             (check "正文 session 内编辑可撤销/重做"
                    (and (search "[first edit]" (getf r :body-after-first))
                         (equal (getf r :body-after-undo) (getf r :initial))
                         (search "[first edit]" (getf r :body-after-redo)))
                    (format nil "~s" r))
             (check "退出后回到主 session 且主文档节点不变"
                    (and (getf r :exit-session)
                         (eql (getf r :main-node-count)
                              (getf r :main-node-count-after))
                         (not (getf r :active-after-exit)))
                    (format nil "~s" r))
             (check "主文档记成一条 object-edit"
                    (and (= (getf r :main-undo-depth)
                            (1+ (getf r :main-undo-depth-before)))
                         (getf r :main-modified))
                    (format nil "~s" r))
             (check "主文档 undo/redo 撤销/重做整段正文编辑"
                    (and (getf r :main-undo)
                         (equal (getf r :body-after-main-undo)
                                (getf r :initial))
                         (getf r :main-redo)
                         (search "[first edit]" (getf r :body-after-main-redo))
                         (search "[second edit]" (getf r :body-after-main-redo)))
                    (format nil "~s" r))
             (check "正文 session 内可插入行内公式并随主文档 undo/redo"
                    (and (getf r :formula-inserted)
                         (not (getf r :formula-after-main-undo))
                         (getf r :formula-after-main-redo))
                    (format nil "~s" r))
             (check "主文档的脚注标记处能取到脚注对象（C-c C-e 入口）"
                    (getf r :object-at)
                    (format nil "~s" r))
             (check "保存重开保留正文编辑、公式与注文区"
                    (and (search "[first edit]" (getf r :reloaded-body-text))
                         (search "[second edit]" (getf r :reloaded-body-text))
                         (getf r :reloaded-formula-p)
                         (search "[first edit]" (getf r :reloaded-endnotes-text))
                         (search "[second edit]" (getf r :reloaded-endnotes-text)))
                    (format nil "~s" r))
             (check "正文编辑会话截图已写入"
                    (and (probe-file *shot*)
                         (with-open-file (in *shot*
                                             :element-type '(unsigned-byte 8))
                           (plusp (file-length in))))
                    *shot*))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ DE1-FOOTNOTE-EDIT：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ DE1-FOOTNOTE-EDIT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ DE1-FOOTNOTE-EDIT-FAILED~%") (uiop:quit 1)))
