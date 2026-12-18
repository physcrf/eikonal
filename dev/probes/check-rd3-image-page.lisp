;;; check-rd3-image-page.lisp --- RD3.4: Figure 4 page rebuild + page reuse.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-rd3-image-page.lisp
;;;
;;; Opens a page-valid .eikon document with the actual Figure 4 PDF image at
;;; width 954, scrolls to the image page, and measures:
;;;   * the first recording of that page (cold display cache),
;;;   * a second refresh at the same scroll (RD2.3 content record reused),
;;;   * a forced full re-record (page reuse off), which exercises the RD3.1
;;;     display-size cache and RD3.2 image-pattern fast path.
;;;
;;; The image is decoded in the background before the measurement so this is
;;; the after-scroll rebuild cost, not PDF rasterization.  The 500ms checks are
;;; the RD3.4 "no hundred-millisecond image block" acceptance threshold.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames ".scratch/state-rd3-image-page/"
                                   (uiop:getcwd))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.image" :silent t)
  (ql:quickload "eikonal.pdf" :silent t))

(setf pdf:*pdf-cache-directory*
      (merge-pathnames ".scratch/rd3-pdf-cache/" (uiop:getcwd)))
(ensure-directories-exist pdf:*pdf-cache-directory*)

(defparameter *figure*
  "/home/crf/Projects/gtempo/paper13/draft/main_v2/figs/ifalgorithms/ifalgorithms.pdf")
(defparameter *doc*
  (namestring (merge-pathnames ".scratch/rd3-image-page.eikon" (uiop:getcwd))))
