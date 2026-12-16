;;; check-command-argument-prompt.lisp --- NY1.3: M-x 参数从 chooser 取。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-command-argument-prompt.lisp
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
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

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *state* nil)
(defvar *arg-seen* :unset)

(defun call-on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame *frame* thunk :seconds 60))

(defun key-event (key-name &optional character)
  (make-instance 'eikonal.clim:key-press-event
                 :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                 :x 0 :y 0 :modifier-state 0
                 :key-name key-name :key-character character))

(defun press (state key-name &optional character)
  (eikonal.editor.base::chooser-pane-key-press state (key-event key-name character)))

(defun current-chooser-state ()
  (call-on-frame
   (lambda ()
     (let (found)
       (labels ((walk (sheet)
                  (when (typep sheet 'eikonal.editor.base::chooser-pane)
                    (setf found
                          (eikonal.editor.base::chooser-pane-state sheet)))
                  (dolist (child (ignore-errors
                                  (eikonal.clim:sheet-children sheet)))
                    (walk child))))
         (walk (eikonal.clim:frame-top-level-sheet *frame*)))
       found))))

(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-probe-two-args :command-table global-table)
    ((first '(member :a :b) :prompt "First")
     (second '(member :x :y) :prompt "Second"))
  (setf cl-user::*arg-seen* (list first second)))

(cl:in-package #:cl-user)

(defun start-frame ()
  (setf *process*
        (eikonal.clim.sys:make-process
         (lambda ()
           (setf *frame* (eikonal.editor.api:make-editor-frame))
           (eikonal.clim:run-frame-top-level *frame*))
         :name "command argument prompt probe"))
  (and (wait-until (lambda () (and *frame*
                                   (eikonal.editor.api:editor-window *frame*))))
       (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))

(unwind-protect
     (progn
       (check "offline editor frame 起来" (start-frame))
       (when *frame*
         (check "两个 member 参数都可 prompt"
                (eikonal.editor.base::command-argument-promptable-p
                 'eikonal.editor.base::com-probe-two-args))
         (check "字符串参数仍回落到原读法"
                (not (eikonal.editor.base::command-argument-promptable-p
                      'eikonal.editor.base::com-find-file)))
         ;; 第一个参数开 chooser；Enter 后自动开第二个。
         (setf *arg-seen* :unset)
         (setf *state*
               (call-on-frame
                (lambda ()
                  (eikonal.editor.base::start-command-argument-prompt
                   'eikonal.editor.base::com-probe-two-args *frame*))))
         (check "第一个参数 prompt 打开"
                (and *state*
                     (eikonal.editor.base:prompt-session-p
                      (eikonal.editor.base::chooser-pane-state-session *state*))))
         (check "第一个 source 是 First"
                (string= "FIRST"
                         (eikonal.editor.base:prompt-source-name
                          (first
                           (eikonal.editor.base:prompt-session-sources
                            (eikonal.editor.base::chooser-pane-state-session
                             *state*))))))
         (call-on-frame (lambda () (press *state* :return #\Return)))
         (setf *state* (current-chooser-state))
         (check "第二个参数 prompt 自动打开"
                (and *state*
                     (string= "SECOND"
                              (eikonal.editor.base:prompt-source-name
                               (first
                                (eikonal.editor.base:prompt-session-sources
                                 (eikonal.editor.base::chooser-pane-state-session
                                  *state*)))))))
         ;; 选第二个成员 :y（默认是 :x，向下移动一格）。
         (call-on-frame (lambda () (press *state* :down)))
         (call-on-frame (lambda () (press *state* :return #\Return)))
         (check "两个参数读完后执行命令"
                (equal '(:a :y) *arg-seen*))
         (check "执行后 overlay 关闭"
                (null (eikonal.editor.base::overlay-z-order *frame*)))
         ;; 取消第一个参数不会执行。
         (setf *arg-seen* :unset)
         (setf *state*
               (call-on-frame
                (lambda ()
                  (eikonal.editor.base::start-command-argument-prompt
                   'eikonal.editor.base::com-probe-two-args *frame*))))
         (call-on-frame (lambda () (press *state* :escape)))
         (check "取消参数不执行"
                (and (eq :unset *arg-seen*)
                     (null (eikonal.editor.base::overlay-z-order *frame*))))
         ;; 走真正的 M-x 分支：provider 返回命令后应进入 prompt-session 参数链。
         (setf *arg-seen* :unset)
         (call-on-frame
          (lambda ()
            (let ((eikonal.editor.base::*extended-command-provider*
                    (lambda (frame table pane)
                      (declare (ignore frame table pane))
                      (values 'eikonal.editor.base::com-probe-two-args
                              "probe"))))
              (eikonal.clim:execute-frame-command
               *frame*
               '(eikonal.editor.base::com-execute-extended-command)))))
         (setf *state* (current-chooser-state))
         (check "M-x 选完命令后进入参数 chooser"
                (and *state*
                     (string= "FIRST"
                              (eikonal.editor.base:prompt-source-name
                               (first
                                (eikonal.editor.base:prompt-session-sources
                                 (eikonal.editor.base::chooser-pane-state-session
                                  *state*)))))))
         (call-on-frame (lambda () (press *state* :return #\Return)))
         (setf *state* (current-chooser-state))
         (call-on-frame (lambda () (press *state* :down)))
         (call-on-frame (lambda () (press *state* :return #\Return)))
         (check "M-x 参数链执行命令"
                (equal '(:a :y) *arg-seen*))))
  (when *frame* (ignore-errors (eikonal.clim:frame-exit *frame*)))
  (when *process* (ignore-errors (eikonal.clim.sys::destroy-process *process*))))

(format t "~&@@@ 检查：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
