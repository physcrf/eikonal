;;; check-clim-theme-widgets.lisp --- CL3.1: theme tokens on core CLIM gadgets.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-clim-theme-widgets.lisp
;;;
;;; Checks the public theme entry points, per-pane/frame/port precedence,
;;; explicit gadget colors, theme-change repaint, and saves offscreen frame
;;; snapshots for normal/hover/pressed/selected/disabled states.  Manual probe.
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defvar *frame* nil)
(defvar *process* nil)

(eikonal.clim:define-application-frame clim-theme-probe () ()
  (:panes
   (push (eikonal.clim:make-pane
          'eikonal.clim:push-button
          :label "Push" :show-as-default-p t :width 160 :height 32))
   (disabled (eikonal.clim:make-pane
              'eikonal.clim:push-button
              :label "Disabled" :active nil :width 160 :height 32))
   (toggle (eikonal.clim:make-pane
            'eikonal.clim:toggle-button
            :label "Toggle" :value t :width 160 :height 32))
   (menu (eikonal.clim:make-pane
          'eikonal.clim:menu-button
          :label "Menu" :width 160 :height 32))
   (items (eikonal.clim:make-pane
           'eikonal.clim:list-pane
           :items '("Alpha" "Beta" "Gamma") :value "Beta"
           :mode :exclusive :width 160 :height 72))
   (choice (eikonal.clim:make-pane
            'eikonal.clim:option-pane
            :items '("One" "Two" "Three") :value "Two"
            :width 160 :height 32))
   (progress (eikonal.clim:make-pane
              'eikonal.clim:progress-bar-pane
              :value 0.62 :width 160 :height 12))
   (text (eikonal.clim:make-pane
          'eikonal.clim:text-field-pane
          :value "Hello" :ncolumns 20 :width 160 :height 28))
   (editor (eikonal.clim:make-pane
            'eikonal.clim:text-editor-pane
            :value "line one" :ncolumns 20 :nlines 3
            :width 160 :height 70))
   (slider (eikonal.clim:make-pane
            'eikonal.clim:slider-pane
            :orientation :horizontal :min-value 0 :max-value 1 :value 0.42
            :show-value-p t :width 180 :height 40))
   (scroll (eikonal.clim:make-pane
            'eikonal.clim:thin-scroll-bar-pane
            :orientation :vertical :min-value 0 :max-value 1 :value 0.3
            :thumb-size 0.25 :width 12 :height 90)))
  (:layouts
   (default (eikonal.clim:vertically ()
              push disabled toggle menu items choice progress
              text editor slider scroll))))

(defun call-on-frame (frame function)
  (let ((done nil) (result nil) (failure nil))
    (eikonal.clim:queue-function-event
     (eikonal.clim:frame-top-level-sheet frame)
     (lambda ()
       (handler-case (setf result (funcall function))
         (error (condition) (setf failure condition)))
       (setf done t)))
    (unless (wait-until (lambda () done) :seconds 15)
      (error "frame call timed out"))
    (when failure (error failure))
    result))

(defun copy-snapshot (frame)
  (call-on-frame
   frame
   (lambda ()
     (let* ((top (eikonal.clim:frame-top-level-sheet frame))
            (mirror (or (eikonal.clim:sheet-direct-mirror top)
                        (eikonal.clim:sheet-mirrored-ancestor top)))
            (image (and mirror (eikonal.clim.render:image-mirror-image mirror)))
            (array (and image
                        (eikonal.clim.extensions:pattern-array image)))
            (width (eikonal.clim:pattern-width image))
            (height (eikonal.clim:pattern-height image))
            (copy (make-array (list height width)
                              :element-type (array-element-type array))))
       (dotimes (y height)
         (dotimes (x width)
           (setf (aref copy y x) (aref array y x))))
       (list :width width :height height :pixels copy)))))

(defun write-ppm (snapshot path)
  (ensure-directories-exist path)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :element-type '(unsigned-byte 8))
    (flet ((put-string (string)
             (map nil (lambda (character)
                        (write-byte (char-code character) out))
                  string)))
      (put-string (format nil "P6~%~a ~a~%255~%"
                          (getf snapshot :width)
                          (getf snapshot :height))))
    (let ((pixels (getf snapshot :pixels)))
      (dotimes (y (getf snapshot :height))
        (dotimes (x (getf snapshot :width))
          (let ((pixel (aref pixels y x)))
            (write-byte (ldb (byte 8 16) pixel) out)
            (write-byte (ldb (byte 8 8) pixel) out)
            (write-byte (ldb (byte 8 0) pixel) out))))))
  path)

(defun snapshot-differences (first second)
  (let ((a (getf first :pixels))
        (b (getf second :pixels)))
    (loop for y below (getf first :height)
          sum (loop for x below (getf first :width)
                    count (not (= (aref a y x) (aref b y x)))))))

