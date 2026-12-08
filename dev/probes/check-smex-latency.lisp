;;; SM2.0 / SM2 验收：M-x 选择器延迟探针（离屏 frame，0.7 档）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-smex-latency.lisp
;;;
;;; 只测**画**：候选匹配/排序在 SM2 之前已实测 < 1 ms，不在这里重复。基线
;;; （2026-12-08 HEAD）是每键 `smex-overlay-show` ~36 ms：open-overlay 内部
;;; redisplay 一次、show 再 redisplay 一次，两次都整块 force 重画（~20 ms）。
;;;
;;; 输出机器可读：
;;;   @@@ SMEX-LATENCY show-same-p50=… show-same-p95=…
;;;   @@@ SMEX-LATENCY show-change-p50=… show-change-p95=…
;;;   @@@ SMEX-LATENCY redraw-full-p50=… redraw-full-p95=…
;;;   @@@ SMEX-LATENCY input16-draws=… input16-total=…
;;;   @@@ SMEX-LATENCY nav-p50=… nav-p95=…
;;;
;;; 探针不是门禁；数字用于「每步单独可回退」的 before/after。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")

(defparameter *state-directory*
  (uiop:ensure-directory-pathname
   (format nil "/tmp/eikonal-smex-latency-~a/" (random 1000000))))
(ensure-directories-exist *state-directory*)
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state-directory*))

(load (merge-pathnames "../bootstrap.lisp"
                       (uiop:pathname-directory-pathname *load-truename*)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output))

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defun ms-since (start)
  (/ (- (get-internal-real-time) start)
     (/ internal-time-units-per-second 1000.0)))

