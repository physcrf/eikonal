;;; C-c C-c 打断正在跑的回合（语言中立那一半 + 按键落在哪条命令上）。
;;;
;;;   sbcl --non-interactive --load check-chat-interrupt.lisp
;;;
;;; 这一份验的是**不开窗**就能验的：
;;;
;;;   1. 后端协议 CHAT-BACKEND-INTERRUPT 默认什么都不做（返回 NIL）；
;;;   2. CHAT-INTERRUPT-TURN 只在会话跑着时打扰后端；后端接了才把「已请求打断」的记号
;;;      立起来，下一个回合开始时清掉；
;;;   3. 底下那行状态：跑着 + 记号 → 「打断中……」，没记号照旧「思考中……」；
;;;   4. C-c C-c 在 global-table / 编辑区 fundamental-table / 输入框 chat-input-table 三处
;;;      都解析到 com-chat-interrupt，M-x 的命令名里有 "Interrupt the running turn"。
;;;
;;; dsh 后端真把回合取消掉那一半（含回合记录与打断说明）在 check-chat-harness.lisp 里。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

;; 这一份会造会话（虽然不登记），把落盘指到临时目录，绝不往用户真实的 ~/.eikonal.d/ 写。
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-chat-interrupt-audit/state/")

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun check-equal (name got expected)
  "比两个值；不一致时把「得到什么、期望什么」都打出来（照 check-extended-command 的做法）。"
  (check name (equal got expected)
         (unless (equal got expected)
           (format nil "得到 ~s，期望 ~s" got expected))))

;;; ---------------------------------------------------------------------------
;;; 1. 一个会记下打断请求的后端
;;; ---------------------------------------------------------------------------

(defclass interrupt-recording-backend (eikonal.chat:chat-backend)
  ((calls :initform 0 :accessor interrupt-backend-calls)
   (answer :initarg :answer :initform t :accessor interrupt-backend-answer)))

(defmethod eikonal.chat:chat-backend-name ((backend interrupt-recording-backend))
  "interrupt-test")

(defmethod eikonal.chat:chat-backend-send ((backend interrupt-recording-backend) session prompt
                                           &key on-message)
  (declare (ignore backend session prompt on-message))
  (list (eikonal.chat:make-chat-message :assistant "答")))

(defmethod eikonal.chat:chat-backend-interrupt ((backend interrupt-recording-backend) session)
  (declare (ignore session))
  (incf (interrupt-backend-calls backend))
  (interrupt-backend-answer backend))