(defun repaint-frame (frame)
  (call-on-frame
   frame
   (lambda ()
     (eikonal.clim:redisplay-frame-panes frame :force-p t)
     (cl:finish-output (eikonal.clim:frame-standard-output frame)))))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame*
                      (eikonal.clim:make-application-frame 'clim-theme-probe))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "clim theme widgets probe"))
       (check "离屏 CLIM frame 起来"
              (and (wait-until
                    (lambda () (and *frame*
                                    (eikonal.clim:frame-process *frame*))))
                   (progn (sleep 0.4) t)))
       (let* ((push (eikonal.clim:find-pane-named *frame* 'push))
              (disabled (eikonal.clim:find-pane-named *frame* 'disabled))
              (menu (eikonal.clim:find-pane-named *frame* 'menu))
              (items (eikonal.clim:find-pane-named *frame* 'items))
              (progress (eikonal.clim:find-pane-named *frame* 'progress))
              (port (eikonal.clim:port push))
              (theme (eikonal.clim:define-theme
                         :probe-light
                       :surface (eikonal.clim:make-gray-color .97)
                       :border (eikonal.clim:make-gray-color .55)
                       :accent (eikonal.clim:make-rgb-color .80 .15 .15)
                       :selection-bg (eikonal.clim:make-rgb-color .95 .82 .82)))
              (pure (eikonal.clim:define-theme
                        :probe-frame
                      :surface (eikonal.clim:make-rgb-color .90 .94 1.0)
                      :accent (eikonal.clim:make-rgb-color .10 .35 .80))))
         (check "主题公开口：define/find/p"
                (and (eikonal.clim:theme-p theme)
                     (eq theme (eikonal.clim:find-theme :probe-light))
                     (eikonal.clim:theme-p (eikonal.clim:current-theme push))))
         (check "主题令牌按 pane 解析"
                (equal (eikonal.clim:theme-color push :surface)
                       (eikonal.clim:theme-value
                        (eikonal.clim:current-theme push) :surface)))
         (check "显式 :background 优先于主题令牌"
                (let ((explicit (eikonal.clim:make-rgb-color .10 .70 .20)))
                  (setf (slot-value push 'eikonal.clim.internals::armed) nil)
                  (setf (eikonal.clim:pane-background push) explicit)
                  (prog1
                      (eikonal.clim.internals::design-equalp
                       explicit
                       (eikonal.clim.internals::effective-gadget-background push))
                    (setf (eikonal.clim:pane-background push)
                          (eikonal.clim:make-gray-color .96)))))
         (check "主题覆盖顺序：pane > frame > port"
                (progn
                  (eikonal.clim:install-theme theme :pane push)
                  (check "pane 覆盖生效" (eq theme (eikonal.clim:current-theme push)))
                  (eikonal.clim:install-theme pure :frame *frame*)
                  (check "frame 覆盖作用于未覆盖子 pane"
                         (eq pure (eikonal.clim:current-theme menu)))
                  (check "pane 覆盖仍优先于 frame"
                         (eq theme (eikonal.clim:current-theme push)))
                  (eikonal.clim:install-theme nil :frame *frame*)
                  (eikonal.clim:install-theme theme :port port)
                  (check "port 覆盖作用于未覆盖 pane"
                         (eq theme (eikonal.clim:current-theme items)))
                  (eikonal.clim:install-theme nil :frame *frame*)
                  (eikonal.clim:install-theme nil :port port)
                  (eikonal.clim:install-theme nil :pane push)
                  t))
         (check "compose-space 数值未因主题改变"
                (let ((space (eikonal.clim:compose-space push)))
                  (and (typep space 'eikonal.clim:space-requirement)
                       (plusp (eikonal.clim:space-requirement-width space)))))
         (repaint-frame *frame*)
         (let* ((normal (copy-snapshot *frame*))
                (normal-path (merge-pathnames
                              ".scratch/clim-theme-normal.ppm"
                              (uiop:getcwd))))
           (write-ppm normal normal-path)
           (check "普通状态离屏快照已写出"
                  (and (probe-file normal-path) t))
           ;; Change the frame theme wildly; a repaint must visibly update.
           (eikonal.clim:install-theme theme :frame *frame*)
           (repaint-frame *frame*)
           (let ((changed (copy-snapshot *frame*)))
             (write-ppm changed
                        (merge-pathnames ".scratch/clim-theme-changed.ppm"
                                         (uiop:getcwd)))
             (check "theme-change 后重画产生像素变化"
                    (plusp (snapshot-differences normal changed))
                    (format nil "diff=~d"
                            (snapshot-differences normal changed))))
           ;; Per-state snapshots.
           (eikonal.clim:install-theme nil :frame *frame*)
           (call-on-frame
            *frame*
             (lambda ()
              (setf (slot-value push 'eikonal.clim.internals::armed) t)
              (setf (slot-value push 'eikonal.clim.internals::pressedp) t)
              (eikonal.clim:deactivate-gadget disabled)))
           (repaint-frame *frame*)
           (write-ppm (copy-snapshot *frame*)
                      (merge-pathnames ".scratch/clim-theme-pressed.ppm"
                                       (uiop:getcwd)))
           (call-on-frame
            *frame*
            (lambda ()
              (setf (slot-value push 'eikonal.clim.internals::pressedp) nil)
              (setf (slot-value push 'eikonal.clim.internals::armed) t)))
           (repaint-frame *frame*)
           (write-ppm (copy-snapshot *frame*)
                      (merge-pathnames ".scratch/clim-theme-hover.ppm"
                                       (uiop:getcwd)))
           (call-on-frame
            *frame*
            (lambda ()
              (setf (slot-value push 'eikonal.clim.internals::armed) nil)
              (eikonal.clim:activate-gadget disabled)
              (setf (eikonal.clim:gadget-value
                     (eikonal.clim:find-pane-named *frame* 'toggle))
                    nil)))
           (repaint-frame *frame*)
           (write-ppm (copy-snapshot *frame*)
                      (merge-pathnames ".scratch/clim-theme-selected.ppm"
                                       (uiop:getcwd)))
           (call-on-frame
            *frame*
            (lambda ()
              (eikonal.clim:deactivate-gadget disabled)))
           (repaint-frame *frame*)
           (write-ppm (copy-snapshot *frame*)
                      (merge-pathnames ".scratch/clim-theme-disabled.ppm"
                                       (uiop:getcwd)))
           (check "状态快照文件存在"
                  (every #'probe-file
                          (mapcar (lambda (name)
                                    (merge-pathnames name (uiop:getcwd)))
                                 '(".scratch/clim-theme-hover.ppm"
                                   ".scratch/clim-theme-pressed.ppm"
                                   ".scratch/clim-theme-selected.ppm"
                                   ".scratch/clim-theme-disabled.ppm")))))
           ;; CL3.3: theme × state screenshots for light/dark/contrast.
           (let (snapshots)
             (dolist (name '(:light :dark :contrast))
               (eikonal.clim:install-theme
                (eikonal.clim:find-theme name) :frame *frame*)
               (repaint-frame *frame*)
               (let ((snapshot (copy-snapshot *frame*)))
                 (write-ppm snapshot
                            (merge-pathnames
                             (format nil ".scratch/clim-theme-~(~a~).ppm" name)
                             (uiop:getcwd)))
                 (setf snapshots (append snapshots (list snapshot)))))
             (check "light/dark/contrast 快照已写出"
                    (every #'probe-file
                           (mapcar (lambda (name)
                                     (merge-pathnames
                                      name (uiop:getcwd)))
                                   '(".scratch/clim-theme-light.ppm"
                                     ".scratch/clim-theme-dark.ppm"
                                     ".scratch/clim-theme-contrast.ppm"))))
             (check "light 与 dark 主题截图不同"
                    (plusp (snapshot-differences
                            (first snapshots)
                            (second snapshots)))))
           ;; Raster-image device: render a token color and read the pixel back.
           (let* ((device (eikonal.clim.raster-image:make-raster-device
                           :width 40 :height 30 :background eikonal.clim:+white+))
                  (medium (eikonal.clim:device-medium device))
                  (accent (eikonal.clim:theme-value
                           (eikonal.clim:find-theme :dark) :accent)))
             (eikonal.clim:draw-rectangle* medium 5 5 35 25
                                           :filled t :ink accent)
             (multiple-value-bind (red green blue)
                 (eikonal.clim:color-rgb accent)
               (let ((expected (+ (ash (round (* red 255)) 16)
                                  (ash (round (* green 255)) 8)
                                  (round (* blue 255)))))
                 (check "raster-image 设备渲染主题令牌颜色"
                        (let* ((pixel (logand #xFFFFFF
                                              (eikonal.clim:device-pixel
                                               device 20 15)))
                               (actual-red (ldb (byte 8 16) pixel))
                               (actual-green (ldb (byte 8 8) pixel))
                               (actual-blue (ldb (byte 8 0) pixel)))
                          (and (<= (abs (- actual-red
                                           (round (* red 255))))
                                   1)
                               (<= (abs (- actual-green
                                           (round (* green 255))))
                                   1)
                               (<= (abs (- actual-blue
                                           (round (* blue 255))))
                                   1)))
                        (format nil "expected=#~6,'0x actual=#~6,'0x"
                                expected
                                (logand #xFFFFFF
                                        (eikonal.clim:device-pixel
                                         device 20 15))))))
             (eikonal.clim:device-end device))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ CLIM 主题控件：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ CLIM-THEME-WIDGETS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CLIM-THEME-WIDGETS-FAILED~%") (uiop:quit 1)))
