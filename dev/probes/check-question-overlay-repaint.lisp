;;; check-question-overlay-repaint.lisp --- 2026-12-13: 弹框只重画卡片那一块。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-question-overlay-repaint.lisp
;;;
;;; 用户 2026-12-13 报「弹出选择框卡顿」。`%QUESTION-OVERLAY-REPAINT` 原来是
;;; `REDISPLAY-FRAME-PANE :FORCE-P T` —— 整段转录区重画，真窗口量到 **128 ms**
;;; （1659 条 record，4 倍限流之后仍是 504 ms 一次）。弹框那一瞬 frame 线程被占满，
;;; 人已经开始按方向键，键全排在后面。
;;;
;;; 这个探针钉的是**重画的范围**，不是像素：
;;;   - 卡片矩形在窗格内、贴底、左右留同样的边；
;;;   - `%QUESTION-OVERLAY-REPAINT` 只调一次 `DOCUMENT-SURFACE-REPAINT-RECT`，
;;;     矩形**小于**整块窗格，且**不再**走 `REDISPLAY-FRAME-PANE`。
;;;
;;; 顺带钉住滚动量取整：绘制侧唯一读口 `DOCUMENT-SURFACE-SCROLL-VALUE` 必须给整数。
;;; 翻页/跟底/恢复视图直接写 `VIEW-STATE-SCROLL`，会绕过
;;; `DOCUMENT-SURFACE-SCROLL-TO` 的取整（实测滚到 4837.81），半像素的字看起来就是残影。
;;;
;;; 离屏探针：真窗口的「卡不卡」仍要在活窗口里按方向键验。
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

(defvar *frame* nil)
(defvar *process* nil)

