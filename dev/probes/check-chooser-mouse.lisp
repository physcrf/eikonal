;;; check-chooser-mouse.lisp --- GM2.2: 选择卡鼠标命中与绘制行几何对齐。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chooser-mouse.lisp
;;;
;;; 用户 2026-12-15：身份选择框鼠标和实际选项错位。选择卡的行高会随条目说明变化
;;; （34/48px），命中必须和 DRAW-CHOOSER-CARD 用同一组几何。这里用带说明的混合行高
;;; 条目，从 CHOOSER-CARD-ROW-RECT 取行中心，分别验证悬停改当前项、点击只移动
;;; 高亮（不提交）、回车才提交。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-chooser-mouse-~a/" (random 1000000)))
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
(defvar *result* nil)
(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))
(defun call-on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame *frame* thunk :seconds 60))

(defun press (state key-name &optional character)
  (call-on-frame
   (lambda ()
     (eikonal.editor.base::chooser-pane-key-press
      state
      (make-instance 'eikonal.clim:key-press-event
                     :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                     :x 0 :y 0 :modifier-state 0
                     :key-name key-name :key-character character)))))

(defun same-ink-p (left right)
  (and left right
       (equalp (multiple-value-list (eikonal.clim:color-rgb left))
               (multiple-value-list (eikonal.clim:color-rgb right)))))

