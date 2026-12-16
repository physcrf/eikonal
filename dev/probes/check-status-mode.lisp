;;; check-status-mode.lisp --- top-bar mode selector (2026-12-16).
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-status-mode.lisp
;;;
;;; A real offscreen editor frame, a small mock chat backend, and a real SDL
;;; pointer click on the mode presentation.  The click must open the chooser
;;; card; choosing 自开发模式 must call the backend switch and update the top
;;; bar.  No harness/model is loaded and no real ~/.eikonal.d is touched.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames "eikonal-status-mode-probe/"
                                   (uiop:temporary-directory))))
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

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *backend* nil)
(defvar *session* nil)
(defvar *mode-presentation* nil)
(defvar *error* nil)
(defvar *mode-piece* nil)
(defvar *mode-state* nil)
(defvar *mode-items* nil)
(defvar *mode-data* nil)

(defclass probe-mode-backend (eikonal.chat:chat-backend)
  ((mode :initarg :mode :initform :standard :accessor probe-mode-backend-mode)
   (switches :initform nil :accessor probe-mode-backend-switches)))

(defmethod eikonal.chat:chat-backend-name ((backend probe-mode-backend))
  "probe-mode")

(defmethod eikonal.chat:chat-backend-status
    ((backend probe-mode-backend) session)
  (declare (ignore session))
  (let ((mode (probe-mode-backend-mode backend)))
    (list :identity "assistant"
          :mode :standard
          :self-dev nil
          :action-space (if (eq mode :standard) nil "std")
          :action-space-mode mode
          :permission :workspace-write)))

(defmethod eikonal.chat:chat-backend-set-action-space
    ((backend probe-mode-backend) mode)
  (push mode (probe-mode-backend-switches backend))
  (setf (probe-mode-backend-mode backend) mode)
  (values nil nil))

(defun call-on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame *frame* thunk :seconds 30))

(defun press (state key-name &optional character)
  (eikonal.editor.base::chooser-pane-key-press
   state
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                  :x 0 :y 0 :modifier-state 0
                  :key-name key-name :key-character character)))

(defun overlay-state ()
  (let* ((entry (first (eikonal.editor.base::frame-chat-overlays *frame*)))
         (pane (getf entry :pane)))
    (and (eq (getf entry :kind) :chooser)
         pane
         (eikonal.editor.base::chooser-pane-state pane))))

(defun push-sdl-button (pane type x y &key (button 1))
  (let ((mirror (or (eikonal.clim:sheet-direct-mirror pane)
                    (eikonal.clim:sheet-direct-mirror
                     (eikonal.clim:frame-top-level-sheet
                      (eikonal.clim:pane-frame pane))))))
    (ecase type
      (:mousemotion
       (funcall (or (eikonal.editor.platform::%sdl-backend-function
                     "PUSH-MOUSE-MOTION-EVENT" mirror)
                    (error "This image has no SDL pointer backend."))
                mirror x y))
      (:mousebuttondown
       (funcall (or (eikonal.editor.platform::%sdl-backend-function
                     "PUSH-MOUSE-BUTTON-EVENT" mirror)
                    (error "This image has no SDL pointer backend."))
                mirror type x y :button button))
      (:mousebuttonup
       (funcall (or (eikonal.editor.platform::%sdl-backend-function
                     "PUSH-MOUSE-BUTTON-EVENT" mirror)
                    (error "This image has no SDL pointer backend."))
                mirror type x y :button button)))))

(defun click-presentation (pane presentation)
  (multiple-value-bind (x1 y1 x2 y2)
      (eikonal.clim:bounding-rectangle* presentation)
    (multiple-value-bind (nx ny)
        (eikonal.clim:transform-position
         (eikonal.clim:sheet-native-transformation pane)
         (round (+ x1 x2) 2) (round (+ y1 y2) 2))
      (push-sdl-button pane :mousemotion nx ny)
      (push-sdl-button pane :mousebuttondown nx ny)
      (push-sdl-button pane :mousebuttonup nx ny))))