(defun wait-until (predicate &key (seconds 15))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defparameter +card-rect-name+ 'eikonal.editor.chat::%question-overlay-card-rect)
(defparameter +repaint-name+ 'eikonal.editor.chat::%question-overlay-repaint)
(defparameter +rect-repaint-name+ 'eikonal.editor.surface:document-surface-repaint-rect)
(defparameter +redisplay-name+ 'eikonal.clim:redisplay-frame-pane)

(defun scroll-value (pane)
  (funcall (symbol-function 'eikonal.editor.surface::document-surface-scroll-value) pane))

;; 父提交上没有卡片矩形函数：用 FOUNDP 间接调，旧代码上探针仍跑完并给出失败项，
;; 而不是一进去就 UNDEFINED-FUNCTION。
(defun card-rect (pane state)
  (when (fboundp +card-rect-name+)
    (funcall (symbol-function +card-rect-name+) pane state)))

(defun repaint-calls (state)
  "调一次 `%QUESTION-OVERLAY-REPAINT`，回 (values RECT-CALLS REDISPLAY-CALLS)。"
  (let ((rect-original (symbol-function +rect-repaint-name+))
        (redisplay-original (symbol-function +redisplay-name+))
        (rect-calls '())
        (redisplay-calls 0))
    (unwind-protect
         (progn
           (setf (symbol-function +rect-repaint-name+)
                 (lambda (target &rest rects)
                   (push (cons target rects) rect-calls)
                   t))
           (setf (symbol-function +redisplay-name+)
                 (lambda (&rest args)
                   (declare (ignore args))
                   (incf redisplay-calls)
                   t))
           (funcall (symbol-function +repaint-name+) state))
      (setf (symbol-function +rect-repaint-name+) rect-original)
      (setf (symbol-function +redisplay-name+) redisplay-original))
    (values (nreverse rect-calls) redisplay-calls)))

;;; 离屏 frame 的编辑窗格在布局跑完之前是 0x0（实测 `pane 0 x 0`），几何量不出来。
;;; 卡片几何只依赖窗格宽高 + PICKER，所以用一个固定尺寸的假窗格量它：走的是同一份
;;; %QUESTION-OVERLAY-CARD-RECT / %QUESTION-OVERLAY-REPAINT 代码，尺寸却是确定的。
(defstruct probe-pane width height)

(defmethod eikonal.clim:bounding-rectangle-width ((pane probe-pane))
  (probe-pane-width pane))

(defmethod eikonal.clim:bounding-rectangle-height ((pane probe-pane))
  (probe-pane-height pane))

(defmethod eikonal.clim:sheet-grafted-p ((pane probe-pane))
  (declare (ignore pane))
  t)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "overlay repaint probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (let* ((pane (eikonal.editor.api:editor-window *frame*))
              (session (eikonal.editor.surface:document-surface-session pane))
              (view (and session (eikonal.editor.base::session-view-state session)))
              (width (round (eikonal.clim:bounding-rectangle-width pane)))
              (height (round (eikonal.clim:bounding-rectangle-height pane))))
         (check "拿得到文档窗格与视图状态" (and pane session view))

         ;; --- 1. 滚动量取整 -------------------------------------------------
         (when view
           (let ((old (eikonal.base::view-state-scroll view)))
             (unwind-protect
                  (progn
                    (setf (eikonal.base::view-state-scroll view) 4837.81)
                    (let ((value (scroll-value pane)))
                      (check "绘制侧滚动量是整数" (integerp value) (format nil "~s" value))
                      (check "绘制侧滚动量取整到最近的像素" (eql value 4838)
                             (format nil "~s" value)))
                    (setf (eikonal.base::view-state-scroll view) 500)
                    (check "已经是整数时原样返回" (eql 500 (scroll-value pane))))
               (setf (eikonal.base::view-state-scroll view) old))))

         ;; --- 2. 卡片几何 ---------------------------------------------------
         ;; 与 %OPEN-QUESTION-OVERLAY 同一份造法：rows → list-navigable → picker。
         (let* ((row-height eikonal.editor.chat::+question-overlay-row-height+)
                (geo (make-probe-pane :width 900 :height 700))
                (geo-width (probe-pane-width geo))
                (geo-height (probe-pane-height geo))
                (rows (list (list :label "选项一" :kind :option :source-index 0)
                            (list :label "选项二" :kind :option :source-index 1)
                            (list :label "取消" :kind :cancel :source-index 2)))
                (list-rows (coerce (loop for row in rows
                                         collect (eikonal.focus:make-list-row
                                                  :label (getf row :label)
                                                  :kind (getf row :kind)
                                                  :source-index (getf row :source-index)))
                                   'vector))
                (navigable (eikonal.focus:make-list-navigable :rows list-rows :wrap-p t))
                (cursor (make-instance 'eikonal.focus:list-cursor
                                       :location (eikonal.focus:make-location
                                                  :navigable navigable
                                                  :position 0
                                                  :revision 0)))
                (picker (eikonal.focus:make-picker-model
                         :source navigable
                         :cursor cursor
                         :row-height row-height
                         :viewport-height (* row-height (length rows))
                         :width 400))
                (state (eikonal.editor.chat::%make-question-overlay-state
                        :frame *frame* :pending nil
                        :question (list :header "测试" :question "选哪个？")
                        :rows rows :cursor cursor :picker picker :pane geo
                        :multi-select-p nil))
                (rect (card-rect geo state)))
           (check "卡片矩形算得出来" (not (null rect))
                  (format nil "pane ~a x ~a，卡片高 ~a，造矩形函数 ~:[缺~;在~]，graft ~:[否~;是~]"
                          geo-width geo-height (eikonal.focus:picker-total-height picker)
                          (fboundp +card-rect-name+)
                          (eikonal.clim:sheet-grafted-p geo)))
           (when rect
             (multiple-value-bind (left top right bottom)
                 (eikonal.clim:bounding-rectangle* rect)
               (check "卡片矩形在窗格里"
                      (and (>= left 0) (>= top 0) (<= right geo-width) (<= bottom geo-height))
                      (format nil "~a ~a ~a ~a / ~a x ~a" left top right bottom
                              geo-width geo-height))
               (check "卡片贴底（离底边不超过 16 像素）"
                      (<= (- geo-height bottom) 16)
                      (format nil "bottom=~a height=~a" bottom geo-height))
               (check "卡片左右留相同的边"
                      (and (<= left 16) (<= (- geo-width right) 16))
                      (format nil "left=~a right-gap=~a" left (- geo-width right)))
               (check "卡片矩形小于整块窗格"
                      (< (* (- right left) (- bottom top)) (* geo-width geo-height)))))

           ;; --- 3. 重画只走卡片矩形 -----------------------------------------
           (when (fboundp +repaint-name+)
             (multiple-value-bind (rect-calls redisplay-calls)
                 (repaint-calls state)
               (check "弹框重画调了一次矩形重画"
                      (= 1 (length rect-calls))
                      (format nil "~d 次" (length rect-calls)))
               (check "弹框重画不再整段 REDISPLAY-FRAME-PANE"
                      (zerop redisplay-calls)
                      (format nil "~d 次" redisplay-calls))
               (let ((repaired (second (first rect-calls))))
                 (check "重画的那块是卡片矩形，不是整块窗格"
                        (and repaired
                             (< (eikonal.clim:bounding-rectangle-width repaired) geo-width)
                             (< (eikonal.clim:bounding-rectangle-height repaired) geo-height))
                        (format nil "~s" repaired))))))))
  (when *frame*
    (ignore-errors (eikonal.clim:frame-exit *frame*)))
  (when *process*
    (ignore-errors (eikonal.clim.sys::destroy-process *process*))))

(format t "~&@@@ 检查：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
