;;; check-code-cell-ui.lisp --- code-cell card, clickable Run control, status chip.
;;;
;;;   sbcl --non-interactive --disable-debugger --load dev/probes/check-code-cell-ui.lisp
;;;
;;; Offscreen frame probe.  It clicks the header Run control through the real
;;; presentation translator, captures running/done screenshots, and checks the
;;; status label and result output.
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames ".scratch/state-code-cell-ui/"
                                   (uiop:getcwd))))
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

(defvar *path*
  (format nil "/tmp/eikonal-code-cell-ui-~d.eikon" (random 1000000)))
(defvar *shot-running*
  (format nil "~a" (merge-pathnames ".scratch/code-cell-ui-running.ppm"
                                    (uiop:getcwd))))
(defvar *shot-done*
  (format nil "~a" (merge-pathnames ".scratch/code-cell-ui-done.ppm"
                                    (uiop:getcwd))))
(defvar *frame* nil)
(defvar *process* nil)
(defvar *pane* nil)
(defvar *document* nil)
(defvar *cell* nil)
(defvar *done* nil)
(defvar *error* nil)
(defvar *click-info* nil)

(with-open-file (out *path* :direction :output
                          :if-exists :supersede
                          :if-does-not-exist :create
                          :external-format :utf-8)
  (write-string
   (format nil "(preamble :version 1 :requires ())~%(document (block :code-cell (list (block :code (list \"(progn (sleep 2) (+ 1 2))\") :attributes (:language \"lisp\"))) :attributes (:id \"c-ui\" :session \"default\")))~%")
   out))