(defparameter *items*
  (list (list :label "Lisp master" :value :lisp-master
              :description "Eikonal 开发：先读约定，再直接查/改/跑")
        (list :label "auto" :value nil)
        (list :label "writing" :value :writing
              :description "写作与编辑助手")
        (list :label "math" :value :math)))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "chooser mouse probe"))
       (check "offline editor frame 起来"
              (and (wait-until (lambda ()
                                 (and *frame*
                                      (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (call-on-frame
        (lambda ()
          (setf *result* :unset
                *state* (eikonal.editor.base::choose-from-list
                         *items*
                         :eyebrow "身份" :title "选择对话身份"
                         :default-index 0
                         :callback (lambda (value cancelled)
                                     (declare (ignore cancelled))
                                     (setf *result* value))))))
       (let* ((state *state*)
              (rect (eikonal.editor.base::chooser-pane-state-card-rect state))
              (items (eikonal.editor.base::chooser-pane-state-items state)))
         (check "选择卡使用手指指针"
                (eq :hand
                    (eikonal.clim:sheet-pointer-cursor
                     (eikonal.editor.base::chooser-pane-state-pane state))))
         (let ((pane (eikonal.editor.base::chooser-pane-state-pane state)))
           (check "活动窗口选择卡当前行用 choice-selected"
                  (same-ink-p
                   (eikonal.editor.base::chooser-card-selected-background pane)
                   (eikonal.theme:face-ink :choice-selected :background nil)))
           (call-on-frame
            (lambda () (eikonal.focus:handle-frame-focus *frame* :inactive)))
           (check "失焦后选择卡当前行底色变灰"
                  (same-ink-p
                   (eikonal.editor.base::chooser-card-selected-background pane)
                   (eikonal.theme:face-ink :selection-inactive :background nil)))
           (call-on-frame
            (lambda () (eikonal.focus:handle-frame-focus *frame* :active)))
           (check "恢复焦点后选择卡当前行回到 choice-selected"
                  (same-ink-p
                   (eikonal.editor.base::chooser-card-selected-background pane)
                   (eikonal.theme:face-ink :choice-selected :background nil))))
         (labels ((row-center-y (index)
                    (let ((row (eikonal.editor.base::chooser-card-row-rect
                                (eikonal.clim:bounding-rectangle-min-x rect)
                                (eikonal.clim:bounding-rectangle-min-y rect)
                                (eikonal.clim:bounding-rectangle-width rect)
                                items index)))
                      (/ (+ (eikonal.clim:bounding-rectangle-min-y row)
                            (eikonal.clim:bounding-rectangle-max-y row))
                         2))))
           ;; 第 0 行带说明（48px），第 1 行 34px；指向第 2 行（48px）中心。
           (call-on-frame
            (lambda ()
              (eikonal.editor.base::chooser-pane-hover
               state 0 (row-center-y 1))))
           (check "鼠标悬停第 2 项（混合行高）更新当前项"
                  (let ((item (eikonal.editor.base::chooser-pane-current-item state)))
                    (and item
                         (null (eikonal.editor.base::chooser-item-value item))
                         (string= "auto"
                                  (eikonal.editor.base::chooser-item-label item))))
                  (format nil "current=~s"
                          (eikonal.editor.base::chooser-pane-current-item state)))
           ;; 第 3 行中心点下去必须选中 :math，而不是按旧的固定行高偏移到上/下一行。
           (call-on-frame
            (lambda ()
              (eikonal.editor.base::chooser-pane-click
               state 0 (row-center-y 3))))
           (check "鼠标点击第 4 项只移动高亮，不提交"
                  (and (eq :unset *result*)
                       (equal :math
                              (eikonal.editor.base::chooser-item-value
                               (eikonal.editor.base::chooser-pane-current-item
                                state))))
                  (format nil "result=~s current=~s"
                          *result*
                          (eikonal.editor.base::chooser-item-value
                           (eikonal.editor.base::chooser-pane-current-item state))))
           (press state :return #\Return)
           (check "鼠标选中后回车才提交"
                  (equal :math *result*)
                  (format nil "result=~s" *result*))))
       ;; 身份 / 模式卡片用 :CLICK-CONFIRMS T：点条目立即确认（用户 2026-12-25）。
       (let* ((state (call-on-frame
                      (lambda ()
                        (setf *result* :unset
                              *state* (eikonal.editor.base::choose-from-list
                                       *items*
                                       :eyebrow "身份" :title "选择对话身份"
                                       :default-index 0
                                       :click-confirms t
                                       :callback
                                       (lambda (value cancelled)
                                         (declare (ignore cancelled))
                                         (setf *result* value)))))))
              (rect (eikonal.editor.base::chooser-pane-state-card-rect state))
              (items (eikonal.editor.base::chooser-pane-state-items state)))
         (labels ((row-center-y (index)
                    (let ((row (eikonal.editor.base::chooser-card-row-rect
                                (eikonal.clim:bounding-rectangle-min-x rect)
                                (eikonal.clim:bounding-rectangle-min-y rect)
                                (eikonal.clim:bounding-rectangle-width rect)
                                items index)))
                      (/ (+ (eikonal.clim:bounding-rectangle-min-y row)
                            (eikonal.clim:bounding-rectangle-max-y row))
                         2))))
           (call-on-frame
            (lambda ()
              (eikonal.editor.base::chooser-pane-click
               state 0 (row-center-y 3))))
           (check "点击即确认的卡片点条目直接提交"
                  (equal :math *result*)
                  (format nil "result=~s" *result*))
           (check "点击确认后选择卡关闭"
                  (eikonal.editor.base::chooser-pane-done-p state))))
       ;; 身份选择卡从顶栏展开：贴在 AI 状态栏下面、左侧对齐；鼠标移动经
       ;; DISPATCH-EVENT 排队时只保留最新一件，不会拖着旧位置跑。
       (let* ((bar (eikonal.editor.base::frame-ai-status-bar *frame*))
              (state (call-on-frame
                      (lambda ()
                        (setf *result* :unset
                              *state* (eikonal.editor.base::choose-from-list
                                       *items*
                                       :eyebrow "身份" :title "选择对话身份"
                                       :default-index 0
                                       :anchor bar
                                       :anchor-gap 6
                                       :anchor-align :left
                                       :callback
                                       (lambda (value cancelled)
                                         (declare (ignore cancelled))
                                         (setf *result* value)))))))
              (info (call-on-frame
                     (lambda ()
                       (let* ((parent (eikonal.editor.base::extended-command-overlay-parent
                                       *frame*))
                              (pane (eikonal.editor.base::chooser-pane-state-pane state))
                              (bar-rect (multiple-value-list
                                         (eikonal.clim:bounding-rectangle*
                                          (eikonal.clim:transform-region
                                           (eikonal.clim:sheet-delta-transformation
                                            bar parent)
                                           (eikonal.clim:sheet-region bar)))))
                              (pane-pos (multiple-value-list
                                         (eikonal.clim:transform-position
                                          (eikonal.clim:sheet-delta-transformation
                                           pane parent)
                                          0 0))))
                         (list :bar-rect bar-rect
                               :pane-pos pane-pos
                               :rect (eikonal.editor.base::chooser-pane-state-card-rect
                                      state)
                               :items (eikonal.editor.base::chooser-pane-state-items
                                       state)))))))
         (check "身份选择卡贴在顶栏下方左侧，不在窗口中间"
                (let ((bar-rect (getf info :bar-rect))
                      (pane-pos (getf info :pane-pos)))
                  (and (<= (abs (- (round (first pane-pos))
                                   (round (first bar-rect))))
                           1)
                       (= (round (second pane-pos))
                          (round (+ (fourth bar-rect) 6)))))
                (format nil "bar=~s pane=~s"
                        (getf info :bar-rect) (getf info :pane-pos)))
         (let* ((rect (getf info :rect))
                (items (getf info :items))
                (pane (eikonal.editor.base::chooser-pane-state-pane state))
                (port (eikonal.clim:port *frame*)))
           (labels ((row-center-y (index)
                      (let ((row (eikonal.editor.base::chooser-card-row-rect
                                  (eikonal.clim:bounding-rectangle-min-x rect)
                                  (eikonal.clim:bounding-rectangle-min-y rect)
                                  (eikonal.clim:bounding-rectangle-width rect)
                                  items index)))
                        (/ (+ (eikonal.clim:bounding-rectangle-min-y row)
                              (eikonal.clim:bounding-rectangle-max-y row))
                           2)))
                    (send-motion (local-y)
                      (multiple-value-bind (nx ny)
                          (eikonal.clim:transform-position
                           (eikonal.clim:sheet-native-transformation pane)
                           0 local-y)
                        (eikonal.clim:dispatch-event
                         pane
                         (make-instance 'eikonal.clim:pointer-motion-event
                                        :sheet pane :x nx :y ny
                                        :modifier-state 0
                                        :pointer (eikonal.clim:port-pointer port))))))
             (send-motion (row-center-y 1))
             (send-motion (row-center-y 2))
             (send-motion (row-center-y 3))
             (wait-until
              (lambda ()
                (let ((item (eikonal.editor.base::chooser-pane-current-item state)))
                  (and item
                       (equal :math
                              (eikonal.editor.base::chooser-item-value item)))))
              :seconds 3)
             (check "连续鼠标移动合并后停在最后一项"
                    (let ((item (eikonal.editor.base::chooser-pane-current-item state)))
                      (and item
                           (equal :math
                                  (eikonal.editor.base::chooser-item-value item))))
                    (format nil "current=~s"
                            (eikonal.editor.base::chooser-pane-current-item state)))))
         (call-on-frame
          (lambda ()
            (eikonal.editor.base::chooser-pane-finish state :cancel t)))))
  (when *frame* (ignore-errors (eikonal.clim:frame-exit *frame*)))
  (when *process* (ignore-errors (eikonal.clim.sys:destroy-process *process*))))

(format t "~&@@@ 选择卡鼠标命中探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
