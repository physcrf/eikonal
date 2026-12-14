;;; measure-transcript-replay.lisp --- LP1.2 基线：追加/折叠时的整次刷新与 present 面积。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/measure-transcript-replay.lisp
;;;
;;; 任务页 §2 的判据：追加/折叠的**整次刷新** < 50ms，present 只覆盖变动带。
;;; 这里先只量、不设门禁：2000 条消息、整段刷新一次后，分别做
;;;   A. 跟底追加（scroll 变）
;;;   B. 读历史追加（follow 关、scroll 不变）
;;;   C. 尾部折叠
;;;   D. 中间折叠
;;; 每次报投影 ms、整次刷新 ms，以及 document-surface 的 版面/擦/录/重放 分段
;;; （instrumentation）和刷新后的 pending 矩形（下次 present 会推的那块）。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(unless (uiop:getenv "EIKONAL_STATE_DIR")
  (setf (uiop:getenv "EIKONAL_STATE_DIR")
        (namestring (merge-pathnames "eikonal-replay-probe-state/"
                                     (uiop:temporary-directory)))))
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
(defvar *out* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 60))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defun probe-ms (start)
  (round (* 1000.0 (- (get-internal-real-time) start))
         internal-time-units-per-second))

(defvar *probe-segments* nil)
(defvar *probe-wrap-originals* nil)

(defun probe-find-fn (name &rest packages)
  (loop for package in packages
        for symbol = (find-symbol name package)
        when (and symbol (fboundp symbol)) return symbol))

(defun probe-wrap (symbol label)
  (let ((original (symbol-function symbol)))
    (push (cons symbol original) cl-user::*probe-wrap-originals*)
    (setf (symbol-function symbol)
          (lambda (&rest args)
            (let ((start (get-internal-real-time)))
              (prog1 (apply original args)
                (push (cons label (cl-user::probe-ms start))
                      cl-user::*probe-segments*)))))))

