;;; check-chat-transcript-real-up.lisp --- 拿用户真实的会话文件，逐行扫「按上键不走」的死点。
;;;
;;;   SESSION=~/.eikonal.d/chats/<ws>/<id>.sexp \
;;;     SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chat-transcript-real-up.lisp
;;;
;;; 用户 2026-12-11 报：对话记录里按上停在 `EIKONAL.EDITOR` 的 `I`/`E` 上，不动了。合成文本
;;; 复现不出来，所以这里直接读真实的会话文件（会话投影出真实 document），逐行扫：
;;;   * 每一行的行首（软换行边界两侧各一次）按上键，落点必须离开这一行 —— 位置和
;;;     亲和都没变就是用户说的「按上不动了」；
;;;   * 从末尾连按上键，不许中途停在原地。
;;;
;;; 修之前跑这份探针：`逐行扫描死点 = 202 处`（用户真实会话，675 行）；修之后 0 处。
;;; 同一份探针在真实窗口里按真键：修前 8 次上键一动不动，修后 40 次每次都在动。
;;;
;;; 手动探针，不进 make test。
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defparameter *session-file*
  (or (uiop:getenv "SESSION")
      (let ((dir #P"/home/crf/.eikonal.d/chats/sf-89f03e2f/"))
        (first (sort (remove-if-not (lambda (path) (search ".sexp" (file-namestring path)))
                                    (directory (merge-pathnames "*.sexp" dir)))
                     #'>
                     :key (lambda (path) (or (ignore-errors (file-write-date path)) 0))))))
  "要复现的会话文件；不给就用该工作区最新的 .sexp。")

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *out* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 300))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.surface)

(defun probe-caret-pane (position)
  (and position
       (list (eikonal.document:document-position-index position)
             (eikonal.document:document-position-offset position))))

(defun probe-caret (pane)
  (probe-caret-pane (eikonal.editor.surface:document-surface-caret pane)))

