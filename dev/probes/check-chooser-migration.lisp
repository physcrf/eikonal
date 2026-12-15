;;; check-chooser-migration.lisp --- GM2.3: 主题/包/debugger restart 走共用选择卡。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chooser-migration.lisp
;;;
;;; 主题/包用真实 chooser host 验证回调、取消、长列表滚动/筛选；debugger 从 worker
;;; 线程进入同步适配（frame 线程开卡、worker 等待），返回值和取消映射保持旧语义。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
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

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *state* nil)
(defvar *picked* :unset)
(defvar *picked-count* 0)
(defvar *worker-result* nil)
(defvar *worker-error* nil)
(defvar *worker-done* nil)

(defun call-on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame *frame* thunk :seconds 60))

(defun key-event (key-name &optional character)
  (make-instance 'eikonal.clim:key-press-event
                 :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                 :x 0 :y 0 :modifier-state 0
                 :key-name key-name :key-character character))

(defun press (key-name &optional character)
  (eikonal.editor.base::chooser-pane-key-press *state* (key-event key-name character)))

(defun type-text (text)
  (loop for character across text do (press nil character)))

(defun overlay-state ()
  (let* ((entry (first (eikonal.editor.base::frame-chat-overlays *frame*)))
         (pane (getf entry :pane)))
    (and (eq (getf entry :kind) :chooser)
         pane
         (eikonal.editor.base::chooser-pane-state pane))))

