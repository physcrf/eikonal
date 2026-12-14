;;; check-startup-paint-count.lisp --- LP1.3：启动时转录区到底整块画了几次。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-startup-paint-count.lisp
;;;
;;; 用户 2026-12-14 报「刚启动输入框打字卡，等一会就好」。票 20261214-110957-7063 的
;;; 看门狗测到窗口起来后 frame 线程连着忙 ~1.7s；打断采样里最大一块是「把恢复出来的
;;; 整篇会话第一次排版 + 字形第一次上屏」，不是流式、不是内容去重、不是 fc-match。
;;;
;;; LP1.3 的计划是「恢复期间不排刷新、窗口可交互后只画一次」。先得知道现在**画了几次**：
;;; 这条探针预登记一条 2000 条消息的会话（锚点 = 当前目录），在窗口起来的整个过程里
;;; 给 `DOCUMENT-SURFACE-REFRESH`（转录区的记录重画入口）与
;;; `DOCUMENT-SURFACE-DISPLAY`（CLIM 整帧重画时的 display）挂只读 wrapper，记录次数、
;;; 耗时、窗格；窗口起来后再等 2 秒收数。wrapper 只记录、不改行为，跑完还原。
;;;
;;; 手动探针，不进 make test；不写用户状态目录。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(unless (uiop:getenv "EIKONAL_STATE_DIR")
  (setf (uiop:getenv "EIKONAL_STATE_DIR")
        (namestring (merge-pathnames "eikonal-startup-paint-probe-state/"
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
(defvar *window-ms* nil)
(defvar *process-start* nil)
(defvar *events* nil)
(defvar *events-lock* (sb-thread:make-mutex :name "startup paint probe events"))
(defvar *process* nil)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun probe-now-ms ()
  (round (* 1000 (- (get-internal-real-time) *process-start*))
         internal-time-units-per-second))

(defun probe-note (kind target start)
  (let ((entry (list :at (probe-now-ms)
                     :kind kind
                     :pane (and target (type-of target))
                     :chat-pane (and *frame*
                                     (ignore-errors
                                       (eikonal.editor.chat::frame-chat-transcript-surface-pane
                                        *frame*)))
                     :ms (round (* 1000 (- (get-internal-real-time) start))
                                internal-time-units-per-second))))
    (sb-thread:with-mutex (*events-lock*)
      (push entry *events*))))

(defun probe-short-backtrace ()
  "调用点前 ~10 帧的函数名（一行），用来认「谁又排了一次整块刷新」。"
  (let ((names '()))
    (do ((frame (ignore-errors (sb-di:top-frame))
                (ignore-errors (sb-di:frame-down frame)))
         (index 0 (1+ index)))
        ((or (null frame) (>= index 18)))
      (let ((name (ignore-errors
                    (sb-di:debug-fun-name (sb-di:frame-debug-fun frame)))))
        (when name (push name names))))
    (format nil "~{~a~^ < ~}" (subseq (nreverse names) 0 (min 10 (length names))))))

(defun probe-instrument ()
  "给重画入口挂只读 wrapper，返回还原函数。"
  (let* ((refresh-symbol 'eikonal.editor.surface:document-surface-refresh)
         (display-symbol 'eikonal.editor.surface:document-surface-display)
         (transcript-symbol 'eikonal.editor.chat:refresh-chat-transcript)
         (surface-symbol 'eikonal.editor.chat:chat-transcript-surface-refresh)
         (old-refresh (symbol-function refresh-symbol))
         (old-display (symbol-function display-symbol))
         (old-transcript (symbol-function transcript-symbol))
         (old-surface (symbol-function surface-symbol)))
    (setf (symbol-function refresh-symbol)
          (lambda (target &rest args)
            (let ((start (get-internal-real-time)))
              (prog1 (apply old-refresh target args)
                (probe-note :refresh target start))))
          (symbol-function display-symbol)
          (lambda (frame pane)
            (let ((start (get-internal-real-time)))
              (prog1 (funcall old-display frame pane)
                ;; 只记转录窗格的 display；编辑区/输入框每帧也走这里。
                (when (typep pane 'eikonal.editor.chat::chat-transcript-surface-pane)
                  (probe-note :display pane start))))))
    (setf (symbol-function transcript-symbol)
          (lambda (frame &rest args)
            (let ((start (get-internal-real-time)))
              (prog1 (apply old-transcript frame args)
                (sb-thread:with-mutex (*events-lock*)
                  (push (list :at (probe-now-ms)
                              :kind :transcript-refresh
                              :args args
                              :backtrace (probe-short-backtrace)
                              :ms (round (* 1000 (- (get-internal-real-time) start))
                                         internal-time-units-per-second))
                        *events*))))))
    (setf (symbol-function surface-symbol)
          (lambda (frame &rest args)
            (let ((start (get-internal-real-time)))
              (prog1 (apply old-surface frame args)
                (sb-thread:with-mutex (*events-lock*)
                  (push (list :at (probe-now-ms)
                              :kind :surface-refresh
                              :backtrace (probe-short-backtrace)
                              :ms (round (* 1000 (- (get-internal-real-time) start))
                                         internal-time-units-per-second))
                        *events*))))))
    (lambda ()
      (setf (symbol-function refresh-symbol) old-refresh
            (symbol-function display-symbol) old-display
            (symbol-function transcript-symbol) old-transcript
            (symbol-function surface-symbol) old-surface))))

;;; --- 预登记一条 2000 条消息的会话（锚点 = 当前目录） -------------------------

(defvar *seed-session*
  (let ((session (eikonal.chat:chat-session-for-anchor
                  (uiop:ensure-directory-pathname (uiop:getcwd)))))
    (dotimes (i 2000)
      (eikonal.chat:chat-append-message
       session :assistant
       (format nil "message ~d with enough body text to wrap onto a second line in the chat column" i)))
    session))

(format t "~&@@@ 参考：预登记会话 ~a 条消息（锚点 ~a）~%"
        (length (eikonal.chat:chat-session-messages *seed-session*))
        (uiop:getcwd))

(unwind-protect
     (let ((restore (probe-instrument)))
       (unwind-protect
            (progn
              (setf *process-start* (get-internal-real-time))
              (setf *process*
                    (eikonal.clim.sys:make-process
                     (lambda ()
                       (setf *frame* (eikonal.editor.api:make-editor-frame))
                       (setf *window-ms* (probe-now-ms))
                       (eikonal.clim:run-frame-top-level *frame*))
                     :name "startup paint count"))
              (check "离屏 editor frame 起来"
                     (wait-until (lambda ()
                                   (and *frame*
                                        (eikonal.editor.api:editor-window *frame*)))
                                 :seconds 30))
              ;; 窗口起来后再等 2 秒：流式/恢复的补刷都在这一段。
              (sleep 2.0)
              (let* ((events (sb-thread:with-mutex (*events-lock*)
                               (reverse *events*)))
                     (refreshes (remove-if-not (lambda (e) (eq (getf e :kind) :refresh)) events))
                     (displays (remove-if-not (lambda (e) (eq (getf e :kind) :display)) events))
                     (chat-refreshes
                       (remove-if-not (lambda (e)
                                        (and (getf e :pane)
                                             (search "CHAT-TRANSCRIPT"
                                                     (princ-to-string (getf e :pane)))))
                                      refreshes))
                     (sum (lambda (list) (reduce #'+ list :key (lambda (e) (getf e :ms)) :initial-value 0))))
                (format t "~&@@@ 参考：窗口起来 ~@[~dms~]（进程启动起算）~%"
                        (and *frame* *window-ms*))
                (format t "~&@@@ 参考：DOCUMENT-SURFACE-REFRESH ~d 次，共 ~dms~%"
                        (length refreshes) (funcall sum refreshes))
                (dolist (event refreshes)
                  (format t "~&@@@   refresh @~dms  ~ams  ~a~%"
                          (getf event :at) (getf event :ms)
                          (if (eq (getf event :pane) (getf event :chat-pane))
                              "聊天转录窗格" (getf event :pane))))
                (format t "~&@@@ 参考：转录窗格 DISPLAY ~d 次，共 ~dms~%"
                        (length displays) (funcall sum displays))
                (dolist (event displays)
                  (format t "~&@@@   display @~dms  ~ams~%" (getf event :at) (getf event :ms)))
                (check "窗口起来时至少画过一次转录区"
                       (or (plusp (length chat-refreshes)) (plusp (length displays))))
                ;; 次数只作参考：LP1.3 的判据是「恢复期间排了几次整块重画」，
                ;; 不是让这条探针替它下结论。
                (format t "~&@@@ 参考：转录区整块重画合计 ~d 次（refresh ~d / display ~d）~%"
                        (+ (length chat-refreshes) (length displays))
                        (length chat-refreshes) (length displays))
                (dolist (event (remove-if-not
                                (lambda (e) (member (getf e :kind)
                                                    '(:transcript-refresh :surface-refresh)))
                                events))
                  (format t "~&@@@   ~a @~dms  ~ams  ~@[args=~s  ~]~a~%"
                          (getf event :kind) (getf event :at) (getf event :ms)
                          (getf event :args) (getf event :backtrace)))))
         (funcall restore)))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (sleep 0.2))
  (let ((state (uiop:getenv "EIKONAL_STATE_DIR")))
    (when (and state (search "eikonal-startup-paint-probe-state" state))
      (ignore-errors (uiop:delete-directory-tree
                      (uiop:ensure-directory-pathname state) :validate t)))))

(format t "~&@@@ 启动重画计数：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
