;;; 审计：没有 smex 包时 M-x 走核心的 minibuffer 回落。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-extended-command-fallback.lisp
;;;
;;; 覆盖：命令表条目/名字/按键、前缀补全、真实 M-x 的 RET 执行、C-g 取消、provider
;;; 注册/摘除，以及「核心镜像不加载 eikonal.smex」。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning)) (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output))

(defun loaded-p (name)
  (let ((system (asdf:find-system name nil)))
    (and system (asdf:component-loaded-p system))))

;;; ---------------------------------------------------------------------------
;;; 1. 没有 smex：核心自己也能回答命令元数据
;;; ---------------------------------------------------------------------------

(check "核心审计不加载 eikonal.smex"
       (not (loaded-p "eikonal.smex")))
(check "没有 EIKONAL.SMEX 包"
       (null (find-package "EIKONAL.SMEX")))
(check "没有 provider 时 M-x 选择器为空"
       (null (eikonal.editor.base:extended-command-provider)))

(let ((table (eikonal.clim:find-command-table
              'eikonal.editor.base::global-table)))
  (check "命令表条目里有 Save buffer"
         (member "Save buffer"
                 (eikonal.editor.base:command-line-names-of-table table)
                 :test #'string=))
  (check "按显示名找 set-mode"
         (eq (eikonal.editor.base:find-command-by-name "Set mode" table)
             'eikonal.editor.base::set-mode))
  (check "按函数名找 save-buffer"
         (eq (eikonal.editor.base:find-command-by-name "save-buffer" table)
             'eikonal.editor.base::save-buffer))
  (check "save-buffer 的按键是 C-x C-s"
         (string= "C-x C-s"
                  (eikonal.editor.base:command-key-string
                   'eikonal.editor.base::save-buffer table))))

;;; ---------------------------------------------------------------------------
;;; 2. 回落的前缀补全
;;; ---------------------------------------------------------------------------

(multiple-value-bind (completed changed-p)
    (eikonal.editor.base::extended-command-complete
     "save-b" '("save-buffer" "set-mode" "undo"))
  (check "TAB 把 save-b 补成 save-buffer"
         (and changed-p (string= "save-buffer" completed))))
(multiple-value-bind (completed changed-p)
    (eikonal.editor.base::extended-command-complete
     "SAVE-B" '("save-buffer" "set-mode"))
  (check "补全大小写不敏感"
         (and changed-p (string= "save-buffer" completed))))
(multiple-value-bind (completed changed-p)
    (eikonal.editor.base::extended-command-complete
     "save buffer" '("save-buffer" "set-mode"))
  (check "没有前缀候选时原样返回"
         (and (not changed-p) (string= "save buffer" completed))))
(let ((candidates (eikonal.editor.base::extended-command-fallback-candidates
                   (eikonal.clim:find-command-table
                    'eikonal.editor.base::global-table)
                   "save-b")))
  (check "前缀候选里有 save-buffer"
         (member "save-buffer"
                 (mapcar (lambda (entry)
                           (eikonal.editor.base:command-name (cdr entry)))
                         candidates)
                 :test #'string=)))

;;; ---------------------------------------------------------------------------
;;; 3. provider 注册表
;;; ---------------------------------------------------------------------------

(labels ((fake-provider (frame table pane)
           (declare (ignore frame table pane))
           (values 'eikonal.editor.base::undo "undo")))
  (eikonal.editor.base:register-extended-command-provider #'fake-provider)
  (check "register provider 后能读到它"
         (eq (eikonal.editor.base:extended-command-provider)
             #'fake-provider))
  (eikonal.editor.base:unregister-extended-command-provider #'fake-provider)
  (check "unregister provider 后回到空"
         (null (eikonal.editor.base:extended-command-provider))))

;;; ---------------------------------------------------------------------------
;;; 4. 真实 M-x：RET 执行、C-g 取消
;;; ---------------------------------------------------------------------------

(defparameter *frame* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *frame* (eikonal.clim:make-application-frame
                  'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *frame*))
 :name "extended-command-fallback-audit")

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 200)) until (funcall predicate) do (sleep 0.005))
  (funcall predicate))

(wait-until (lambda () (typep *frame* 'eikonal.clim:application-frame))
            :seconds 30)
(sleep 2)

(defun push-key (char &optional (modifier-state 0))
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                  :x 0 :y 0 :modifier-state modifier-state
                  :key-name (intern (string-upcase (string char)) :keyword)
                  :key-character char)))

(defun push-meta (char)
  (push-key char (eikonal.clim:make-modifier-state :meta)))

(defun push-control (char)
  (push-key char (eikonal.clim:make-modifier-state :control)))

(defun push-string (string)
  (loop for char across string
        do (push-key char) (sleep 0.06)))

(defun press-return ()
  (push-key #\Return)
  (sleep 0.3))

(defun press-escape ()
  (push-key #\Escape)
  (sleep 0.3))

(defun start-mx ()
  (push-meta #\x)
  (sleep 0.3))

(setf (symbol-value 'eikonal.editor.base::*extended-command-history*) '())
(start-mx)
(push-string "undo")
(press-return)
(check "没有 smex 时 M-x RET 执行 undo"
       (member "undo" (eikonal.editor.base:extended-command-history)
               :test #'string=))

(setf (symbol-value 'eikonal.editor.base::*extended-command-history*) '())
(start-mx)
(push-string "undo")
(push-control #\g)
(sleep 0.3)
(check "没有 smex 时 C-g 取消，不记历史"
       (null (eikonal.editor.base:extended-command-history)))

;; 显示名也能直接敲：M-x 输入 `Save buffer` 后 Escape（不真的存盘）。
(start-mx)
(push-string "Save buffer")
(press-return)
(press-escape)
(check "没有 smex 时按显示名也能选中 Save buffer"
       (member "save-buffer" (eikonal.editor.base:extended-command-history)
               :test #'string=))

;;; ---------------------------------------------------------------------------
;;; 5. 思考期间：别的线程排来的命令不能把 M-x 打断
;;; ---------------------------------------------------------------------------
;;;
;;; 回合线程在模型吐字时不断 EXECUTE-FRAME-COMMAND 排 COM-CHAT-REFRESH。那条跨线程
;;; 调用会把命令做成 EXECUTE-COMMAND-EVENT；事件在 M-x 的 READ-GESTURE 里被处理时，
;;; 原来直接 THROW，把 M-x 整个抛掉 —— 用户看到提示钉在屏幕上、后面敲的字全没反应
;;; （2026-11-03 报）。这里用同一形状复现：一边排队刷新，一边敲完 M-x。
(setf (symbol-value 'eikonal.editor.base::*extended-command-history*) '())
(let ((stop nil))
  (eikonal.clim.sys:make-process
   (lambda ()
     (loop repeat 80 until stop
           do (ignore-errors
                (eikonal.clim:execute-frame-command
                 *frame* '(eikonal.editor.base::com-chat-refresh)))
              (sleep 0.02)))
   :name "extended-command-stream-audit")
  (start-mx)
  (push-string "undo")
  (press-return)
  (sleep 0.3)
  (setf stop t))
(check "流式刷新排队期间 M-x 仍能读完并执行"
       (member "undo" (eikonal.editor.base:extended-command-history)
               :test #'string=))
;; 出问题时别把 M-x 留在半截，后面的审计还要用这块 frame。
(press-escape)

;;; ---------------------------------------------------------------------------

(format t "~&@@@ 检查 ~d 项，失败 ~d 项~%" *checks* *failures*)
(format t "~&@@@ ~:[FALLBACK-FAILED~;FALLBACK-OK~]~%" (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
