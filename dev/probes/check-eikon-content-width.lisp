;;; check-eikon-content-width.lisp --- `.eikon` 页面按编辑窗格宽度排版。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-eikon-content-width.lisp
;;;
;;; 用户 2026-12-28：打开 `.eikon` 后内容宽度看起来被固定，应随页面宽度调整。
;;; `.eikon` 页面保留 :prose 字体，但不吃 60em 阅读版心；这里在真实离屏 frame
;;; 上把版心压到 2em，确认页面仍铺满窗格、左右不产生版心偏移。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(defparameter *probe-state*
  (merge-pathnames "eikonal-content-width-probe/" (uiop:temporary-directory)))
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *probe-state*))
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
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name
          (and (not ok) detail))
  (finish-output)
  ok)

(defvar *frame* nil)
(defvar *process* nil)

(defun page-content ()
  (format nil "(preamble :version 1 :requires () :style :generic)~%~
               (document (block :paragraph ~%~
               (list \"This is a long enough paragraph for width probing.\")))~%"))

(defun frame-width-info (&optional width)
  (eikonal.editor.platform::editor-call-on-frame
   *frame*
   (lambda ()
     (let ((pane (eikonal.editor.base:frame-main-surface-pane *frame*)))
       (unless (eikonal.editor.base::frame-editor-visible-p *frame*)
         (eikonal.editor.base::set-editor-visible *frame* t :refresh-panes nil))
       (when width
         (eikonal.clim:layout-frame *frame* width 900)
         (eikonal.editor.base:relayout-frame *frame*)
         (sleep 0.1))
       ;; 把版心压到 2em，确保任何普通阅读面都会触发封顶；`.eikon` 仍应放行。
       (eikonal.appearance:set-setting :measure-doc-em 2)
       (let* ((session (and pane
                            (eikonal.editor.surface:document-surface-session pane)))
              (document (and session (eikonal.base:session-document session)))
              (pane-width (and pane
                               (round (eikonal.clim:bounding-rectangle-width pane))))
              (padding (and pane
                            (eikonal.editor.surface::document-surface-body-padding
                             pane)))
              (cap (eikonal.editor.surface:document-surface-measure-px))
              (offset (and pane
                           (eikonal.editor.surface:document-surface-measure-offset
                            pane)))
              (wrap (and pane
                         (eikonal.editor.surface:document-surface-wrap-width pane)))
              (profile-name
                (and session
                     (eikonal.editor.surface:document-surface-font-profile-name
                      pane session)))
              (proportional-p
                (eikonal.editor.surface:document-surface-proportional-profile-p
                 profile-name)))
         (list :pane pane
               :document document
               :document-type (and document (type-of document))
               :pane-width pane-width
               :padding padding
               :cap cap
               :offset offset
               :wrap wrap
               :measure-cap-p (and pane
                                   (eikonal.editor.surface:document-surface-measure-cap-p
                                    pane))
               :document-cap-p
               (eikonal.editor.surface:document-surface-document-measure-cap-p
                document)
               :profile-name profile-name
               :proportional-p proportional-p
               :prose-p (and pane
                             (eikonal.editor.surface:document-surface-prose-p
                              pane))))) )))

(defun open-probe-frame (page)
  (setf (uiop:getenv "EIKONAL_OPEN_FILE") (namestring page))
  (setf *process*
        (eikonal.clim.sys:make-process
         (lambda ()
           (setf *frame* (eikonal.editor.api:make-editor-frame))
           (eikonal.clim:run-frame-top-level *frame*))
         :name "eikon content width probe"))
  (loop repeat 9000
        until (and *frame* (eikonal.editor.api:editor-window *frame*))
        do (sleep 0.01))
  (loop repeat 800
        until (let ((description
                      (ignore-errors
                        (eikonal.editor.chat:editor-page-description *frame*))))
                (and description
                     (string= (namestring (getf description :path))
                              (namestring page))))
        do (sleep 0.02))
  (sleep 0.5))

(let* ((page (merge-pathnames "content-width.eikon" *probe-state*)))
  (ensure-directories-exist page)
  (with-open-file (out page :direction :output :if-exists :supersede
                            :if-does-not-exist :create :external-format :utf-8)
    (write-string (page-content) out))
  (unwind-protect
       (progn
         (open-probe-frame page)
         (check "离屏 editor frame 起来"
                (and *frame* (eikonal.editor.api:editor-window *frame*)))
         (check "页面以 eikon tree 文档打开"
                (let ((description
                        (ignore-errors
                          (eikonal.editor.chat:editor-page-description *frame*))))
                  (and description
                       (string= (namestring (getf description :path))
                                (namestring page)))))
         (let* ((info (frame-width-info))
                (pane-width (getf info :pane-width))
                (padding (getf info :padding))
                (cap (getf info :cap))
                (offset (getf info :offset))
                (wrap (getf info :wrap))
                (available (and pane-width padding
                                (- pane-width (* 2 padding)))))
           (check "pane 级阅读版心仍启用，只对 eikon 文档放行"
                  (and (eq t (getf info :measure-cap-p))
                       (null (getf info :document-cap-p))
                       (typep (getf info :document)
                              'eikonal.eikon:eikon-document)))
           (check "eikon 页面的 :prose 确实是比例正文（旧版会被版心收住）"
                  (and (eq :prose (getf info :profile-name))
                       (getf info :proportional-p))
                  (format nil "profile=~s proportional=~s"
                          (getf info :profile-name)
                          (getf info :proportional-p)))
           (check "测试宽度确实大于被压小的版心"
                  (and available cap (> available cap))
                  (format nil "available=~s cap=~s" available cap))
           (check "eikon 页面不产生版心居中偏移"
                  (and (numberp offset) (zerop offset))
                  (format nil "offset=~s" offset))
           (check "eikon 页面不进入比例正文阅读款"
                  (null (getf info :prose-p)))
           (check "正文可用宽度等于窗格宽减两边留白"
                  (and available wrap (= wrap available))
                  (format nil "wrap=~s available=~s" wrap available)))
         (check "普通 document 仍默认吃阅读版心"
                (eikonal.editor.surface:document-surface-document-measure-cap-p
                 (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "plain")))))
         (let* ((narrow (frame-width-info 1000))
                (wide (frame-width-info 2000)))
           (check "页面变宽时正文可用宽度跟着增加"
                  (and (< (getf narrow :wrap) (getf wide :wrap))
                       (zerop (getf narrow :offset))
                       (zerop (getf wide :offset)))
                  (format nil "narrow=~s wide=~s"
                          (getf narrow :wrap) (getf wide :wrap)))))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (sleep 0.3)
    (ignore-errors (eikonal.clim.sys:destroy-process *process*))))

(format t "~&@@@ 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ EIKON-CONTENT-WIDTH-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ EIKON-CONTENT-WIDTH-FAILED~%") (uiop:quit 1)))
