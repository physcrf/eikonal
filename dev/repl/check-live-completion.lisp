;;; 真窗口（离屏 SDL）里跑一遍 M1 的补全：C-M-i 补公共前缀、再按循环候选。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-live-completion.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-completion-audit/")
(handler-bind ((warning #'muffle-warning)) (ql:quickload "eikonal.editor" :silent t))

(defparameter *frame* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *frame* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *frame*))
 :name "completion-audit")

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 200)) until (funcall predicate) do (sleep 0.005))
  (funcall predicate))

(wait-until (lambda () (typep *frame* 'eikonal.clim:application-frame)))
(sleep 2)

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (label ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok label detail)
  (finish-output))

(defun editor-buffer ()
  (eikonal.esclados.frame:present-buffer *frame*))

(defun buffer-text ()
  (let ((items (eikonal.text.editing:items
                (eikonal.text.editing:point (editor-buffer))
                eikonal.text.editing:buffer :forward)))
    (coerce items 'string)))

(defun set-buffer-text (text &optional (point-column 0))
  (let* ((buffer (editor-buffer))
         (point (eikonal.text.editing:point buffer)))
    (setf (eikonal.text.editing:items point eikonal.text.editing:buffer :forward) text)
    (setf (eikonal.cluffer:cursor-position point) point-column)
    ;; 补全的循环状态挂在命令边界上；直接改缓冲区不是命令，手动清掉。
    (setf (eikonal.editor.base::frame-completion-session *frame*) nil)))

(defparameter +control+ eikonal.clim.internals::+control-key+)
(defparameter +meta+ eikonal.clim.internals::+meta-key+)

(defun push-key (char &optional (modifier-state 0))
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                  :x 0 :y 0 :modifier-state modifier-state
                  :key-name (intern (string-upcase (string char)) :keyword)
                  :key-character char)))

(defun complete ()
  (push-key #\i (+ +control+ +meta+))
  (sleep 0.8))

;;; 1. 唯一候选：C-M-i 直接补完。
(set-buffer-text "alpha beta alpha" 2)
(complete)
(check "唯一候选：al → alpha" (string= (buffer-text) "alpha beta alpha")
       (buffer-text))
(check "唯一候选：光标在词尾"
       (eql 5 (eikonal.cluffer:cursor-position
               (eikonal.text.editing:point (editor-buffer)))))

;;; 2. 两个候选：第一下补公共前缀，第二/第三下循环候选。
(set-buffer-text "al alpine alpha" 2)
(complete)
(check "多候选：先补到公共前缀 alp" (string= (buffer-text) "alp alpine alpha")
       (buffer-text))
(complete)
(check "多候选：再按一次给第一个候选 alpha"
       (string= (buffer-text) "alpha alpine alpha") (buffer-text))
(complete)
(check "多候选：再按一次给第二个候选 alpine"
       (string= (buffer-text) "alpine alpine alpha") (buffer-text))

;;; 3. 不是补全的命令会清掉循环状态：打字之后重新问源。
(set-buffer-text "al alpine alpha" 2)
(complete)
(push-key #\x)
(sleep 0.2)
(complete)
(check "打了别的字之后重新开始，而不是接着翻上一轮"
       (string= (buffer-text) "alpx alpine alpha") (buffer-text))

;;; 4. 没有候选时不动缓冲区。
(set-buffer-text "zzz" 3)
(complete)
(check "没有候选：缓冲区原样" (string= (buffer-text) "zzz") (buffer-text))

;;; 5. M2：会话存在、C-n/C-p 选、RET 接受、ESC 取消。
(defun session ()
  (eikonal.editor.base::frame-completion-session *frame*))

(set-buffer-text "al alpine alpha" 2)
(complete)
(check "会话：多候选时挂上会话" (not (null (session))))
(push-key #\n +control+)
(sleep 0.6)
(check "C-n：选中第一个候选 alpha"
       (string= (buffer-text) "alpha alpine alpha") (buffer-text))
(push-key #\p +control+)
(sleep 0.6)
(check "C-p：绕回最后一个候选 alpine"
       (string= (buffer-text) "alpine alpine alpha") (buffer-text))
(push-key #\Return)
(sleep 0.6)
(check "RET：接受并收掉会话" (null (session)))

(set-buffer-text "al alpine alpha" 2)
(complete)
(push-key #\Escape)
(sleep 0.6)
(check "ESC：取消会话，已插入的文本留着"
       (and (null (session)) (string= (buffer-text) "alp alpine alpha"))
       (buffer-text))

;;; 6. 打字收窄：会话跟着新前缀重算候选。
(set-buffer-text "al alpha alpine" 2)
(complete)
(push-key #\h)
(sleep 0.8)
(let ((s (session)))
  (check "打字后会话还在" (not (null s)))
  (check "打字后候选收窄到 alpha"
         (and s (equal (eikonal.base:completion-session-items s) '("alpha")))
         (and s (format nil "~s" (eikonal.base:completion-session-items s)))))
(push-key #\Tab)
(sleep 0.6)
(check "TAB：只剩一个候选时补完整" (string= (buffer-text) "alpha alpha alpine")
       (buffer-text))
(push-key #\Return)
(sleep 0.6)
(check "TAB 之后 RET 结束会话" (null (session)))

;;; 7. C-g 走 abort 钩子，也要收掉会话。
(set-buffer-text "al alpine alpha" 2)
(complete)
(push-key #\g +control+)
(sleep 0.6)
(check "C-g：abort 钩子收掉会话" (null (session)))

;;; 8. 自动触发（M3）：completion-mode 打开时，打完词字符自动摆出候选，但不插字。
(set-buffer-text "a alpha alpine" 1)
(eikonal.base:enable-minor-mode
 (eikonal.esclados.frame:present-buffer *frame*)
 eikonal.editor.base::completion-mode)
(push-key #\l)
(sleep 0.8)
(let ((s (session)))
  (check "自动补全：打 l 之后会话出现" (not (null s)))
  (check "自动补全：不往缓冲区里插字" (string= (buffer-text) "al alpha alpine")
         (buffer-text)))
(push-key #\Return)
(sleep 0.6)
(check "自动补全：RET 接受第一个候选"
       (string= (buffer-text) "alpha alpha alpine") (buffer-text))
(check "自动补全：接受后会话收掉" (null (session)))
(eikonal.base:disable-minor-mode
 (eikonal.esclados.frame:present-buffer *frame*)
 eikonal.editor.base::completion-mode)

;;; 9. 异步源（M4）：pending 会话 → 结果回 frame 线程 → 选中；过期结果丢掉。
(defun async-test-provider (buffer point)
  (let ((word (eikonal.base:completion-buffer-words buffer point)))
    (when word
      (eikonal.base:make-completion-spec
       :start (eikonal.base:completion-spec-start word)
       :end   (eikonal.base:completion-spec-end word)
       :kind  :async-test
       :async t
       :collection
       (lambda (prefix then)
         (declare (ignore prefix))
         (eikonal.clim.sys:make-process
          (lambda ()
            (sleep 0.3)
            (funcall then '("alpha" "alpine")))
          :name "async-completion-test"))))))

(setf (eikonal.base:editor-variable
       (editor-buffer) 'eikonal.base:completion-functions)
      (list #'async-test-provider))
(set-buffer-text "al alpha alpine" 2)
(push-key #\i (+ +control+ +meta+))
(sleep 0.05)
(let ((s (session)))
  (check "异步：先挂 pending 会话" (and s (eikonal.base:completion-session-pending s)))
  (check "异步：结果回来前不插字" (string= (buffer-text) "al alpha alpine")
         (buffer-text)))
(sleep 0.9)
(let ((s (session)))
  (check "异步：结果回来，pending 清掉"
         (and s (not (eikonal.base:completion-session-pending s))))
  (check "异步：候选是 alpha/alpine"
         (and s (equal (eikonal.base:completion-session-items s)
                       '("alpha" "alpine")))
         (and s (format nil "~s" (eikonal.base:completion-session-items s)))))
(push-key #\n +control+)
(sleep 0.6)
(check "异步：C-n 选中第一个候选" (string= (buffer-text) "alpha alpha alpine")
       (buffer-text))
(push-key #\Return)
(sleep 0.6)
(check "异步：RET 收掉会话" (null (session)))

;; 过期结果：取消之后 0.3 秒才回来的那一批不能落进缓冲区/会话。
(set-buffer-text "al alpha alpine" 2)
(push-key #\i (+ +control+ +meta+))
(sleep 0.1)
(push-key #\Escape)
(sleep 0.9)
(check "异步：取消后晚到的结果被丢掉"
       (and (null (session)) (string= (buffer-text) "al alpha alpine"))
       (buffer-text))

;; 恢复默认源，后面的抓图仍走同步补全。
(setf (eikonal.base:editor-variable
       (editor-buffer) 'eikonal.base:completion-functions)
      (list #'eikonal.base:completion-file-paths
            #'eikonal.base:completion-buffer-words))

;;; 10. 在**编辑区**里再走一遍并抓图（M2 的渲染证据）。
(load (merge-pathnames "eikonal-tools.lisp" *load-truename*))
(on-frame-result (lambda ()
                   (eikonal.editor.base::set-editor-visible *frame* t)
                   (eikonal.editor.base::chat-input-leave *frame*)))
(sleep 1)
(set-buffer-text "al alpine alpha" 2)
(complete)
(sleep 0.5)
(check "编辑区：多候选会话" (not (null (session))))
(check "编辑区：公共前缀" (string= (buffer-text) "alp alpine alpha")
       (buffer-text))
(let ((ppm #p"/home/crf/.quicklisp/local-projects/eikonal/dev/snapshots/completion-m2.ppm"))
  (format t "~&@@@ 抓图 -> ~a~%"
          (and (on-frame-result (lambda () (snapshot-frame ppm))) t)))
(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:exit :code (if (zerop *failures*) 0 1))
