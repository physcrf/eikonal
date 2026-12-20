;;; check-scroll-dirty-region.lisp --- RD4.1: 滚动快路宣布的脏区有多大。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-scroll-dirty-region.lisp
;;;
;;; 打开 400 行纯文本，把光标放到末尾，按 UP 驱动 60 步光标移动。每步之后主动
;;; 调 MEDIUM-FINISH-OUTPUT（真实应用里下一步的 COPY-AREA 会做同一件事），再读
;;; paint recorder：
;;;   - :present 的 bbox/面积/次数（窗口最终拿到的脏区）；
;;;   - :notify 里整 pane 矩形的条数（旧快路每步都 NOTE-SHEET-REGION-PAINTED 整 pane）；
;;;   - 非滚动步的像素与整块刷新一致。
;;; 手动探针，不进 make test，也不在生产路径常开 instrumentation。
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames
                   ".scratch/state-scroll-dirty-region/" (uiop:getcwd))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *out* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(defun probe-mirror ()
  (let* ((top (eikonal.clim:frame-top-level-sheet eikonal.clim:*application-frame*)))
    (or (eikonal.clim:sheet-direct-mirror top)
        (let ((ancestor (eikonal.clim:sheet-mirrored-ancestor top)))
          (and ancestor (eikonal.clim:sheet-direct-mirror ancestor))))))

