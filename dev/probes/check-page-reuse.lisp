;;; check-page-reuse.lisp --- RD2.3: retained-page reuse must match a full re-record.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-page-reuse.lisp
;;;
;;; Opens a block-heavy Markdown document in an offscreen editor frame.  After a
;;; page is recorded, it scrolls inside that page and forces a retained replay,
;;; then forces a full re-record at the same scroll.  The retained content record
;;; must be the same object, the refresh must not record the page again, and the
;;; pane pixels must be identical.  A cross-page scroll is timed for the
;;; remaining page-boundary cost.
;;;
;;; Manual probe, not part of `make test'.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames ".scratch/state-page-reuse/"
                                   (uiop:getcwd))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.markdown" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defparameter *doc*
  (namestring (merge-pathnames ".scratch/page-reuse-probe.md" (uiop:getcwd))))
(ensure-directories-exist *doc*)
(with-open-file (out *doc* :direction :output :if-exists :supersede)
  (format out "# Page reuse probe~%~%")
  (dotimes (i 80)
    (format out "## Section ~d~%~%" i)
    (format out "Paragraph ~d has enough words to wrap across several lines at the editor width, with 中文混排 and punctuation.~%~%" i)
    (format out "```lisp~%(+ ~d 1)~%```~%~%" i)))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *result* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(defun probe-page-reuse-pattern ()
  (let* ((top (eikonal.clim:frame-top-level-sheet eikonal.clim:*application-frame*))
         (mirror (or (eikonal.clim:sheet-direct-mirror top)
                     (eikonal.clim:sheet-mirrored-ancestor top)))
         (image (and mirror (eikonal.clim.render:image-mirror-image mirror)))
         (array (and image (eikonal.clim.extensions:pattern-array image)))
         (width (and array (array-dimension array 1)))
         (height (and array (array-dimension array 0))))
    (when array
      (let ((copy (make-array (list height width))))
        (dotimes (y height)
          (dotimes (x width)
            (setf (aref copy y x) (aref array y x))))
        (list :width width :height height :pixels copy)))))

(defun probe-page-reuse-pane-rect (pane)
  (ignore-errors
    (let ((region (eikonal.clim:sheet-region pane)))
      (multiple-value-bind (rx0 ry0 rx1 ry1)
          (eikonal.clim:bounding-rectangle* region)
        (declare (ignore rx0 ry0))
        (multiple-value-bind (x0 y0)
            (eikonal.clim:transform-position
             (eikonal.clim:sheet-native-transformation pane) 0 0)
          (list (round x0) (round y0)
                (round (+ x0 rx1)) (round (+ y0 ry1))))))))

(defun probe-page-reuse-pixel-diff (first second &key rect)
  (let* ((a (getf first :pixels))
         (b (getf second :pixels))
         (width (getf first :width))
         (height (getf first :height))
         (count 0)
         (x0 nil) (y0 nil) (x1 nil) (y1 nil))
    (dotimes (y height)
      (dotimes (x width)
        (when (or (null rect)
                  (and (<= (first rect) x) (<= x (third rect))
                       (<= (second rect) y) (<= y (fourth rect))))
          (unless (= (logand (aref a y x) #xffffff)
                     (logand (aref b y x) #xffffff))
            (incf count)
            (setf x0 (if x0 (min x0 x) x)
                  x1 (if x1 (max x1 x) x)
                  y0 (if y0 (min y0 y) y)
                  y1 (if y1 (max y1 y) y))))))
    (list :count count :bbox (and x0 (list x0 y0 x1 y1)))))

(defun probe-page-reuse-presentations (pane)
  (let ((count 0))
    (eikonal.clim:map-over-output-records
     (lambda (record)
       (when (typep record 'eikonal.clim:presentation)
         (incf count)))
     (eikonal.clim:stream-output-history pane))
    count))

(define-internal-command (com-probe-page-reuse :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*result* nil)
  (handler-case
      (progn
        (eikonal.editor.base::open-path cl-user::*doc*)
        (sleep 0.4)
        (let* ((frame eikonal.clim:*application-frame*)
               (pane (or (eikonal.editor.api:frame-main-surface-pane frame)
                         (eikonal.editor.api:editor-window frame)))
               (session (eikonal.editor.surface:document-surface-session pane))
               (state (and session (eikonal.editor.api:session-view-state session))))
          (unless (and pane session state)
            (error "page-reuse probe: no editor surface/document session"))
          (let* ((flag eikonal.editor.surface::*document-surface-reuse-recorded-page*)
                 (pane-height (or (ignore-errors
                                   (round (eikonal.clim:bounding-rectangle-height pane)))
                                  700))
                 (page-height (max 900 (+ pane-height 512)))
                 (origin (or (ignore-errors
                              (eikonal.editor.surface::document-surface-content-origin-y
                               0 pane))
                             0))
                 ;; Start in the middle of page 0 so the small retained scroll
                 ;; stays inside the same recorded page.
                 (base-scroll (max 0 (round (+ origin (floor page-height 2)))))
                 (scroll (max 80 (floor page-height 8)))
                 (rect (probe-page-reuse-pane-rect pane))
                 (initial nil)
                 (retained-snapshot nil)
                 (initial-wrapper nil)
                 (retained-wrapper nil)
                 (initial-presentations 0)
                 (retained-presentations 0)
                 (record-ms nil)
                 (replay-ms nil)
                 (retained-wall-ms nil)
                 (full-wall-ms nil)
                 (cross-page-record-ms nil)
                 (cross-page-replay-ms nil)
                 (cross-page-recorded 0)
                 (cross-page-reused 0))
            ;; Record the page around the middle of page 0.
            (setf (eikonal.base:view-state-scroll state) base-scroll)
            (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
            (sleep 0.15)
            (eikonal.editor.surface:document-surface-refresh pane)
            (sleep 0.15)
            (setf initial-wrapper
                  (eikonal.editor.surface::document-surface-content-wrapper pane)
                  initial (probe-page-reuse-pattern)
                  initial-presentations (probe-page-reuse-presentations pane))
            ;; Scroll within page 0: this must replay the retained content record.
            ;; One settle refresh lets the scroll-driven chrome change finish;
            ;; the next refresh is the pure retained-content replay path.
            (setf (eikonal.base:view-state-scroll state) (+ base-scroll scroll))
            (eikonal.editor.surface:document-surface-refresh pane)
            (let ((t0 (get-internal-real-time)))
              (let ((eikonal.editor.surface::*document-surface-refresh-instrumentation* t))
                (eikonal.editor.surface:document-surface-refresh pane)
                (setf record-ms eikonal.editor.surface::*document-surface-last-record-ms*
                      replay-ms eikonal.editor.surface::*document-surface-last-replay-ms*))
              (setf retained-wall-ms
                    (round (* 1000 (- (get-internal-real-time) t0))
                           internal-time-units-per-second)))
            (sleep 0.15)
            (setf retained-snapshot (probe-page-reuse-pattern)
                  retained-wrapper
                  (eikonal.editor.surface::document-surface-content-wrapper pane)
                  retained-presentations (probe-page-reuse-presentations pane))
            ;; Force a full re-record at the same scroll for the pixel comparison.
            (let ((t0 (get-internal-real-time)))
              (let ((eikonal.editor.surface::*document-surface-reuse-recorded-page* nil))
                (eikonal.editor.surface:document-surface-refresh pane))
              (setf full-wall-ms
                    (round (* 1000 (- (get-internal-real-time) t0))
                           internal-time-units-per-second)))
            (sleep 0.15)
            (let ((full (probe-page-reuse-pattern))
                  (rect (or rect (probe-page-reuse-pane-rect pane))))
              (let ((retained-vs-full
                      (probe-page-reuse-pixel-diff retained-snapshot full :rect rect))
                    (initial-vs-retained
                      (probe-page-reuse-pixel-diff initial retained-snapshot :rect rect)))
                ;; Cross-page: timing of the remaining page-boundary rebuild.
                (setf (eikonal.base:view-state-scroll state)
                      (+ base-scroll page-height scroll))
                (let ((eikonal.editor.surface::*document-surface-refresh-instrumentation* t))
                  (eikonal.editor.surface:document-surface-refresh pane)
                  (setf cross-page-record-ms
                        eikonal.editor.surface::*document-surface-last-record-ms*
                        cross-page-replay-ms
                        eikonal.editor.surface::*document-surface-last-replay-ms*
                        cross-page-recorded
                        (eikonal.editor.surface::document-surface-last-recorded-paragraph-count pane)
                        cross-page-reused
                        (eikonal.editor.surface::document-surface-last-reused-paragraph-count pane)))
                (setf cl-user::*result*
                      (list :flag flag
                            :base-scroll base-scroll
                            :scroll scroll
                            :pane-height pane-height
                            :page-height page-height
                            :rect rect
                            :retained-wrapper-eq
                            (and initial-wrapper retained-wrapper
                                 (eq initial-wrapper retained-wrapper))
                            :retained-record-ms record-ms
                            :retained-replay-ms replay-ms
                            :retained-wall-ms retained-wall-ms
                            :full-wall-ms full-wall-ms
                            :presentations-initial initial-presentations
                            :presentations-retained retained-presentations
                            :initial-vs-retained-diff (getf initial-vs-retained :count)
                            :retained-vs-full-diff (getf retained-vs-full :count)
                            :retained-vs-full-bbox (getf retained-vs-full :bbox)
                            :cross-page-record-ms cross-page-record-ms
                            :cross-page-replay-ms cross-page-replay-ms
                            :cross-page-recorded-paragraphs cross-page-recorded
                            :cross-page-reused-paragraphs cross-page-reused))))))
    (error (condition) (setf cl-user::*error* condition)))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "page reuse probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-page-reuse))
       (wait-until (lambda () (or *result* *error*)) :seconds 120)
       (if *error*
           (check "页复用探针没有报错" nil (princ-to-string *error*))
           (progn
             (check "页复用开关默认开启" (eq (getf *result* :flag) t)
                    (format nil "flag=~s" (getf *result* :flag)))
             (check "同页滚动复用同一个 content record"
                    (getf *result* :retained-wrapper-eq))
             (check "滚动确实改变了画面"
                    (plusp (getf *result* :initial-vs-retained-diff))
                    (format nil "diff=~s" (getf *result* :initial-vs-retained-diff)))
             (check "retained 页像素 == 强制整帧重录"
                    (zerop (getf *result* :retained-vs-full-diff))
                    (format nil "diff=~s bbox=~s"
                            (getf *result* :retained-vs-full-diff)
                            (getf *result* :retained-vs-full-bbox)))
             (check "presentation 记录数量不随 retained replay 改变"
                    (and (> (getf *result* :presentations-initial) 0)
                         (= (getf *result* :presentations-initial)
                            (getf *result* :presentations-retained)))
                    (format nil "initial=~s retained=~s"
                            (getf *result* :presentations-initial)
                            (getf *result* :presentations-retained)))
             (format t "~&@@@ 同页 retained：wall=~s ms；强制重录 wall=~s ms；跨页重建：record=~s ms replay=~s ms record-paragraphs=~s reused-paragraphs=~s~%"
                     (getf *result* :retained-wall-ms)
                     (getf *result* :full-wall-ms)
                     (getf *result* :cross-page-record-ms)
                     (getf *result* :cross-page-replay-ms)
                     (getf *result* :cross-page-recorded-paragraphs)
                     (getf *result* :cross-page-reused-paragraphs)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ PAGE-REUSE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ PAGE-REUSE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ PAGE-REUSE-FAILED~%") (uiop:quit 1)))
