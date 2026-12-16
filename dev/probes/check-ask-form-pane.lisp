;;; check-ask-form-pane.lisp --- FM3 F3.2/F3.3/F3.4：自绘 ASK-PANE 的布局与输入。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-ask-form-pane.lisp
;;;
;;; 真离屏 frame + SDL 文本输入：
;;;   * 三字段垂直排列、按钮几何；
;;;   * Tab/Shift-Tab 切字段、:TEXTINPUT 进当前字段；
;;;   * 点击字段/OK 按钮（合成 pointer 事件）；
;;;   * Enter 提交、Esc 取消、校验失败留在表单并聚焦第一个错误字段。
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
  (finish-output)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *state* nil)
(defvar *callback* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 1000))
        until (funcall predicate)
        do (sleep 0.001))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(defun %probe-open-form (fields &key enforce-validation)
  (setf cl-user::*callback* nil cl-user::*error* nil)
  (handler-case
      (setf cl-user::*state*
            (ask-pane fields
                      :enforce-validation enforce-validation
                      :callback (lambda (result cancelled invalid)
                                  (setf cl-user::*callback*
                                        (list result cancelled invalid)))))
    (error (condition) (setf cl-user::*error* condition))))

(define-internal-command (com-probe-form-open :command-table global-table) ()
  (%probe-open-form
   (list (list :name :name :prompt "Name: " :type 'string :default "pane")
         (list :name :count :prompt "Count: " :type 'integer)
         (list :name :note :prompt "Note: " :type 'string))
   :enforce-validation nil))

(define-internal-command (com-probe-form-open-invalid :command-table global-table) ()
  (%probe-open-form
   (list (list :name :even :prompt "Even: " :type 'integer :default 7
               :validate #'evenp))
   :enforce-validation t))

(cl:in-package #:cl-user)

(defun form ()
  (eikonal.editor.base::ask-pane-state-form *state*))

(defun form-index ()
  (eikonal.editor.base:ask-form-index (form)))

(defun form-value (index)
  (eikonal.editor.base:ask-field-current-value
   (eikonal.editor.base:ask-form-field (form) index)))

(defun push-pointer (pane x y)
  "X/Y are pane-local; the event stores native coords and untransforms them."
  (multiple-value-bind (native-x native-y)
      (eikonal.clim:transform-position
       (eikonal.clim:sheet-native-transformation pane) x y)
    (eikonal.editor.base::ask-pane-pointer-press
     *state*
     (make-instance 'eikonal.clim:pointer-button-press-event
                    :sheet pane :x native-x :y native-y
                    :button 1 :modifier-state 0))))

(defun probe-mirror ()
  (or (eikonal.clim:sheet-direct-mirror
       (eikonal.clim:frame-top-level-sheet *frame*))
      (eikonal.clim:sheet-mirrored-ancestor
       (eikonal.clim:frame-top-level-sheet *frame*))))

(defun sdl-input-function (name)
  (or (eikonal.editor.platform::%sdl-backend-function name (probe-mirror))
      (error "This image has no SDL input backend for ~a." name)))

(defun push-key-token (token)
  (multiple-value-bind (scancode mask)
      (eikonal.editor.platform::platform-parse-key-token token)
    (funcall (sdl-input-function "PUSH-KEY-EVENT") (probe-mirror)
             scancode :modifier mask)))

(defun push-text-token (text)
  (funcall (sdl-input-function "PUSH-TEXT-EVENT") (probe-mirror) text))

(defun press-enter ()
  (eikonal.editor.base::ask-pane-key-press
   *state*
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.editor.base::ask-pane-state-pane *state*)
                  :key-name :return :key-character #\Return :modifier-state 0)))

(defun press-key (name &key character (modifier-state 0))
  (eikonal.editor.base::ask-pane-key-press
   *state*
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.editor.base::ask-pane-state-pane *state*)
                  :key-name name :key-character character
                  :modifier-state modifier-state)))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "ask form pane probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       ;; 1. 打开三字段表单
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-form-open))
       (wait-until (lambda () (or *state* *error*)))
       (check "表单打开" (and *state* (null *error*))
              (and *error* (princ-to-string *error*)))
       (when *state*
         (let* ((pane (eikonal.editor.base::ask-pane-state-pane *state*))
                (rows (eikonal.editor.base::ask-pane-field-rows pane))
                (buttons (eikonal.editor.base::ask-pane-button-rects pane)))
           (check "三个字段各一行、y 递增"
                  (and (= 3 (length rows))
                       (apply #'< (mapcar #'third rows)))
                  (format nil "~s" rows))
           (check "OK/Cancel 两个按钮"
                  (= 2 (length buttons)))
           ;; 2. Tab 切字段 + 文本输入
           (push-key-token "tab")
           (sleep 0.2)
           (check "Tab 到第二个字段"
                  (wait-until (lambda () (= 1 (form-index))))
                  (format nil "index=~d" (form-index)))
           (push-text-token "42")
           (sleep 0.2)
           (check "TEXTINPUT 进入 count 字段"
                  (wait-until (lambda () (equal "42" (form-value 1))) :seconds 3)
                  (format nil "value=~s" (form-value 1)))
           (push-key-token "tab")
           (sleep 0.15)
           (check "Tab 到第三个字段"
                  (wait-until (lambda () (= 2 (form-index))))
                  (format nil "index=~d" (form-index)))
           (push-text-token "hi")
           (sleep 0.2)
           (check "TEXTINPUT 进入 note 字段"
                  (wait-until (lambda () (equal "hi" (form-value 2))) :seconds 3)
                  (format nil "value=~s" (form-value 2)))
           ;; 3. 点击第一个字段 → 焦点回 0
           (let ((row (first rows)))
             (push-pointer pane (+ (second row) 20) (+ (third row) 10)))
           (check "点击字段行切换焦点"
                  (wait-until (lambda () (= 0 (form-index))))
                  (format nil "index=~d" (form-index)))
           ;; 4. Shift-Tab（X11 的 ISO_Left_Tab）到上一个 → 从 0 不动
           (press-key :iso-left-tab :character #\Tab
                      :modifier-state eikonal.clim:+shift-key+)
           (check "首字段 Shift-Tab 不动"
                  (eql 0 (form-index)))
           ;; 5. 点击 OK 提交
           (let ((ok (first buttons)))
             (push-pointer pane
                           (round (/ (+ (second ok) (fourth ok)) 2))
                           (round (/ (+ (third ok) (fifth ok)) 2))))
           (check "点击 OK 提交"
                  (wait-until (lambda () (eikonal.editor.base:ask-pane-done-p *state*)))
                  (format nil "done=~s" (eikonal.editor.base:ask-pane-done-p *state*)))
           (check "提交结果是 name/count/note"
                  (let ((result (eikonal.editor.base:ask-pane-result *state*)))
                    (and (equal "pane" (cdr (assoc :name result)))
                         (= 42 (cdr (assoc :count result)))
                         (equal "hi" (cdr (assoc :note result)))))
                  (format nil "~s" (eikonal.editor.base:ask-pane-result *state*)))
           (check "回调收到同一结果"
                  (and *callback*
                       (equal (eikonal.editor.base:ask-pane-result *state*)
                              (first *callback*))))))
       ;; 6. 无效表单：Enter 提交留在表单、聚焦错误字段；Esc 取消
       (setf *state* nil *error* nil *callback* nil)
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-form-open-invalid))
       (wait-until (lambda () (or *state* *error*)))
       (when *state*
         (setf (eikonal.editor.base:ask-form-index (form)) 0)
         (press-enter)
         (sleep 0.1)
         (check "校验失败时 Enter 不提交"
                (not (eikonal.editor.base:ask-pane-done-p *state*)))
         (check "校验失败标记 :even"
                (member :even (eikonal.editor.base:ask-form-invalid (form)))
                (format nil "~s" (eikonal.editor.base:ask-form-invalid (form))))
         (push-key-token "escape")
         (sleep 0.2)
         (check "Esc 取消"
                (wait-until (lambda () (and (eikonal.editor.base:ask-pane-done-p *state*)
                                            (eikonal.editor.base:ask-pane-cancelled *state*))))
                (format nil "done=~s cancelled=~s"
                        (eikonal.editor.base:ask-pane-done-p *state*)
                        (eikonal.editor.base:ask-pane-cancelled *state*)))
         (check "取消后回调收到 cancelled=T"
                (and *callback* (second *callback*))))
       (check "探针没有 *error*" (null *error*)
              (and *error* (princ-to-string *error*))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ ASK-FORM-PANE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ ASK-FORM-PANE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ ASK-FORM-PANE-FAILED~%") (uiop:quit 1)))
