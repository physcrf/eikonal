;;; check-isearch-focus.lisp --- FM1.4：I-search 的 :isearch binding + preview cursor。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-isearch-focus.lisp
;;;
;;; 用合成 SDL 键真的跑 C-s "beta" RET / C-s "zzz" ESC，验：
;;;   * 搜索中 current-binding 是 :isearch，port focus 在搜索窗格；
;;;   * 接受后 cursor transaction commit，caret 停在 beta 起点；
;;;   * 取消后 rollback，caret 回 origin；
;;;   * 两次都关闭 binding、恢复 port focus。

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
(defvar *setup* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun search-if-alpha (text)
  (loop for index below (length text)
        when (alpha-char-p (char text index)) return index))

(defun push-key (key-name &key character (modifier-state 0))
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                  :x 0 :y 0 :modifier-state modifier-state
                  :key-name key-name :key-character character)))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-isearch-setup :command-table global-table) ()
  (setf cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (focus-target-caret-pane
                    (eikonal.editor.surface:focus-target frame))))
        (set-editor-visible frame t :refresh-panes nil)
        (eikonal.clim:layout-frame frame 1120 910)
        (relayout-frame frame)
        (eikonal.editor.surface:focus-frame-on frame :editor)
        (let* ((pane (or (focus-target-caret-pane
                          (eikonal.editor.surface:focus-target frame))
                         pane))
               (session (eikonal.editor.surface:document-surface-session pane))
               (buffer (buffer-of-pane pane)))
          (eikonal.base:session-set-caret
           session
           (eikonal.buffer:document-line-column-position buffer 0 0))
          (setf cl-user::*setup*
                (list :pane pane :session session :buffer buffer
                      :text (base:buffer-text buffer)))
          t))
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
              :name "isearch-focus probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-isearch-setup))
       (wait-until (lambda () (or *setup* *error*)))
       (if *error*
           (check "isearch 前置设置没报错" nil (princ-to-string *error*))
           (let* ((pane (getf *setup* :pane))
                  (port (eikonal.clim:port *frame*))
                  (before (eikonal.clim:port-keyboard-input-focus port)))
             ;; 用真实按键把文本打进编辑区（每次 self-insert 是一个 document 命令）。
             (dolist (char (coerce "alpha beta gamma" 'list))
               (push-key (if (char= char #\Space)
                             :space
                             (intern (string-upcase (string char)) :keyword))
                         :character char)
               (sleep 0.02))
             (push-key :a :character #\a
                       :modifier-state (eikonal.clim:make-modifier-state :control))
             (sleep 0.2)
             (let* ((text (eikonal.base:buffer-text (getf *setup* :buffer)))
                    (start (search "bet" text))
                    (query "bet"))
               (check "缓冲区文本已输入"
                      (string= "alpha beta gamma" text) (format nil "~s" text))
               (check "查询起点是 6" (= 6 start))
               ;; 接受路径：C-s beta RET。
               (eikonal.clim:execute-frame-command
                *frame* '(eikonal.editor.base::com-isearch-forward))
               (check "进入 isearch 后 binding 存在"
                      (wait-until
                       (lambda ()
                         (let* ((focus (gethash *frame*
                                                eikonal.editor.base::*isearch-focuses*))
                                (binding (and focus
                                              (eikonal.focus:current-binding focus))))
                           (and binding
                                (eq :isearch (eikonal.focus:binding-kind binding)))))))
               (let* ((focus (gethash *frame* eikonal.editor.base::*isearch-focuses*))
                      (binding (and focus (eikonal.focus:current-binding focus))))
                 (check "isearch binding 是 :isearch"
                        (eq :isearch (and binding (eikonal.focus:binding-kind binding))))
                 (check "isearch 打开时 port focus 在搜索窗格"
                        (eq pane (eikonal.clim:port-keyboard-input-focus port)))
                 (check "isearch binding 的 cursor 就是 session cursor"
                        (eikonal.focus:cursor-id
                         (eikonal.focus:binding-cursor binding))
                        (eikonal.focus:cursor-id
                         (eikonal.base:session-focus-cursor
                          (eikonal.editor.surface:document-surface-session
                           (getf *setup* :pane))))))
               (dolist (char (coerce query 'list))
                 (push-key (intern (string-upcase (string char)) :keyword)
                           :character char)
                 (sleep 0.03))
               (check "binding 里 query 是 \"bet\""
                      (wait-until
                       (lambda ()
                         (let ((focus (gethash *frame*
                                               eikonal.editor.base::*isearch-focuses*)))
                           (and focus
                                (equal "bet"
                                       (eikonal.editor.base::isearch-focus-query
                                        focus)))))))
               (check "binding last-match 指向 beta 偏移 6"
                      (let ((focus (gethash *frame*
                                            eikonal.editor.base::*isearch-focuses*)))
                        (eql 6 (eikonal.editor.base::isearch-focus-last-match
                                focus))))
               (push-key :return :character #\Return)
               (check "接受后 isearch binding 关闭"
                      (wait-until
                       (lambda ()
                         (null (gethash *frame* eikonal.editor.base::*isearch-focuses*)))))
               (let ((caret (eikonal.editor.surface:document-surface-caret
                             (getf *setup* :pane)))
                     (expected (eikonal.buffer:document-line-column-position
                                (getf *setup* :buffer) 0 start)))
                 (check "接受后 caret 停在 beta 起点"
                        (eikonal.document:position= caret expected)
                        (format nil "caret=~s expected=~s" caret expected)))
               (check "接受后 port focus 恢复"
                      (eq before (eikonal.clim:port-keyboard-input-focus port)))
               ;; 取消路径：回到 origin，C-s zzz ESC 回 origin。
               (eikonal.base:session-set-caret
                (getf *setup* :session)
                (eikonal.buffer:document-line-column-position (getf *setup* :buffer) 0 0))
               (eikonal.clim:execute-frame-command
                *frame* '(eikonal.editor.base::com-isearch-forward))
               (wait-until
                (lambda () (gethash *frame* eikonal.editor.base::*isearch-focuses*)))
               (dolist (char '(#\z #\z #\z))
                 (push-key (intern (string-upcase (string char)) :keyword)
                           :character char)
                 (sleep 0.03))
               (push-key :escape)
               (check "取消后 isearch binding 关闭"
                      (wait-until
                       (lambda ()
                         (null (gethash *frame* eikonal.editor.base::*isearch-focuses*)))))
               (check "取消后 caret 回 origin"
                      (let ((caret (eikonal.editor.surface:document-surface-caret
                                    (getf *setup* :pane)))
                            (expected (eikonal.buffer:document-line-column-position
                                       (getf *setup* :buffer) 0 0)))
                        (eikonal.document:position= caret expected)))
               ;; FM1.7.5：确定性键序列 fuzz —— 读循环不该丢键/卡死/漏恢复焦点。
               (eikonal.base:session-set-caret
                (getf *setup* :session)
                (eikonal.buffer:document-line-column-position (getf *setup* :buffer) 0 0))
               (eikonal.clim:execute-frame-command
                *frame* '(eikonal.editor.base::com-isearch-forward))
               (check "fuzz：isearch 重新打开"
                      (wait-until
                       (lambda ()
                         (gethash *frame* eikonal.editor.base::*isearch-focuses*))))
               (dolist (key (list (list :a #\a) (list :b #\b) (list :backspace nil)
                                  (list :space #\Space) (list :a #\a)
                                  (list :backspace nil) (list :t #\t)
                                  (list :a #\a) (list :backspace nil)
                                  (list :e #\e) (list :t #\t) (list :a #\a)))
                 (destructuring-bind (key-name character) key
                   (if character
                       (push-key key-name :character character)
                       (push-key key-name))
                   (sleep 0.02)))
               (push-key :escape)
               (check "fuzz 后 isearch binding 关闭"
                      (wait-until
                       (lambda ()
                         (null (gethash *frame* eikonal.editor.base::*isearch-focuses*)))))
               (check "fuzz 后 port focus 恢复"
                      (eq before (eikonal.clim:port-keyboard-input-focus port)))
               (check "fuzz 后探针没有 *error*" (null *error*)
                      (and *error* (princ-to-string *error*))))))
       (check "isearch 探针没有 *error*" (null *error*)
              (and *error* (princ-to-string *error*))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ ISEARCH-FOCUS：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ ISEARCH-FOCUS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ ISEARCH-FOCUS-FAILED~%") (uiop:quit 1)))
