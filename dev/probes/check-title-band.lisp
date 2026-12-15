;;; check-title-band.lisp --- eikonal 文档标题带（投影层，只读）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-title-band.lisp
;;;
;;; 用户 2026-12-15：mnd.eikon 的 preamble `:title` 在编辑区完全看不到。标题带由
;;; 文档协议的 `DOCUMENT-DISPLAY-TITLE` 派生，读 eikonal 页头的 `:title`，画在
;;; 内容原点上面，随内容滚动，不产生文档节点、不参与编辑；首块已经是
;;; `:title-page`（或同名标题）时让位，避免重复。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(defparameter *probe-state*
  (merge-pathnames "eikonal-title-band-probe/" (uiop:temporary-directory)))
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
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defvar *frame* nil)
(defvar *process* nil)

(defun page-content (title)
  (format nil "(preamble :version 1 :requires () :style :generic :title \"~a\")~%~
           (eikonal.base:document~%~
           ~2@T(eikonal.base:block-page :heading (list \"Body Section\") :attributes (list :heading-level 1))~%~
           ~2@T\"Body text.\")~%" title))

(defun history-has-text-p (pane text)
  (let ((found nil))
    (labels ((walk (record)
               (unless found
                 (let ((string
                         (or (ignore-errors
                               (eikonal.clim:text-displayed-output-record-string record))
                             (ignore-errors (slot-value record 'climi::string)))))
                   (when (and (stringp string) (search text string))
                     (setf found t))))
               (unless found
                 (dolist (child (ignore-errors
                                 (coerce (eikonal.clim:output-record-children record)
                                         'list)))
                   (walk child)))))
      (let ((history (ignore-errors (eikonal.clim:stream-output-history pane))))
        (when history (walk history))))
    found))

(defun title-record-x (pane title)
  "Title text record's X in pane coordinates (own offset), or NIL.
  Nested output records add their parents' offsets; the draw record's own
  offset is the coordinate passed to DRAW-TEXT*."
  (let ((history (ignore-errors (eikonal.clim:stream-output-history pane)))
        (found nil))
    (labels ((walk (record ox)
               (unless found
                 (multiple-value-bind (rx ry)
                     (eikonal.clim:output-record-position record)
                   (declare (ignore ry))
                   (let* ((ax (+ ox rx))
                          (string (or (ignore-errors
                                        (eikonal.clim:text-displayed-output-record-string record))
                                      (ignore-errors (slot-value record 'climi::string)))))
                     (when (and (stringp string) (search title string))
                       (setf found (round rx)))
                     (dolist (child (ignore-errors
                                     (coerce (eikonal.clim:output-record-children record)
                                             'list)))
                       (walk child ax)))))))
      (when history (walk history 0)))
    found))

(defun on-frame (fn)
  (eikonal.editor.platform::editor-call-on-frame *frame* fn))

(defun frame-pane-info (title)
  (on-frame
   (lambda ()
     (let* ((pane (eikonal.editor.base:frame-main-surface-pane *frame*))
            (session (and pane
                          (eikonal.editor.surface:document-surface-session pane)))
            (document (and session
                           (eikonal.base:session-document session)))
            (layout (and session
                         (eikonal.editor.surface:document-surface-layout pane))))
       (when layout
         ;; 离屏帧默认收着编辑区（宽度 0）：先展开再排一次，否则 wrap-width 为 NIL。
         (unless (eikonal.editor.base::frame-editor-visible-p *frame*)
           (eikonal.editor.base::set-editor-visible *frame* t :refresh-panes nil))
         (when (or (null (eikonal.clim:bounding-rectangle-width pane))
                   (zerop (eikonal.clim:bounding-rectangle-width pane)))
           (eikonal.editor.base:relayout-frame *frame*)
           (eikonal.clim:layout-frame *frame* 1120 910))
         (eikonal.clim:redisplay-frame-pane *frame* pane :force-p t))
       (list :pane pane
             :layout layout
             :display-title
             (and document
                  (eikonal.document:document-display-title document))
             :band (multiple-value-list
                    (eikonal.editor.surface:document-surface-title-band pane))
             :padding (eikonal.editor.surface::document-surface-body-padding pane)
             :origin0 (eikonal.editor.surface:document-surface-content-origin-y 0 pane)
             :origin40 (eikonal.editor.surface:document-surface-content-origin-y 40 pane)
             :content-height
             (and layout
                  (eikonal.editor.surface:document-surface-content-height-for
                   layout pane))
             :layout-height (and layout
                                 (eikonal.typesetting:layout-height layout))
             :origin-x (eikonal.editor.surface:document-surface-content-origin-x pane)
             :wrap-width (eikonal.editor.surface:document-surface-wrap-width pane)
             :title-width (let ((band (multiple-value-list
                                       (eikonal.editor.surface:document-surface-title-band pane))))
                            (and (first band)
                                 (ignore-errors
                                   (eikonal.clim:stream-string-width
                                    pane (first band) :text-style (second band)))))
             :title-x (title-record-x pane title)
             :has-title-record (history-has-text-p pane title))))))

(defun run-frame-probe ()
  (let* ((title "Title Band Probe")
         (page (merge-pathnames "title-band.eikon" *probe-state*)))
    (ensure-directories-exist page)
    (with-open-file (out page :direction :output :if-exists :supersede
                              :if-does-not-exist :create :external-format :utf-8)
      (write-string (page-content title) out))
    (setf (uiop:getenv "EIKONAL_OPEN_FILE") (namestring page))
    (setf *process*
          (eikonal.clim.sys:make-process
           (lambda ()
             (setf *frame* (eikonal.editor.api:make-editor-frame))
             (eikonal.clim:run-frame-top-level *frame*))
           :name "title band probe"))
    (check "离屏 editor frame 起来"
           (loop repeat 9000
                 until (and *frame* (eikonal.editor.api:editor-window *frame*))
                 do (sleep 0.01)
                 finally (return (and *frame*
                                      (eikonal.editor.api:editor-window *frame*)))))
    (check "页面以 tree 文档打开"
           (loop repeat 800
                 until (let ((description
                               (ignore-errors
                                 (eikonal.editor.chat:editor-page-description *frame*))))
                         (and description
                              (string= (namestring (getf description :path))
                                       (namestring page))))
                 do (sleep 0.02)
                 finally (return (let ((description
                                        (ignore-errors
                                          (eikonal.editor.chat:editor-page-description *frame*))))
                                   (and description
                                        (string= (namestring (getf description :path))
                                                 (namestring page)))))))
    (sleep 0.5)
    (let* ((result (frame-pane-info title))
           (pane (getf result :pane))
           (band (getf result :band))
           (band-title (first band))
           (band-height (fifth band))
           (padding (getf result :padding))
           (origin0 (getf result :origin0)))
      (check "document-display-title 读到 preamble :title"
             (equal (getf result :display-title) title)
             (format nil "~s" (getf result :display-title)))
      (check "标题带返回标题与正高度"
             (and (equal band-title title)
                  (numberp band-height)
                  (plusp band-height))
             (format nil "band=~s" band))
      (check "内容原点包含标题带（上留白 + 标题带）"
             (and (numberp origin0) (numberp band-height)
                  (= origin0 (+ padding band-height)))
             (format nil "origin0=~s padding=~s band=~s"
                     origin0 padding band-height))
      (check "滚动只平移内容原点，不重复算标题带"
             (= (getf result :origin40) (- origin0 40)))
      (check "内容可滚动高度包含标题带"
             (and (numberp (getf result :content-height))
                  (numberp (getf result :layout-height))
                  (numberp band-height)
                  (= (getf result :content-height)
                     (+ (getf result :layout-height)
                        (* 2 padding)
                        band-height)))
             (format nil "content=~s layout=~s padding=~s band=~s"
                     (getf result :content-height)
                     (getf result :layout-height)
                     padding band-height))
      (check "pane↔content y 换算往返"
             (= 123 (eikonal.editor.surface:document-surface-pane-y->content-y
                     (+ origin0 123) 0 pane)))
      (check "标题带真的画进了输出记录"
             (getf result :has-title-record))
      (check "标题带在正文版心内水平居中"
             (let ((x (getf result :title-x))
                   (origin-x (getf result :origin-x))
                   (wrap (getf result :wrap-width))
                   (text-width (getf result :title-width)))
               (and (numberp x) (numberp origin-x) (numberp wrap)
                    (numberp text-width)
                    (plusp wrap)
                    (< text-width wrap)
                    (<= (abs (- x (+ origin-x (round (/ (- wrap text-width) 2)))))
                        1)
                    (> x origin-x)))
             (format nil "title-x=~s origin-x=~s wrap=~s text-width=~s"
                     (getf result :title-x) (getf result :origin-x)
                     (getf result :wrap-width)
                     (getf result :title-width))))))

(unwind-protect
     (run-frame-probe)
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

;; 首块占位/已有同名标题：派生标题必须让位。
(let* ((fields (list (cons "title" "Title Band Probe")))
       (with-title-page
         (eikonal.eikon:make-eikon-document
          :nodes (list (eikonal.document:make-block
                        :title-page
                        (list (eikonal.document:make-text-run "Title Band Probe"))))
          :fields fields))
       (with-same-heading
         (eikonal.eikon:make-eikon-document
          :nodes (list (eikonal.document:make-block
                        :heading
                        (list (eikonal.document:make-text-run "Title Band Probe"))
                        :attributes (list :level 1)))
          :fields fields))
       (with-other-heading
         (eikonal.eikon:make-eikon-document
          :nodes (list (eikonal.document:make-block
                        :heading
                        (list (eikonal.document:make-text-run "Body Section"))
                        :attributes (list :level 1)))
          :fields fields)))
  (check "首块 :title-page 时派生标题让位"
         (null (eikonal.document:document-display-title with-title-page)))
  (check "首块已是同名标题时派生标题让位"
         (null (eikonal.document:document-display-title with-same-heading)))
  (check "首块是别的标题时派生标题保留"
         (equal (eikonal.document:document-display-title with-other-heading)
                "Title Band Probe")))

(format t "~&@@@ 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ TITLE-BAND-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ TITLE-BAND-FAILED~%") (uiop:quit 1)))