(cl:in-package #:eikonal.editor.base)

(defun %find-code-cell-presentation (pane document)
  (let ((found nil))
    (eikonal.clim:map-over-output-records
     (lambda (record)
       (when (typep record 'eikonal.clim:presentation)
         (let ((object (eikonal.clim:presentation-object record)))
           (when (eikonal.presentation:presentation-handle-p object)
             (let* ((path (eikonal.presentation:presentation-handle-path object))
                    (node (and path
                               (eikonal.document:document-node-at-path
                                document path))))
               (when (and node
                          (eikonal.code-cell:code-cell-node-p node))
                 (setf found record)))))))
     (eikonal.clim:stream-output-history pane))
    found))

(define-internal-command (com-probe-ui-click :command-table global-table) ()
  (setf cl-user::*done* nil cl-user::*error* nil cl-user::*click-info* nil)
  (handler-case
      (progn
        (open-path cl-user::*path*)
        (let* ((frame eikonal.clim:*application-frame*)
               (pane (or (frame-main-surface-pane frame)
                         (editor-window frame)))
               (session (eikonal.editor.surface:document-surface-session pane))
               (document (eikonal.base:session-document session)))
          (setf cl-user::*pane* pane
                cl-user::*document* document
                cl-user::*cell* (eikonal.document:document-node-at document 0))
          (eikonal.editor.surface:document-surface-refresh pane)
          (let ((presentation (%find-code-cell-presentation pane document)))
            (when presentation
              (multiple-value-bind (x1 y1 x2 y2)
                  (eikonal.clim:bounding-rectangle* presentation)
                (multiple-value-bind (rx1 ry1 rx2 ry2)
                    (eikonal.typesetting:code-cell-run-button-rect
                     x1 y1 (- x2 x1))
                  (setf cl-user::*click-info*
                        (list :presentation presentation
                              :x1 x1 :y1 y1 :x2 x2 :y2 y2
                              :rx1 rx1 :ry1 ry1 :rx2 rx2 :ry2 ry2))
                  (let* ((cx (round (/ (+ rx1 rx2) 2)))
                         (cy (round (/ (+ ry1 ry2) 2)))
                         (scroll (eikonal.editor.surface::document-surface-scroll-value pane))
                         (layout (eikonal.editor.surface:document-surface-layout pane)))
                    (multiple-value-bind (layout-x layout-y)
                        (eikonal.editor.surface:document-surface-pane->layout-point
                         cx cy scroll pane)
                      (setf cl-user::*click-info*
                            (append cl-user::*click-info*
                                    (list :click-x cx :click-y cy
                                          :layout-x layout-x :layout-y layout-y
                                          :layout-hit
                                          (not (null
                                                (eikonal.editor.surface::%code-cell-run-button-hit
                                                 document layout #(0)
                                                 layout-x layout-y))))))))
                  (multiple-value-bind (native-x native-y)
                      (eikonal.clim:transform-position
                       (eikonal.clim:sheet-native-transformation pane)
                       (round (/ (+ rx1 rx2) 2))
                       (round (/ (+ ry1 ry2) 2)))
                    (eikonal.clim:queue-event
                     pane
                     (make-instance 'eikonal.clim:pointer-button-press-event
                                    :sheet pane
                                    :x native-x
                                    :y native-y
                                    :button eikonal.clim:+pointer-left-button+
                                    :modifier-state 0)))))))))
    (error (condition) (setf cl-user::*error* condition)))
  (setf cl-user::*done* t))

(define-internal-command (com-probe-ui-shot-running :command-table global-table) ()
  (let* ((frame eikonal.clim:*application-frame*)
         (pane (or (frame-main-surface-pane frame)
                   (editor-window frame))))
    (declare (ignore pane))
    (eikonal.editor.platform::frame-screenshot frame :path cl-user::*shot-running*)))

(define-internal-command (com-probe-ui-shot-done :command-table global-table) ()
  (let* ((frame eikonal.clim:*application-frame*)
         (pane (or (frame-main-surface-pane frame)
                   (editor-window frame))))
    (declare (ignore pane))
    (eikonal.editor.platform::frame-screenshot frame :path cl-user::*shot-done*)))

(cl:in-package #:cl-user)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defun cell-status ()
  (eikonal.editor.surface::code-cell-run-status *document* "c-ui"))

(defun status-label ()
  (getf (eikonal.editor.surface::%code-cell-run-status-label
         *document* *cell*)
        :label))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "code-cell UI probe"))
       (check "离屏 editor frame 起来"
              (wait-until (lambda ()
                            (and *frame*
                                 (eikonal.editor.api:editor-window *frame*)
                                 (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-ui-click))
       (check "点击命令完成" (wait-until (lambda () *done*)))
       (check "找到代码格块 presentation"
              (and (null *error*) (getf *click-info* :presentation)))
       (check "点击后格进入 running"
              (wait-until (lambda () (eq (cell-status) :running)) :seconds 5)
              (format nil "status=~s click=~s"
                      (cell-status) *click-info*))
       (check "running 时状态标签是运行中"
              (equal "运行中" (status-label)))
       (check "运行态状态函数返回运行中"
              (equal "运行中"
                     (getf (funcall
                            (eikonal.editor.surface::%document-surface-code-cell-status-function
                             *pane*)
                            :code-cell #(0))
                           :label)))
       (sleep 0.2)
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-ui-shot-running))
       (check "格完成"
              (wait-until (lambda () (eq (cell-status) :done)) :seconds 10))
       (check "done 时状态标签是完成"
              (equal "完成" (status-label)))
       (sleep 0.2)
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-ui-shot-done))
       (sleep 0.2)
       (let* ((cell (eikonal.code-cell:find-code-cell-by-id
                     *document* "c-ui"))
              (outputs (eikonal.code-cell:code-cell-output-nodes cell)))
         (check "点击运行按钮得到结果 3"
                (and (= 1 (length outputs))
                     (equal "3" (eikonal.document:node-plain-text
                                 (first outputs))))))
       (check "运行/完成截图已写入"
              (and (probe-file *shot-running*)
                   (probe-file *shot-done*))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (delete-file *path*)))

(format t "~&@@@ code-cell UI：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
