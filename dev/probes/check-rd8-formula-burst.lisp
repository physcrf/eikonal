;;; RD8 真实 SDL 键盘 burst 探针（手动，不进 make test）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-rd8-formula-burst.lisp
;;;
;;; 与 check-rd1-formula.lisp 不同，这里不经由 surface 函数直接调用，而是把真实
;;; SDL key-down / text-input / key-up 事件推进 SDL 队列（eikonal.clim.sdl3 的
;;; %PUSH-KEY 与 PUSH-TEXT-EVENT），走完整的后端翻译 → 命令表 → 公式编辑 → 重画。
;;;
;;; 记录：
;;;   - 逐键（每键等落帧）的按键 → 落帧 p50/p95 与行带重画 p95；
;;;   - 连续 burst 的尾帧：band 次数、full 次数、fallback 次数、末键 → 落帧；
;;;   - display / inline 两个公式变体；连打与连删。
;;; 判据：真实 SDL 路径也必须落到行带（不落回整窗），band 重画 p95 ≤ 30ms，
;;; 尾帧没有掉帧（pending 落帧清零）。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load #P"/home/crf/.quicklisp/local-projects/eikonal/dev/bootstrap.lisp")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "~&@@@ 失败 ~a~@[  ~a~]~%" name detail))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 2000))
        until (funcall predicate)
        do (sleep 0.0005))
  (funcall predicate))