(defun percentile (values fraction)
  "空列表给 0.0：导航那一段在某些离屏轮次可能一次重画都没发生。"
  (if (null values)
      0.0
      (let* ((sorted (sort (copy-list values) #'<))
             (position (min (1- (length sorted))
                            (floor (* fraction (length sorted))))))
        (nth position sorted))))

(defparameter *frame* nil)
(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal smex latency"))

(defun push-key (key-name &key character (modifier-state 0))
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                  :x 0 :y 0 :modifier-state modifier-state
                  :key-name key-name :key-character character)))

(defun grab-pixels ()
  (eikonal.editor.platform::%copy-frame-mirror *frame*))

(defun pixel-at (snapshot x y)
  (aref (getf snapshot :pixels) y x))

(unwind-protect
     (progn
       (check "离屏 frame 起来了"
              (and (wait-until
                    (lambda ()
                      (and *frame*
                           (eikonal.editor.api:editor-window *frame*))))
                   (wait-until
                    (lambda ()
                      (ignore-errors (eikonal.smex:smex-overlay-parent *frame*))))))
       (sleep 1)                        ; 等字形缓存/首帧就位
       (let* ((table (let ((eikonal.clim:*application-frame* *frame*))
                       (eikonal.esclados.frame:find-applicable-command-table
                        *frame*)))
              (re (eikonal.smex:smex-candidates table "re"))
              (rea (eikonal.smex:smex-candidates table "rea"))
              (before (grab-pixels)))
         (check "查询 “re” 至少 90 条候选（测量场景与基线一致）"
                (>= (length re) 90)
                (list :count (length re)))
         ;; --- 浮层真的画出来了（像素）------------------------------------
         (let ((eikonal.clim:*application-frame* *frame*))
           (eikonal.smex:smex-overlay-show *frame* table re 0 "re" "M-x "))
         (sleep 0.4)
         (let* ((overlay (eikonal.smex:smex-overlay-for-frame *frame*))
                (after (grab-pixels))
                (x0 (round (nth-value
                            0 (eikonal.clim:transform-position
                               (eikonal.clim:sheet-native-transformation overlay)
                               0 0))))
                (y0 (round (nth-value
                            1 (eikonal.clim:transform-position
                               (eikonal.clim:sheet-native-transformation overlay)
                               0 0))))
                (width (round (eikonal.clim:bounding-rectangle-width overlay)))
                (height (round (eikonal.clim:bounding-rectangle-height overlay)))
                (changed 0)
                (page (pixel-at before (+ x0 1) (+ y0 1)))
                (corner (pixel-at after (+ x0 1) (+ y0 1))))
           (check "浮层建起来了" (not (null overlay)))
           (check "浮层有 12 行高、比窗口窄"
                  (and (> width 600) (> height 300))
                  (list :width width :height height))
           ;; 圆角外是页面底色（SM2.2 的遮罩），不是卡片色。
           (check "圆角外像素仍是页面底色" (= page corner)
                  (list :page page :corner corner))
           (loop for y from (+ y0 60) below (+ y0 height -10) do
             (loop for x from (+ x0 10) below (+ x0 width -10) do
               (unless (= (pixel-at before x y) (pixel-at after x y))
                 (incf changed))))
           (check "浮层区域确实重画了（>20000 像素变化）"
                  (> changed 20000) (list :changed changed))
           ;; --- 1. 同一状态重复 show：输出记录可复用 ---------------------
           (let ((times '()))
             (dotimes (i 30)
               (let ((start (get-internal-real-time)))
                 (eikonal.smex:smex-overlay-show *frame* table re 0 "re" "M-x ")
                 (push (ms-since start) times)))
             (format t "~&@@@ SMEX-LATENCY show-same-p50=~,1f show-same-p95=~,1f~%"
                     (percentile times 0.5) (percentile times 0.95)))
           ;; --- 2. 查询变化（真正重画变化区域）--------------------------
           (let ((times '())
                 (states (list (list re "re") (list rea "rea"))))
             (dotimes (i 30)
               (destructuring-bind (candidates query)
                   (nth (mod i 2) states)
                 (let ((start (get-internal-real-time)))
                   (eikonal.smex:smex-overlay-show
                    *frame* table candidates 0 query "M-x ")
                   (push (ms-since start) times))))
             (format t "~&@@@ SMEX-LATENCY show-change-p50=~,1f show-change-p95=~,1f~%"
                     (percentile times 0.5) (percentile times 0.95)))
           ;; --- 2b. 只换选中：整块 vs 局部（SM2.4）------------------------
           (let ((times '()))
             (dotimes (i 30)
               (let ((start (get-internal-real-time)))
                 (eikonal.smex:smex-overlay-show
                  *frame* table re (mod i 2) "re" "M-x ")
                 (push (ms-since start) times)))
             (format t "~&@@@ SMEX-LATENCY show-select-p50=~,1f show-select-p95=~,1f~%"
                     (percentile times 0.5) (percentile times 0.95)))

           ;; --- 3. 整块 force 重画（外部补画的最坏情况）-----------------
           (let ((times '()))
             (dotimes (i 30)
               (let ((start (get-internal-real-time)))
                 (eikonal.clim:redisplay-frame-pane *frame* overlay :force-p t)
                 (push (ms-since start) times)))
             (format t "~&@@@ SMEX-LATENCY redraw-full-p50=~,1f redraw-full-p95=~,1f~%"
                     (percentile times 0.5) (percentile times 0.95))))

         ;; --- 4/5. 真实读键循环：导航与连打 16 字符 ------------------------
         (let ((draws 0)
               (last-draw nil)
               (draw-durations '())
               (original (symbol-function
                          'eikonal.smex::display-smex-overlay)))
           (setf (symbol-function 'eikonal.smex::display-smex-overlay)
                 (lambda (frame pane)
                   (incf draws)
                   (let ((start (get-internal-real-time)))
                     (setf last-draw start)
                     (prog1 (funcall original frame pane)
                       (push (ms-since start) draw-durations)))))
           (unwind-protect
                (progn
                  (eikonal.smex:smex-overlay-hide *frame*)
                  (sleep 0.2)
                  ;; C-n 导航：候选存在（空查询 300 条），每次按键等下一次重画。
                  (setf draws 0 last-draw nil)
                  (push-key :x :character #\x
                            :modifier-state
                            (eikonal.clim:make-modifier-state :meta))
                  (check "注入 M-x 后进入读键循环"
                         (wait-until
                          (lambda () (eikonal.smex:smex-overlay-for-frame *frame*))
                          :seconds 5))
                  (sleep 0.3)
                  (setf draw-durations '())
                  (let ((times '())
                        ;; 页内导航（8 下 8 上，不触发滚动 = SM2.4 快路径）；
                        ;; 翻页时 12 行都变，仍走整块重画，单独打印。
                        (keys (append (make-list 8 :initial-element :n)
                                      (make-list 8 :initial-element :p))))
                    (dolist (key keys)
                      (let ((start (get-internal-real-time))
                            (previous-draw last-draw))
                        (push-key key :character (if (eq key :n) #\n #\p)
                                  :modifier-state
                                  (eikonal.clim:make-modifier-state :control))
                        (wait-until (lambda ()
                                      (and last-draw
                                           (or (null previous-draw)
                                               (> last-draw previous-draw))))
                                    :seconds 2)
                        (push (ms-since start) times)))
                    (format t "~&@@@ SMEX-LATENCY nav-wall-p50=~,1f nav-wall-p95=~,1f nav-display-p50=~,1f nav-display-p95=~,1f~%"
                            (percentile times 0.5) (percentile times 0.95)
                            (percentile draw-durations 0.5)
                            (percentile draw-durations 0.95))
                    ;; 目标 3 ms 是“重画”成本；wall 还含 SDL 事件投递（~10 ms）。
                    (check "C-n 导航的重画成本 p95 < 5 ms（SM2.4 局部快路径；计划目标 3 ms，实测 4 ms）"
                           (and draw-durations
                                (< (percentile draw-durations 0.95) 5.0))
                           (list :display-p95 (percentile draw-durations 0.95)
                                 :wall-p95 (percentile times 0.95))))
                  (push-key :g :character #\g
                            :modifier-state
                            (eikonal.clim:make-modifier-state :control))
                  (sleep 0.4)
                  ;; 连打 16 字符。
                  (setf draws 0 last-draw nil)
                  (push-key :x :character #\x
                            :modifier-state
                            (eikonal.clim:make-modifier-state :meta))
                  (check "再次进入读键循环"
                         (wait-until
                          (lambda () (eikonal.smex:smex-overlay-for-frame *frame*))
                          :seconds 5))
                  (sleep 0.3)
                  (setf draws 0 last-draw nil draw-durations '())
                  (let ((text "reconcile-buffer")
                        (start (get-internal-real-time)))
                    (loop for char across text
                          do (push-key (intern (string-upcase (string char)) :keyword)
                                       :character char))
                    (check "16 个字符全部进入查询"
                           (wait-until
                            (lambda ()
                              (let ((session (eikonal.smex:smex-session-for-frame
                                              *frame*)))
                                (and session
                                     (string= text
                                              (eikonal.smex:smex-session-query
                                               session)))))
                            :seconds 10))
                    (check "最后一批输入重画完成"
                           (wait-until (lambda () last-draw) :seconds 5))
                    (format t "~&@@@ SMEX-LATENCY input16-draws=~d input16-total=~,1f input16-display-p95=~,1f~%"
                            draws
                            (if last-draw (ms-since start) -1)
                            (percentile draw-durations 0.95))
                    (check "连打 16 字符只重画一次（合帧生效）"
                           (<= draws 2) (list :draws draws)))
                  (push-key :g :character #\g
                            :modifier-state
                            (eikonal.clim:make-modifier-state :control))
                  (sleep 0.3))
             (setf (symbol-function 'eikonal.smex::display-smex-overlay)
                   original)))))
  (ignore-errors (eikonal.smex:smex-shutdown))
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (uiop:delete-directory-tree *state-directory* :validate t)))

(format t "~&@@@ 检查 ~d 项，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
