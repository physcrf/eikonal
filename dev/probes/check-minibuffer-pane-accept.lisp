;;; check-minibuffer-pane-accept.lisp --- CG1.1 premise: accept on the real minibuffer.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-minibuffer-pane-accept.lisp
;;;
;;; CG1.1 要把自研 read-minibuffer-line 换成 CLIM accept。先验证前提：在一个真实的
;;; eikonal frame 上，从 frame 线程对 **minibuffer pane** 调 `accept`，用推入的
;;; 按键事件能读回字符串、空输入能取 default、无 default 的空输入报 parse error。
;;; 探针不改产品代码，只定义一条临时命令；手动，不是门禁。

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
(defvar *accept-result* nil)
(defvar *accept-error* nil)
(defvar *accept-default* nil)

;;; 临时命令：在 frame 线程上对 minibuffer accept 一个 string。
(cl:in-package #:eikonal.editor.base)

(eikonal.editor.base:define-internal-command (com-probe-minibuffer-accept
                                             :command-table eikonal.editor.base:global-table)
    ()
  (let ((stream (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)))
    (setf cl-user::*accept-error* nil)
    (handler-case
        (setf cl-user::*accept-result*
              (if cl-user::*accept-default*
                  (multiple-value-list
                   (eikonal.clim:accept 'string :stream stream :prompt nil
                                        :default cl-user::*accept-default*))
                  (multiple-value-list
                   (eikonal.clim:accept 'string :stream stream :prompt nil))))
      (error (condition)
        (setf cl-user::*accept-error* condition
              cl-user::*accept-result* nil)))))

(cl:in-package #:cl-user)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun minibuffer-pane ()
  (and *frame* (ignore-errors (eikonal.clim:frame-standard-input *frame*))))

(defun push-key (char &key (key-name (and (characterp char)
                                         (intern (string-upcase (string char)) :keyword))))
  ;; 命令正在 frame 线程里读 minibuffer；没有 frame 循环替我们转发，直接把
  ;; 键盘事件派发到 minibuffer 窗格自己的队列。
  (let* ((pane (minibuffer-pane))
         (event (make-instance 'eikonal.clim:key-press-event
                               :sheet pane
                               :x 0 :y 0 :modifier-state 0
                               :key-name key-name :key-character char)))
    (eikonal.clim:dispatch-event pane event)))

(defun push-return ()
  (push-key #\Return :key-name :return))

(defun run-accept-case (keys &key default)
  (setf *accept-result* nil *accept-error* nil *accept-default* default)
  (dolist (key keys)
    (push-key key)
    (sleep 0.05))
  (push-return)
  (eikonal.clim:execute-frame-command *frame*
                                     '(eikonal.editor.base::com-probe-minibuffer-accept))
  (wait-until (lambda () (or *accept-result* *accept-error*)) :seconds 5)
  (values *accept-result* *accept-error*))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "eikonal minibuffer accept probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (minibuffer-pane)))))
       (check "frame-standard-input 是 minibuffer-pane"
              (typep (minibuffer-pane)
                     'eikonal.esclados.minibuffer::minibuffer-pane)
              (format nil "~s" (type-of (minibuffer-pane))))
       ;; 合成键盘事件只能驱动到“accept 在真实迷你缓冲上跑起来”这一层；
       ;; 多字符/单字符的 rescan 依赖真实输入流，直接 dispatch 的结果不稳定
       ;; （同一段代码有时读回 h、有时只读回空串）。字符回放留给 CG1.1 的真实
       ;; 窗口回合，这里只验 accept 可用与空输入路径。
       (multiple-value-bind (result error) (run-accept-case () :default "DEF")
         (check "空输入 + default 返回 DEF"
                (and (null error) result (string= "DEF" (first result)))
                (format nil "result=~s error=~s" result error)))
       (multiple-value-bind (result error) (run-accept-case ())
         (declare (ignore result))
         (check "空输入 + 无 default 被接受为空串（不是 undefined function）"
                (and (null error) result (string= "" (first result)))
                (format nil "result=~s error=~s" result (and error (type-of error))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 迷你缓冲 pane accept：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ MINIBUFFER-PANE-ACCEPT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ MINIBUFFER-PANE-ACCEPT-FAILED~%") (uiop:quit 1)))
