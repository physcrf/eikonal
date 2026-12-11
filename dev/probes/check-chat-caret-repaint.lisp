;;; check-chat-caret-repaint.lisp --- 对话区光标：移动不留残影 / 唤起编辑面板不抢焦点。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chat-caret-repaint.lisp
;;;
;;; 用户 2026-12-10 报：「在聊天对话区移动光标有重影，并且在编辑面板唤起的时候出现按上键
;;; 无法移动的情况」。第二件在这里钉住：从对话区唤起编辑面板是**改布局**，焦点仍在对话区，
;;; 上/下键继续挪对话区那根光标；只有从输入框唤起才把字交回编辑区。
;;;
;;; 判据是**像素**，并且只比对话窗格那一块（状态栏里的时钟文字一直在变，不能拿来比）：
;;;   * 残影：右移一格再左移回来，光标回到原位后整块像素必须和出发时一模一样；
;;;   * 换焦点：面板开出来、焦点搬完，再整块重画一遍，两张图必须一样（旧光标要擦掉）。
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

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(defun probe-snapshot ()
  "把这一帧的 mirror 复制成 (:width :height :pixels)（帧线程上调用）。"
  (let* ((top (eikonal.clim:frame-top-level-sheet eikonal.clim:*application-frame*))
         (mirror (or (eikonal.clim:sheet-direct-mirror top)
                     (eikonal.clim:sheet-mirrored-ancestor top)))
         (image (and mirror (eikonal.clim.render:image-mirror-image mirror)))
         (array (and image (eikonal.clim.extensions:pattern-array image)))
         (width (and image (eikonal.clim:pattern-width image)))
         (height (and image (eikonal.clim:pattern-height image))))
    (when array
      (let ((copy (make-array (list height width))))
        (dotimes (y height)
          (dotimes (x width)
            (setf (aref copy y x) (aref array y x))))
        (list :width width :height height :pixels copy)))))

(defun probe-pane-rect (pane)
  "PANE 在窗口像素坐标里的 (x0 y0 x1 y1)；拿不到给 NIL。"
  (ignore-errors
    (let ((region (eikonal.clim:sheet-region pane)))
      (multiple-value-bind (rx0 ry0 rx1 ry1)
          (eikonal.clim:bounding-rectangle* region)
        (declare (ignore rx0 ry0))
        (multiple-value-bind (x0 y0)
            (eikonal.clim:transform-position
             (eikonal.clim:sheet-native-transformation pane) 0 0)
          (list (round x0) (round y0)
                (round (+ x0 rx1)) (round (+ y0 ry1))))))))

