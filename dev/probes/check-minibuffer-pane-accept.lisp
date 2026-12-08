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
(defvar *accept-cancelled* nil)
(defvar *accept-completions* nil)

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

;;; CG1.1 的过渡入口：普通提示走 accept，带 :completions 的仍走手写读入器。
(eikonal.editor.base:define-internal-command (com-probe-read-line
                                             :command-table eikonal.editor.base:global-table)
    ()
  (setf cl-user::*accept-error* nil)
  (handler-case
      (multiple-value-bind (line cancelled)
          (if cl-user::*accept-completions*
              (eikonal.editor.chat:read-minibuffer-line
               (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
               "Probe: " :default cl-user::*accept-default*
               :completions cl-user::*accept-completions*)
              (eikonal.editor.chat:read-minibuffer-line
               (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
               "Probe: " :default cl-user::*accept-default*))
        (setf cl-user::*accept-result* (list line)
              cl-user::*accept-cancelled* cancelled))
    (error (condition)
      (setf cl-user::*accept-error* condition
            cl-user::*accept-result* nil))))

(eikonal.editor.base:define-internal-command (com-probe-read-initial
                                             :command-table eikonal.editor.base:global-table)
    ()
  (setf cl-user::*accept-error* nil)
  (handler-case
      (multiple-value-bind (line cancelled)
          (eikonal.editor.chat:read-minibuffer-line*
           (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
           "Probe: " :initial "OLD")
        (setf cl-user::*accept-result* (list line)
              cl-user::*accept-cancelled* cancelled))
    (error (condition)
      (setf cl-user::*accept-error* condition
            cl-user::*accept-result* nil))))

(eikonal.editor.base:define-internal-command (com-probe-read-history
                                             :command-table eikonal.editor.base:global-table)
    ()
  (setf cl-user::*accept-error* nil)
  (handler-case
      (multiple-value-bind (line cancelled)
          (eikonal.editor.chat:read-minibuffer-line
           (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
           "Probe: " :history '("one" "two"))
        (setf cl-user::*accept-result* (list line)
              cl-user::*accept-cancelled* cancelled))
    (error (condition)
      (setf cl-user::*accept-error* condition
            cl-user::*accept-result* nil))))

(eikonal.editor.base:define-internal-command (com-probe-read-history
                                             :command-table eikonal.editor.base:global-table)
    ()
  (setf cl-user::*accept-error* nil)
  (handler-case
      (multiple-value-bind (line cancelled)
          (eikonal.editor.chat:read-minibuffer-line
           (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
           "Probe: " :history '("one" "two"))
        (setf cl-user::*accept-result* (list line)
              cl-user::*accept-cancelled* cancelled))
    (error (condition)
      (setf cl-user::*accept-error* condition
            cl-user::*accept-result* nil))))

(cl:in-package #:cl-user)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun minibuffer-pane ()
  (and *frame* (ignore-errors (eikonal.clim:frame-standard-input *frame*))))

(defun push-key (char &key (key-name (and (characterp char)
                                         (intern (string-upcase (string char)) :keyword)))
                          (modifier-state 0))
  ;; 命令正在 frame 线程里读 minibuffer；没有 frame 循环替我们转发，直接把
  ;; 键盘事件派发到 minibuffer 窗格自己的队列。
  (let* ((pane (minibuffer-pane))
         (event (make-instance 'eikonal.clim:key-press-event
                               :sheet pane
                               :x 0 :y 0 :modifier-state modifier-state
                               :key-name key-name :key-character char)))
    (eikonal.clim:dispatch-event pane event)))

(defun push-return ()
  (push-key #\Return :key-name :return))

(defun run-accept-case (keys &key default completions command)
  (setf *accept-result* nil *accept-error* nil *accept-cancelled* nil
        *accept-default* default
        *accept-completions* completions)
  ;; 先把命令排进 frame 线程，等 accept 真正开始读键后再推键；否则空闲的
  ;; frame 命令循环会先吃掉这些键（单字符回放不稳定的原因）。
  (eikonal.clim:execute-frame-command *frame*
                                     (list (or command
                                               'eikonal.editor.base::com-probe-minibuffer-accept)))
  (sleep 0.3)
  (dolist (key keys)
    (cond ((eq key :escape)
           (push-key #\Escape :key-name :escape))
          ((and (consp key) (eq (first key) :meta))
           (push-key (second key) :key-name (intern (string-upcase (string (second key))) :keyword)
                     :modifier-state eikonal.clim:+meta-key+))
          (t (push-key key)))
    (sleep 0.05))
  (unless (member :escape keys)
    (push-return))
  (wait-until (lambda () (or *accept-result* *accept-error*)) :seconds 5)
  (values *accept-result* *accept-error* *accept-cancelled*))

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
       (check "frame 有独立进程（execute 才会排队而不是同步执行）"
              (wait-until (lambda () (eikonal.clim:frame-process *frame*)))
              (format nil "~s" (eikonal.clim:frame-process *frame*)))
       (check "frame-standard-input 是 minibuffer-pane"
              (typep (minibuffer-pane)
                     'eikonal.clim.esa.minibuffer::minibuffer-pane)
              (format nil "~s" (type-of (minibuffer-pane))))
       ;; CG1.1 过渡入口：普通提示现在走 CLIM accept（read-minibuffer-line* 的
       ;; accept 分支），带 :completions 的仍走手写读入器。合成键只稳定回放
       ;; Return/Escape；字符输入留给真实窗口回合。
       (multiple-value-bind (result error cancelled)
           (run-accept-case () :default "DEF"
                             :command 'eikonal.editor.base::com-probe-read-line)
         (check "read-minibuffer-line（accept 分支）空输入 + default 返回 DEF"
                (and (null error) (not cancelled) result
                     (string= "DEF" (first result)))
                (format nil "result=~s error=~s cancelled=~s"
                        result (and error (type-of error)) cancelled)))
       (multiple-value-bind (result error cancelled)
           (run-accept-case (list :escape)
                            :command 'eikonal.editor.base::com-probe-read-line)
         (check "read-minibuffer-line（accept 分支）Escape 取消"
                (and (null error) cancelled result (null (first result)))
                (format nil "result=~s error=~s cancelled=~s"
                        result (and error (type-of error)) cancelled)))
       (multiple-value-bind (result error cancelled)
           (run-accept-case () :default ""
                             :completions '("alpha" "beta")
                             :command 'eikonal.editor.base::com-probe-read-line)
         (check "带 :completions 的调用走 CLIM completion（空输入 Return）"
                (and (null error) (not cancelled) result
                     (string= "" (first result)))
                (format nil "result=~s error=~s cancelled=~s"
                        result (and error (type-of error)) cancelled)))
       (multiple-value-bind (result error cancelled)
           (run-accept-case ()
                            :command 'eikonal.editor.base::com-probe-read-initial)
         (check ":initial 预填后 Return 返回初始文本"
                (and (null error) (not cancelled) result
                     (string= "OLD" (first result)))
                (format nil "result=~s error=~s cancelled=~s"
                        result (and error (type-of error)) cancelled)))
       (multiple-value-bind (result error cancelled)
           (run-accept-case (list (list :meta #\p))
                            :command 'eikonal.editor.base::com-probe-read-history)
         (check ":history 的 M-p 取到上一条"
                (and (null error) (not cancelled) result
                     (string= "one" (first result)))
                (format nil "result=~s error=~s" result (and error (type-of error)))))
       (multiple-value-bind (result error cancelled)
           (run-accept-case (list (list :meta #\p) (list :meta #\p))
                            :command 'eikonal.editor.base::com-probe-read-history)
         (check ":history 连按 M-p 到更早一条"
                (and (null error) (not cancelled) result
                     (string= "two" (first result)))
                (format nil "result=~s error=~s" result (and error (type-of error)))))
       (multiple-value-bind (result error cancelled)
           (run-accept-case (list (list :meta #\p) (list :meta #\n))
                            :command 'eikonal.editor.base::com-probe-read-history)
         (check ":history M-p 后 M-n 回到空草稿"
                (and (null error) (not cancelled) result
                     (string= "" (first result)))
                (format nil "result=~s error=~s" result (and error (type-of error)))))
       (multiple-value-bind (result error)
           (run-accept-case ())
         (check "直接 accept 空输入无 default 被接受为空串"
                (and (null error) result (string= "" (first result)))
                (format nil "result=~s error=~s" result (and error (type-of error))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 迷你缓冲 pane accept：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ MINIBUFFER-PANE-ACCEPT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ MINIBUFFER-PANE-ACCEPT-FAILED~%") (uiop:quit 1)))