(defun start-frame ()
  (setf *process*
        (eikonal.clim.sys:make-process
         (lambda ()
           (setf *frame* (eikonal.editor.api:make-editor-frame))
           (eikonal.clim:run-frame-top-level *frame*))
         :name "chooser migration probe"))
  (and (wait-until (lambda () (and *frame*
                                   (eikonal.editor.api:editor-window *frame*))))
       (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))

(defun pick-theme (names action)
  (setf *picked* :unset *picked-count* 0)
  (call-on-frame
   (lambda ()
     (setf *state*
           (eikonal.editor.base::choose-theme-and
            names "测试主题"
            (lambda (name)
              (setf *picked* name)
              (incf *picked-count*))))
     nil))
  *state*)

(defun pick-package (names)
  (setf *picked* :unset *picked-count* 0)
  (call-on-frame
   (lambda ()
     (setf *state*
           (eikonal.editor.base::choose-package-and
            "Install package: " names
            (lambda (name)
              (setf *picked* name)
              (incf *picked-count*))))
     nil))
  *state*)

(defun open-debugger-async ()
  (setf *worker-result* nil *worker-error* nil *worker-done* nil)
  (sb-thread:make-thread
   (lambda ()
     (handler-case
         (let ((eikonal.clim:*application-frame* *frame*))
           (setf *worker-result*
                 (eikonal.editor.platform:read-debugger-choice
                  "Boom" '((:name "ABORT") (:name "RETRY")))))
       (error (condition)
         (setf *worker-error* condition)))
     (setf *worker-done* t))
   :name "debugger-card worker"))

(unwind-protect
     (progn
       (check "offline editor frame 起来" (start-frame))
       (when *frame*
         ;; --- 主题：回调、当前标记、筛选后选择。
         (let* ((names (eikonal.theme:available-theme-names))
                (target (or (find-if-not (lambda (name)
                                           (string= name "eikonal-chat-dsh"))
                                         names)
                            (first names))))
           (check "可用主题非空" (and names target))
           (let ((state (pick-theme names nil)))
             (check "主题选择卡打开" (and state
                                      (eikonal.editor.base::chooser-pane-state-focus state)))
             (check "主题卡标题/entries 带说明/当前项"
                    (and (string= "测试主题" (eikonal.editor.base::chooser-pane-state-title state))
                         (= (length names) (length (eikonal.editor.base::chooser-pane-state-items state)))
                         (every (lambda (item)
                                  (eikonal.editor.base::chooser-item-description item))
                                (eikonal.editor.base::chooser-pane-state-items state))
                         (equal (mapcar (lambda (item)
                                          (and (eikonal.editor.base::chooser-item-current-p item) t))
                                        (eikonal.editor.base::chooser-pane-state-items state))
                                (mapcar #'eikonal.theme:theme-enabled-p names))))
             (call-on-frame (lambda () (type-text target)))
             (check "主题筛选缩到目标项"
                    (equal target
                           (eikonal.editor.base::chooser-item-value
                            (eikonal.editor.base::chooser-pane-current-item state))))
             (call-on-frame (lambda () (press :return #\Return)))
             (check "主题回调收到选中的名字"
                    (and (equal target *picked*) (= 1 *picked-count*)))
             (check "选完 overlay 关闭"
                    (null (eikonal.editor.base::overlay-z-order *frame*)))
             ;; 取消不回调。
             (setf *picked* :unset *picked-count* 0)
             (call-on-frame (lambda ()
                              (setf *state*
                                    (eikonal.editor.base::choose-theme-and
                                     names "测试主题"
                                     (lambda (name)
                                       (setf *picked* name)
                                       (incf *picked-count*))))
                              nil))
             (call-on-frame (lambda () (press :escape)))
             (check "主题 Esc 不回调"
                    (and (eq *picked* :unset) (zerop *picked-count*)))))
         ;; --- 包：长列表 clamp/滚动 + 筛选。
         (let* ((names (loop for index below 100
                             collect (format nil "pkg-~3,'0d" index)))
                (target "pkg-099"))
           (let ((state (pick-package names)))
             (check "包选择卡打开" (and state
                                      (eikonal.editor.base::chooser-pane-state-focus state)))
             (check "100 项长列表被 viewport 截断"
                    (and (= 100 (eikonal.focus:picker-row-count
                                 (eikonal.editor.base::chooser-pane-state-picker state)))
                         (< (eikonal.editor.base::chooser-pane-state-viewport-height state)
                            (eikonal.editor.base::chooser-items-height
                             (eikonal.editor.base::chooser-pane-state-items state)))))
             (call-on-frame (lambda () (press :end)))
             (check "End 跳到末项并滚动"
                    (and (equal target
                                (eikonal.editor.base::chooser-item-value
                                 (eikonal.editor.base::chooser-pane-current-item state)))
                         (plusp (eikonal.focus:picker-model-scroll
                                 (eikonal.editor.base::chooser-pane-state-picker state)))))
             (call-on-frame (lambda () (type-text target)))
             (check "包筛选缩到 1 项"
                    (= 1 (eikonal.focus:picker-row-count
                          (eikonal.editor.base::chooser-pane-state-picker state))))
             (call-on-frame (lambda () (press :return #\Return)))
             (check "包回调收到选中名字" (equal target *picked*))
             ;; 取消。
             (setf *picked* :unset *picked-count* 0)
             (call-on-frame (lambda ()
                              (setf *state*
                                    (eikonal.editor.base::choose-package-and
                                     "Install package: " names
                                     (lambda (name)
                                       (setf *picked* name)
                                       (incf *picked-count*))))
                              nil))
             (call-on-frame (lambda () (press :escape)))
             (check "包 Esc 不回调" (and (eq *picked* :unset)
                                        (zerop *picked-count*)))))
         ;; --- debugger restart：worker 线程同步等待，frame 线程开卡。
         (let ((worker (open-debugger-async)))
           (check "debugger 选择卡出现"
                  (wait-until (lambda () (and (overlay-state)
                                              (equal "重启"
                                                     (eikonal.editor.base::chooser-pane-state-eyebrow
                                                      (overlay-state)))))))
           ;; 等 worker 的 EDITOR-CALL-ON-FRAME 把 handoff 槽放开；主线程
           ;; 自己的 CALL-ON-FRAME 还要用同一个槽送按键。
           (check "worker 打开后 handoff 槽释放"
                  (wait-until (lambda ()
                                (null (eikonal.editor.base::frame-editor-read *frame*)))
                              :seconds 5))
           (call-on-frame (lambda ()
                            (setf *state* (overlay-state))
                            (press :down)
                            (press :return #\Return)))
           (check "worker 等到 restart 索引 1"
                  (and (wait-until (lambda () *worker-done*))
                       (eql 1 *worker-result*)
                       (null *worker-error*))
                  (format nil "result=~s error=~s" *worker-result* *worker-error*))
           (sb-thread:join-thread worker))
         (let ((worker (open-debugger-async)))
           (wait-until (lambda () (overlay-state)))
           (wait-until (lambda ()
                         (null (eikonal.editor.base::frame-editor-read *frame*)))
                       :seconds 5)
           (call-on-frame (lambda ()
                            (setf *state* (overlay-state))
                            (press :escape)))
           (check "debugger Esc 返回 :abort"
                  (and (wait-until (lambda () *worker-done*))
                       (eq :abort *worker-result*)
                       (null *worker-error*))
                  (format nil "result=~s error=~s" *worker-result* *worker-error*))
           (sb-thread:join-thread worker))))
  (when *frame* (ignore-errors (eikonal.clim:frame-exit *frame*)))
  (when *process* (ignore-errors (eikonal.clim.sys::destroy-process *process*))))

(format t "~&@@@ 检查：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
