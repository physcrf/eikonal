;;; check-overlay-damage-repaint.lisp --- 底层窗格局部重画后要补画逻辑浮层。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-overlay-damage-repaint.lisp
;;;
;;; 用户 2026-12-15：选择卡从顶栏打开后叠在编辑面板上，鼠标移到编辑面板，
;;; 重叠区域露出编辑面板内容；鼠标在卡内移动时只剩当前高亮行。根因是 damage
;;; flush 走 REPAINT-SHEET-REGION，不经过 REDISPLAY-FRAME-PANE，浮层没有跟着
;;; 补画。这里用真实的 editor damage 验证 REPAINT-OVERLAY-LAYER 的浮层补画路径
;;; 会被调到，并确认补画目标是打开的选择卡。
;;; 2026-12-16：文档窗格在 frame 线程上的 inline 整块重画也不经过 damage，
;;; 同样会盖掉浮层；这里再验一遍 inline 路径也补画了选择卡。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-overlay-damage-~a/" (random 1000000)))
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
(defvar *overlay-repaints* nil)
(defvar *measuring* nil)
(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))
(defun call-on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame *frame* thunk :seconds 60))
(defparameter *items*
  (list (list :label "auto" :value nil)
        (list :label "Lisp master" :value :lisp-master
              :description "Eikonal 开发：先读约定，再直接查/改/跑")
        (list :label "writing" :value :writing
              :description "写作与编辑助手")))
(defparameter *file*
  (merge-pathnames "../../.scratch/overlay-damage-probe.txt" *load-truename*))
(with-open-file (out *file* :direction :output :if-exists :supersede
                          :external-format :utf-8)
  (write-line "编辑面板正文一" out)
  (write-line "编辑面板正文二" out)
  (write-line "编辑面板正文三" out))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "overlay damage repaint probe"))
       (check "offline editor frame 起来"
              (and (wait-until (lambda ()
                                 (and *frame*
                                      (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (call-on-frame (lambda () (eikonal.editor.api:open-path (namestring *file*))))
       (check "编辑面板显示出来"
              (wait-until (lambda ()
                            (eikonal.editor.base::frame-editor-visible-p *frame*))
                          :seconds 5))
       (sleep 0.3)
       (setf *state*
             (call-on-frame
              (lambda ()
                (eikonal.editor.base::choose-from-list
                 *items* :eyebrow "身份" :title "选择对话身份"
                 :anchor (eikonal.editor.base::frame-ai-status-bar *frame*)
                 :anchor-align :left :anchor-gap 6
                 :callback (lambda (&rest args)
                             (declare (ignore args)))))))
       (check "选择卡打开" (and *state*
                                (eikonal.editor.base::chooser-pane-state-pane *state*)))
       ;; 先抽干打开卡片时堆积的 damage，后面数和补画次数才只反映这次编辑区 damage。
       (call-on-frame (lambda () (eikonal.clim:flush-damage *frame*)))
       (let* ((overlay-pane (eikonal.editor.base::chooser-pane-state-pane *state*))
              (editor (eikonal.editor.api:editor-window *frame*))
              (original (symbol-function 'eikonal.clim:repaint-sheet-region)))
         (setf *overlay-repaints* nil)
         (setf (symbol-function 'eikonal.clim:repaint-sheet-region)
               (lambda (sheet region &rest args &key &allow-other-keys)
                 (when (and *measuring* (eq sheet overlay-pane))
                   (push region *overlay-repaints*))
                 (apply original sheet region args)))
         (unwind-protect
              (progn
                (call-on-frame
                 (lambda ()
                   (let ((*measuring* t))
                     (eikonal.clim:damage-sheet
                      editor (eikonal.clim:sheet-region editor))
                     (eikonal.clim:flush-damage *frame*))))
                (check "底层编辑区 damage flush 时同步补画了选择卡，且一次 flush 只补一次"
                       (= 1 (length *overlay-repaints*))
                       (format nil "补画 ~d 次" (length *overlay-repaints*)))
               (check "选择卡仍处于打开状态"
                       (not (eikonal.editor.base::chooser-pane-done-p *state*))))
           (setf (symbol-function 'eikonal.clim:repaint-sheet-region) original)))
       ;; 同样的重叠问题也发生在文档窗格在 frame 线程上做整块 inline 重画时：
       ;; 那条路径不经过 damage queue，原来不会补画逻辑浮层。
       (let* ((overlay-pane (eikonal.editor.base::chooser-pane-state-pane *state*))
              (editor (eikonal.editor.api:editor-window *frame*))
              (original (symbol-function 'eikonal.editor.base::redisplay-frame-overlays))
              (calls 0))
         (declare (ignore overlay-pane))
         (unwind-protect
              (progn
                (setf (symbol-function 'eikonal.editor.base::redisplay-frame-overlays)
                      (lambda (frame)
                        (when *measuring* (incf calls))
                        (funcall original frame)))
                (call-on-frame
                 (lambda ()
                   (let ((*measuring* t))
                     (eikonal.editor.surface:document-surface-refresh editor))))
                (check "编辑区 inline 整块重画后也补画选择卡"
                       (plusp calls)
                       (format nil "补画 ~d 次" calls)))
           (setf (symbol-function 'eikonal.editor.base::redisplay-frame-overlays)
                 original)))
       (call-on-frame
        (lambda ()
          (eikonal.editor.base::chooser-pane-finish *state* :cancel t))))
  (when *frame* (ignore-errors (eikonal.clim:frame-exit *frame*)))
  (when *process* (ignore-errors (eikonal.clim.sys:destroy-process *process*))))

(format t "~&@@@ 浮层 damage 补画探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
