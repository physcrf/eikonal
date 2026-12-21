;;; check-topbar-hover.lisp --- 顶栏身份标签悬停：灰底、直接画，不 replay。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-topbar-hover.lisp
;;;
;;; 用户 2026-12-21：顶栏未展开时，鼠标放到 Lisp master 上会出现一圈描边框，而且
;;; 不跟手。现在悬停是围绕可点项的中性灰圆角底；信息栏直接画像素，不走整条输出
;;; 历史的 replay。这里验证高亮记录能被认成顶栏可点项，且重画不调用 STREAM-REPLAY。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-topbar-hover-~a/" (random 1000000)))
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
(defvar *result* nil)

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))
(defun call-on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame *frame* thunk :seconds 60))

(defun find-presentation (pane type)
  (let ((found nil))
    (labels ((walk (record)
               (when (and (typep record 'eikonal.clim:presentation)
                          (eikonal.clim:presentation-subtypep
                           (eikonal.clim:presentation-type record) type))
                 (setf found record))
               (eikonal.clim:map-over-output-records #'walk record)))
      (walk (eikonal.clim:stream-output-history pane)))
    found))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "topbar hover probe"))
       (check "offline editor frame 起来"
              (and (wait-until (lambda ()
                                 (and *frame*
                                      (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (setf *result*
             (call-on-frame
              (lambda ()
                (let* ((bar (eikonal.editor.base::frame-ai-status-bar *frame*))
                       (identity (find-presentation
                                  bar 'eikonal.editor.base::ai-status-identity))
                       (mode (find-presentation
                              bar 'eikonal.editor.base::ai-status-mode))
                       (orig-replay (symbol-function
                                     'eikonal.clim:stream-replay))
                       (replay-count 0))
                  (when (null identity)
                    (return-from nil nil))
                  (setf (eikonal.clim.internals::frame-highlited-presentation *frame*)
                        (cons identity bar))
                  (let ((hovered (eikonal.editor.base::ai-status-hover-record
                                  *frame* bar)))
                    (unwind-protect
                         (progn
                           (setf (symbol-function 'eikonal.clim:stream-replay)
                                 (lambda (&rest args)
                                   (incf replay-count)
                                   (apply orig-replay args)))
                           (let ((start (get-internal-real-time)))
                             (eikonal.clim:repaint-sheet-region
                              bar (eikonal.clim:sheet-region bar))
                             (setf *result*
                                   (list :identity (not (null identity))
                                         :mode (not (null mode))
                                         :hovered (not (null hovered))
                                         :replays replay-count
                                         :ms (round
                                              (* 1000.0
                                                 (/ (- (get-internal-real-time) start)
                                                    internal-time-units-per-second))))))
                           (setf (eikonal.clim.internals::frame-highlited-presentation *frame*)
                                 nil))
                      (setf (symbol-function 'eikonal.clim:stream-replay)
                            orig-replay))))
                *result*)))
       (let ((result *result*))
         (check "顶栏有身份/模式 presentation"
                (and (getf result :identity) (getf result :mode))
                (format nil "identity=~s mode=~s"
                        (getf result :identity) (getf result :mode)))
         (check "高亮记录识别为顶栏可点项"
                (getf result :hovered)
                (format nil "hovered=~s" (getf result :hovered)))
         (check "悬停重画不触发整条输出历史 replay"
                (and (zerop (getf result :replays))
                     (getf result :hovered))
                (format nil "replays=~d ms=~s"
                        (getf result :replays) (getf result :ms))))
       (sleep 0.1))
  (when *frame* (ignore-errors (eikonal.clim:frame-exit *frame*)))
  (when *process* (ignore-errors (eikonal.clim.sys:destroy-process *process*))))

(format t "~&@@@ 顶栏悬停探针：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
