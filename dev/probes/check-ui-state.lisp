;;; check-ui-state.lisp --- editor {op:"state"} and editor-act {op:"input"}.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-ui-state.lisp
;;;
;;; Opens an offscreen editor frame, fills the transcript, then:
;;;   1. platform-ui-state reports the focused transcript, its caret and screen
;;;      coordinates, the window size and the chat state;
;;;   2. platform-input pushes a real SDL Up key at the transcript and the caret
;;;      moves (the synthetic path reaches the frame);
;;;   3. platform-input types text at the editor and the document revision rises.
;;; Manual probe, not a gate.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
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
(defvar *state* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(defun probe-fill-transcript (frame count)
  (let ((session (eikonal.editor.chat::frame-chat-session frame)))
    (eikonal.editor.chat:enable-chat-transcript-surface frame)
    (dotimes (i count)
      (eikonal.chat:chat-append-message
       session :assistant
       (format nil "probe message ~d: short body for the UI-state probe" i)))
    (eikonal.editor.chat:refresh-chat-transcript frame :follow t)
    (eikonal.clim:redisplay-frame-panes frame :force-p t)
    (sleep 0.2)
    ;; Scroll to the bottom, then check the retained page actually covers the
    ;; viewport.  The old window started on a page-height grid but was only one
    ;; page tall; at the bottom the viewport extended past the page end and the
    ;; lower part stayed blank (2026-12-11: [43632,44844] vs viewport ending at
    ;; 45383).
    (eikonal.editor.chat:chat-scroll-transcript-to-bottom frame)
    (sleep 0.2)
    ;; Regression for the 2026-12-11 dual-owner bug: CLIM's force redisplay used
    ;; to call DOCUMENT-SURFACE-DISPLAY directly, leaving CONTENT-WRAPPER detached
    ;; from the history while CONTENT-RECORD-P still said T.  Every document
    ;; surface must keep one wrapper attached after a force-p pass.
    (let* ((pane (eikonal.editor.chat::frame-chat-transcript-surface-pane frame))
           (wrapper (and pane
                         (eikonal.editor.surface::document-surface-content-wrapper pane)))
           (history (and pane (eikonal.clim:stream-output-history pane))))
      (cl-user::check "force redisplay 后 content wrapper 仍挂在 history 上"
                      (and wrapper history
                           (eq (eikonal.clim:output-record-parent wrapper) history))
                      (list :wrapper (and wrapper t)
                            :parent (and wrapper
                                         (eikonal.clim:output-record-parent wrapper))))
      (cl-user::check "content-record-p 与 attached wrapper 一致"
                      (and pane wrapper
                           (eikonal.editor.surface::document-surface-content-record-p pane)))
      ;; The retained page must cover scroll..scroll+pane-height.  A page that
      ;; stops at the grid boundary leaves the bottom of the viewport blank.
      (when pane
        (multiple-value-bind (start height)
            (eikonal.editor.surface::document-surface-content-window pane)
          (let ((scroll (eikonal.editor.surface::document-surface-scroll-value pane))
                (pane-height (eikonal.clim:bounding-rectangle-height pane)))
            (cl-user::check "retained page 覆盖整个视口"
                            (and (<= start scroll)
                                 (>= (+ start height) (+ scroll pane-height)))
                            (list :start start :height height
                                  :scroll scroll :pane-height pane-height)))))
      ;; The status bar is an incremental updating-output pane.  Its record must
      ;; stay single-child; the re-entrancy guard keeps it that way.
      (let* ((bar (eikonal.editor.base::frame-ai-status-bar frame))
             (record (and bar (eikonal.clim.internals::updating-record bar))))
        (cl-user::check "状态栏 updating record 仍是单 child"
                        (and bar record
                             (= 1 (eikonal.clim:output-record-count record)))
                        (and record
                             (eikonal.clim:output-record-count record)))))))

(define-internal-command (com-probe-ui-setup :command-table global-table) ()
  (setf cl-user::*state* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*))
        (probe-fill-transcript frame 24)
        (eikonal.editor.surface:focus-frame-on frame :transcript)
        (sleep 0.2)
        (setf cl-user::*state*
              (eikonal.editor.platform:platform-ui-state frame :records t :trace 5)))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(defun probe-caret-of (state pane)
  "PANE's plist inside a PLATFORM-UI-STATE result."
  (find pane (getf state :panes) :key (lambda (item) (getf item :pane))))

