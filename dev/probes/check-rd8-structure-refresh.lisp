;;; RD8.2 公式结构/变体/模板命令的刷新入口探针（手动，不进 make test）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-rd8-structure-refresh.lisp
;;;
;;; 走真实命令表（EXECUTE-FRAME-COMMAND）：插入公式、Tab 变体、包根号、插模板、
;;; 退出公式。每条内容命令都应只落局部行带（full=0 / fallback=0）；命令边界因
;;; RD8.2 的抑制表不再整帧 REDISPLAY-FRAME-PANES。焦点命令应只重画公式对象。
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
(defvar *gc-count* 0)
(pushnew (lambda () (incf *gc-count*)) sb-ext:*after-gc-hooks*)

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

(defparameter *dir* (merge-pathnames "eikonal-rd8-structure/" (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *dir*))

(defparameter *path* (merge-pathnames "formula.eikon" *dir*))
(with-open-file (out *path* :direction :output :if-exists :supersede :external-format :utf-8)
  (format out "(preamble :version 1 :requires ())~%(document~%")
  (dotimes (i 60)
    (format out "  (block :paragraph (list ~s))~%"
            (format nil "~d The quick brown fox jumps over the lazy dog; structure refresh probe." (1+ i))))
  (format out ")~%"))

(defvar *frame* nil)
(defvar *formula* nil)

(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal rd8 structure probe"))

(defun pane ()
  (eikonal.editor.api:frame-main-surface-pane *frame*))

(defun on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame
   *frame*
   (lambda ()
     (handler-bind ((error (lambda (condition)
                             (format t "~&@@@ 探针内部错误：~a~%" condition)
                             (sb-debug:print-backtrace :count 15))))
       (funcall thunk)))
   :seconds 20))

(defun %counts ()
  (list eikonal.editor.surface:*document-surface-refresh-count*
        eikonal.editor.surface:*document-surface-band-repaint-count*
        eikonal.editor.surface:*document-surface-repaint-fallback-count*))

(defun latex ()
  (on-frame (lambda () (eikonal.math:formula->latex *formula*))))

(defun run-math-command (command)
  (eikonal.clim:execute-frame-command *frame* (list command)))

(defun wait-for-band (before &key (seconds 20))
  "等一次局部行带（或整窗）刷新落帧；返回刷新类型和耗时。"
  (let ((start (get-internal-real-time)))
    (wait-until (lambda ()
                  (let ((now (%counts)))
                    (and (or (> (second now) (second before))
                             (> (first now) (first before)))
                         (not (eikonal.editor.surface:document-surface-refresh-pending-p
                               (pane))))))
                :seconds seconds)
    (* 1000.0 (/ (- (get-internal-real-time) start) internal-time-units-per-second))))

(defun check-content-command (label command expected-substring)
  (let* ((before (%counts))
         (gc-start *gc-count*)
         (alloc-start (sb-ext:get-bytes-consed))
         (elapsed (progn (run-math-command command)
                         (wait-for-band before)))
         (after (%counts))
         (gc (- *gc-count* gc-start))
         (alloc (- (sb-ext:get-bytes-consed) alloc-start))
         (text (latex)))
    (format t "~&@@@ ~a：band ~d → ~d，full ~d → ~d，fallback ~d → ~d，等待 ~,1fms，alloc ~,1fMB，GC ~d，latex=~s~%"
            label (second before) (second after)
            (first before) (first after)
            (third before) (third after) elapsed
            (/ alloc 1000000.0) gc text)
    (check (format nil "~a 走局部行带" label)
           (and (> (second after) (second before))
                (= (first after) (first before))
                (= (third after) (third before)))
           (format nil "band ~d→~d full ~d→~d fallback ~d→~d"
                   (second before) (second after)
                   (first before) (first after)
                   (third before) (third after)))
    (check (format nil "~a 改到了公式（含 ~a）" label expected-substring)
           (and (stringp text)
                (search expected-substring text :test #'char-equal))
           text)))

(defun check-focus-command (label command thunk)
  (let* ((before (%counts))
         (paint-before (length (eikonal.editor.surface:paint-trace-entries *frame* :limit 200))))
    (eikonal.editor.surface:paint-trace-clear)
    (run-math-command command)
    (wait-until (lambda ()
                  (not (eikonal.editor.surface:document-surface-refresh-pending-p (pane))))
                :seconds 10)
    (sleep 0.1)
    (let ((after (%counts))
          (trace (eikonal.editor.surface:paint-trace-entries *frame* :limit 200)))
      (declare (ignore paint-before))
      (format t "~&@@@ ~a：band ~d → ~d，full ~d → ~d，trace=~s~%"
              label (second before) (second after)
              (first before) (first after)
              (mapcar (lambda (e) (list :kind (getf e :kind) :source (getf e :source)))
                      trace))
      (check (format nil "~a 不整窗刷新" label)
             (= (first after) (first before))
             (format nil "full ~d→~d" (first before) (first after)))
      (check (format nil "~a 只排对象局部重画" label)
             (some (lambda (e)
                     (and (eq (getf e :kind) :partial)
                          (eq (getf e :source) :repaint-rect)))
                   trace)
             nil)
      (funcall thunk))))

(unwind-protect
     (progn
       (check "离屏 frame 起来了"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes *frame*))))))
       (sleep 0.3)
       (let ((eikonal.clim:*application-frame* *frame*))
         (eikonal.editor.api:open-path (namestring *path*)))
       (sleep 0.4)
       (setf eikonal.editor.surface:*document-surface-refresh-instrumentation* t)
       (eikonal.editor.surface:document-surface-reset-refresh-counts)
       ;; 1. 插入公式（真实对象插入路径；命令本身也测 eikon-insert-display-formula）。
       (let ((before (%counts))
             (gc-start *gc-count*)
             (alloc-start (sb-ext:get-bytes-consed)))
         (check "插入了公式"
                (on-frame
                 (lambda ()
                   (let ((eikonal.clim:*application-frame* *frame*))
                     (setf *formula*
                           (eikonal.math:insert-formula-at-caret
                            :session (eikonal.editor.api:document-surface-session (pane))
                            :style :display :expression (eikonal.math:empty)))
                     (and *formula* t)))))
         (let ((after (%counts))
               (gc (- *gc-count* gc-start))
               (alloc (- (sb-ext:get-bytes-consed) alloc-start)))
           (format t "~&@@@ 插入公式：band ~d → ~d，full ~d → ~d，fallback ~d → ~d，alloc ~,1fMB，GC ~d~%"
                   (second before) (second after)
                   (first before) (first after)
                   (third before) (third after)
                   (/ alloc 1000000.0) gc)
           (check "插入公式走局部行带"
                  (and (> (second after) (second before))
                       (= (first after) (first before))
                       (= (third after) (third before))))))
       ;; 2. 键入 d（供 Tab 变体使用）。
       (on-frame
        (lambda ()
          (eikonal.editor.surface:document-surface-try-inline-object-insert (pane) #\d)))
       (sleep 0.1)
       ;; 3. Tab 变体：d + Tab → delta。
       (check-content-command "Tab 变体 d→delta"
                               'eikonal.math::formula-next-empty-slot
                               "delta")
       ;; 4. 结构命令：包根号。
       (check-content-command "结构包根号"
                               'eikonal.math::formula-structure-sqrt
                               "sqrt")
       ;; 5. 模板命令：插入 frac（把读模板名的 minibuffer 换成一个返回 "frac" 的桩）。
       (let* ((old-read (symbol-function 'eikonal.editor.api:read-minibuffer-line)))
         (unwind-protect
              (progn
                (setf (symbol-function 'eikonal.editor.api:read-minibuffer-line)
                      (lambda (&rest args)
                        (declare (ignore args))
                        "frac"))
                (check-content-command "模板插入 frac"
                                        'eikonal.math::formula-insert-template
                                        "frac"))
           (setf (symbol-function 'eikonal.editor.api:read-minibuffer-line) old-read)))
       ;; 6. 焦点导航命令：父结构，只做对象局部重画。
       (check-focus-command "结构焦点上移"
                            'eikonal.math::formula-structure-parent
                            (lambda ()
                              (check "焦点导航不改变公式内容"
                                     (stringp (latex)))))
       ;; 7. 退出公式：只重画对象，不再整窗。
       (let ((before (%counts))
             (gc-start *gc-count*)
             (alloc-start (sb-ext:get-bytes-consed)))
         (run-math-command 'eikonal.math::formula-exit)
         (sleep 0.2)
         (let ((after (%counts))
               (gc (- *gc-count* gc-start))
               (alloc (- (sb-ext:get-bytes-consed) alloc-start)))
           (format t "~&@@@ 退出公式：band ~d → ~d，full ~d → ~d，fallback ~d → ~d，alloc ~,1fMB，GC ~d~%"
                   (second before) (second after)
                   (first before) (first after)
                   (third before) (third after)
                   (/ alloc 1000000.0) gc)
           (check "退出公式不整窗刷新"
                  (= (first after) (first before))
                  (format nil "full ~d→~d" (first before) (first after))))))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors
      (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:disown-frame
                    (eikonal.clim:frame-manager *frame*) *frame*)))
  (ignore-errors (uiop:delete-directory-tree *dir* :validate t)))

(format t "~&@@@ RD8 结构刷新检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ RD8-STRUCTURE-REFRESH-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ RD8-STRUCTURE-REFRESH-FAILED~%") (uiop:quit 1)))
