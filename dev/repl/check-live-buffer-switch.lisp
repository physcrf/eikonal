;;; 在常驻 REPL 里跑：真窗口里按 C-x b 切缓冲区（读名字、TAB 补全、空输入、取消、开新的）。
;;;
;;;   ./eikonal-repl-up.sh
;;;   echo '(start-eikonal)' | ./repl-send.sh _eikonal-repl.fifo _eikonal-repl.out
;;;   ./repl-eval.sh eikonal-tools.lisp
;;;   ./repl-eval.sh check-live-buffer-switch.lisp
;;;
;;; 审计（DEV/AUDITS/CHECK-BUFFER-SWITCH.LISP）验的是纯逻辑（补全规则、名字查找、MRU）；
;;; 这里补上只有真窗口才能验的那一段：C-x b → 迷你缓冲读一行 → 切/新建。
;;;
;;; 一切按键都用 PUSH-KEY 送（见 CHECK-LIVE-WRAP 头注释：INSERT-TEXT 会让重画跑在 REPL
;;; 线程上，撞 SDL2 的并发哈希表）。起点是**开窗默认状态：编辑区收着、字交给聊天输入框**
;;; —— C-x b 自己应该把编辑区开出来（见 BUFFERS.LISP 的 SWITCH-TO-BUFFER-BY-NAME）。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(start-eikonal)

(defparameter *live-checks* 0)
(defparameter *live-failures* 0)

(defun live-check (label ok &optional detail)
  (incf *live-checks*)
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok label detail)
  (unless ok (incf *live-failures*)))

(defun push-key (char &optional (modifier-state 0))
  "往编辑窗格送一个真实按键事件（由 frame 自己的线程处理）。"
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (find-text-pane) :x 0 :y 0
                  :modifier-state modifier-state
                  :key-name (intern (string-upcase (string char)) :keyword)
                  :key-character char)))

(defun wait-until (thunk &key (timeout 25) (interval 0.3))
  (loop repeat (round (/ timeout interval))
        for value = (ignore-errors (funcall thunk))
        when value do (return value)
        do (sleep interval)))

(defun press (char &optional (modifier-state 0))
  (push-key char modifier-state)
  (sleep 0.3))

(defun press-string (string)
  (loop for char across string do (press char)))

(defun buffer-name (buffer)
  (and buffer (ignore-errors (eikonal.esclados.utils:name buffer))))

(defun editor-state ()
  "编辑区那块现在怎么样：显示着吗、当前是哪个缓冲区、一共有哪些标签、最近用过哪些。"
  (on-frame-result
   (lambda ()
     (let* ((frame *frame*)
            (editor (eikonal.editor.base::editor-window frame))
            (current (and editor (eikonal.editor.base::buffer-of-pane editor))))
       (list :visible (eikonal.editor.base::frame-editor-visible-p frame)
             :current (buffer-name current)
             :buffers (loop for buffer in (eikonal.esclados.frame:buffers frame)
                            collect (buffer-name buffer))
             :history (loop for buffer in (eikonal.editor.base::frame-buffer-history frame)
                            collect (buffer-name buffer)))))))

(defun current-name () (getf (editor-state) :current))
(defun buffer-names () (getf (editor-state) :buffers))

(defun wait-current (name &key (timeout 25))
  (wait-until (lambda () (equal (current-name) name)) :timeout timeout))

;;; ---------------------------------------------------------------------------
;;; 0. 起点：开窗默认只留聊天面板
;;; ---------------------------------------------------------------------------

(live-check "起点：编辑区收着、只有一块标签"
            (let ((state (editor-state)))
              (and (null (getf state :visible))
                   (= (length (getf state :buffers)) 1)))
            (format nil "~s" (editor-state)))

;;; C-M-N 新建一块（编辑器收着也照开新标签，SHOW-BUFFER 用的是编辑区那块窗格）。
(press #\n (logior eikonal.clim:+control-key+ eikonal.clim:+meta-key+))
(live-check "C-M-N 之后有两块标签，当前是新的那块"
            (and (wait-until (lambda () (= (length (buffer-names)) 2)))
                 (equal (current-name) "*scratch*<2>"))
            (format nil "~s" (editor-state)))

;;; ---------------------------------------------------------------------------
;;; 1. C-x b + 空输入 = 上一个缓冲区，顺带把编辑区开出来
;;; ---------------------------------------------------------------------------

(press #\x eikonal.clim:+control-key+)
(press #\b)
(press #\Return)
(live-check "C-x b 空输入：切到上一个缓冲区（*scratch*）"
            (and (wait-current "*scratch*")
                 (equal (current-name) "*scratch*"))
            (format nil "~s" (editor-state)))
(live-check "C-x b 顺带把编辑区开出来了（SET-EDITOR-VISIBLE）"
            (getf (editor-state) :visible)
            (format nil "~s" (editor-state)))
(live-check "标签数没变（还是两块）" (= (length (buffer-names)) 2)
            (format nil "~s" (buffer-names)))

;;; ---------------------------------------------------------------------------
;;; 2. TAB 补全：打 "*s" 补成 "*scratch*"（补不动的话会新开一块叫 "*s" 的）
;;; ---------------------------------------------------------------------------

(press #\x eikonal.clim:+control-key+)
(press #\b)
(press-string "*s")
(press #\Tab)
(press #\Return)
(live-check "TAB 把 \"*s\" 补成 \"*scratch*\"，没有新开 \"*s\""
            (and (wait-current "*scratch*")
                 (= (length (buffer-names)) 2))
            (format nil "~s" (editor-state)))

;;; ---------------------------------------------------------------------------
;;; 3. 名字不认识：开一块同名的（Emacs 的 C-x b 就是这个行为）
;;; ---------------------------------------------------------------------------

(press #\x eikonal.clim:+control-key+)
(press #\b)
(press-string "fresh")
(press #\Return)
(live-check "不认识的名字：新开一块 \"fresh\" 并切过去"
            (and (wait-current "fresh")
                 (member "fresh" (buffer-names) :test #'string=)
                 (= (length (buffer-names)) 3))
            (format nil "~s" (editor-state)))

;;; ---------------------------------------------------------------------------
;;; 4. 连按 C-x b：在最近用过的那两块之间来回跳（MRU）
;;; ---------------------------------------------------------------------------

(press #\x eikonal.clim:+control-key+)
(press #\b)
(press #\Return)
(live-check "空输入回到上一个（*scratch*）" (and (wait-current "*scratch*"))
            (format nil "~s" (editor-state)))
(press #\x eikonal.clim:+control-key+)
(press #\b)
(press #\Return)
(live-check "再按一次又回到 fresh（来回跳）" (and (wait-current "fresh"))
            (format nil "~s" (editor-state)))

;;; ---------------------------------------------------------------------------
;;; 5. Escape 取消：什么都不动
;;; ---------------------------------------------------------------------------

(let ((before (editor-state)))
  (press #\x eikonal.clim:+control-key+)
  (press #\b)
  (press-string "zz")
  (press #\Escape)
  (sleep 1)
  (live-check "Escape 取消：当前缓冲区与标签都没变"
              (let ((after (editor-state)))
                (and (equal (getf after :current) (getf before :current))
                     (equal (getf after :buffers) (getf before :buffers))))
              (format nil "~s -> ~s" before (editor-state))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%"
        (- *live-checks* *live-failures*) *live-failures*)
(finish-output)
