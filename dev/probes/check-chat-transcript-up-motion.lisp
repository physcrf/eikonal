;;; check-chat-transcript-up-motion.lisp --- 对话记录里按上键：每一步都往上走，不留残影。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chat-transcript-up-motion.lisp
;;;
;;; 用户 2026-12-11 报：「在 EIKONAL.EDITOR 这里按上无法移动，从 unbound 后面按上会先到
;;; EDITOR，然后到 EIKONAL 的 I 或者 E，就卡住了。另外有残影。」那段字里带**行内代码**
;;; （`EIKONAL.EDITOR.CHAT::*FONT-SIZE*`、`unbound`），所以这里的消息也带行内代码与代码块。
;;;
;;; 两条断言：
;;;   1. 逐行扫描：把光标放到每一行的行首和行尾（软换行边界两侧各一次），按上键 ——
;;;      落点必须换一个位置（模型层真的往上走了）。落点位置不变 = 用户看到的「按上没反应」。
;;;   2. 连按上键走到文档开头，中途不许停。
;;;
;;; 手动探针，不进 make test。
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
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
(defvar *out* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 60))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.surface)

(defparameter *messages*
  (list "The variable `EIKONAL.EDITOR.CHAT::*FONT-SIZE*` is unbound（字体改过之后报警）。"
        "在 EIKONAL.EDITOR 这里按上无法移动，从 unbound 后面按上会先到 EDITOR，然后到 EIKONAL 的 I 或者 E，就卡住了。"
        "另外有残影，我已经截图了。"
        (format nil "Example:~%~%```~%~
(defun chat-input-toggle-editor (frame)~%  (when (typep frame 'eikonal) (set-editor-visible frame t)))~%~
(defun %document-surface-move-display-row (pane direction affinity &key goal-x)~%  (declare (ignore goal-x)))~%~
(let ((*font-size* 18)) (chat-input-toggle-editor (eikonal.clim:*application-frame*)))~%```~%")
        "第二段：In absorption, deep electron is filled. In emission, deep electron is empty."
        "第三段：`chat-input-toggle-editor` 现在只在焦点本来在输入框里时才把字交回编辑器。"))

(defun probe-caret-pane (position)
  (and position
       (list (eikonal.document:document-position-index position)
             (eikonal.document:document-position-offset position))))

(defun probe-caret (pane)
  (probe-caret-pane (eikonal.editor.surface:document-surface-caret pane)))

(defun probe-line-info (pane)
  (let* ((layout (eikonal.editor.surface:document-surface-layout pane))
         (caret (eikonal.editor.surface:document-surface-caret pane))
         (affinity (eikonal.editor.surface:document-surface-caret-affinity pane))
         (lines (and layout (eikonal.typesetting:layout-content-lines layout)))
         (line (and layout caret
                    (eikonal.typesetting:layout-line-index
                     layout caret (and (eq affinity :next) t)))))
    (list (and line (position line lines :test #'eq))
          (and lines (length lines))
          (and line (probe-caret-pane
                     (eikonal.typesetting:line-box-start-position
                      (eikonal.typesetting:content-line-line line))))
          (and line (probe-caret-pane
                     (eikonal.typesetting:line-box-end-position
                      (eikonal.typesetting:content-line-line line)))))))

(defun probe-caret-rect (pane)
  (let ((rect (eikonal.editor.surface:document-surface-caret-rect pane)))
    (and rect
         (mapcar #'round
                 (multiple-value-list (eikonal.clim:bounding-rectangle* rect))))))

(defun probe-line-at (pane index)
  (let* ((layout (eikonal.editor.surface:document-surface-layout pane))
         (lines (and layout (eikonal.typesetting:layout-content-lines layout))))
    (and lines (< index (length lines)) (aref lines index))))

(defun probe-shared-start-lines (pane)
  "行首缝隙相同的行（代码卡片/多行块的行就是这样）：返回 ((行号 起点 终点) …)。"
  (let* ((layout (eikonal.editor.surface:document-surface-layout pane))
         (lines (eikonal.typesetting:layout-content-lines layout))
         (count (length lines))
         (spots '()))
    (dotimes (i count)
      (let* ((line (aref lines i))
             (start (eikonal.typesetting:line-box-start-position
                     (eikonal.typesetting:content-line-line line)))
             (end (eikonal.typesetting:line-box-end-position
                   (eikonal.typesetting:content-line-line line))))
        (when (and (plusp i)
                   (eikonal.document:position=
                    start
                    (eikonal.typesetting:line-box-start-position
                     (eikonal.typesetting:content-line-line (aref lines (1- i))))))
          (push (list i (probe-caret-pane start) (probe-caret-pane end)) spots))))
    (nreverse spots)))

(defun probe-scan-dead (pane)
  "逐行扫描：从每一行的行首按上键，落点必须变。返回死点列表。"
  (let* ((layout (eikonal.editor.surface:document-surface-layout pane))
         (lines (eikonal.typesetting:layout-content-lines layout))
         (count (length lines))
         (dead '()))
    ;; 不只测行首：用户卡住的是「行尾/软换行边界」（(533 12) 这种），行首那条
    ;; 路径根本走不到；行首两侧 + 行尾两侧都要测。
    (dolist (side (list nil :next))
      (dotimes (i count)
        (let* ((line (aref lines i))
               (line-box (eikonal.typesetting:content-line-line line))
               (start (eikonal.typesetting:line-box-start-position line-box))
               (end (eikonal.typesetting:line-box-end-position line-box)))
          (dolist (which (list :start :end))
            (let ((position (if (eq which :end) end start)))
              (eikonal.editor.surface:document-surface-apply-caret
               pane position :side side :refresh :none :ensure nil)
              (let ((rect-before (probe-caret-rect pane)))
                (eikonal.editor.surface:document-surface-move-caret pane :up)
                (let ((now (probe-caret pane))
                      (rect-after (probe-caret-rect pane)))
                  ;; 死点 = 位置和亲和都没变。位置相同但亲和改了是软换行边界两侧的
                  ;; 可见切换（矩形确实在动），不算。
                  (when (and (> i 0) now
                             (equalp now (probe-caret-pane position))
                             (eq (eikonal.editor.surface:document-surface-caret-affinity pane)
                                 side))
                    (push (list :side side :which which :line i :at now
                                :start (probe-caret-pane position)
                                :rect-before rect-before
                                :rect-after rect-after
                                :line-info (probe-line-info pane))
                          dead)))))))))
    (values count (nreverse dead))))

(defun probe-step (pane direction)
  ;; 「动了」= 位置或亲和至少一个变了。这条探针不重画、不滚动，RECT 会贴在窗格顶上，
  ;; 所以不能拿矩形当判据。
  (let ((before (probe-caret pane))
        (affinity (eikonal.editor.surface:document-surface-caret-affinity pane)))
    (eikonal.editor.surface:document-surface-move-caret pane direction)
    (sleep 0.01)
    (list :before before :after (probe-caret pane)
          :rect (probe-caret-rect pane)
          :lines (probe-line-info pane)
          :moved (or (not (equalp before (probe-caret pane)))
                     (not (eq affinity
                              (eikonal.editor.surface:document-surface-caret-affinity
                               pane)))))))

(define-internal-command (com-probe-transcript-up :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (eikonal.editor.chat::frame-chat-transcript-surface-pane frame))
             (session (eikonal.editor.chat::frame-chat-session frame)))
        (eikonal.editor.base:set-editor-visible frame t)
        (eikonal.editor.chat:enable-chat-transcript-surface frame)
        (dolist (text *messages*)
          (eikonal.chat:chat-append-message session :assistant text))
        (eikonal.editor.chat:refresh-chat-transcript frame :follow t)
        (eikonal.editor.chat:chat-transcript-buffer-focus frame)
        (eikonal.clim:redisplay-frame-panes frame :force-p t)
        (sleep 0.4)
        (let ((shared (probe-shared-start-lines pane)))
          (format t "~&@@@ 行首相同的行 = ~d 处：~s~%" (length shared)
                  (subseq shared 0 (min 6 (length shared)))))
        (multiple-value-bind (count dead)
            (probe-scan-dead pane)
          ;; 逐行扫描会把光标留在某处；从头再走一遍「连按上键」。
          (eikonal.editor.surface:document-surface-apply-caret
           pane (eikonal.document:document-end-position
                 (base:session-document
                  (eikonal.editor.surface:document-surface-session pane)))
           :side nil :refresh :full)
          (sleep 0.2)
          (let ((steps '()))
            (dotimes (i 200)
              (push (probe-step pane :up) steps)
              ;; 走到第一行就停：再往上本来就没有行了。
              (when (zerop (or (first (probe-line-info pane)) 0)) (return)))
            (setf cl-user::*out*
                  (list :lines count
                        :dead dead
                        :steps (nreverse steps))))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "transcript up probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                           '(eikonal.editor.surface::com-probe-transcript-up))
       (wait-until (lambda () (or *out* *error*)) :seconds 240)
       (check "对话记录上键探测无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (when *out*
         (let* ((steps (getf *out* :steps))
                (dead (getf *out* :dead))
                (first-stall (loop for step in steps
                                   ;; 第一行上的那一次「不动」是对的：上面没有行了。
                                   while (plusp (or (first (getf step :lines)) 0))
                                   unless (getf step :moved)
                                     return step))
                (finish (getf (car (last steps)) :after)))
           (format t "~&@@@ 版面行数 = ~d；逐行扫描死点 = ~d 处~%"
                   (getf *out* :lines) (length dead))
           (loop for spot in dead for i from 0
                 while (< i 6)
                 do (format t "~&@@@   死点 ~d：~s~%" i spot))
           (format t "~&@@@ 连按上键：~d 步，-> ~s~@[，第一处没动 ~s~]~%"
                   (length steps) finish first-stall)
           (check "逐行扫描：每一行按上键都离开了本行" (null dead)
                  (and dead (format nil "~s" (first dead))))
           (check "连按上键：每一步都动了" (null first-stall)
                  (and first-stall (format nil "~s" first-stall)))
           (check "连按上键：一路走到第一行" (equalp (first (getf (car (last steps)) :lines)) 0)
                  finish))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 对话记录上键探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
