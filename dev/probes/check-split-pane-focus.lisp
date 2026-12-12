;;; check-split-pane-focus.lisp --- FM1.3 第一片：点分窗换焦点。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-split-pane-focus.lisp
;;;
;;; 验：分窗后点额外窗格，EDITOR-WINDOW / MAIN-SURFACE-CURRENT-PANE /
;;; DOCUMENT-SURFACE-FOCUS-PANE 都指向被点那块；CARET-SHOWN-P 只点亮它；
;;; PORT focus 也跟着走；再点回旧窗格能翻回去。离屏 frame，不是活窗验收。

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
(defvar *result* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-split-pane-focus :command-table global-table) ()
  (setf cl-user::*result* nil
        cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (main (frame-main-surface-pane frame))
             (port (eikonal.clim:port frame)))
        ;; 离屏 frame 默认是 chat-only；把编辑区显出来，焦点才会派生成 :EDITOR。
        (eikonal.editor.base::set-editor-visible frame t :refresh-panes nil)
        (eikonal.clim:layout-frame frame 1120 910)
        (eikonal.editor.base::relayout-frame frame)
        (eikonal.editor.base::split-window-in-frame
         frame :horizontal main)
        (let* ((windows (eikonal.clim.esa.frame:windows frame))
               (extra (second windows)))
          (setf cl-user::*result*
                (list :window-count (length windows)
                      :main main :extra extra
                      :main-is-extra (eq main extra)))
          (setf (getf cl-user::*result* :editor-before)
                (eq main (eikonal.editor.base::editor-window frame)))
          ;; 点额外窗格：应换焦点，并且只点亮这一块。
          (eikonal.editor.surface::document-surface-click extra 20 20)
          (let* ((cursor (eikonal.editor.surface::document-surface-cursor-at-pixel
                          extra 20 20))
                 (caret (eikonal.editor.surface:document-surface-caret extra)))
            (setf (getf cl-user::*result* :click-cursor-matches-caret)
                  (and cursor
                       (eikonal.document:position=
                        caret
                        (eikonal.focus:location-position
                         (eikonal.focus:cursor-location cursor))))))
          (setf (getf cl-user::*result* :editor-after-extra)
                (eq extra (eikonal.editor.base::editor-window frame)))
          (setf (getf cl-user::*result* :main-current-after-extra)
                (eq extra (eikonal.editor.surface:main-surface-current-pane frame)))
          (setf (getf cl-user::*result* :focus-pane-after-extra)
                (eq extra (eikonal.editor.surface:document-surface-focus-pane frame)))
          (setf (getf cl-user::*result* :caret-extra)
                (eikonal.editor.base::caret-shown-p extra))
          (setf (getf cl-user::*result* :caret-old-main)
                (eikonal.editor.base::caret-shown-p main))
          (setf (getf cl-user::*result* :port-after-extra)
                (eikonal.clim:port-keyboard-input-focus port))
          (let* ((ui (eikonal.editor.platform:platform-ui-state
                      frame :records nil :trace 0))
                 (cursors (getf ui :cursors))
                 (active (find-if (lambda (cursor)
                                    (getf cursor :active-p))
                                  cursors)))
            (setf (getf cl-user::*result* :active-cursor-pane)
                  (and active (getf active :pane)))
            (setf (getf cl-user::*result* :cursor-count)
                  (length cursors)))
          ;; 再点回旧窗格（现在它是 extra）：焦点要翻回去。
          (eikonal.editor.surface::document-surface-click main 20 20)
          (setf (getf cl-user::*result* :editor-after-main)
                (eq main (eikonal.editor.base::editor-window frame)))
          (setf (getf cl-user::*result* :caret-main)
                (eikonal.editor.base::caret-shown-p main))
          (setf (getf cl-user::*result* :caret-extra-again)
                (eikonal.editor.base::caret-shown-p extra))
          (setf (getf cl-user::*result* :port-after-main)
                (eikonal.clim:port-keyboard-input-focus port))
          ;; C-x o：在 windows 序列里切下一块（与点击走同一个 focus-editor-pane）。
          (setf (getf cl-user::*result* :other-1)
                (eq extra (eikonal.editor.base::other-window-in-frame frame)))
          (setf (getf cl-user::*result* :editor-other-1)
                (eq extra (eikonal.editor.base::editor-window frame)))
          (setf (getf cl-user::*result* :other-2)
                (eq main (eikonal.editor.base::other-window-in-frame frame)))
          (setf (getf cl-user::*result* :editor-other-2)
                (eq main (eikonal.editor.base::editor-window frame)))
          ;; 关闭 active pane：提升剩下的那块，焦点/port focus/光标跟着它。
          (eikonal.editor.surface::document-surface-click extra 20 20)
          (eikonal.editor.base::delete-window-in-frame frame)
          (setf (getf cl-user::*result* :window-count-after-close)
                (length (eikonal.clim.esa.frame:windows frame)))
          (setf (getf cl-user::*result* :editor-after-close)
                (eq main (eikonal.editor.base::editor-window frame)))
          (setf (getf cl-user::*result* :port-after-close)
                (eikonal.clim:port-keyboard-input-focus port))
          (setf (getf cl-user::*result* :caret-after-close)
                (eikonal.editor.base::caret-shown-p main))
          (setf (getf cl-user::*result* :done) t)))
    (error (condition)
      (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "split-pane-focus probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-split-pane-focus))
       (wait-until (lambda () (or *error* (and *result* (getf *result* :done)))))
       (if *error*
           (check "分窗焦点探针没报错" nil (princ-to-string *error*))
           (let ((result *result*))
             (check "分窗后有两块窗格"
                    (= 2 (getf result :window-count)))
             (check "额外窗格和主窗格不是同一块"
                    (not (getf result :main-is-extra)))
             (check "点击前 editor-window 是主窗格"
                    (getf result :editor-before))
             (check "点额外窗格后 editor-window 换过去"
                    (getf result :editor-after-extra))
             (check "点额外窗格后 main-surface-current-pane 换过去"
                    (getf result :main-current-after-extra))
             (check "点额外窗格后 document-surface-focus-pane 换过去"
                    (getf result :focus-pane-after-extra))
             (check "额外窗格画活动光标"
                    (getf result :caret-extra))
             (check "点击后的 caret 与 hit-test cursor 一致"
                    (getf result :click-cursor-matches-caret))
             (check "旧主窗格不再画活动光标"
                    (not (getf result :caret-old-main)))
             (check "点额外窗格后 port focus 跟着走"
                    (eq (getf result :extra) (getf result :port-after-extra)))
             (check "editor state :cursors 只有 editor 是 active"
                    (eq :editor (getf result :active-cursor-pane))
                    (format nil "active=~s count=~s"
                            (getf result :active-cursor-pane)
                            (getf result :cursor-count)))
             (check "再点旧窗格后 editor-window 翻回去"
                    (getf result :editor-after-main))
             (check "旧窗格重新画活动光标"
                    (getf result :caret-main))
             (check "额外窗格再次变成不活动"
                    (not (getf result :caret-extra-again)))
             (check "再点旧窗格后 port focus 翻回去"
                    (eq (getf result :main) (getf result :port-after-main)))
             (check "C-x o 切到额外窗格"
                    (getf result :other-1))
             (check "C-x o 后 editor-window 是额外窗格"
                    (getf result :editor-other-1))
             (check "再按 C-x o 切回主窗格"
                    (getf result :other-2))
             (check "再按 C-x o 后 editor-window 是主窗格"
                    (getf result :editor-other-2))
             (check "关闭 active pane 后只剩一块"
                    (= 1 (getf result :window-count-after-close)))
             (check "关闭 active pane 后 editor-window 是剩下的那块"
                    (getf result :editor-after-close))
             (check "关闭 active pane 后 port focus 跟着剩下的那块"
                    (eq (getf result :main) (getf result :port-after-close)))
             (check "关闭 active pane 后剩下的那块画活动光标"
                    (getf result :caret-after-close)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ SPLIT-PANE-FOCUS：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ SPLIT-PANE-FOCUS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ SPLIT-PANE-FOCUS-FAILED~%") (uiop:quit 1)))
