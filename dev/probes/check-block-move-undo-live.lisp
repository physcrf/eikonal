;;; check-block-move-undo-live.lisp --- block-move-down must be one undo step.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-block-move-undo-live.lisp
;;;
;;; 2026-12-12 的 reorder-list 任务实测：block-move-down 返回 OK、保存也成功，但
;;; undo 两次顺序不变。原因是 MOVE-BLOCK-IN-DOCUMENT 的 DOCUMENT-REPLACE 没盖
;;; session 章，session 的 undo 栈看不到。修后这里在离屏 frame 里打开两行列表，
;;; 移一次、undo 一次，断言顺序回到原样；再 redo 回到交换后的顺序。
(cl:in-package #:cl-user)

(defparameter *state*
  (merge-pathnames "eikonal-block-move-undo/" (uiop:temporary-directory)))
(defparameter *page* (merge-pathnames "move-undo.eikon" *state*))
(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *page*)
(with-open-file (out *page* :direction :output :if-exists :supersede
                          :external-format :utf-8)
  (format out "(preamble :version 1 :requires () :title \"Move undo\")~%")
  (format out "(document~%")
  (format out "  (block-page :heading (list \"Title\") :attributes (:level 1))~%")
  (format out "  (block-page :list-item (list \"First item\") :attributes (:indent 0))~%")
  (format out "  (block-page :list-item (list \"Second item\") :attributes (:indent 0)))~%"))

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-open :command-table global-table)
    ((path 'string))
  (open-path path))
(cl:in-package #:cl-user)

(defun page-text ()
  (eikonal.editor.platform::editor-call-on-frame
   *frame*
   (lambda ()
     (let* ((pane (eikonal.editor.base:frame-main-surface-pane *frame*))
            (session (and pane
                          (eikonal.editor.surface:document-surface-session pane)))
            (document (and session (eikonal.editor.base::session-document session))))
       (list :revision (and document
                            (eikonal.document:document-revision document))
             :text (and document
                        (eikonal.document:document-plain-text document)))))))

(defun move-first-down ()
  (eikonal.editor.platform::editor-call-on-frame
   *frame*
   (lambda ()
     (let ((eikonal.clim:*application-frame* *frame*))
       (multiple-value-bind (frame pane session)
           (eikonal.editor.surface::structure-edit-target)
         (declare (ignore frame pane))
         (let* ((document (eikonal.editor.base::session-document session))
                (block (eikonal.document:document-node-at document 1)))
           (eikonal.editor.surface::move-top-level-block block :down)))))))

(defun call-command (name)
  (eikonal.editor.platform:platform-call-command name '() :frame *frame*))

(defun heading-level-now ()
  (eikonal.editor.platform::editor-call-on-frame
   *frame*
   (lambda ()
     (let* ((pane (eikonal.editor.base:frame-main-surface-pane *frame*))
            (session (and pane
                          (eikonal.editor.surface:document-surface-session pane)))
            (document (and session (eikonal.editor.base::session-document session)))
            (block (and document (eikonal.document:document-node-at document 0))))
       (and block (eikonal.editor.surface:heading-level block))))))

(defun demote-heading-and-level ()
  (eikonal.editor.platform::editor-call-on-frame
   *frame*
   (lambda ()
     (let ((eikonal.clim:*application-frame* *frame*))
       (multiple-value-bind (frame pane session)
           (eikonal.editor.surface::structure-edit-target)
         (declare (ignore frame pane))
         (let* ((document (eikonal.editor.base::session-document session))
                (block (eikonal.document:document-node-at document 0)))
           (eikonal.editor.surface:heading-level
            (eikonal.editor.surface:change-heading-level block 1))))))))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "block move undo"))
       (check "离屏 editor frame 起来"
              (loop repeat 9000
                    until (and *frame* (eikonal.editor.api:editor-window *frame*))
                    do (sleep 0.01)
                    finally (return (and *frame*
                                         (eikonal.editor.api:editor-window *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* (list 'eikonal.editor.base::com-probe-open (namestring *page*)))
       (loop repeat 600
             until (let ((description
                           (ignore-errors
                             (eikonal.editor.chat:editor-page-description *frame*))))
                     (and description
                          (string= (namestring (getf description :path))
                                   (namestring *page*))))
             do (sleep 0.02))
       (sleep 0.3)
       (let* ((before (page-text))
              (revision (getf before :revision)))
         (check "原顺序 First/Second"
                (and (search "TitleFirst itemSecond item" (getf before :text)) t)
                (getf before :text))
         (move-first-down)
         (let ((after-move (page-text)))
           (format t "~&@@@ move: ~s~%" (getf after-move :revision))
           (check "移动后 Second/First"
                  (and (search "TitleSecond itemFirst item" (getf after-move :text)) t)
                  (getf after-move :text))
           (check "移动 bump revision"
                  (> (or (getf after-move :revision) 0) (or revision 0)))
           (call-command "undo")
           (let ((after-undo (page-text)))
             (format t "~&@@@ undo: ~s~%" (getf after-undo :revision))
             (check "一次 undo 回到 First/Second"
                    (and (search "TitleFirst itemSecond item" (getf after-undo :text)) t)
                    (getf after-undo :text)))
           (call-command "redo")
           (let ((after-redo (page-text)))
             (check "redo 回到 Second/First"
                    (and (search "TitleSecond itemFirst item" (getf after-redo :text)) t)
                    (getf after-redo :text)))
           ;; The same replace-top-level-block path backs heading level and list
           ;; indent; demote the heading and undo it.
           (let ((level (demote-heading-and-level)))
             (check "标题降级后 level 2" (= level 2) (format nil "level=~a" level))
             (call-command "undo")
             (let ((restored (heading-level-now)))
               (check "一次 undo 恢复标题 level 1" (= restored 1)
                      (format nil "level=~a" restored)))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(ignore-errors (uiop:delete-directory-tree *state* :validate t))

(format t "~&@@@ BLOCK-MOVE-UNDO：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