(defun find-mode-presentation (pane)
  (let ((found nil))
    (labels ((walk (record)
               (when (and (typep record 'eikonal.clim:presentation)
                          (eikonal.clim:presentation-subtypep
                           (eikonal.clim:presentation-type record)
                           'eikonal.editor.base::ai-status-mode))
                 (setf found record))
               (eikonal.clim:map-over-output-records #'walk record)))
      (walk (eikonal.clim:stream-output-history pane)))
    found))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (handler-case
                    (progn
                      (setf *frame* (eikonal.editor.api:make-editor-frame))
                      (eikonal.clim:run-frame-top-level *frame*))
                  (error (condition) (setf *error* condition))))
              :name "status mode probe"))
       (check "离屏 editor frame 起来"
              (wait-until (lambda ()
                            (and *frame*
                                 (eikonal.editor.api:editor-window *frame*)
                                 (eikonal.clim:frame-process *frame*)))))
       (check "frame 启动无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (call-on-frame
        (lambda ()
          (setf *backend* (make-instance 'probe-mode-backend))
          (setf *session*
                (eikonal.chat:make-chat-session
                 :anchor (namestring (uiop:temporary-directory))
                 :backend *backend*))
          (setf (eikonal.editor.base:frame-chat-session *frame*) *session*)
          (eikonal.editor.base::refresh-ai-status-bar *frame*)
          nil))
       (sleep 0.3)
       (call-on-frame
        (lambda ()
          (let* ((bar (eikonal.editor.base::frame-ai-status-bar *frame*))
                 (piece (eikonal.editor.base::ai-status-piece-for-segment
                         :mode (eikonal.editor.base::ai-status-data *frame*))))
            (setf *mode-presentation* (find-mode-presentation bar))
            (setf *mode-piece* piece)
            nil)))
       (check "模式文本是「标准模式」"
              (and *mode-piece*
                   (equal "标准模式" (eikonal.editor.base::ai-status-piece-text
                                      *mode-piece*))))
       (check "模式 piece 是 AI-STATUS-MODE presentation"
              (and *mode-piece*
                   (eq 'eikonal.editor.base::ai-status-mode
                       (eikonal.editor.base::ai-status-piece-presentation
                        *mode-piece*))))
       (check "顶栏输出历史里有模式 presentation"
              (and *mode-presentation*
                   (equal "标准模式"
                          (eikonal.clim:presentation-object *mode-presentation*)))
              (format nil "~s" *mode-presentation*))
       (check "模式点击命令存在"
              (fboundp 'eikonal.editor.base::com-ai-status-choose-mode))
       (check "模式 presentation translator 存在"
              (and (eikonal.clim:find-presentation-translator
                    'eikonal.editor.base::ai-status-mode->choose-mode
                    'eikonal.editor.base::global-table)
                   t))
       (check "编辑区展开时模式段仍在（可点）"
              (let* ((data (list :identity "assistant" :mode :standard
                                 :self-dev nil :action-space-mode :standard
                                 :action-space nil :permission :workspace-write))
                     (pieces (eikonal.editor.base::ai-status-left-pieces data t))
                     (mode-piece
                       (find 'eikonal.editor.base::ai-status-mode pieces
                             :key #'eikonal.editor.base::ai-status-piece-presentation
                             :test #'eq)))
                (and mode-piece
                     (equal "标准模式"
                            (eikonal.editor.base::ai-status-piece-text
                             mode-piece)))))
       ;; A genuine SDL pointer click on the mode presentation must open the
       ;; chooser; the next keys move to 自开发模式 and apply it.
       (when *mode-presentation*
         (let* ((bar (eikonal.editor.base::frame-ai-status-bar *frame*)))
           (click-presentation bar *mode-presentation*)))
       (check "点击模式标签打开选择卡"
              (wait-until (lambda ()
                            (handler-case
                                (call-on-frame (lambda () (and (overlay-state) t)))
                              (error () nil)))
                          :seconds 10))
       (call-on-frame
        (lambda ()
          (let ((state (overlay-state)))
            (setf *mode-state* state)
            (when state
              (setf *mode-items*
                    (eikonal.editor.base::chooser-pane-state-items state))
              (press state :down)
              (press state :return #\Return))
            nil)))
       (sleep 0.2)
       (check "选择卡含标准/自开发两档"
              (and *mode-items*
                   (find :standard *mode-items*
                         :key (lambda (item)
                                (eikonal.editor.base::chooser-item-value item))
                         :test #'eq)
                   (find :runtime-dev *mode-items*
                         :key (lambda (item)
                                (eikonal.editor.base::chooser-item-value item))
                         :test #'eq)))
       (check "选到自开发模式并切换后端"
              (and (equal :runtime-dev (probe-mode-backend-mode *backend*))
                   (equal '(:runtime-dev)
                          (probe-mode-backend-switches *backend*))))
       (call-on-frame
        (lambda ()
          (setf *mode-data*
                (eikonal.editor.base::ai-status-data *frame*))
          nil))
       (check "顶栏状态跟着变成自开发模式"
              (and (eq :runtime-dev (getf *mode-data* :action-space-mode))
                   (null (overlay-state)))))
  (when *frame* (ignore-errors (eikonal.clim:frame-exit *frame*)))
  (sleep 0.3)
  (when *process* (ignore-errors (eikonal.clim.sys:destroy-process *process*))))

(format t "~&@@@ 状态栏模式：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ STATUS-MODE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ STATUS-MODE-FAILED~%") (uiop:quit 1)))