(defun probe-pane-rect (pane)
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

(defun probe-rect-area (rect)
  (when rect
    (max 0 (* (- (third rect) (first rect))
              (- (fourth rect) (second rect))))))

(defun probe-rect-equal-p (a b)
  (and a b (every (lambda (x y) (<= (abs (- x y)) 1)) a b)))

(defun probe-rect-union (rects)
  (when rects
    (list (reduce #'min rects :key #'first)
          (reduce #'min rects :key #'second)
          (reduce #'max rects :key #'third)
          (reduce #'max rects :key #'fourth))))

(defun probe-pixel-snapshot ()
  (let* ((top (eikonal.clim:frame-top-level-sheet eikonal.clim:*application-frame*))
         (mirror (probe-mirror))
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

(defun probe-pixel-diff (first second &key rect)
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

(defun probe-entries-since (mirror kind since)
  (remove-if-not
   (lambda (entry)
     (and (eq (getf entry :kind) kind)
          (>= (getf entry :at) since)))
   (eikonal.clim.render:paint-recorder-entries
    :mirror mirror :kind kind :limit 100000)))

(defun probe-scroll-dirty (frame pane &key (steps 60))
  "每步：按 UP、强制 present 一次、读这一段的 :notify / :present 矩形。"
  (let ((mirror (probe-mirror))
        (pane-rect (probe-pane-rect pane))
        (records '())
        (present-count 0)
        (whole-notify-count 0)
        (whole-present-count 0))
    (eikonal.clim.render:paint-recorder-start :limit 100000)
    (eikonal.clim:redisplay-frame-panes frame :force-p t)
    (eikonal.clim:medium-finish-output (eikonal.clim:frame-top-level-sheet frame))
    (eikonal.clim.render:paint-recorder-clear)
    (dotimes (i steps)
      (let* ((scroll-before (eikonal.editor.surface::document-surface-scroll-value pane))
             (start (get-internal-real-time))
             (t0 start))
        (eikonal.editor.surface::document-surface-move-caret pane :up)
        (eikonal.clim:medium-finish-output (eikonal.clim:frame-top-level-sheet frame))
        (let* ((ms (round (/ (- (get-internal-real-time) t0) 1000.0)))
               (scroll-after (eikonal.editor.surface::document-surface-scroll-value pane))
               (scrolled (not (eql scroll-before scroll-after)))
               (notify (probe-entries-since mirror :notify start))
               (present (probe-entries-since mirror :present start))
               (notify-rects (loop for e in notify
                                   for r = (getf e :region)
                                   when (and (listp r) (= 4 (length r))) collect r))
               (present-rects (loop for e in present
                                    for r = (getf e :region)
                                    when (and (getf e :staged)
                                              (listp r) (= 4 (length r)))
                                      collect r))
               (notify-whole (count-if (lambda (r) (probe-rect-equal-p r pane-rect))
                                       notify-rects))
               (present-whole (count-if (lambda (r) (probe-rect-equal-p r pane-rect))
                                        present-rects))
               (present-union (probe-rect-union present-rects)))
          (incf present-count (length present))
          (incf whole-notify-count notify-whole)
          (incf whole-present-count present-whole)
          (push (list :step i
                      :scrolled scrolled
                      :ms ms
                      :notify-count (length notify-rects)
                      :notify-whole notify-whole
                      :notify-union (probe-rect-union notify-rects)
                      :present-count (length present)
                      :present-whole present-whole
                      :present-union present-union
                      :present-area (probe-rect-area present-union))
                records))))
    (eikonal.clim.render:paint-recorder-stop)
    (list :pane-rect pane-rect
          :pane-area (probe-rect-area pane-rect)
          :steps (nreverse records)
          :present-count present-count
          :whole-notify-count whole-notify-count
          :whole-present-count whole-present-count)))

(define-internal-command (com-probe-scroll-dirty :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*))
        (eikonal.editor.base::open-path (namestring cl-user::*editor-probe-file*))
        (sleep 0.8)
        (let* ((pane (eikonal.editor.api:editor-window frame))
               (session (and pane (eikonal.editor.surface:document-surface-session pane)))
               (document (and session (eikonal.base:session-document session))))
          (when (and session document)
            (eikonal.editor.surface:document-surface-goto-position
             pane (eikonal.document:document-end-position document))
            (sleep 0.2))
          (setf cl-user::*out* (probe-scroll-dirty frame pane :steps 60))
          (sleep 0.05)
          (let* ((before (probe-pixel-snapshot))
                 (rect (probe-pane-rect pane)))
            (eikonal.editor.surface::document-surface-refresh pane)
            (sleep 0.05)
            (setf (getf cl-user::*out* :diff)
                  (probe-pixel-diff before (probe-pixel-snapshot) :rect rect)))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(defparameter *editor-probe-file*
  (merge-pathnames ".scratch/probe-scroll-dirty-region.txt" (uiop:getcwd)))
(with-open-file (out *editor-probe-file* :direction :output
                                    :if-exists :supersede)
  (dotimes (i 400)
    (format out "line ~3,'0d: probe text with a long body that wraps across the editor width when the pane is narrow (~d)~%"
            i i)))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "scroll dirty region probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                           '(eikonal.editor.base::com-probe-scroll-dirty))
       (wait-until (lambda () (or *out* *error*)) :seconds 240)
       (check "脏区探测无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (when *out*
         (let* ((steps (getf *out* :steps))
                (scrolled (remove-if-not (lambda (s) (getf s :scrolled)) steps))
                (area (getf *out* :pane-area))
                (scroll-area (mapcar (lambda (s) (getf s :present-area)) scrolled))
                (scroll-ms (mapcar (lambda (s) (getf s :ms)) scrolled))
                (whole-notify (getf *out* :whole-notify-count))
                (whole-present (getf *out* :whole-present-count)))
           (format t "~&@@@ 脏区探针：步数 ~d，滚动步 ~d，pane-area ~d~%"
                   (length steps) (length scrolled) area)
           (format t "~&@@@ 滚动步 present 面积 = ~s~%" scroll-area)
           (format t "~&@@@ 滚动步耗时 ms = ~s~%" scroll-ms)
           (format t "~&@@@ 滚动步 notify/present 样例：~%")
           (dolist (s (subseq scrolled 0 (min 4 (length scrolled))))
             (format t "~&@@@   step ~d notify-union=~s present-union=~s~%"
                     (getf s :step) (getf s :notify-union)
                     (getf s :present-union)))
           (format t "~&@@@ present 总数 ~d，整 pane notify ~d，整 pane present ~d~%"
                   (getf *out* :present-count) whole-notify whole-present)
           (check "至少一步带动滚动" (plusp (length scrolled)))
           (check "滚动快路不再宣布整 pane 脏区"
                  (zerop whole-notify)
                  (format nil "整 pane notify ~d 条" whole-notify))
           (let ((diff (getf *out* :diff)))
             (check "滚动后像素 == 整块刷新后的像素"
                    (zerop (or (getf diff :count) 0))
                    (format nil "差 ~s px，bbox ~s"
                            (getf diff :count) (getf diff :bbox)))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 滚动脏区探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
