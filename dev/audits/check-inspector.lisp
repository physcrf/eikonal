;;; 审计：RP1 A2 的 inspect 面——buffer / decoration / chat message / 普通值。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-inspector.lisp
;;;
;;; 两段：
;;;   1. 数据段（无 frame）：INSPECT-OBJECT 的形状与槽；读不到的可选状态不报错。
;;;   2. 接线段（离屏 eikonal frame）：平台查询 :inspect 分派、frame 局部标记、
;;;      没有聊天会话时的明确错误。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.api" :silent t))

(defun inspect-row (object &key path)
  (eikonal.editor.base::inspect-object object :path path))

(defun slot-value-of (row name)
  (let ((entry (find name (getf row :slots)
                     :key (lambda (item) (getf item :name))
                     :test #'string=)))
    (and entry (getf entry :value))))

(defun frame-local-p (op)
  (eikonal.editor.base::platform-frame-local-op-p op))

;;; ---------------------------------------------------------------------------
;;; 1. 数据段
;;; ---------------------------------------------------------------------------

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (setf (eikonal.base:buffer-name buffer) "inspect-probe")
  (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer) "alpha")
  (eikonal.base:add-decoration buffer 0 0 0 3 (list :face :bold :tag :probe))
  (let ((row (inspect-row buffer :path "buffer:inspect-probe")))
    (check "buffer：类型与 path"
           (and (string= "buffer" (getf row :type))
                (string= "buffer:inspect-probe" (getf row :path))))
    (check "buffer：名字 / 行数 / 点"
           (and (search "inspect-probe" (slot-value-of row "name"))
                (equal 1 (slot-value-of row "lines"))
                (equal 5 (slot-value-of row "point"))))
    (check "buffer：decoration 进 elements"
           (let ((elements (getf row :elements)))
             (and (= 1 (length elements))
                  (equal 0 (getf (first elements) :line))
                  (equal 0 (getf (first elements) :column))
                  (equal 3 (getf (first elements) :end-column))
                  (search ":TAG :PROBE" (getf (first elements) :attributes))))))
  (let* ((decoration (first (eikonal.base:buffer-decorations buffer)))
         (row (inspect-row decoration :path "decoration:0")))
    (check "decoration：类型与 attributes"
           (and (string= "decoration" (getf row :type))
                (string= "decoration:0" (getf row :path))
                (search ":FACE :BOLD" (getf (first (getf row :elements)) :attributes))))))

(let* ((message (eikonal.chat:make-chat-message :assistant "hello inspector"))
       (row (inspect-row message :path "message:0")))
  (check "chat message：类型 / role / text"
         (and (string= "chat-message" (getf row :type))
              (search ":ASSISTANT" (slot-value-of row "role"))
              (search "hello inspector" (slot-value-of row "text")))))

(let ((row (inspect-row (vector 1 2 3) :path "vector")))
  (check "vector：elements 有界"
         (and (= 3 (length (getf row :elements)))
              (equal 1 (getf (second (getf row :elements)) :index)))))

(let ((row (inspect-row 'car :path "symbol:car")))
  (check "symbol：不因没有槽而报错"
         (and (string= "symbol" (getf row :type))
              (null (getf row :slots)))))

(check "读取失败不炸：hash-table 仍是合法 inspect"
       (let ((row (inspect-row (make-hash-table))))
         (string= "hash-table" (getf row :type))))

;;; ---------------------------------------------------------------------------
;;; 1b. 人的 *Inspector* 渲染与目标解析（无窗口）
;;; ---------------------------------------------------------------------------

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (setf (eikonal.base:buffer-name buffer) "inspector-ui-probe")
  (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer) "alpha")
  (eikonal.base:add-decoration buffer 0 0 0 3 (list :face :bold))
  (let ((text (eikonal.editor.base::format-inspect-text buffer :path "ui")))
    (check "inspector 文本：type/slots/elements"
           (and (search "type: buffer" text)
                (search "slots:" text)
                (search "name" text)
                (search "elements:" text)
                (search "0:0-0:3" text))))
  (check "inspect-target-at-point 在没有装饰的位置回落到 buffer"
         (eq buffer (eikonal.editor.base::inspect-target-at-point buffer))))

(let ((decoration (eikonal.base:make-decoration 1 2 3 4 '(:face :bold))))
  (check "decoration-covering-p 半开区间"
         (and (eikonal.editor.base::decoration-covering-p decoration 1 2)
              (eikonal.editor.base::decoration-covering-p decoration 2 0)
              (eikonal.editor.base::decoration-covering-p decoration 3 3)
              (not (eikonal.editor.base::decoration-covering-p decoration 1 1))
              (not (eikonal.editor.base::decoration-covering-p decoration 3 4)))))

(check "inspector 渲染 vector 的 elements"
       (search "[0] 1"
               (eikonal.editor.base::format-inspect-text (vector 1 2 3))))

(check "没有 frame 时 node 目标解析返回 NIL"
       (null (eikonal.editor.base::node-at-point-object nil)))

(check "没有 frame 时 presentation 目标为 NIL"
       (null (eikonal.editor.base::presentation-object-at-point nil)))

(check "chat message node 的 presentation 目标是那条消息"
       (let* ((message (eikonal.chat:make-chat-message :assistant "presented"))
              (node (eikonal.chat:make-message-node message)))
         (eq message (eikonal.editor.base::presentation-object-of-node node))))

(dolist (name '("lisp-inspect" "lisp-inspect-buffer" "lisp-inspect-quit"))
  (check (format nil "命令 ~a 注册为用户命令" name)
         (let ((row (eikonal.api:platform-command name)))
           (and row (string= name (getf row :name))))))

;;; ---------------------------------------------------------------------------
;;; 2. 接线段（离屏 frame）
;;; ---------------------------------------------------------------------------

(check "平台：:inspect 是 frame 局部查询"
       (frame-local-p :inspect))

(let* ((frame (eikonal.clim:make-application-frame
               'eikonal.editor.base::eikonal))
       (row nil)
       (message-error nil))
  (eikonal.clim.sys:make-process
   (lambda () (eikonal.clim:run-frame-top-level frame))
   :name "inspector audit")
  (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes frame))))
  (wait-until (lambda ()
                (member (ignore-errors (eikonal.clim:frame-state frame))
                        '(:enabled :shrunk))))
  (sleep 0.3)
  (unwind-protect
       (progn
         (setf row (eikonal.editor.base::platform-query
                    :inspect '(:target :buffer) frame))
         (check "平台：当前 buffer 的 inspect 形状"
                (and (string= "buffer" (getf row :type))
                     (stringp (slot-value-of row "name"))))
         (setf message-error
               (handler-case
                   (eikonal.editor.base::platform-query
                    :inspect '(:target :message :index 0) frame)
                 (error (condition) (princ-to-string condition))))
         (check "平台：没有聊天会话时明确报错"
                (search "聊天会话" (or message-error ""))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------

(report-audit :label "inspect 检查")
(if (zerop *failures*)
    (progn (format t "~&@@@ INSPECTOR-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ INSPECTOR-FAILED~%") (uiop:quit 1)))