(defun probe-diff (first second &key rect)
  "两张 snapshot 的像素差：(:count N :bbox (x0 y0 x1 y1))；给了 RECT 只看那一块。"
  (let* ((a (getf first :pixels))
         (b (getf second :pixels))
         (width (getf first :width))
         (height (getf first :height))
         (count 0)
         (x0 nil) (y0 nil) (x1 nil) (y1 nil))
    (dotimes (y height)
      (dotimes (x width)
        (when (or (null rect)
                  (and (<= (first rect) x) (<= x (third rect))
                       (<= (second rect) y) (<= y (fourth rect))))
          (unless (= (logand (aref a y x) #xffffff)
                     (logand (aref b y x) #xffffff))
            (incf count)
            (setf x0 (if x0 (min x0 x) x)
                  x1 (if x1 (max x1 x) x)
                  y0 (if y0 (min y0 y) y)
                  y1 (if y1 (max y1 y) y))))))
    (list :count count :bbox (and x0 (list x0 y0 x1 y1)))))

(defun probe-caret (pane)
  (let ((caret (eikonal.editor.surface:document-surface-caret pane)))
    (and caret
         (list (eikonal.document:document-position-index caret)
               (eikonal.document:document-position-offset caret)))))

(defun probe-fill-transcript (frame count)
  "往对话记录里塞 COUNT 条短消息，然后把 transcript 表面刷出来。"
  (let ((session (eikonal.editor.chat::frame-chat-session frame)))
    (eikonal.editor.chat:enable-chat-transcript-surface frame)
    (dotimes (i count)
      (eikonal.chat:chat-append-message
       session :assistant
       (format nil "probe message ~d: short body for caret probing" i)))
    (eikonal.editor.chat:refresh-chat-transcript frame :follow t)
    (eikonal.clim:redisplay-frame-panes frame :force-p t)
    (sleep 0.2)))

(defun probe-mid-caret (pane)
  "光标放在倒数第六行行内偏移 +3 处（可见、右移一格不会立刻换行）。"
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (document (and session (base:session-document session)))
         (layout (eikonal.editor.surface:document-surface-layout pane))
         (lines (and layout (eikonal.typesetting:layout-content-lines layout))))
    (when (and document lines (plusp (length lines)))
      (let* ((line (aref lines (max 0 (- (length lines) 6))))
             (start (eikonal.typesetting:line-box-start-position
                     (eikonal.typesetting:content-line-line line)))
             (text-length (length (eikonal.document:document-plain-text document))))
        (eikonal.document:make-document-position-path
         (eikonal.document:document-position-path start)
         (min (+ (eikonal.document:document-position-offset start) 3)
              (max 0 (1- text-length))))))))

(defun probe-focus-kind ()
  (eikonal.editor.surface:focus-target-kind
   (eikonal.editor.surface:focus-target eikonal.clim:*application-frame*)))

(defun probe-ghost (pane)
  "右移一格再左移回来；光标回到原位后窗格像素必须和出发时一模一样。"
  (let ((rect (probe-pane-rect pane))
        (start (probe-mid-caret pane)))
    (when start
      (eikonal.editor.surface:document-surface-goto-position pane start)
      (eikonal.clim:redisplay-frame-panes eikonal.clim:*application-frame* :force-p t)
      (sleep 0.15)
      (let ((before (probe-snapshot))
            (caret0 (probe-caret pane)))
        (eikonal.editor.surface:document-surface-move-caret pane :right)
        (eikonal.clim:redisplay-frame-panes eikonal.clim:*application-frame* :force-p t)
        (sleep 0.15)
        (let ((caret1 (probe-caret pane)))
          (eikonal.editor.surface:document-surface-move-caret pane :left)
          (eikonal.clim:redisplay-frame-panes eikonal.clim:*application-frame* :force-p t)
          (sleep 0.15)
          (let ((after (probe-snapshot))
                (caret2 (probe-caret pane)))
            (list :rect rect
                  :caret (list caret0 caret1 caret2)
                  :returned (and (equalp caret0 caret2) t)
                  :roundtrip (probe-diff before after :rect rect))))))))

(defun probe-up (pane)
  "上键那条路（DOCUMENT-SURFACE-MOVE-CARET :UP）：光标要动，窗格也要重画。"
  (let ((rect (probe-pane-rect pane))
        (start (probe-mid-caret pane)))
    (when start
      (eikonal.editor.surface:document-surface-goto-position pane start)
      (eikonal.clim:redisplay-frame-panes eikonal.clim:*application-frame* :force-p t)
      (sleep 0.15)
      (let ((before (probe-snapshot))
            (caret0 (probe-caret pane)))
        (eikonal.editor.surface:document-surface-move-caret pane :up)
        (eikonal.clim:redisplay-frame-panes eikonal.clim:*application-frame* :force-p t)
        (sleep 0.15)
        (let ((after (probe-snapshot))
              (caret1 (probe-caret pane)))
          (list :caret (list caret0 caret1)
                :moved (and (not (equalp caret0 caret1)) t)
                :pixels (probe-diff before after :rect rect)))))))

(defun probe-focus-ghost (pane)
  "焦点搬走之后，对话窗格必须和「刚整块重画过」的一模一样（旧光标要擦干净）。"
  (let ((rect (probe-pane-rect pane))
        (start (probe-mid-caret pane)))
    (when start
      (eikonal.editor.surface:document-surface-goto-position pane start)
      (eikonal.clim:redisplay-frame-panes eikonal.clim:*application-frame* :force-p t)
      (sleep 0.15)
      (let ((before-move (probe-snapshot)))
        (eikonal.editor.surface:document-surface-move-caret pane :up)
        (eikonal.clim:redisplay-frame-panes eikonal.clim:*application-frame* :force-p t)
        (sleep 0.15)
        (let ((after-move (probe-snapshot)))
          (eikonal.clim:redisplay-frame-pane eikonal.clim:*application-frame* pane
                                            :force-p t)
          (sleep 0.15)
          (list :rect rect
                :before-move before-move
                :after-move after-move
                :fresh (probe-snapshot)))))))

(defun probe-summary (state)
  "把一条探测结果压成可打印的小 plist（不带像素数组）。"
  (let ((ghost (getf state :ghost))
        (up (getf state :up))
        (focus-ghost (getf state :focus-ghost)))
    (list :label (getf state :label)
          :focus (getf state :focus)
          :caret (getf ghost :caret)
          :returned (getf ghost :returned)
          :roundtrip-count (getf (getf ghost :roundtrip) :count)
          :roundtrip-bbox (getf (getf ghost :roundtrip) :bbox)
          :up-caret (getf up :caret)
          :up-moved (getf up :moved)
          :up-pixels (getf (getf up :pixels) :count)
          :focus-ghost-count
          (and focus-ghost
               (getf (probe-diff (getf focus-ghost :after-move)
                                 (getf focus-ghost :fresh)
                                 :rect (getf focus-ghost :rect))
                     :count)))))

(defun probe-state (label)
  (let* ((frame eikonal.clim:*application-frame*)
         (pane (eikonal.editor.chat::frame-chat-transcript-surface-pane frame)))
    (probe-summary
     (list :label label
           :focus (probe-focus-kind)
           :ghost (probe-ghost pane)
           :up (probe-up pane)))))

(define-internal-command (com-probe-chat-caret :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (eikonal.editor.chat::frame-chat-transcript-surface-pane frame))
             (results '()))
        (probe-fill-transcript frame 12)
        (eikonal.editor.chat:chat-transcript-buffer-focus frame)
        (sleep 0.3)
        ;; 1) 只有对话区：移动光标不留残影
        (push (probe-state :chat) results)
        ;; 2) 从对话区唤起编辑面板：焦点必须留在对话区，上键继续挪对话区光标
        (chat-input-toggle-editor frame)
        (sleep 0.4)
        (push (probe-state :chat-with-editor) results)
        (push (probe-summary
               (list :label :focus-ghost
                     :focus (probe-focus-kind)
                     :focus-ghost (probe-focus-ghost pane)))
              results)
        ;; 3) 从输入框唤起：字交回编辑区（旧行为不能丢）
        (let ((editor-was-visible (frame-editor-visible-p frame)))
          (set-editor-visible frame (not editor-was-visible))
          (sleep 0.3)
          (eikonal.editor.chat:chat-input-start-typing frame)
          (sleep 0.2)
          (let ((focus-before (probe-focus-kind)))
            (chat-input-toggle-editor frame)
            (sleep 0.4)
            (push (list :label :input-toggle
                        :focus-before focus-before
                        :focus-after (probe-focus-kind)
                        :editor-visible (and (frame-editor-visible-p frame) t))
                  results)))
        (setf cl-user::*out* (nreverse results)))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "chat caret probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                           '(eikonal.editor.base::com-probe-chat-caret))
       (wait-until (lambda () (or *out* *error*)) :seconds 180)
       (check "对话区光标探测无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (dolist (entry *out*)
         (case (getf entry :label)
           (:input-toggle
            (format t "~&@@@ 从输入框唤起：焦点 ~s -> ~s，编辑区可见 ~s~%"
                    (getf entry :focus-before) (getf entry :focus-after)
                    (getf entry :editor-visible))
            (check "从输入框唤起编辑面板：焦点在唤起前是输入框"
                   (eq (getf entry :focus-before) :input))
            (check "从输入框唤起编辑面板：字交回编辑区"
                   (eq (getf entry :focus-after) :editor)))
           (:focus-ghost
            (format t "~&@@@ 换焦点后对话区残影：~s~%" (getf entry :focus-ghost-count))
            (check "换了焦点之后对话区不留旧光标"
                   (zerop (or (getf entry :focus-ghost-count) 0))))
           (t
            (format t "~&@@@ ~a 焦点 ~s 光标 ~s 右移再左移差 ~s 上键 ~s -> ~s（重画 ~s px）~%"
                    (getf entry :label) (getf entry :focus) (getf entry :caret)
                    (list (getf entry :roundtrip-count) (getf entry :roundtrip-bbox))
                    (first (getf entry :up-caret)) (second (getf entry :up-caret))
                    (getf entry :up-pixels))
            (when (eq (getf entry :label) :chat-with-editor)
              (check "从对话区唤起编辑面板：焦点仍在对话区"
                     (eq (getf entry :focus) :transcript)))
            (check (format nil "~a：右移再左移光标回原位" (getf entry :label))
                   (getf entry :returned))
            (check (format nil "~a：移动光标不留残影" (getf entry :label))
                   (zerop (or (getf entry :roundtrip-count) 0)))
            (check (format nil "~a：上键移动光标" (getf entry :label))
                   (getf entry :up-moved))
            (check (format nil "~a：上键重画了窗格" (getf entry :label))
                   (plusp (or (getf entry :up-pixels) 0)))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 对话区光标探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
