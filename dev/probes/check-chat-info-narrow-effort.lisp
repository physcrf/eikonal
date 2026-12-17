;;; check-chat-info-narrow-effort.lisp --- 编辑区展开时 info 条：模型靠左、思考强度靠右。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-chat-info-narrow-effort.lisp
;;;
;;; 用户 2026-12-16 要的排法：唤起编辑面板之后，聊天框下面的 info 左边是模型名、右边
;;; 是思考强度，两者分开；编辑面板收起之后还是原样（目录在左、模型名与思考强度在
;;; 右）。改之前窄条把「模型 · 思考强度 高」整串挤在左边。
;;;
;;; 判据走真的绘制入口 DRAW-CHAT-STATUS-BAR，只把「看得见的宽度」与「落笔」两处换成
;;; 探针自己的记录器：记下每段文字的 (text . x)。窄条（392）时模型名与思考强度必须
;;; 是两段、分开摆，思考强度贴右沿（右侧留白之前）；宽条（900）时仍是老样子一整段
;;; 靠右。
;;; 手动探针，不进 make test。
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

(defclass probe-backend () ())

(eval `(defmethod ,(find-symbol "CHAT-BACKEND-MODEL" :eikonal.chat)
           ((b probe-backend))
         (declare (ignore b))
         "deepseek-chat"))
(eval `(defmethod ,(find-symbol "CHAT-BACKEND-REASONING-EFFORT" :eikonal.chat)
           ((b probe-backend))
         (declare (ignore b))
         "high"))

(defun make-probe-session ()
  "一条真会话（槽都有初值），后端换成只报模型名与思考强度的探针后端。"
  (let ((session (make-instance (find-symbol "CHAT-SESSION" :eikonal.chat))))
    (setf (slot-value session (find-symbol "%BACKEND" :eikonal.chat))
          (make-instance 'probe-backend))
    session))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *out* nil)
(defvar *error* nil)

(defun wait-until (predicate &key (seconds 60))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-probe-chat-info-narrow :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (frame-chat-info frame))
             (pad (ui-status-bar-side-pad))
             (gap (ui-status-bar-gap))
             (text-x (+ pad (ui-status-bar-icon-size) gap))
             (session (cl-user::make-probe-session))
             (old-session (frame-chat-session frame))
             (old-width (symbol-function 'status-bar-visible-width))
             (old-draw (symbol-function 'draw-status-bar-text))
             (recorded '()))
        (labels ((shot (width)
                   (setf recorded '())
                   (setf (symbol-function 'status-bar-visible-width)
                         (lambda (p) (declare (ignore p)) width))
                   (setf (symbol-function 'draw-status-bar-text)
                         (lambda (p text x y ink &key (align-x :left))
                           (declare (ignore p y ink align-x))
                           (push (cons text x) recorded)))
                   (setf (frame-chat-session frame) session)
                   (unwind-protect (draw-chat-status-bar frame pane)
                     (setf (frame-chat-session frame) old-session
                           (symbol-function 'status-bar-visible-width) old-width
                           (symbol-function 'draw-status-bar-text) old-draw))
                   (nreverse recorded)))
          (let* ((effort-text "思考强度 高")
                 (model "deepseek-chat")
                 (combined (format nil "~a · ~a" model effort-text))
                 (narrow (shot 392))
                 (wide (shot 900))
                 (effort-width (status-bar-text-width pane effort-text))
                 (model-width (status-bar-text-width pane model))
                 (combined-width (status-bar-text-width pane combined))
                 (narrow-model (find model narrow :key #'car :test #'string=))
                 (narrow-effort (find effort-text narrow :key #'car :test #'string=))
                 (wide-combined (find combined wide :key #'car :test #'string=)))
            (setf cl-user::*out*
                  (list :pane (and pane (class-name (class-of pane)))
                        :pad pad :gap gap :text-x text-x
                        :narrow narrow :wide wide
                        :model-width model-width
                        :effort-width effort-width
                        :combined-width combined-width)))))
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "chat info narrow probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-chat-info-narrow))
       (wait-until (lambda () (or *out* *error*)) :seconds 120)
       (check "info 条排版探测无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (let* ((narrow (getf *out* :narrow))
              (wide (getf *out* :wide))
              (text-x (getf *out* :text-x))
              (pad (getf *out* :pad))
              (gap (getf *out* :gap))
              (model-width (getf *out* :model-width))
              (effort-width (getf *out* :effort-width))
              (combined-width (getf *out* :combined-width))
              (combined "deepseek-chat · 思考强度 高")
              (narrow-texts (mapcar #'car narrow))
              (narrow-model (find "deepseek-chat" narrow :key #'car :test #'string=))
              (narrow-effort (find "思考强度 高" narrow :key #'car :test #'string=))
              (wide-combined (find combined wide :key #'car :test #'string=)))
         (format t "~&@@@ 参考：窄条 ~s~%@@@ 参考：宽条 ~s~%" narrow wide)
         (check "窄条：模型名与思考强度是两段、分开画"
                (and narrow-model narrow-effort
                     (not (find combined narrow-texts :test #'string=)))
                (format nil "narrow=~s" narrow-texts))
         (check "窄条：模型名靠左（左边距/图标/间距之后）"
                (and narrow-model (= (cdr narrow-model) text-x))
                (format nil "model-x=~a text-x=~a"
                        (and narrow-model (cdr narrow-model)) text-x))
         (check "窄条：思考强度贴右沿（右侧留白之前）"
                (and narrow-effort
                     (= (cdr narrow-effort) (- 392 pad effort-width)))
                (format nil "effort-x=~a want=~a"
                        (and narrow-effort (cdr narrow-effort))
                        (- 392 pad effort-width)))
         (check "窄条：模型名与思考强度之间留得开（不挤在一起）"
                (and narrow-model narrow-effort
                     (>= (- (cdr narrow-effort) text-x gap) model-width))
                (format nil "model-width=~a effort-x=~a gap=~a"
                        model-width (and narrow-effort (cdr narrow-effort)) gap))
         (check "宽条（编辑面板收起）：仍是「模型 · 思考强度」一整段靠右"
                (and wide-combined
                     (= (cdr wide-combined) (- 900 pad combined-width)))
                (format nil "wide=~s" (mapcar #'car wide)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 聊天 info 条窄排探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
