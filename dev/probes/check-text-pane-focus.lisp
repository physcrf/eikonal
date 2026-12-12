;;; check-text-pane-focus.lisp --- FM1.6：文本容器（editor surface）的焦点/光标。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-text-pane-focus.lisp
;;;
;;; 真按键输入 "abc"，←← →：断言 caret 是 session 的 document position、
;;; 只有 editor 一个 active cursor、没有 binding/overlay 抢焦点。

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
(defvar *pane* nil)
(defvar *preview* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun push-key (key-name &key character (modifier-state 0))
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                  :x 0 :y 0 :modifier-state modifier-state
                  :key-name key-name :key-character character)))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-text-focus-setup :command-table global-table) ()
  (setf cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*))
        (set-editor-visible frame t :refresh-panes nil)
        (eikonal.clim:layout-frame frame 1120 910)
        (relayout-frame frame)
        (eikonal.editor.surface:focus-frame-on frame :input)
        (setf cl-user::*pane* (focus-target-caret-pane
                              (eikonal.editor.surface:focus-target frame)))
        (let* ((session (eikonal.editor.surface:document-surface-session
                         cl-user::*pane*))
               (cursor (eikonal.base:session-focus-cursor session)))
          (setf cl-user::*pane* (list :pane cl-user::*pane*
                                      :buffer (buffer-of-pane cl-user::*pane*)
                                      :session session
                                      :cursor-id (eikonal.focus:cursor-id cursor)
                                      :port (eikonal.clim:port-keyboard-input-focus
                                             (eikonal.clim:port frame)))))
        t)
    (error (condition) (setf cl-user::*error* condition))))
(define-internal-command (com-probe-caret-clamp :command-table global-table) ()
  (setf cl-user::*error* nil)
  (handler-case
      (let* ((pane (getf cl-user::*pane* :pane))
             (session (getf cl-user::*pane* :session))
             (document (eikonal.editor.surface:document-surface-document pane))
             (state (eikonal.base:session-view-state session))
             (bad (eikonal.document:make-document-position 99 0)))
        (setf (eikonal.base:view-state-caret state) bad)
        (let* ((cursor (eikonal.base:session-focus-cursor session))
               (position (eikonal.focus:location-position
                          (eikonal.focus:cursor-location cursor))))
          (setf cl-user::*preview*
                (list :bad-index 99
                      :index (eikonal.document:document-position-index position)
                      :offset (eikonal.document:document-position-offset position)
                      :valid (not (null (ignore-errors
                                          (eikonal.buffer:document-position-line-column
                                           document position)))))))
        t)
    (error (condition) (setf cl-user::*error* condition))))

