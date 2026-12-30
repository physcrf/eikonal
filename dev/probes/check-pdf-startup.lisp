;;; check-pdf-startup.lisp --- `eikonal FILE.pdf` must enter the PDF viewer.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-pdf-startup.lisp
;;;
;;; 用户 2026-12-30：「eikonal file.pdf 显示空白」。启动路把 PDF 当 UTF-8 文本读，
;;; 解码失败后落到同名的空 scratch；PDF 包自己的打开器没有参与路径分派。
;;;
;;; 契约：EIKONAL_OPEN_FILE 指向真实 PDF 时，主编辑区是只读的 pdf-mode 缓冲区，
;;; 里面确实有一个 PDF 页对象，而不是空 scratch。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(defparameter *probe-state*
  (merge-pathnames "eikonal-pdf-startup-probe-state/"
                   (uiop:temporary-directory)))
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *probe-state*))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.pdf" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defvar *frame* nil)
(defvar *process* nil)

(defun on-frame (fn)
  (eikonal.editor.platform::editor-call-on-frame *frame* fn))

(defun probe-pane ()
  (on-frame
   (lambda ()
     (let* ((pane (eikonal.editor.base:frame-main-surface-pane *frame*))
            (session (and pane
                          (eikonal.editor.surface:document-surface-session pane)))
            (buffer (and session (eikonal.base:session-document session)))
            (page (and buffer
                       (loop for index below (eikonal.document:document-node-count buffer)
                             for node = (eikonal.document:document-node-at buffer index)
                             when (and (eq :inline-object
                                           (eikonal.document:node-kind node))
                                       (typep (eikonal.document:node-object node)
                                              'pdf:pdf-page))
                               return (eikonal.document:node-object node)))))
       (list :mode (and buffer (eikonal.editor.api:buffer-mode buffer))
             :read-only (and buffer
                             (eikonal.editor.api:buffer-read-only-p buffer))
             :page page)))))

(unwind-protect
     (let ((fixture (merge-pathnames
                     "../../../eikonal.pdf/tests/fixtures/one-page.pdf"
                     (uiop:pathname-directory-pathname *load-truename*))))
       (check "测试 PDF 夹具存在" (probe-file fixture)
              (format nil "~a" fixture))
       (when (probe-file fixture)
         ;; 探针不碰用户 ~/.eikonal.d 的页面缓存。
         (setf pdf:*pdf-cache-directory*
               (merge-pathnames "cache/pdf/" *probe-state*))
         (setf (uiop:getenv "EIKONAL_OPEN_FILE") (namestring fixture))
         (setf *process*
               (eikonal.clim.sys:make-process
                (lambda ()
                  (setf *frame* (eikonal.editor.api:make-editor-frame))
                  (eikonal.clim:run-frame-top-level *frame*))
                :name "PDF startup probe"))
         (check "离屏 editor frame 起来"
                (loop repeat 9000
                      until (and *frame*
                                 (eq (eikonal.clim:frame-state *frame*)
                                     :enabled))
                      do (sleep 0.01)
                      finally (return (and *frame*
                                           (eq (eikonal.clim:frame-state *frame*)
                                               :enabled)))))
         ;; 等首帧后的 OPEN-STARTUP-FILE 把 PDF 换进主编辑区。
         (sleep 1.0)
         (let ((info (probe-pane)))
           (check "启动后直接进入 pdf-mode"
                  (eq (getf info :mode) pdf:pdf-mode)
                  (format nil "mode=~s" (getf info :mode)))
           (check "PDF 缓冲区只读"
                  (getf info :read-only)
                  (format nil "read-only=~s" (getf info :read-only)))
           (check "主编辑区里是 PDF 页对象（不是空 scratch）"
                  (typep (getf info :page) 'pdf:pdf-page)
                  (format nil "page=~s" (getf info :page))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (uiop:delete-directory-tree *probe-state* :validate t)))

(format t "~&@@@ 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ PDF-STARTUP-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ PDF-STARTUP-FAILED~%") (uiop:quit 1)))
