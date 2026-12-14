;;; measure-first-paint-split.lisp --- LP1.3：把「恢复出来的长会话第一次铺满」拆成四段。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/measure-first-paint-split.lisp
;;;
;;; 用户 2026-12-14 报「刚启动 eikonal 的时候输入框很卡，打字都卡，等一会就好」。LP1.3
;;; 的判据是冷启动头 2 秒单键 p95 < 50ms；`check-startup-first-paint-budget` 只报
;;; 「首次铺满 ≈ 435ms / 热了再整块重画 ≈ 196ms」，不说明这 435ms 在排版层、擦除、
;;; 录制、回放之间怎么分。这条探针把同一趟拆开（只读，不改行为）：
;;;
;;;   * 投影：`CHAT-TRANSCRIPT-SURFACE-DOCUMENT`（LP1.1 之后应该 ≈ 0）；
;;;   * 排版：丢掉窗口版面 + typeset 外层缓存后重新 `DOCUMENT-SURFACE-LAYOUT`；
;;;   * 擦除 / 录制 / 回放：`DOCUMENT-SURFACE-REFRESH` 内部已有的三个
;;;     `*DOCUMENT-SURFACE-LAST-{CLEAR,RECORD,REPLAY}-MS*` 打点；
;;;   * 单独回放一页（`DOCUMENT-SURFACE-REPLAY-CONTENT`）和单独擦底。
;;;
;;; PROBE_MESSAGES 可改条数（默认 2000，和用户冷启动时的会话同一量级）。fixture 的
;;; 构造在计时窗口之外；跑完删临时 state 目录。
;;;
;;; 手动探针，不进 make test。数字写回 documentation/tasks 的 LP1.3「结果」。
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(unless (uiop:getenv "EIKONAL_STATE_DIR")
  (setf (uiop:getenv "EIKONAL_STATE_DIR")
        (namestring (merge-pathnames "eikonal-first-paint-split-state/"
                                     (uiop:temporary-directory)))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *frame* nil)
(defvar *out* nil)
(defvar *error* nil)
(defvar *process* nil)

(cl:in-package #:eikonal.editor.base)

(defun probe-wait (predicate &key (seconds 60))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defun probe-ms (thunk)
  (let ((start (get-internal-real-time)))
    (funcall thunk)
    (round (/ (- (get-internal-real-time) start) 1000))))

(defun probe-message-count ()
  (or (ignore-errors
        (parse-integer (or (uiop:getenv "PROBE_MESSAGES") "") :junk-allowed t))
      2000))

(defun probe-reset-throttle (frame)
  (remhash frame (symbol-value (find-symbol "*CHAT-TRANSCRIPT-REFRESH-STATE*"
                                            "EIKONAL.EDITOR.CHAT"))))

(defun probe-instrumentation (name)
  (symbol-value (find-symbol name "EIKONAL.EDITOR.SURFACE")))

(define-internal-command (com-probe-first-paint-split :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (progn
        (let ((frame eikonal.clim:*application-frame*))
          (let* ((chat (eikonal.editor.chat::frame-chat-session frame))
                 (pane (eikonal.editor.chat::frame-chat-transcript-surface-pane frame)))
            (eikonal.editor.chat:enable-chat-transcript-surface frame)
            (dotimes (i (probe-message-count))
              (eikonal.chat:chat-append-message
               chat :assistant
               (format nil "message ~d with enough body text to wrap onto a second line in the chat column" i)))
            (setf eikonal.editor.surface:*document-surface-refresh-instrumentation* t)
            (let* ((first (probe-ms (lambda ()
                                      (eikonal.editor.chat:refresh-chat-transcript
                                       frame :force-follow t))))
                   (first-clear (probe-instrumentation
                                 "*DOCUMENT-SURFACE-LAST-CLEAR-MS*"))
                   (first-record (probe-instrumentation
                                  "*DOCUMENT-SURFACE-LAST-RECORD-MS*"))
                   (first-replay (probe-instrumentation
                                  "*DOCUMENT-SURFACE-LAST-REPLAY-MS*"))
                   (projection (probe-ms (lambda ()
                                           (eikonal.editor.chat::chat-transcript-surface-document
                                            frame))))
                   (layout (eikonal.editor.surface:document-surface-layout pane))
                   (lines (and layout (length (eikonal.typesetting:layout-lines layout))))
                   (height (and layout (eikonal.typesetting:layout-height layout))))
              (sleep 0.1)
              (probe-reset-throttle frame)
              ;; GC 放到计时窗外：LP1.2 已经量到 100ms 级离群常常是 GC 停顿。
              (sb-ext:gc :full t)
              ;; 第二次：内容没变，直接整块重画一页（热）——就是「热了再整块重画」。
              (let* ((second (probe-ms (lambda ()
                                         (eikonal.editor.surface:document-surface-refresh
                                          pane))))
                     (second-clear (probe-instrumentation
                                    "*DOCUMENT-SURFACE-LAST-CLEAR-MS*"))
                     (second-record (probe-instrumentation
                                     "*DOCUMENT-SURFACE-LAST-RECORD-MS*"))
                     (second-replay (probe-instrumentation
                                     "*DOCUMENT-SURFACE-LAST-REPLAY-MS*"))
                     (erase (probe-ms (lambda ()
                                        (eikonal.editor.surface::document-surface-erase-region
                                         pane))))
                     (replay (probe-ms (lambda ()
                                         (eikonal.editor.surface::document-surface-replay-content
                                          pane)))))
                ;; 冷排版：窗口版面缓存和 typeset 外层缓存一起丢，重新排整篇（只排不画）。
                ;; 放在最后：前面的「首次/第二次」都按已经排好的版面算。
                (eikonal.editor.surface:document-surface-invalidate-layout pane)
                (eikonal.typesetting:layout-invalidate-all)
                (let ((cold-layout (probe-ms (lambda ()
                                               (eikonal.editor.surface:document-surface-layout
                                                pane)))))
                  (setf cl-user::*out*
                        (list :first first :first-clear first-clear
                              :first-record first-record :first-replay first-replay
                              :projection projection :lines lines :height height
                              :cold-layout cold-layout
                              :second second :second-clear second-clear
                              :second-record second-record :second-replay second-replay
                              :erase erase :replay replay)))))))
    (error (condition) (setf cl-user::*error* condition)))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "first paint split probe"))
       (eikonal.editor.base::probe-wait
        (lambda () (and *frame*
                        (eikonal.editor.api:editor-window *frame*)
                        (eikonal.clim:frame-process *frame*))))
       (eikonal.clim:execute-frame-command *frame*
                                           '(eikonal.editor.base::com-probe-first-paint-split))
       (eikonal.editor.base::probe-wait (lambda () (or *out* *error*)) :seconds 180)
       (if *error*
           (format t "~&@@@ 失败 首帧拆分探针  ~a~%" *error*)
           (let ((out *out*))
             (format t "~&@@@ 参考：~a 条 / ~a 行 / 版面高 ~a px~%"
                     (eikonal.editor.base::probe-message-count)
                     (getf out :lines) (getf out :height))
             (format t "~&@@@ 首次铺满 ~ams = 投影 ~ams + 冷排版 ~ams + 擦除 ~ams + 录制 ~ams + 回放 ~ams~%"
                     (getf out :first) (getf out :projection) (getf out :cold-layout)
                     (getf out :first-clear) (getf out :first-record) (getf out :first-replay))
             (format t "~&@@@ 第二次整块重画 ~ams = 擦除 ~ams + 录制 ~ams + 回放 ~ams~%"
                     (getf out :second) (getf out :second-clear)
                     (getf out :second-record) (getf out :second-replay))
             (format t "~&@@@ 参考：单独擦底 ~ams；单独回放一页 ~ams~%"
                     (getf out :erase) (getf out :replay)))))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (sleep 0.3))
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (let ((state (uiop:getenv "EIKONAL_STATE_DIR")))
    (when (and state (search "eikonal-first-paint-split-state" state))
      (ignore-errors (uiop:delete-directory-tree
                      (uiop:ensure-directory-pathname state) :validate t)))))
(format t "~&@@@ 首帧拆分探针完成~%")
(finish-output)
(uiop:quit 0)