;; 默认的后端协议：不会打断就是什么都不做，返回 NIL。
(check "默认的 CHAT-BACKEND-INTERRUPT 是 NIL（后端没实现就是不会打断）"
       (null (eikonal.chat:chat-backend-interrupt (make-instance 'eikonal.chat:echo-chat-backend)
                                                  nil)))

;; 空闲时：不打扰后端。
(let* ((backend (make-instance 'interrupt-recording-backend))
       (session (eikonal.chat:make-chat-session :backend backend)))
  (check "空闲时 CHAT-INTERRUPT-TURN 给 NIL"
         (null (eikonal.chat:chat-interrupt-turn session)))
  (check "空闲时后端一次都没被叫过" (zerop (interrupt-backend-calls backend))))

;; 跑着时，后端接了：返回 T、记号立起来、状态那行写「打断中……」。
(let* ((backend (make-instance 'interrupt-recording-backend :answer t))
       (session (eikonal.chat:make-chat-session :backend backend)))
  (eikonal.chat:chat-begin-turn session "问")
  (check "跑着时 CHAT-INTERRUPT-TURN 给 T" (eikonal.chat:chat-interrupt-turn session))
  (check "后端被叫了一次" (= 1 (interrupt-backend-calls backend)))
  (check "记号立起来了" (eikonal.chat:chat-session-interrupt-requested-p session))
  (check "跑着 + 记号：状态那行写「打断中……」"
         (let ((text (eikonal.editor.base::chat-status-text session)))
           (and (search "打断中" text) (search "秒" text)))
         (eikonal.editor.base::chat-status-text session))
  ;; 这一回合正常收尾（这个假后端不管打断）；记号留到下一个回合开始时才清。
  (eikonal.chat:chat-finish-turn session "问")
  (check "收尾后记号还在（界面还拿得到）"
         (eikonal.chat:chat-session-interrupt-requested-p session))
  (eikonal.chat:chat-begin-turn session "再问")
  (check "新回合开始记号清掉"
         (null (eikonal.chat:chat-session-interrupt-requested-p session)))
  (check "没记号时状态那行照旧「深度求索中……」"
         (let ((text (eikonal.editor.base::chat-status-text session)))
           (and (search "深度求索中" text) (not (search "打断中" text)))))
  (eikonal.chat:chat-finish-turn session "再问"))

;; 后端不接（返回 NIL）：记号不立，照旧「思考中……」。
(let* ((backend (make-instance 'interrupt-recording-backend :answer nil))
       (session (eikonal.chat:make-chat-session :backend backend)))
  (eikonal.chat:chat-begin-turn session "问")
  (check "后端不接时 CHAT-INTERRUPT-TURN 给 NIL"
         (null (eikonal.chat:chat-interrupt-turn session)))
  (check "后端不接时记号不立"
         (null (eikonal.chat:chat-session-interrupt-requested-p session)))
  (check "后端不接时状态那行照旧「深度求索中……」"
         (let ((text (eikonal.editor.base::chat-status-text session)))
           (and (search "深度求索中" text) (not (search "打断中" text)))))
  (eikonal.chat:chat-finish-turn session "问"))

;;; ---------------------------------------------------------------------------
;;; 2. C-c C-c 落在哪条命令上
;;; ---------------------------------------------------------------------------
;;;
;;; 按命令循环真正的走法查（ESCLADOS 的 FIND-GESTURES-WITH-INHERITANCE 逐级翻
;;; command-table-inherit-from）：编辑区那张表与输入框那张表都要查，光查 global-table
;;; 会漏掉「继承顺序里被别的表抢了先」这种错。

(defun key-event (character modifier)
  (make-instance 'eikonal.clim:key-press-event
                 :sheet nil :x 0 :y 0 :key-name nil
                 :key-character character
                 :modifier-state (eikonal.clim:make-modifier-state modifier)))

(defun resolve-c-c-c-c (table)
  (let ((item (eikonal.esclados.command-processor::find-gestures-with-inheritance
               (list (key-event #\c :control) (key-event #\c :control))
               table)))
    (and item (first (eikonal.clim:command-menu-item-value item)))))

(check-equal "C-c C-c 在 global-table 里解析到 com-chat-interrupt"
             (resolve-c-c-c-c 'eikonal.editor.base::global-table)
             'eikonal.editor.base::com-chat-interrupt)
(check-equal "C-c C-c 在编辑区的 fundamental-table 里解析到 com-chat-interrupt"
             (resolve-c-c-c-c 'eikonal.editor.fundamental-view:fundamental-table)
             'eikonal.editor.base::com-chat-interrupt)
(check-equal "C-c C-c 在输入框的 chat-input-table 里解析到 com-chat-interrupt"
             (resolve-c-c-c-c 'eikonal.editor.base::chat-input-table)
             'eikonal.editor.base::com-chat-interrupt)

(check "M-x 的命令名里有 Interrupt the running turn"
       (and (member "Interrupt the running turn"
                    (eikonal.editor.base::command-line-names-of-table
                     'eikonal.editor.base::global-table)
                    :test #'string=)
            t))
(check "com-chat-interrupt 没有必填参数（M-x 选了名字就直接执行）"
       (null (eikonal.editor.base::command-required-args 'eikonal.editor.base::com-chat-interrupt))
       (format nil "~s" (eikonal.editor.base::command-required-args
                         'eikonal.editor.base::com-chat-interrupt)))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%"
        (- *checks* *failures*) *failures*)
(finish-output)
