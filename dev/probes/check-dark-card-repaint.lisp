;;; check-dark-card-repaint.lisp --- GM2.0: 暗色空区里的卡片不能擦成白底。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-dark-card-repaint.lisp
;;;
;;; 2026-12-15 暗色离屏：打开再关掉提问选择框后，卡片原来的矩形变成一整块白色，
;;; 卡片开着时外侧 3px 阴影边也是白的。`PANE-BACKGROUND` / `MEDIUM-BACKGROUND`
;;; 读口都已经是暗色，问题出在真正重画的永久 sheet medium 上：主题只改了 stream 的
;;; 颜色槽，永久 medium 仍是白色；damage 队列的擦底用的正是这个 medium。
;;;
;;; 这个探针在 frame 启动后检查：
;;;   - 文档/聊天窗格的永久 sheet medium 背景 = 主题默认底色；
;;;   - 打开、关闭提问卡片期间，damage 擦底用的颜色都不是白色；
;;;   - 卡片关闭后永久 medium 背景没有被翻回白色。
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

(defun wait-until (predicate &key (seconds 15))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defun rgb-list (color)
  (multiple-value-list (eikonal.clim:color-rgb color)))

(defun same-rgb-p (left right)
  (and left right
       (every (lambda (a b) (< (abs (- a b)) 0.001)) left right)))

(defun dark-rgb-p (rgb)
  (and rgb (every (lambda (v) (<= 0.0 v 0.12)) rgb) t))

(defun permanent-medium-bg (pane)
  "PANE 的**永久** sheet medium 背景。

不能用 `SHEET-MEDIUM`：对输出录制流它返回当前 recording context 的临时
medium（永远是白底），正是这个探针要绕开的读口。"
  (let* ((medium (ignore-errors (eikonal.clim.internals::%sheet-medium pane))))
    (and medium (rgb-list (eikonal.clim:medium-background medium)))))

(defun call-on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame *frame* thunk :seconds 30))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *expected* nil)

(eikonal.theme:load-theme :eikonal-dark)
(setf *expected* (rgb-list (eikonal.theme:face-ink :default :background nil)))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "dark card repaint probe"))
       (check "暗色离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (when *frame*
         (let* ((doc (eikonal.editor.api:editor-window *frame*))
                (chat (eikonal.editor.chat:chat-surface-pane *frame*)))
           (check "文档与聊天窗格都在" (and doc chat))
           (let ((doc-bg (permanent-medium-bg doc))
                 (chat-bg (permanent-medium-bg chat)))
             (check "文档窗格永久 medium 底色 = 暗色主题默认底"
                    (same-rgb-p doc-bg *expected*)
                    (format nil "expected=~s doc=~s" *expected* doc-bg))
             (check "聊天窗格永久 medium 底色 = 暗色主题默认底"
                    (same-rgb-p chat-bg *expected*)
                    (format nil "expected=~s chat=~s" *expected* chat-bg)))
           ;; 覆盖 damage 擦底：只记聊天窗格在开关卡片时的擦底色。
           (let ((original (symbol-function 'eikonal.clim.internals::%damage-erase))
                 (erases '())
                 (state nil))
             (unwind-protect
                  (progn
                    (setf (symbol-function 'eikonal.clim.internals::%damage-erase)
                          (lambda (sheet medium region)
                            (when (eq sheet chat)
                              (push (rgb-list
                                     (eikonal.clim:medium-background medium))
                                    erases))
                            (funcall original sheet medium region)))
                    (call-on-frame
                     (lambda ()
                       (let* ((request
                                (list :questions
                                      (coerce
                                       (list (list :header "确认"
                                                   :question "保存这些改动吗？"
                                                   :multi-select nil
                                                   :options
                                                   (coerce
                                                    (list (list :label "保存")
                                                          (list :label "放弃"))
                                                    'vector)))
                                       'vector)))
                              (pending (eikonal.editor.chat::%make-pending-question
                                        request nil))
                              (question (aref (getf request :questions) 0)))
                         (setf state
                               (eikonal.editor.chat::%open-question-overlay
                                eikonal.clim:*application-frame*
                                pending question
                                (eikonal.editor.chat:option-labels question)))
                         (sleep 0.2)
                         (eikonal.editor.chat::%question-overlay-close state)
                         nil)))
                    (check "打开/关闭卡片时至少发生了一次聊天窗格重画"
                           (plusp (length erases))
                           (format nil "~d 次" (length erases)))
                    (check "打开/关闭卡片时的擦底色全是暗色（没有白块/白边）"
                           (and erases (every #'dark-rgb-p erases))
                           (format nil "~s" (remove-duplicates erases :test #'equal))))
                (setf (symbol-function 'eikonal.clim.internals::%damage-erase) original)))
           (check "卡片关闭后聊天窗格永久 medium 仍是暗色"
                  (let ((bg (permanent-medium-bg chat)))
                    (dark-rgb-p bg))
                  (format nil "~s" (permanent-medium-bg chat))))))
  (when *frame*
    (ignore-errors (eikonal.clim:frame-exit *frame*)))
  (when *process*
    (ignore-errors (eikonal.clim.sys::destroy-process *process*))))

(format t "~&@@@ 检查：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
