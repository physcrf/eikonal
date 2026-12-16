;;; check-chooser-trigger-click.lisp --- 连点身份入口不关闭重开选择卡。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chooser-trigger-click.lisp
;;;
;;; 用户 2026-12-16：身份选择卡刚点没反应，多点两下才弹出，而且会闪。
;;; 根因是点击顶栏引发的焦点迁移先把已经打开的卡取消，随后同一个点击又走
;;; CHOOSE-FROM-LIST 重开：卡片关→开，入口的 REQUEST-KEY 去重根本轮不到。
;;; 这里用真实 SDL 指针点击验证：第二次点同一个身份标签后，overlay 仍是同一个
;;; pane/state，CHOOSER-PANE-FINISH 没有被调用，页面上仍只有一张选择卡。
;;; 外部点击取消由 check-chooser-outside-focus.lisp 单独验证。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-chooser-trigger-~a/" (random 1000000)))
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
  (finish-output)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *finished* 0)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun chooser-entry ()
  (and *frame*
       (find :chooser (eikonal.editor.base::frame-chat-overlays *frame*)
             :key (lambda (entry) (getf entry :kind)))))

(defun chooser-pane-count ()
  (labels ((walk (sheet)
             (+ (if (typep sheet 'eikonal.editor.base::chooser-pane) 1 0)
                (loop for child in (eikonal.clim:sheet-children sheet)
                      sum (walk child)))))
    (walk (eikonal.clim:sheet-parent
           (eikonal.clim:frame-standard-input *frame*)))))

(defun push-sdl-button (pane type x y &key (button 1))
  "推一件真实 SDL 指针事件；TYPE 是 :mousemotion / :mousebuttondown / :mousebuttonup。"
  (let ((mirror (or (eikonal.clim:sheet-direct-mirror pane)
                    (eikonal.clim:sheet-direct-mirror
                     (eikonal.clim:frame-top-level-sheet
                      (eikonal.clim:pane-frame pane))))))
    (flet ((backend (name)
             (or (eikonal.editor.platform::%sdl-backend-function name mirror)
                 (error "This image has no SDL pointer backend."))))
      (ecase type
        (:mousemotion
         (funcall (backend "PUSH-MOUSE-MOTION-EVENT") mirror x y))
        (:mousebuttondown
         (funcall (backend "PUSH-MOUSE-BUTTON-EVENT")
                  mirror type x y :button button))
        (:mousebuttonup
         (funcall (backend "PUSH-MOUSE-BUTTON-EVENT")
                  mirror type x y :button button))))))

(defun click-pane-point (pane x y)
  (push-sdl-button pane :mousemotion x y)
  (sleep 0.02)
  (push-sdl-button pane :mousebuttondown x y)
  (sleep 0.02)
  (push-sdl-button pane :mousebuttonup x y))

(defun find-identity-presentation (pane)
  (let ((found nil))
    (labels ((walk (record)
               (when (and (typep record 'eikonal.clim:presentation)
                          (eikonal.clim:presentation-subtypep
                           (eikonal.clim:presentation-type record)
                           'eikonal.editor.base::ai-status-identity))
                 (setf found record))
               (eikonal.clim:map-over-output-records #'walk record)))
      (walk (eikonal.clim:stream-output-history pane)))
    found))

(defun identity-click-point ()
  (let* ((bar (eikonal.editor.base::frame-ai-status-bar *frame*))
         (presentation (find-identity-presentation bar)))
    (when presentation
      (multiple-value-bind (x1 y1 x2 y2)
          (eikonal.clim:bounding-rectangle* presentation)
        (multiple-value-bind (nx ny)
            (eikonal.clim:transform-position
             (eikonal.clim:sheet-native-transformation bar)
             (round (+ x1 x2) 2)
             (round (+ y1 y2) 2))
          (values bar (round nx) (round ny)))))))

(let ((original-finish
        (symbol-function 'eikonal.editor.base::chooser-pane-finish)))
  (unwind-protect
       (progn
         (setf (symbol-function 'eikonal.editor.base::chooser-pane-finish)
               (lambda (&rest args)
                 (incf *finished*)
                 (apply original-finish args)))
         (setf *process*
               (eikonal.clim.sys:make-process
                (lambda ()
                  (setf *frame* (eikonal.editor.api:make-editor-frame))
                  (eikonal.clim:run-frame-top-level *frame*))
                :name "chooser trigger click probe"))
         (check "offline editor frame 起来"
                (and (wait-until (lambda ()
                                   (and *frame*
                                        (eikonal.editor.api:editor-window *frame*))))
                     (wait-until (lambda ()
                                   (eikonal.clim:frame-process *frame*)))))
         (sleep 0.5)
         (multiple-value-bind (bar x y) (identity-click-point)
           (check "顶栏有身份 presentation" (and bar x y))
           (when (and bar x y)
             (click-pane-point bar x y)
             (check "第一次点击打开身份卡"
                    (wait-until #'chooser-entry :seconds 5))
             (let* ((entry (chooser-entry))
                    (pane (and entry (getf entry :pane)))
                    (state (and pane (eikonal.editor.base::chooser-pane-state pane)))
                    (finished-before *finished*))
               (check "打开后只有一个选择卡 pane"
                      (and state (= 1 (chooser-pane-count))))
               (sleep 0.3)
               ;; 同一个入口再点一次（真实 SDL 指针：先有焦点迁移再有按键）。
               (click-pane-point bar x y)
               (sleep 0.5)
               (let* ((entry-again (chooser-entry))
                      (pane-again (and entry-again (getf entry-again :pane)))
                      (state-again
                        (and pane-again
                             (eikonal.editor.base::chooser-pane-state pane-again))))
                 (check "连点同一入口复用同一张卡（不关闭重开）"
                        (and state entry-again
                             (eq pane pane-again)
                             (eq state state-again)
                             (not (eikonal.editor.base::chooser-pane-done-p state))))
                 (check "连点同一入口不触发 CHOOSER-PANE-FINISH"
                        (= finished-before *finished*))
                 (check "连点后仍然只有一张选择卡"
                        (= 1 (chooser-pane-count))))
               (when state
                 (eikonal.editor.platform:editor-call-on-frame
                  *frame*
                  (lambda ()
                    (eikonal.editor.base::chooser-pane-finish state :cancel t))
                  :seconds 20)))))
         )
    (setf (symbol-function 'eikonal.editor.base::chooser-pane-finish)
          original-finish)
    (when *frame* (ignore-errors (eikonal.clim:frame-exit *frame*)))
    (sleep 0.3)
    (when *process* (ignore-errors (eikonal.clim.sys:destroy-process *process*)))))

(format t "~&@@@ 选择卡入口连点探针：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