(defun probe-scan-dead (pane)
  "逐行扫上键死点（位置与亲和都没变）；返回 (values 行数 死点列表)。"
  (let* ((layout (eikonal.editor.surface:document-surface-layout pane))
         (lines (eikonal.typesetting:layout-content-lines layout))
         (count (length lines))
         (dead '()))
    (dolist (side (list nil :next))
      (dotimes (i count)
        (let* ((line (aref lines i))
               (start (eikonal.typesetting:line-box-start-position
                       (eikonal.typesetting:content-line-line line))))
          (eikonal.editor.surface:document-surface-apply-caret
           pane start :side side :refresh :none :ensure nil)
          (eikonal.editor.surface:document-surface-move-caret pane :up)
          (let ((now (probe-caret pane))
                (affinity (eikonal.editor.surface:document-surface-caret-affinity pane)))
            ;; 死点 = 位置和亲和都没变（屏幕上真的没动）。位置相同但亲和改了是软换行边界
            ;; 两侧的可见切换，不算。
            (when (and (> i 0) now (equalp now (probe-caret-pane start))
                       (eq affinity side))
              (push (list :side side :line i :at now
                          :start (probe-caret-pane start))
                    dead))))))
    (values count (nreverse dead))))

(defun probe-caret-rect (pane)
  (let ((rect (eikonal.editor.surface:document-surface-caret-rect pane)))
    (and rect
         (mapcar #'round
                 (multiple-value-list (eikonal.clim:bounding-rectangle* rect))))))

(defun probe-walk (pane steps)
  "从末尾连按上键 STEPS 次：记位置/亲和/光标矩形，找「用户看不见动静」的步。

  不可见 = 光标矩形没变（屏幕上那根光标一动不动），或者位置与亲和都没变。"
  (let ((shots '())
        (invisible '())
        (dead nil))
    (dotimes (i steps)
      (let ((before (probe-caret pane))
            (affinity (eikonal.editor.surface:document-surface-caret-affinity pane))
            (rect (probe-caret-rect pane)))
        (eikonal.editor.surface:document-surface-move-caret pane :up)
        (let ((after (probe-caret pane))
              (affinity2 (eikonal.editor.surface:document-surface-caret-affinity pane))
              (rect2 (probe-caret-rect pane)))
          (push (list :before before :after after :rect rect :rect2 rect2) shots)
          (when (equalp rect rect2)
            (push (list :step i :at before :rect rect) invisible))
          (when (and (equalp before after) (eq affinity affinity2))
            (push (list :step i :at before) dead)
            (return)))))
    (values (nreverse shots) (nreverse dead) (nreverse invisible))))

(define-internal-command (com-probe-real-up :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (eikonal.editor.chat::frame-chat-transcript-surface-pane frame))
             (loaded (multiple-value-bind (count sessions)
                         (eikonal.chat::chat-store-load-session-files
                          (list cl-user::*session-file*))
                       (declare (ignore count))
                       sessions)))
        (when (null loaded) (error "会话文件读不出会话：~a" cl-user::*session-file*))
        (eikonal.editor.base:set-editor-visible frame t)
        (eikonal.editor.chat:show-chat-session frame (first loaded))
        (eikonal.editor.chat:chat-transcript-buffer-focus frame)
        (eikonal.clim:redisplay-frame-panes frame :force-p t)
        (sleep 0.5)
        (multiple-value-bind (count dead)
            (probe-scan-dead pane)
          (eikonal.editor.surface:document-surface-apply-caret
           pane (eikonal.document:document-end-position
                 (base:session-document
                  (eikonal.editor.surface:document-surface-session pane)))
           :side nil :refresh :full)
          (sleep 0.3)
          (multiple-value-bind (shots walk-dead invisible)
              (probe-walk pane 400)
            (setf cl-user::*out*
                  (list :lines count :dead dead :walk-dead walk-dead
                        :invisible invisible :shots shots)))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (format t "~&@@@ 会话文件 ~a~%" *session-file*)
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "real transcript up probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                           '(eikonal.editor.surface::com-probe-real-up))
       (wait-until (lambda () (or *out* *error*)) :seconds 280)
       (check "真实会话上键探测无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (when *out*
         (let ((dead (getf *out* :dead))
               (walk-dead (getf *out* :walk-dead))
               (invisible (getf *out* :invisible)))
           (format t "~&@@@ 版面行数 = ~d，逐行扫描死点 = ~d 处，连按上键死步 = ~d 处，看不见动静的步 = ~d 处~%"
                   (getf *out* :lines) (length dead) (length walk-dead)
                   (length invisible))
           (loop for spot in invisible for i from 0
                 while (< i 8)
                 do (format t "~&@@@   看不见 ~d：~s~%" i spot))
           (loop for spot in dead for i from 0
                 while (< i 6)
                 do (format t "~&@@@   扫描死点 ~d：~s~%" i spot))
           (loop for spot in walk-dead for i from 0
                 while (< i 6)
                 do (format t "~&@@@   连按死步 ~d：~s~%" i spot))
           (format t "~&@@@ 连按上键前 30 步（位置 位置' 矩形 矩形'）:~%")
           (loop for shot in (getf *out* :shots)
                 for i from 0
                 while (< i 30)
                 do (format t "~&@@@   ~2d ~s -> ~s   矩形 ~s -> ~s~%"
                            i (getf shot :before) (getf shot :after)
                            (getf shot :rect) (getf shot :rect2)))
           (check "逐行扫描：每一行按上键屏幕上的光标都动了" (null dead)
                  (and dead (format nil "~s" (first dead))))
           (check "连按上键：没有原地不动的步" (null walk-dead)
                  (and walk-dead (format nil "~s" (first walk-dead))))
           ;; 光标矩形这里只作参考：这条探针不重画也不滚动，RECT 会一直贴在窗格顶上
           ;; （y=13），所以「矩形没变」在这个进程里不等于用户没看见动静 —— 真正靠
           ;; 真实窗口按键验的是 CHANGELOG 里那次 40 次上键的实测。
           (format t "~&@@@ 参考：光标矩形同上一拍 ~d 步（本进程不重画，属正常）~%"
                   (length invisible)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 真实会话上键探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