(defun percentile (values p)
  (let* ((sorted (sort (copy-list values) #'<))
         (index (min (1- (length sorted))
                     (max 0 (floor (* p (length sorted)))))))
    (nth index sorted)))

(defun median (values) (percentile values 0.5))

(defparameter *dir* (merge-pathnames "eikonal-rd8-sdl-burst/" (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *dir*))

(defun write-probe-document (name)
  (let ((path (merge-pathnames name *dir*)))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :external-format :utf-8)
      (format out "(preamble :version 1 :requires ())~%")
      (format out "(document~%")
      (dotimes (i 80)
        (format out "  (block :paragraph (list ~s))~%"
                (format nil "~d The quick brown fox jumps over the lazy dog; real SDL formula typing probe."
                        (1+ i))))
      (format out ")~%"))
    path))

(defvar *frame* nil)
(defvar *formula* nil)
(defvar *document* nil)

(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal rd8 sdl formula probe"))

(defun pane ()
  (eikonal.editor.api:frame-main-surface-pane *frame*))

(defun on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame
   *frame*
   (lambda ()
     (handler-bind ((error (lambda (condition)
                             (format t "~&@@@ 探针内部错误：~a~%" condition)
                             (sb-debug:print-backtrace :count 20))))
       (funcall thunk)))
   :seconds 20))

(defun mirror ()
  (or (eikonal.clim:sheet-direct-mirror
       (eikonal.clim:frame-top-level-sheet *frame*))
      (eikonal.clim:sheet-mirrored-ancestor
       (eikonal.clim:frame-top-level-sheet *frame*))))

(defun %push-key-down-up (scancode-key)
  (let* ((scancode (eikonal.clim.sdl3.bindings:scancode-key-to-value scancode-key))
         (keycode (eikonal.clim.sdl3.bindings:get-key-from-scancode scancode 0 1)))
    (eikonal.clim.sdl3::%push-key (mirror) :key-down keycode scancode 0 1 0)
    (eikonal.clim.sdl3::%push-key (mirror) :key-up keycode scancode 0 0 0)))

(defun push-character (character)
  "一次真实按键：SDL key-down → SDL text-input → SDL key-up（和物理键盘一致）。"
  (let* ((scancode-key (intern (string-upcase (string character)) :keyword))
         (scancode (eikonal.clim.sdl3.bindings:scancode-key-to-value scancode-key))
         (keycode (eikonal.clim.sdl3.bindings:get-key-from-scancode scancode 0 1)))
    (eikonal.clim.sdl3::%push-key (mirror) :key-down keycode scancode 0 1 0)
    (eikonal.clim.sdl3:push-text-event (mirror) (string character))
    (eikonal.clim.sdl3::%push-key (mirror) :key-up keycode scancode 0 0 0)))

(defun push-backspace ()
  (let* ((scancode-key :backspace)
         (scancode (eikonal.clim.sdl3.bindings:scancode-key-to-value scancode-key))
         (keycode (eikonal.clim.sdl3.bindings:get-key-from-scancode scancode 0 1)))
    (eikonal.clim.sdl3::%push-key (mirror) :key-down keycode scancode 0 1 0)
    (eikonal.clim.sdl3::%push-key (mirror) :key-up keycode scancode 0 0 0)))

(defun %counts ()
  (list eikonal.editor.surface:*document-surface-refresh-count*
        eikonal.editor.surface:*document-surface-band-repaint-count*
        eikonal.editor.surface:*document-surface-repaint-fallback-count*
        eikonal.editor.surface:*document-surface-refresh-defer-count*))

(defun x-count-on-frame ()
  (on-frame (lambda ()
              (count #\x (eikonal.math:formula->latex *formula*)))))

(defun edit-epoch ()
  "当前文档的编辑代数。每次公式字符编辑/结构提交都会 +1；比在热循环里读
FORMULA->LATEX 便宜得多，也不会在等落帧时自己制造 GC 噪声。"
  (eikonal.document:document-edit-epoch *document*))

(defun pending-p ()
  (eikonal.editor.surface:document-surface-refresh-pending-p (pane)))

(defun reset-metrics ()
  (setf eikonal.editor.surface:*document-surface-refresh-instrumentation* t)
  (eikonal.editor.surface:document-surface-reset-refresh-counts))

(defun run-variant (style path label)
  (let ((eikonal.clim:*application-frame* *frame*))
    (eikonal.editor.api:open-path (namestring path)))
  (sleep 0.4)
  (check (format nil "~a 打开了文档" label)
         (let* ((surface (pane))
                (session (eikonal.editor.api:document-surface-session surface))
                (document (and session
                               (eikonal.editor.api:session-document session))))
           (and document
                (> (length (eikonal.document:document-nodes document)) 50))))
  (check (format nil "~a 插入了公式" label)
         (on-frame
          (lambda ()
            (let ((eikonal.clim:*application-frame* *frame*))
              (setf *document*
                    (eikonal.editor.api:session-document
                     (eikonal.editor.api:document-surface-session (pane)))
                    *formula*
                    (eikonal.math:insert-formula-at-caret
                     :session (eikonal.editor.api:document-surface-session (pane))
                     :style style :expression (eikonal.math:empty)))
              (and *formula* t)))))
  ;; 预热：字体、布局、首次行带。
  (let ((epoch (edit-epoch)))
    (dotimes (i 5)
      (push-character #\w)
      (wait-until (lambda () (> (edit-epoch) epoch)) :seconds 5)
      (setf epoch (edit-epoch))
      (sleep 0.02)))
  ;; 清空预热字符。
  (dotimes (i 5)
    (push-backspace)
    (sleep 0.03))
  (wait-until (lambda () (not (pending-p))) :seconds 5)
  (reset-metrics)
  ;; 逐键（每键等落帧）：按键 → 落帧与行带耗时。
  (let ((paced-start-x (x-count-on-frame))
        (latencies '()) (fulls 0) (fallbacks 0) (band-times '()))
    (dotimes (i 30)
      (let* ((before-full (first (%counts)))
             (before-fallback (third (%counts)))
             (before-band (second (%counts)))
             (before-epoch (edit-epoch))
             (start (get-internal-real-time)))
        (push-character #\x)
        ;; 等这一键进入模型并落帧：edit-epoch 改完、band/full 计数在重画收尾后才加。
        (wait-until (lambda ()
                      (let ((now (%counts)))
                        (and (> (edit-epoch) before-epoch)
                             (or (> (second now) before-band)
                                 (> (first now) before-full))
                             (not (pending-p)))))
                    :seconds 10)
        (let ((end (get-internal-real-time)))
          (push (* 1000.0 (/ (- end start) internal-time-units-per-second))
                latencies)
          (push eikonal.editor.surface:*document-surface-last-band-ms* band-times))
        (setf fulls (+ fulls (- (first (%counts)) before-full))
              fallbacks (+ fallbacks (- (third (%counts)) before-fallback)))))
    (let ((l50 (median latencies)) (l95 (percentile latencies 0.95))
          (b50 (median band-times)) (b95 (percentile band-times 0.95)))
      (check (format nil "~a 逐键 30 键后公式计数" label)
             (= (x-count-on-frame) (+ paced-start-x 30))
             (format nil "x=~d expected=~d"
                     (x-count-on-frame) (+ paced-start-x 30)))
      (format t "~&@@@ ~a 逐键 30 键（真实 SDL）：按键→落帧 p50 ~ams / p95 ~ams / max ~ams；band p50 ~ams / p95 ~ams / max ~ams；full ~d fallback ~d~%"
              label l50 l95 (reduce #'max latencies) b50 b95
              (reduce #'max band-times) fulls fallbacks)
      (check (format nil "~a 逐键 band p95 ≤ 30ms" label) (<= b95 30) b95)
      (check (format nil "~a 逐键没有整窗刷新/回退" label)
             (and (zerop fulls) (zerop fallbacks))
             (format nil "full=~d fallback=~d" fulls fallbacks))))
  ;; 逐键连删 15 字（真实 SDL）：同样只落行带。
  (let ((start-x (x-count-on-frame))
        (latencies '()) (fulls 0) (fallbacks 0) (band-times '()))
    (dotimes (i 15)
      (let* ((before-full (first (%counts)))
             (before-fallback (third (%counts)))
             (before-band (second (%counts)))
             (before-epoch (edit-epoch))
             (start (get-internal-real-time)))
        (push-backspace)
        (wait-until (lambda ()
                      (let ((now (%counts)))
                        (and (> (edit-epoch) before-epoch)
                             (or (> (second now) before-band)
                                 (> (first now) before-full))
                             (not (pending-p)))))
                    :seconds 10)
        (let ((end (get-internal-real-time)))
          (push (* 1000.0 (/ (- end start) internal-time-units-per-second))
                latencies)
          (push eikonal.editor.surface:*document-surface-last-band-ms* band-times))
        (setf fulls (+ fulls (- (first (%counts)) before-full))
              fallbacks (+ fallbacks (- (third (%counts)) before-fallback)))))
    (let ((l50 (median latencies)) (l95 (percentile latencies 0.95))
          (b50 (median band-times)) (b95 (percentile band-times 0.95)))
      (check (format nil "~a 逐键连删 15 字后公式计数" label)
             (= (x-count-on-frame) (- start-x 15))
             (format nil "x=~d expected=~d"
                     (x-count-on-frame) (- start-x 15)))
      (format t "~&@@@ ~a 逐键连删 15 字（真实 SDL）：按键→落帧 p50 ~ams / p95 ~ams / max ~ams；band p50 ~ams / p95 ~ams / max ~ams；full ~d fallback ~d~%"
              label l50 l95 (reduce #'max latencies) b50 b95
              (reduce #'max band-times) fulls fallbacks)
      (check (format nil "~a 连删 band p95 ≤ 30ms" label) (<= b95 30) b95)
      (check (format nil "~a 连删没有整窗刷新/回退" label)
             (and (zerop fulls) (zerop fallbacks))
             (format nil "full=~d fallback=~d" fulls fallbacks))))
  ;; 连续 burst：真实 SDL 事件一次推 20 个字符，尾帧必须落行带。
  (let ((bursts 5)
        (per-burst 20)
        (latencies '()) (last-key-latencies '()) (fulls 0) (fallbacks 0)
        (defer-counts '()) (pending-at-end 0) (settled 0))
    (dotimes (round bursts)
      (let* ((before (%counts))
             (before-x (x-count-on-frame))
             (before-epoch (edit-epoch))
             (start (get-internal-real-time)))
        (dotimes (i per-burst)
          (push-character #\x))
        (let ((last-push (get-internal-real-time)))
          (when (wait-until (lambda ()
                              (let ((now (%counts)))
                                (and (>= (edit-epoch) (+ before-epoch per-burst))
                                     (or (> (second now) (second before))
                                         (> (first now) (first before)))
                                     (not (pending-p)))))
                            :seconds 30)
            (incf settled))
          (let ((end (get-internal-real-time)))
            (push (* 1000.0 (/ (- end start) internal-time-units-per-second))
                  latencies)
            (push (* 1000.0 (/ (- end last-push) internal-time-units-per-second))
                  last-key-latencies)
            (push (- (fourth (%counts)) (fourth before)) defer-counts)
            (when (pending-p) (incf pending-at-end))
            (setf fulls (+ fulls (- (first (%counts)) (first before)))
                  fallbacks (+ fallbacks (- (third (%counts)) (third before))))
            (check (format nil "~a burst ~d 字符后公式计数" label per-burst)
                   (= (x-count-on-frame) (+ before-x per-burst))
                   (format nil "x=~d expected=~d" (x-count-on-frame) (+ before-x per-burst)))))))
    (format t "~&@@@ ~a burst ~dx5（真实 SDL）：首键→尾帧 p50 ~ams / p95 ~ams；末键→尾帧 p50 ~ams / p95 ~ams；defer ~s；full ~d fallback ~d；尾帧 pending ~d；settled ~d~%"
            label (* bursts per-burst) (median latencies) (percentile latencies 0.95)
            (median last-key-latencies) (percentile last-key-latencies 0.95)
            defer-counts fulls fallbacks pending-at-end settled)
    (check (format nil "~a burst 无整窗刷新/回退" label)
           (and (zerop fulls) (zerop fallbacks))
           (format nil "full=~d fallback=~d" fulls fallbacks))
    (check (format nil "~a burst 尾帧不欠帧" label)
           (zerop pending-at-end)
           (format nil "pending=~d" pending-at-end))
    (check (format nil "~a burst 每轮都落尾帧" label)
           (= settled bursts)
           (format nil "settled=~d" settled)))
  ;; 连删 burst。
  (let ((bursts 5)
        (per-burst 10)
        (fulls 0) (fallbacks 0) (latencies '()) (pending-at-end 0) (settled 0))
    (dotimes (round bursts)
      (let ((before (%counts))
            (before-epoch (edit-epoch)))
        (dotimes (i per-burst)
          (push-backspace))
        (let ((last-push (get-internal-real-time)))
          (when (wait-until (lambda ()
                              (let ((now (%counts)))
                                (and (>= (edit-epoch) (+ before-epoch per-burst))
                                     (or (> (second now) (second before))
                                         (> (first now) (first before)))
                                     (not (pending-p)))))
                            :seconds 30)
            (incf settled))
          (let ((end (get-internal-real-time)))
            (push (* 1000.0 (/ (- end last-push) internal-time-units-per-second))
                  latencies)
            (setf fulls (+ fulls (- (first (%counts)) (first before)))
                  fallbacks (+ fallbacks (- (third (%counts)) (third before)))
                  pending-at-end (+ pending-at-end (if (pending-p) 1 0)))))))
    (format t "~&@@@ ~a 退格 burst ~dx5（真实 SDL）：末键→尾帧 p50 ~ams / p95 ~ams；full ~d fallback ~d；尾帧 pending ~d；settled ~d~%"
            label (* bursts per-burst) (median latencies) (percentile latencies 0.95)
            fulls fallbacks pending-at-end settled)
    (check (format nil "~a 退格 burst 无整窗刷新/回退" label)
           (and (zerop fulls) (zerop fallbacks))
           (format nil "full=~d fallback=~d" fulls fallbacks))
    (check (format nil "~a 退格 burst 尾帧不欠帧" label)
           (zerop pending-at-end)
           (format nil "pending=~d" pending-at-end))
    (check (format nil "~a 退格 burst 每轮都落尾帧" label)
           (= settled bursts)
           (format nil "settled=~d" settled))))

(unwind-protect
     (progn
       (check "离屏 frame 起来了"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes *frame*))))))
       (sleep 0.3)
       (run-variant :display (write-probe-document "formula-display.eikon") "display")
       (run-variant :inline (write-probe-document "formula-inline.eikon") "inline"))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors
      (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:disown-frame
                    (eikonal.clim:frame-manager *frame*) *frame*)))
  (ignore-errors (uiop:delete-directory-tree *dir* :validate t)))

(format t "~&@@@ RD8 SDL burst 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ RD8-SDL-BURST-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ RD8-SDL-BURST-FAILED~%") (uiop:quit 1)))
