;;; check-chooser-pane.lisp --- GM2.2: 非阻塞选择卡宿主的行为合同。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chooser-pane.lisp
;;;
;;; 打开 → 默认项/模态焦点 → ↑↓ → Enter 写回 → 关闭恢复；Esc 取消；多选空格；
;;; 输入筛选。键用真实 CLIM KEY-PRESS-EVENT 对象送到 CHOPPER-PANE 的键处理入口。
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
(defvar *result* nil)
(defvar *cancelled* nil)
(defvar *before-focus* nil)

(defun call-on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame *frame* thunk :seconds 60))

(defun key-event (key-name &optional character)
  (make-instance 'eikonal.clim:key-press-event
                 :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                 :x 0 :y 0 :modifier-state 0
                 :key-name key-name :key-character character))

(defun press (state key-name &optional character)
  (eikonal.editor.base::chooser-pane-key-press state (key-event key-name character)))

(defparameter *items*
  (list (list :label "A" :value :a) (list :label "B" :value :b)
        (list :label "C" :value :c)))

(defun start-frame ()
  (setf *process*
        (eikonal.clim.sys:make-process
         (lambda ()
           (setf *frame* (eikonal.editor.api:make-editor-frame))
           (eikonal.clim:run-frame-top-level *frame*))
         :name "chooser pane probe"))
  (and (wait-until (lambda () (and *frame*
                                   (eikonal.editor.api:editor-window *frame*))))
       (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))

(defun open-chooser (&key (default-index 0) multi-select filter-p)
  (setf *result* :unset *cancelled* :unset)
  (call-on-frame
   (lambda ()
     (setf *state*
           (eikonal.editor.base::choose-from-list
            *items*
            :eyebrow "测试" :title "选一个"
            :default-index default-index
            :multi-select multi-select
            :filter-p filter-p
            :callback
            (lambda (value cancelled)
              (setf *result* value *cancelled* cancelled))))))
  *state*)

(unwind-protect
     (progn
       (check "offline editor frame 起来" (start-frame))
       (when *frame*
         (setf *before-focus*
               (call-on-frame
                (lambda ()
                  (eikonal.clim:port-keyboard-input-focus
                   (eikonal.clim:port *frame*)))))
         (let ((state (open-chooser :default-index 1)))
           (check "选择卡打开" (and state (eikonal.clim:sheet-grafted-p
                                         (eikonal.editor.base::chooser-pane-state-pane state))))
           (check "默认高亮项来自 DEFAULT-INDEX"
                  (equal :b (eikonal.editor.base::chooser-item-value
                             (eikonal.editor.base::chooser-pane-current-item state))))
           (check "overlay 栈登记 :chooser"
                  (eq :chooser (first (eikonal.editor.base::overlay-z-order *frame*))))
           (check "模态 binding 是 :chooser"
                  (eq :chooser
                      (eikonal.focus:binding-kind
                       (eikonal.focus:current-binding
                        (eikonal.editor.base::chooser-pane-state-focus state)))))
           (check "端口焦点在浮层上"
                  (eq (eikonal.editor.base::chooser-pane-state-pane state)
                      (eikonal.clim:port-keyboard-input-focus
                       (eikonal.clim:port *frame*))))
           (call-on-frame (lambda () (press state :down)))
           (check "↓ 移到下一项"
                  (equal :c (eikonal.editor.base::chooser-item-value
                             (eikonal.editor.base::chooser-pane-current-item state))))
           (call-on-frame (lambda () (press state :return #\Return)))
           (check "Enter 回调选中值" (and (equal :c *result*)
                                          (null *cancelled*)))
           (check "Enter 后 overlay/binding 关闭"
                  (and (null (eikonal.editor.base::overlay-z-order *frame*))
                       (null (eikonal.editor.base::chooser-pane-state-focus state))))
           (check "关闭后 port 焦点恢复"
                  (eq *before-focus*
                      (eikonal.clim:port-keyboard-input-focus
                       (eikonal.clim:port *frame*)))))
         ;; Esc 取消。
         (let ((state (open-chooser :default-index 0)))
           (call-on-frame (lambda () (press state :escape)))
           (check "Esc 取消：回调收到 cancelled"
                  (and (eq *result* nil) (eq *cancelled* t)))
           (check "Esc 后 overlay 关闭"
                  (null (eikonal.editor.base::overlay-z-order *frame*))))
         ;; 多选：空格勾选，结果按条目顺序。
         (let ((state (open-chooser :multi-select t :default-index 0)))
           (call-on-frame (lambda ()
                            (press state :space #\Space)
                            (press state :down)
                            (press state :space #\Space)))
           (check "多选空格勾选两项"
                  (equal '(0 1) (eikonal.editor.base::chooser-pane-state-marks state)))
           (call-on-frame (lambda () (press state :return #\Return)))
           (check "多选结果按条目顺序"
                  (and (equal '(:a :b) *result*) (null *cancelled*))))
         ;; 筛选：输入 B 缩小到一项，回车选中它。
         (let ((state (open-chooser :filter-p t :default-index 0)))
           (call-on-frame (lambda () (press state nil #\B)))
           (check "输入筛选缩小到 1 项"
                  (= 1 (eikonal.focus:picker-row-count
                        (eikonal.editor.base::chooser-pane-state-picker state))))
           (call-on-frame (lambda () (press state :return #\Return)))
           (check "筛选后 Enter 选中 B" (equal :b *result*)))
         ;; 禁用项不提交：默认焦点在禁用项上，Enter 不关闭。
         (let ((state (call-on-frame
                       (lambda ()
                         (setf *result* :unset *cancelled* :unset)
                         (setf *state*
                               (eikonal.editor.base::choose-from-list
                                (list (list :label "X" :value :x :disabled-p t)
                                      (list :label "Y" :value :y))
                                :default-index 0
                                :callback (lambda (value cancelled)
                                            (setf *result* value
                                                  *cancelled* cancelled))))
                         *state*))))
           (call-on-frame (lambda () (press state :return #\Return)))
           (check "禁用项 Enter 不提交、卡片留着"
                  (and (eq *result* :unset)
                       (eikonal.editor.base::chooser-pane-state-focus state)))
           (call-on-frame (lambda () (press state :escape))))))
  (when *frame* (ignore-errors (eikonal.clim:frame-exit *frame*)))
  (when *process* (ignore-errors (eikonal.clim.sys::destroy-process *process*))))

(format t "~&@@@ 检查：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