(with-open-file (out *doc* :direction :output :if-exists :supersede
                     :external-format :utf-8)
  (format out "(preamble :version 1 :requires (\"eikonal.eikon\" \"eikonal.image\" \"eikonal.pdf\") :title \"RD3 image page\")~%")
  (format out "(document~%")
  (dotimes (i 80)
    (format out "\"Filler line ~d: text above the figure keeps the image off the first page and exercises the page window.\" :line~%" i))
  (format out "(image \"~a\" :page 1 :width 954) :line~%" *figure*)
  (dotimes (i 80)
    (format out "\"Filler tail line ~d: text below the figure keeps the document scrollable after it.\" :line~%" i))
  (format out ")~%"))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *result* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(defun probe-rd3-image-object (document)
  (loop for i below (eikonal.document:document-node-count document)
        for node = (eikonal.document:document-node-at document i)
        when (and (eq (eikonal.document:node-kind node) :inline-object)
                  (typep (eikonal.document:node-object node)
                         'eikonal.image:image-object))
          return (eikonal.document:node-object node)))

(define-internal-command (com-probe-rd3-image :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*result* nil)
  (handler-case
      (progn
        ;; Give the editor the full window width: the 954px figure fits in the
        ;; default 1120px frame only when the chat panel is not taking 400px.
        (eikonal.editor.base:set-chat-visible eikonal.clim:*application-frame* nil)
        (sleep 0.2)
        (eikonal.editor.base::open-path cl-user::*doc*)
        (sleep 0.5)
        (let* ((frame eikonal.clim:*application-frame*)
               (pane (or (eikonal.editor.api:frame-main-surface-pane frame)
                         (eikonal.editor.api:editor-window frame)))
               (session (eikonal.editor.surface:document-surface-session pane))
               (state (and session (eikonal.editor.api:session-view-state session)))
               (document (and session (eikonal.editor.api:session-document session))))
          (unless (and pane session state document)
            (error "RD3 image page probe: no editor surface/document session"))
          (let ((image (probe-rd3-image-object document)))
            (unless image
              (error "RD3 image page probe: no image-object node"))
            ;; Decode in the background (the real GUI path), then wait for it
            ;; before measuring page rebuild.  PDF rasterization is not the
            ;; page-rebuild cost the RD3.4 acceptance targets.
            (eikonal.image:image-object-start-async-decode image)
            (eikonal.image:image-object-wait image :timeout 30)
            (let ((pattern (eikonal.image:image-object-pattern image)))
              (unless pattern
                (error "RD3 image page probe: image decode failed: ~a"
                       (or (ignore-errors
                            (eikonal.image:image-object-failure-reason image))
                           "unknown")))
              ;; Establish the layout and locate the image box.
              (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
              (sleep 0.2)
              (eikonal.editor.surface:document-surface-refresh pane)
              (sleep 0.2)
              (let* ((layout (eikonal.editor.surface:document-surface-layout pane))
                     (pane-height (or (ignore-errors
                                       (round (eikonal.clim:bounding-rectangle-height pane)))
                                      800))
                     (origin (or (ignore-errors
                                  (eikonal.editor.surface::document-surface-content-origin-y
                                   0 pane))
                                 0)))
                (multiple-value-bind (box box-x content-y)
                    (eikonal.editor.surface:document-surface-object-box-by-object
                     layout image)
                  (declare (ignore box-x))
                  (unless box
                    (error "RD3 image page probe: image has no layout box"))
                  (let* ((image-height (+ (eikonal.typesetting:box-height box)
                                          (eikonal.typesetting:box-depth box)))
                         (top-offset (max 0 (floor (- pane-height image-height) 2)))
                         (scroll (max 0 (round (+ content-y origin (- top-offset)))))
                         (t0 nil)
                         (first-ms nil)
                         (retained-ms nil)
                         (full-ms nil)
                         (wrapper1 nil)
                         (wrapper2 nil)
                         (display-pattern nil))
                    (setf (eikonal.base:view-state-scroll state) scroll)
                    ;; First recording of the image page (cold display cache).
                    (setf t0 (get-internal-real-time))
                    (eikonal.editor.surface:document-surface-refresh pane)
                    (setf first-ms
                          (round (* 1000 (- (get-internal-real-time) t0))
                                 internal-time-units-per-second)
                          wrapper1
                          (eikonal.editor.surface::document-surface-content-wrapper pane)
                          display-pattern
                          (eikonal.image::%display-pattern image))
                    (sleep 0.05)
                    ;; Same scroll again: the content record must be reused.
                    (setf t0 (get-internal-real-time))
                    (eikonal.editor.surface:document-surface-refresh pane)
                    (setf retained-ms
                          (round (* 1000 (- (get-internal-real-time) t0))
                                 internal-time-units-per-second)
                          wrapper2
                          (eikonal.editor.surface::document-surface-content-wrapper pane))
                    (sleep 0.05)
                    (eikonal.editor.platform::frame-screenshot
                     frame :path (namestring
                                  (merge-pathnames ".scratch/rd3-image-page.ppm"
                                                   (uiop:getcwd))))
                    ;; Force a full re-record at the same scroll.  The image
                    ;; display cache is warm; this is the page-boundary cost.
                    (setf t0 (get-internal-real-time))
                    (let ((eikonal.editor.surface::*document-surface-reuse-recorded-page* nil))
                      (eikonal.editor.surface:document-surface-refresh pane))
                    (setf full-ms
                          (round (* 1000 (- (get-internal-real-time) t0))
                                 internal-time-units-per-second))
                    (sleep 0.05)
                    (setf cl-user::*result*
                          (list :image-decode-state
                                (eikonal.image:image-object-decode-state image)
                                :pattern-width (eikonal.clim:pattern-width pattern)
                                :pattern-height (eikonal.clim:pattern-height pattern)
                                :display-pattern-p (not (null display-pattern))
                                :display-width (and display-pattern
                                                    (eikonal.clim:pattern-width display-pattern))
                                :display-height (and display-pattern
                                                     (eikonal.clim:pattern-height display-pattern))
                                :image-height image-height
                                :pane-height pane-height
                                :scroll scroll
                                :wrapper-eq (and wrapper1 wrapper2
                                                 (eq wrapper1 wrapper2))
                                :first-ms first-ms
                                :retained-ms retained-ms
                                :full-ms full-ms
                                :shot (namestring
                                       (merge-pathnames ".scratch/rd3-image-page.ppm"
                                                        (uiop:getcwd))))))))))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "rd3 image page probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-rd3-image))
       (wait-until (lambda () (or *result* *error*)) :seconds 120)
       (if *error*
           (check "RD3 图片页探针没有报错" nil (princ-to-string *error*))
           (progn
             (check "Figure 4 图片已解码" (not (null (getf *result* :image-decode-state)))
                    (format nil "decode=~s" (getf *result* :image-decode-state)))
             (check "RD3.1 显示尺寸缓存已生成"
                    (and (getf *result* :display-pattern-p)
                         (= 954 (getf *result* :display-width)))
                    (format nil "display=~sx~s base=~sx~s"
                            (getf *result* :display-width)
                            (getf *result* :display-height)
                            (getf *result* :pattern-width)
                            (getf *result* :pattern-height)))
             (check "同页刷新复用 RD2.3 content record"
                    (getf *result* :wrapper-eq))
             (check "图片页首次录制 < 500ms"
                    (< (getf *result* :first-ms) 500)
                    (format nil "first=~s ms retained=~s ms full=~s ms"
                            (getf *result* :first-ms)
                            (getf *result* :retained-ms)
                            (getf *result* :full-ms)))
             (check "强制整帧重录 < 500ms（图片不再是数百 ms 阻塞）"
                    (< (getf *result* :full-ms) 500)
                    (format nil "full=~s ms second=~s ms"
                            (getf *result* :full-ms)
                            (getf *result* :retained-ms)))
             (check "Figure 4 页面截图已写入"
                    (probe-file (getf *result* :shot))
                    (getf *result* :shot))
             (format t "~&@@@ RD3 图片页：base-pattern=~sx~s display=~sx~s first=~s ms retained=~s ms full=~s ms~%"
                     (getf *result* :pattern-width)
                     (getf *result* :pattern-height)
                     (getf *result* :display-width)
                     (getf *result* :display-height)
                     (getf *result* :first-ms)
                     (getf *result* :retained-ms)
                     (getf *result* :full-ms)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ RD3-IMAGE-PAGE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ RD3-IMAGE-PAGE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ RD3-IMAGE-PAGE-FAILED~%") (uiop:quit 1)))