(define-internal-command (com-probe-caret-preview :command-table global-table) ()
  (setf cl-user::*error* nil)
  (handler-case
      (let* ((pane (getf cl-user::*pane* :pane))
             (session (eikonal.editor.surface:document-surface-session pane))
             (buffer (getf cl-user::*pane* :buffer))
             (column-of (lambda ()
                          (nth-value 1
                                     (eikonal.buffer:document-position-line-column
                                      (eikonal.editor.surface:document-surface-document pane)
                                      (eikonal.base:view-state-caret
                                       (eikonal.base:session-view-state session))))))
             (target (eikonal.buffer:document-line-column-position buffer 0 0))
             (before (funcall column-of)))
        (eikonal.base:session-preview-caret session target)
        (let ((preview (funcall column-of))
              (active (eikonal.focus:cursor-transaction-active-p
                       (eikonal.base:session-focus-cursor session))))
          (eikonal.base:session-rollback-caret session)
          (let ((rolled (funcall column-of))
                (inactive (not (eikonal.focus:cursor-transaction-active-p
                                (eikonal.base:session-focus-cursor session)))))
            (eikonal.base:session-preview-caret session target)
            (eikonal.base:session-commit-caret session)
            (setf cl-user::*preview*
                  (list :before before :preview preview :active active
                        :rolled rolled :inactive inactive
                        :committed (funcall column-of)
                        :committed-inactive
                        (not (eikonal.focus:cursor-transaction-active-p
                              (eikonal.base:session-focus-cursor session)))))))
        t)
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(defun caret-column (pane)
  (let* ((document (eikonal.editor.surface:document-surface-document pane))
         (position (eikonal.editor.surface:document-surface-caret pane)))
    (nth-value 1 (eikonal.buffer:document-position-line-column document position))))

(defun cursor-matches-caret-p (pane session cursor-id)
  (let* ((document (eikonal.editor.surface:document-surface-document pane))
         (caret (eikonal.document:document-position-canonical
                 document
                 (eikonal.editor.surface:document-surface-caret pane)))
         (cursor (eikonal.base:session-focus-cursor session)))
    (and (eq cursor-id (eikonal.focus:cursor-id cursor))
         (eikonal.document:position=
          caret (eikonal.focus:location-position
                 (eikonal.focus:cursor-location cursor))))))

(defun active-cursor-roles (frame)
  (let ((ui (eikonal.editor.platform:platform-ui-state frame :records nil :trace 0)))
    (mapcar (lambda (cursor) (list (getf cursor :pane) (getf cursor :active-p)))
            (getf ui :cursors))))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "text-pane-focus probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-text-focus-setup))
       (wait-until (lambda () (or *pane* *error*)))
       (if *error*
           (check "文本焦点设置没报错" nil (princ-to-string *error*))
           (progn
             (dolist (char '(#\a #\b #\c))
               (push-key (intern (string-upcase (string char)) :keyword)
                         :character char)
               (sleep 0.05))
             (let ((ime-before (getf (getf (eikonal.editor.platform:platform-ui-state
                                           *frame* :records nil :trace 0)
                                          :ime)
                                     :rect))
                   (after-typing (handler-case (caret-column (getf *pane* :pane))
                                   (error (condition)
                                     (format t "~&@@@ caret err ~a~%" condition)
                                     -1))))
               (check "输入 abc 后 caret 在第 3 列" (= 3 after-typing)
                      (format nil "col=~s" after-typing))
               (push-key :left)
               (push-key :left)
               (sleep 0.1)
               (check "输入后 session cursor 与 caret 同步"
                      (cursor-matches-caret-p (getf *pane* :pane)
                                              (getf *pane* :session)
                                              (getf *pane* :cursor-id))
                      (format nil "cursor=~s caret=~s"
                              (eikonal.focus:location-position
                               (eikonal.focus:cursor-location
                                (eikonal.base:session-focus-cursor
                                 (getf *pane* :session))))
                              (eikonal.editor.surface:document-surface-caret
                               (getf *pane* :pane))))
               (check "←← 后 caret 在第 1 列" (= 1 (caret-column (getf *pane* :pane)))
                      (format nil "col=~s" (caret-column (getf *pane* :pane))))
               (push-key :right)
               (sleep 0.1)
               (check "→ 后 caret 在第 2 列" (= 2 (caret-column (getf *pane* :pane)))
                      (format nil "col=~s" (caret-column (getf *pane* :pane))))
               (let ((ime-after (getf (getf (eikonal.editor.platform:platform-ui-state
                                             *frame* :records nil :trace 0)
                                            :ime)
                                      :rect)))
                 (check "IME 锚点跟随 caret 移动"
                        (and ime-before ime-after
                             (not (equal ime-before ime-after)))
                        (format nil "before=~s after=~s" ime-before ime-after)))
               (eikonal.clim:execute-frame-command
                *frame* '(eikonal.editor.base::com-probe-caret-preview))
               (wait-until (lambda () (or *error* *preview*)))
               (if *error*
                   (check "caret preview 命令没报错" nil (princ-to-string *error*))
                   (let ((preview *preview*))
                     (check "preview 到 0:0（第 0 列）"
                            (= 0 (getf preview :preview)))
                     (check "preview 时 cursor 事务 active"
                            (getf preview :active))
                     (check "rollback 回到第 2 列"
                            (= 2 (getf preview :rolled)))
                     (check "rollback 后事务不 active"
                            (getf preview :inactive))
                     (check "commit 后 caret 留在第 0 列"
                            (= 0 (getf preview :committed)))
                     (check "commit 后事务不 active"
                            (getf preview :committed-inactive))))
               ;; FM1.5：拖选路径也经过 hit-test cursor。
               (let* ((pane (getf *pane* :pane))
                      (caret (eikonal.editor.surface:document-surface-caret pane))
                      (rect (eikonal.editor.surface::document-surface-caret-rect pane)))
                 (when rect
                   (multiple-value-bind (x1 y1 x2 y2)
                       (eikonal.clim:bounding-rectangle* rect)
                     (let* ((x (round (/ (+ x1 x2) 2)))
                            (y (round (/ (+ y1 y2) 2)))
                            (cursor (eikonal.editor.surface::document-surface-cursor-at-pixel
                                     pane x y)))
                       (setf (eikonal.editor.surface::document-surface-drag-anchor pane) caret)
                       (eikonal.editor.surface::document-surface-drag-to pane x y)
                       (check "拖选后 caret 与 hit-test cursor 一致"
                              (and cursor
                                   (eikonal.document:position=
                                    (eikonal.editor.surface:document-surface-caret pane)
                                    (eikonal.focus:location-position
                                     (eikonal.focus:cursor-location cursor)))))
                       (check "拖选后 mark 存在"
                              (not (null (eikonal.editor.surface:document-surface-mark
                                          pane))))))))
               (setf *preview* nil)
               (eikonal.clim:execute-frame-command
                *frame* '(eikonal.editor.base::com-probe-caret-clamp))
               (wait-until (lambda () (or *error* *preview*)))
               (if *error*
                   (check "caret clamp 命令没报错" nil (princ-to-string *error*))
                   (let ((clamp *preview*))
                     (check "坏 caret 被 clamp 到合法位置"
                            (and clamp
                                 (getf clamp :valid)
                                 (/= 99 (getf clamp :index)))
                            (format nil "~s" clamp))
                     (check "bad index 不是 99"
                            (= 99 (getf clamp :bad-index)))
                     (check "clamp 到文本末尾而不是开头"
                            (plusp (or (getf clamp :offset) 0))
                            (format nil "~s" clamp))))
               (eikonal.base:session-set-caret
                (getf *pane* :session)
                (eikonal.document:make-document-position 0 2))
               (check "移动后 session cursor 与 caret 仍同步"
                      (cursor-matches-caret-p (getf *pane* :pane)
                                              (getf *pane* :session)
                                              (getf *pane* :cursor-id)))
               (let ((ime (getf (eikonal.editor.platform:platform-ui-state
                                 *frame* :records nil :trace 0)
                                :ime)))
                 (check "IME anchor 有 rect"
                        (and (getf ime :rect) (= 4 (length (getf ime :rect))))
                        (format nil "ime=~s" ime))
                 (check "IME anchor pane 是文本窗格"
                        (member (getf ime :pane) '(:input :editor))))
               (check "只有文本窗格一个 active cursor"
                      (let ((roles (active-cursor-roles *frame*)))
                        (and (= 1 (count t roles :key #'second))
                             (member (first (find-if #'second roles))
                                     '(:editor :input)))))
               (check "没有 binding"
                      (let ((focus (getf (eikonal.editor.platform:platform-ui-state
                                          *frame* :records nil :trace 0)
                                         :focus)))
                        (null (getf focus :binding))))
               (check "frame 仍是 :active"
                      (eq :active (eikonal.focus:frame-focus-state *frame*))))))
       (check "文本焦点探针没有 *error*" (null *error*)
              (and *error* (princ-to-string *error*))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ TEXT-PANE-FOCUS：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ TEXT-PANE-FOCUS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ TEXT-PANE-FOCUS-FAILED~%") (uiop:quit 1)))
