;;; check-chooser-outside-focus.lisp --- 瞬态选择卡的外部点击与顶层保持。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chooser-outside-focus.lisp
;;;
;;; 用户 2026-12-16：身份选择卡弹出后，鼠标移到编辑面板，重叠区域会露出编辑面板；
;;; 期待是卡一直在最顶层，点击 Eikonal 别处夺走焦点时取消选择，而 AI 的
;;; :question 选择框不会因此消失。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-chooser-outside-~a/" (random 1000000)))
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
(defvar *result* :unset)
(defvar *cancelled* :unset)
(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))
(defun call-on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame *frame* thunk :seconds 60))
(defun focus-event (sheet)
  (make-instance 'eikonal.clim.extensions:window-manager-focus-event
                 :sheet sheet))
(defparameter *items*
  (list (list :label "A" :value :a)
        (list :label "B" :value :b)))
(defparameter *file*
  (merge-pathnames "../../.scratch/chooser-outside-focus.txt" *load-truename*))

(with-open-file (out *file* :direction :output :if-exists :supersede
                          :external-format :utf-8)
  (write-line "编辑面板正文" out))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "chooser outside focus probe"))
       (check "offline editor frame 起来"
              (and (wait-until (lambda ()
                                 (and *frame*
                                      (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (call-on-frame (lambda ()
                        (eikonal.editor.api:open-path (namestring *file*))))
       (let ((target (eikonal.editor.api:editor-window *frame*))
             (chooser nil))
         (labels ((open-chooser ()
                    (setf *result* :unset *cancelled* :unset)
                    (call-on-frame
                     (lambda ()
                       (setf *state*
                             (eikonal.editor.base::choose-from-list
                              *items*
                              :eyebrow "身份" :title "选一个"
                              :callback
                              (lambda (value cancelled)
                                (setf *result* value
                                      *cancelled* cancelled))))))
                    (setf chooser (eikonal.editor.base::chooser-pane-state-pane
                                   *state*))
                    *state*))
           ;; 卡内点击：焦点事件指向卡本身，不能取消。
           (open-chooser)
           (call-on-frame (lambda ()
                            (eikonal.clim:handle-event chooser (focus-event chooser))))
           (check "选择卡内部获得焦点不取消卡"
                  (not (eikonal.editor.base::chooser-pane-done-p *state*)))
           (call-on-frame (lambda ()
                            (eikonal.editor.base::chooser-pane-finish *state* :cancel t)))
           ;; OS 切回窗口（top-level sheet）的焦点事件不取消。
           (open-chooser)
           (call-on-frame
            (lambda ()
              (eikonal.clim:handle-event
               (eikonal.clim:frame-top-level-sheet *frame*)
               (focus-event (eikonal.clim:frame-top-level-sheet *frame*)))))
           (check "OS focus-gained 不取消选择卡"
                  (not (eikonal.editor.base::chooser-pane-done-p *state*)))
           (call-on-frame (lambda ()
                            (eikonal.editor.base::chooser-pane-finish *state* :cancel t)))
           ;; 点到编辑面板：焦点迁移事件取消选择卡，并把 port focus 交给目标。
           (open-chooser)
           (call-on-frame (lambda ()
                            (eikonal.clim:handle-event target (focus-event target))))
           (check "点击编辑面板取消选择卡"
                  (and (eikonal.editor.base::chooser-pane-done-p *state*)
                       (eq t *cancelled*)))
           (check "取消后浮层栈清空"
                  (null (eikonal.editor.base::overlay-z-order *frame*)))
           (check "port 焦点交给被点击的编辑区"
                  (eq target
                      (eikonal.clim:port-keyboard-input-focus
                       (eikonal.clim:port *frame*)))))
         ;; AI 提问的 :question 选择框在同样的焦点事件下不消失。
         (let* ((request '(:questions #((:question "Pick?"
                                        :options #((:label "A") (:label "B"))))))
                (pending (eikonal.editor.chat::%make-pending-question request nil))
                (question (aref (getf request :questions) 0))
                (state (call-on-frame
                        (lambda ()
                          (eikonal.editor.chat::%open-question-overlay
                           *frame* pending question '("A" "B"))))))
           (call-on-frame (lambda ()
                            (eikonal.clim:handle-event target (focus-event target))))
           (check "AI 提问的 :question 卡片不被外部焦点取消"
                  (and state
                       (not (null (eikonal.editor.base::frame-question-focus *frame*)))
                       (eq :question
                           (first (eikonal.editor.base::overlay-z-order *frame*)))))
           (call-on-frame (lambda ()
                            (eikonal.editor.chat::%question-overlay-cancel state))))))
  (when *frame* (ignore-errors (eikonal.clim:frame-exit *frame*)))
  (when *process* (ignore-errors (eikonal.clim.sys:destroy-process *process*))))

(format t "~&@@@ 选择卡外部焦点探针：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
