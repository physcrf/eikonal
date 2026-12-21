;;; check-frame-geometry.lisp --- 帧几何不变量 / paint-trace / 绘制归属（2026-12-11）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-frame-geometry.lisp
;;;
;;; 守三条 2026-12-11 定下的不变量：
;;;
;;;   1. **LAYOUT-FRAME 不给尺寸时按窗口现有尺寸排，不再按首选尺寸把顶层 sheet
;;;      撑大**。旧行为（eikonal.clim 父提交）：`(layout-frame frame)` 走
;;;      `%LAYOUT-SHEET` 的默认分支，把顶层 sheet resize 成 `compose-space` 的
;;;      首选尺寸；内容一长（composer 展开、流式回答变高）sheet 就比窗口高，SDL3
;;;      后端把整张 texture 缩到窗口，1 像素的弧/光标被重采样吃掉——用户看到的
;;;      「直边在、四个圆角断」。
;;;   2. **paint-trace 记下最后落笔者**：入口（refresh / 局域重画 / expose）、线程、
;;;      窗格、脏区；同一块矩形能回答「谁最后画的」。
;;;   3. **worker 线程不画**：不在 frame 线程的 refresh 只排
;;;      `SURFACE-REFRESH-EVENT`，由 frame 线程画；trace 里留下 deferred 记录。
;;;
;;; 手动探针，不进 make test。父提交上 1、3 应当红。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)

(defun wait-until (predicate &key (seconds 15))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defun on-frame (thunk &key (seconds 10))
  (eikonal.editor.platform:editor-call-on-frame *frame* thunk :seconds seconds))

(defun sheet-size ()
  (on-frame (lambda ()
              (multiple-value-list
               (eikonal.clim:bounding-rectangle-size
                (eikonal.clim:frame-top-level-sheet *frame*))))))

(defun transcript-pane ()
  (eikonal.editor.platform::platform-pane-for-name *frame* :transcript))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "frame geometry probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.clim:frame-process *frame*))))
                   (wait-until (lambda () (transcript-pane)))))
       (when *frame*
         ;; --- 1. 帧几何：显式缩小窗口后，不给尺寸的 layout 不许把它撑回去。
         (let* ((before (sheet-size))
                (width (round (first before)))
                (height (round (second before)))
                (target-width (- width 200))
                (target-height (- height 200)))
           (check "初始 sheet 非零" (and (plusp width) (plusp height))
                  (list width height))
           (on-frame (lambda ()
                       (eikonal.clim:layout-frame *frame* target-width target-height)))
           (let ((shrunk (sheet-size)))
             (check "显式 layout 改尺寸生效"
                    (and (= (round (first shrunk)) target-width)
                         (= (round (second shrunk)) target-height))
                    shrunk)
             ;; 这一条是父提交上的红：旧的裸 layout-frame 会把 sheet resize 回
             ;; compose-space 的首选尺寸（比窗口大），后端于是整帧缩放。
             (on-frame (lambda () (eikonal.clim:layout-frame *frame*)))
             (let ((after-bare (sheet-size)))
               (check "裸 layout-frame 保持窗口尺寸，不再撑到首选尺寸"
                      (and (= (round (first after-bare)) target-width)
                           (= (round (second after-bare)) target-height))
                      (format nil "before=~s after=~s" shrunk after-bare)))))

         ;; --- 2. scene 的帧几何事实存在且与 sheet 对得上。
         (let ((geometry (on-frame
                          (lambda ()
                            (eikonal.editor.platform::platform-ui-frame-geometry
                             *frame*)))))
           (check "scene 帧几何有 sheet 尺寸"
                  (and (getf geometry :sheet)
                       (plusp (getf (getf geometry :sheet) :width))
                       (plusp (getf (getf geometry :sheet) :height)))
                  geometry)
           (check "sheet 尺寸与 platform-ui-window-size 一致"
                  (let ((window (on-frame
                                 (lambda ()
                                   (eikonal.editor.platform::platform-ui-window-size
                                    *frame*)))))
                    (and window
                         (= (first window) (getf (getf geometry :sheet) :width))
                         (= (second window) (getf (getf geometry :sheet) :height))))
                  (getf geometry :sheet)))

         ;; --- 3. paint-trace：frame 线程的 refresh 留下 :refresh/:inline 记录。
         (eikonal.editor.surface:paint-trace-clear)
         (on-frame (lambda ()
                     (eikonal.editor.surface:document-surface-refresh
                      (transcript-pane))))
         (let* ((entries (eikonal.editor.surface:paint-trace-entries *frame* :limit 20))
                (entry (find :refresh entries :key (lambda (e) (getf e :kind))))
                (frame-thread (eikonal.clim.sys:process-name
                               (eikonal.clim:frame-process *frame*))))
           (check "refresh 在 trace 里（:refresh/:inline）"
                  (and entry
                       (eq (getf entry :source) :inline)
                       (equal (getf entry :thread) frame-thread))
                  (and entry (list :thread (getf entry :thread)
                                   :frame-thread frame-thread)))
           (check "trace 记录窗格与脏区"
                  (and entry (getf entry :pane) (getf entry :region))
                  (and entry (getf entry :region))))

         ;; --- 4. worker 线程不画：请求被排成事件，由 frame 线程补画。
         (eikonal.editor.surface:paint-trace-clear)
         (check "worker 线程的 refresh 返回 :deferred"
                (eq (eikonal.editor.surface:document-surface-refresh
                     (transcript-pane))
                    :deferred))
         ;; 事件队列在 frame 线程上；等它把 deferred 的 refresh 画掉。
         (let ((frame-thread (eikonal.clim.sys:process-name
                              (eikonal.clim:frame-process *frame*))))
           (check "deferred 之后由 frame 线程画出 :inline"
                  (and (wait-until
                        (lambda ()
                          (let ((entries (eikonal.editor.surface:paint-trace-entries
                                          *frame* :limit 40)))
                            (find-if (lambda (e)
                                       (and (eq (getf e :kind) :refresh)
                                            (eq (getf e :source) :inline)))
                                     entries)))
                        :seconds 5)
                       (equal (let ((entries (eikonal.editor.surface:paint-trace-entries
                                              *frame* :limit 40)))
                                (getf (find-if (lambda (e)
                                                 (and (eq (getf e :kind) :refresh)
                                                      (eq (getf e :source) :inline)))
                                               entries)
                                      :thread))
                              frame-thread)))
           ;; 顺序：trace 是新到旧，inline 记录必须排在 deferred 前面。
           (let* ((entries (eikonal.editor.surface:paint-trace-entries *frame* :limit 40))
                  (inline-pos (position-if (lambda (e)
                                             (and (eq (getf e :kind) :refresh)
                                                  (eq (getf e :source) :inline)))
                                           entries))
                  (deferred-pos (position-if (lambda (e) (getf e :deferred))
                                             entries)))
             (check "deferred 在 inline 之前（先请求、后绘制）"
                    (and inline-pos deferred-pos (< inline-pos deferred-pos))
                    (list :inline inline-pos :deferred deferred-pos))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (when *process* (ignore-errors (eikonal.clim.sys:destroy-process *process*))))

(format t "~&@@@ 帧几何探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ FRAME-GEOMETRY-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FRAME-GEOMETRY-FAILED~%") (uiop:quit 1)))