(defun probe-state ()
  (eikonal.editor.platform:editor-call-on-frame
   *frame*
   (lambda ()
     (eikonal.editor.platform:platform-ui-state *frame* :records nil :trace 0))
   :seconds 10))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "ui state probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                           '(eikonal.editor.base::com-probe-ui-setup))
       (wait-until (lambda () (or *state* *error*)) :seconds 60)
       (check "界面快照无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (when *state*
         (let* ((focus (getf *state* :focus))
                (transcript (probe-caret-of *state* :transcript))
                (caret (getf transcript :caret)))
           (check "焦点在对话区" (eq (getf focus :kind) :transcript)
                  (getf focus :kind))
           (check "对话区有光标与屏幕坐标" (and caret (getf caret :screen))
                  caret)
           (check "窗口尺寸非零" (and (getf (getf *state* :window) :width)
                                     (plusp (getf (getf *state* :window) :width))))
           (check "聊天状态可见" (member (getf (getf *state* :chat) :state)
                                         '(:idle :running))
                  (getf (getf *state* :chat) :state))
           ;; FM2 CE4：每个 pane 的 position 带子环境 scope 摘要。
           (check "schema-version 是 4"
                  (= 4 (getf *state* :schema-version))
                  (format nil "~s" (getf *state* :schema-version)))
           (check "每个 pane 的 :scope 是 document/table/formula"
                  (let ((panes (getf *state* :panes)))
                    (and panes
                         (every (lambda (pane)
                                  (let ((scope (getf pane :scope)))
                                    (and scope
                                         (member (getf scope :kind)
                                                 '(:document :table :formula)))))
                                panes)))
                  (format nil "~s"
                          (mapcar (lambda (pane) (getf pane :scope))
                                  (getf *state* :panes))))))
       ;; 2) committed text reaches the composer through SDL :TEXTINPUT.
       (let* ((result (eikonal.editor.platform:platform-input
                       *frame* :text "hello" :pane :input
                       :settle-ms 80 :timeout-ms 3000))
              (input-after (probe-caret-of (getf result :after) :input)))
         (format t "~&@@@ text-input after ~s~%"
                 (list :text (getf input-after :text)
                       :caret (getf input-after :caret)))
         (check "输入框收到 SDL 文字"
                (and (getf input-after :text)
                     (search "hello" (getf input-after :text)))
                (getf input-after :text)))
       ;; 3) a real SDL key reaches the focused composer and moves the caret.
       (let* ((result (eikonal.editor.platform:platform-input
                       *frame* :keys "left" :pane :input
                       :settle-ms 80 :timeout-ms 3000))
              (input-before (probe-caret-of (getf result :before) :input))
              (input-after (probe-caret-of (getf result :after) :input)))
         (format t "~&@@@ key after ~s~%"
                 (list :before (getf (getf input-before :caret) :offset)
                       :after (getf (getf input-after :caret) :offset)
                       :trace (getf (getf result :after) :input-trace)))
         (check "SDL 按键到达 frame（输入框光标移动）"
                (getf result :moved)
                (format nil "~a -> ~a"
                        (getf (getf input-before :caret) :offset)
                        (getf (getf input-after :caret) :offset))))
       ;; 4) STEPS records the caret screen after each key, so "model moved,
       ;; screen did not" is visible (the table-cell 1217:0->1217:1 trap).
       (let* ((result (eikonal.editor.platform:platform-input
                       *frame* :keys "left left" :pane :input :steps t
                       :settle-ms 80 :timeout-ms 3000))
              (steps (getf result :steps)))
         (check "STEPS 给出逐步屏幕轨迹"
                (and (= 2 (length steps))
                     (every (lambda (step)
                              (getf (getf step :caret) :screen))
                            steps))
                (format nil "~s"
                        (mapcar (lambda (step)
                                  (list (getf step :key)
                                        (getf (getf step :caret) :offset)
                                        (getf (getf step :caret) :screen)))
                                steps))))
     )
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ UI-STATE 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