(defun probe-install-segments ()
  "Wrap the direct calls REFRESH-CHAT-TRANSCRIPT makes, to attribute the total."
  (setf cl-user::*probe-segments* nil
        cl-user::*probe-wrap-originals* nil)
  (dolist (spec '(("MAYBE-ENABLE-CHAT-TRANSCRIPT-SURFACE" "EIKONAL.EDITOR.CHAT")
                  ("CHAT-LIVE-SYNC-SHOWN" "EIKONAL.EDITOR.CHAT")
                  ("UPDATE-CHAT-TRANSCRIPT-BUFFER" "EIKONAL.EDITOR.CHAT")
                  ("CHAT-TRANSCRIPT-SURFACE-REFRESH" "EIKONAL.EDITOR.CHAT")
                  ("REFRESH-AI-STATUS-BAR" "EIKONAL.EDITOR.BASE")
                  ("REFRESH-AI-STATUS-BAR" "EIKONAL.EDITOR.CHAT")
                  ("REFRESH-CHAT-TASK-BAR" "EIKONAL.EDITOR.CHAT")
                  ("CHAT-BACKEND-STATUS-CACHED" "EIKONAL.EDITOR.CHAT")
                  ("NOTE-CHAT-TRANSCRIPT-CONTENT" "EIKONAL.EDITOR.CHAT")))
    (let ((symbol (apply #'probe-find-fn spec)))
      (when symbol (probe-wrap symbol (first spec))))))

(defun probe-uninstall-segments ()
  (dolist (pair cl-user::*probe-wrap-originals*)
    (setf (symbol-function (car pair)) (cdr pair)))
  (setf cl-user::*probe-wrap-originals* nil))

(cl:in-package #:eikonal.editor.base)

(defun probe-reset-throttle (frame)
  (remhash frame (symbol-value (find-symbol "*CHAT-TRANSCRIPT-REFRESH-STATE*"
                                            "EIKONAL.EDITOR.CHAT"))))

(defun probe-scroll (pane)
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (state (and session (eikonal.base:session-view-state session))))
    (and state (eikonal.base:view-state-scroll state))))

(defun probe-pending (frame)
  (let* ((top (eikonal.clim:frame-top-level-sheet frame))
         (mirror (and top (or (eikonal.clim:sheet-direct-mirror top)
                              (let ((a (eikonal.clim:sheet-mirrored-ancestor top)))
                                (and a (eikonal.clim:sheet-direct-mirror a))))))
        (dirty (and mirror (eikonal.clim.render:image-dirty-region mirror))))
    (when (and dirty (not (eq dirty eikonal.clim:+nowhere+)))
      (multiple-value-bind (x1 y1 x2 y2)
          (eikonal.clim:bounding-rectangle* dirty)
        (list (floor x1) (floor y1) (ceiling x2) (ceiling y2))))))

(defun probe-refresh (frame tag &key (follow t) force-follow gc-first)
  (probe-reset-throttle frame)
  ;; GC 放到计时窗口外：这样剩下的离群就不是 GC。
  (when gc-first (sb-ext:gc :full t))
  (let ((eikonal.editor.surface::*document-surface-refresh-instrumentation* t)
        (start (get-internal-real-time)))
    (eikonal.editor.chat:refresh-chat-transcript
     frame :follow follow :force-follow force-follow)
    (list :tag tag
          :total (cl-user::probe-ms start)
          :layout eikonal.editor.surface::*document-surface-last-layout-ms*
          :clear eikonal.editor.surface::*document-surface-last-clear-ms*
          :record eikonal.editor.surface::*document-surface-last-record-ms*
          :replay eikonal.editor.surface::*document-surface-last-replay-ms*
          :pending (probe-pending frame)
          :scroll (probe-scroll
                   (eikonal.editor.chat::frame-chat-transcript-surface-pane frame)))))

(define-internal-command (com-probe-replay-cost :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (chat (or (eikonal.editor.chat::frame-chat-session frame)
                       (eikonal.chat:chat-session-for-anchor
                        (eikonal.editor.chat:frame-chat-anchor frame))))
             (pane (eikonal.editor.chat::frame-chat-transcript-surface-pane frame)))
        (setf (eikonal.editor.chat::frame-chat-session frame) chat)
        (eikonal.editor.chat:enable-chat-transcript-surface frame)
        (dotimes (i 2000)
          (eikonal.chat:chat-append-message
           chat :assistant
           (format nil "message ~d with enough body text to wrap onto a second line in the chat column" i)))
        (eikonal.editor.chat:refresh-chat-transcript frame :follow t :force-follow t)
        (sleep 0.3)
        (let ((follow (list)))
          ;; A. 跟底追加：scroll 会变
          (setf (eikonal.editor.chat::chat-transcript-surface-follow-p pane) t)
          ;; 同一个进程里连做 3 次跟底追加：第 2/3 次是热的，用来区分
          ;; 「冷字形/首帧」与「每次刷新都慢」。
          (dotimes (i 3)
            (eikonal.chat:chat-append-message
             chat :assistant (format nil "append while following ~d" i))
            (setf (eikonal.editor.chat::chat-transcript-surface-follow-p pane) t)
            (if (zerop i)
                (progn
                  (cl-user::probe-install-segments)
                  (let ((row (probe-refresh frame :follow-append :force-follow t :gc-first t)))
                    (cl-user::probe-uninstall-segments)
                    (setf (getf row :segments) (reverse cl-user::*probe-segments*))
                    (push row follow)))
                (push (probe-refresh
                       frame (if (= i 1) :follow-append-warm :follow-append-warm2)
                       :force-follow t :gc-first t)
                      follow)))
          ;; B. 读历史追加：follow 关、scroll 不变
          (let* ((session (eikonal.editor.surface:document-surface-session pane))
                 (state (and session (eikonal.base:session-view-state session))))
            (when state (setf (eikonal.base:view-state-scroll state) 400)))
          (setf (eikonal.editor.chat::chat-transcript-surface-follow-p pane) nil)
          (eikonal.chat:chat-append-message chat :assistant "append while reading history")
          (setf (eikonal.editor.chat::chat-transcript-surface-follow-p pane) nil)
          (push (probe-refresh frame :reading-append :follow nil) follow)
          ;; C. 尾部折叠 / D. 中间折叠（同一套刷新路径）
          (let ((messages (coerce (eikonal.chat:chat-session-messages chat) 'vector)))
            (eikonal.editor.chat:toggle-chat-message (aref messages 1999)))
          (push (probe-refresh frame :tail-fold :follow nil) follow)
          (let ((messages (coerce (eikonal.chat:chat-session-messages chat) 'vector)))
            (eikonal.editor.chat:toggle-chat-message (aref messages 1000)))
          (push (probe-refresh frame :middle-fold :follow nil) follow)
          (setf cl-user::*out* (nreverse follow))))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (eikonal.clim.sys:make-process
        (lambda ()
          (setf *frame* (eikonal.editor.api:make-editor-frame))
          (eikonal.clim:run-frame-top-level *frame*))
        :name "replay cost probe")
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-panes *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-replay-cost))
       (wait-until (lambda () (or *out* *error*)) :seconds 300)
       (check "重放测量无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (when *out*
         (dolist (row *out*)
           (format t "~&@@@ ~a: 整次 ~ams；pending ~s~%"
                   (getf row :tag) (getf row :total) (getf row :pending))
           (dolist (segment (getf row :segments))
             (format t "~&@@@    ~a ~ams~%" (car segment) (cdr segment))))
         (check "四个场景都有数"
                (every (lambda (row) (numberp (getf row :total))) *out*))))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (sleep 0.2))
  (let ((state (uiop:getenv "EIKONAL_STATE_DIR")))
    (when (and state (search "eikonal-replay-probe-state" state))
      (ignore-errors (uiop:delete-directory-tree
                      (uiop:ensure-directory-pathname state) :validate t)))))

(format t "~&@@@ 重放测量：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ 说明：只报数，不设 <50ms 门禁（那是 LP1.2 的判据，先拿基线）。~%")
(uiop:quit (if (zerop *failures*) 0 1))
