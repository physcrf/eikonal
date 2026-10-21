;;; 在常驻 REPL 里跑：真窗口里按键撤销/重做。
;;;
;;;   ./eikonal-repl-up.sh
;;;   echo '(start-eikonal)' | ./repl-send.sh _eikonal-repl.fifo _eikonal-repl.out
;;;   ./repl-eval.sh eikonal-tools.lisp
;;;   ./repl-eval.sh check-live-undo.lisp
;;;
;;; 审计（DEV/AUDITS/CHECK-UNDO.LISP）验的是引擎与命令边界的**模拟**；这里补上只有真
;;; 窗口才能验的两件事：
;;;
;;;   1. 命令边界真的由 GUI.LISP 的 EXECUTE-FRAME-COMMAND 给 —— 三个独立的打字命令
;;;      合成一步，一次 C-_ 把三个字全撤掉；
;;;   2. C-_ / C-? 这两个**按键事件**（CLIM 事件队列 → 手势 → 命令表 → 命令）真的走到
;;;      COM-UNDO / COM-REDO；换行那条命令把前后两段打字断开。
;;;
;;; 两条规矩：
;;;
;;;   * 一切按键都用 PUSH-KEY 送（见 CHECK-LIVE-WRAP 头注释：INSERT-TEXT 会让重画跑在
;;;     REPL 线程上，撞 SDL2 的并发哈希表）；准备缓冲区直接动 Cluffer，不触发重画。
;;;   * **一律读「焦点缓冲区」**（WITH-CURRENT-CURSOR，命令的 CURRENT-BUFFER 就是它），
;;;     不按 FIND-TEXT-PANE 找回那块窗格的 buffer —— 实测那两个不是同一个对象（面板那
;;;     边还有一块文本窗格），照窗格找会读到一块没人编辑的空缓冲区，检查全假失败。
;;;     事件送进哪块窗格无所谓：命令跑起来认的是 CURRENT-WINDOW 上的缓冲区。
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
  "轮询 THUNK 直到它为真；返回真值或 NIL（超时）。重画要时间，别拿固定 sleep 赌。"
  (loop repeat (round (/ timeout interval))
        for value = (ignore-errors (funcall thunk))
        when value do (return value)
        do (sleep interval)))

(defun buffer-lines ()
  (getf (buffer-summary) :text))

(defun wait-text (expected &key (timeout 25))
  "等到焦点缓冲区的正文变成 EXPECTED（一行一个字符串）。"
  (wait-until (lambda () (equal (buffer-lines) expected)) :timeout timeout))

(defun focus-depth ()
  "焦点缓冲区的历史深度（在 ON-FRAME-RESULT 的上下文里调）。"
  (eikonal.editor.base::with-current-cursor (cursor)
    (let ((buffer (eikonal.cluffer:buffer cursor)))
      (list :undo (length (eikonal.base:undo-groups buffer))
            :redo (length (eikonal.base:redo-groups buffer))
            :open (let ((group (eikonal.base:undo-open-group buffer)))
                    (if group (eikonal.base:undo-group-entry-count group) 0))))))

(defun depth-now ()
  (on-frame-result #'focus-depth))

(defun clear-focus-buffer ()
  "把焦点缓冲区清成一行、光标回开头，并忘掉历史 —— 一个干净的起点。

直接动 Cluffer（不触发重画，见头注释）。"
  (eikonal.editor.base::with-current-cursor (cursor)
    (let* ((buffer (eikonal.cluffer:buffer cursor))
           (point (eikonal.text.editing:point buffer)))
      (loop while (> (eikonal.cluffer:line-count buffer) 1)
            do (eikonal.cluffer:join-line (eikonal.cluffer:find-line buffer 0)))
      (let ((line (eikonal.cluffer:find-line buffer 0)))
        (loop while (plusp (eikonal.cluffer:item-count line))
              do (eikonal.cluffer:delete-item-at-position line 0))
        (eikonal.cluffer:detach-cursor point)
        (eikonal.cluffer:attach-cursor point line 0))
      (eikonal.base:clear-undo-history buffer)
      (eikonal.cluffer:line-count buffer))))

(defun clear-editor ()
  (on-frame-result #'clear-focus-buffer))

(defun press (char &optional (modifier-state 0))
  (push-key char modifier-state)
  (sleep 0.4))

;;; ---------------------------------------------------------------------------
;;; 0. 先把编辑区打开
;;;
;;; 开窗默认只留聊天面板：字都进聊天输入框，回车把那条发出去（编辑区藏起来时
;;; FRAME:PRESENT-WINDOW 就把字给输入框，见 GUI.LISP）。C-x e 把编辑区显回来，
;;; SET-EDITOR-VISIBLE 顺带清掉「字交给输入框」那个开关 —— 从这一步起字才进编辑器。
;;; 头一次跑这份脚本时没做这一步，结果整轮都在聊天输入框里打字（回车一按输入框就
;;; 清空了，于是「换行自成一组」那几条全假失败）。
;;; ---------------------------------------------------------------------------

(press #\x eikonal.clim:+control-key+)
(press #\e)
(live-check "C-x e 打开编辑区（字交给编辑器）"
            (and (on-frame-result
                  (lambda () (eikonal.editor.base::frame-editor-visible-p *frame*)))
                 (not (on-frame-result
                       (lambda () (eikonal.editor.base::frame-chat-input-active *frame*)))))
            (format nil "visible=~s chat-input-active=~s"
                    (on-frame-result (lambda () (eikonal.editor.base::frame-editor-visible-p *frame*)))
                    (on-frame-result (lambda () (eikonal.editor.base::frame-chat-input-active *frame*)))))

;;; ---------------------------------------------------------------------------
;;; 1. 三个打字命令合成一步：一次 C-_ 全撤，一次 C-? 全回来
;;; ---------------------------------------------------------------------------

(clear-editor)
(press #\a)
(press #\b)
(press #\c)
(live-check "三个按键打进去" (and (wait-text '("abc"))) (format nil "~s" (buffer-lines)))
(live-check "打字攒在一组里（还没封口）"
            (and (wait-until (lambda () (equal (depth-now) '(:undo 0 :redo 0 :open 3))))
                 (equal (depth-now) '(:undo 0 :redo 0 :open 3)))
            (format nil "~s" (depth-now)))

(press #\_ eikonal.clim:+control-key+)
(live-check "C-_ 一次把三个字全撤掉（打字合并）" (and (wait-text '("")))
            (format nil "~s" (buffer-lines)))
(live-check "撤完：撤销栈空、重做栈一组"
            (and (wait-until (lambda () (equal (depth-now) '(:undo 0 :redo 1 :open 0))))
                 (equal (depth-now) '(:undo 0 :redo 1 :open 0)))
            (format nil "~s" (depth-now)))

(press #\? eikonal.clim:+control-key+)
(live-check "C-? 重做回来" (and (wait-text '("abc"))) (format nil "~s" (buffer-lines)))

;;; ---------------------------------------------------------------------------
;;; 2. 换行把前后两段打字断开：撤三次才回到空
;;; ---------------------------------------------------------------------------

(clear-editor)
(live-check "清空之后是一行空" (and (wait-text '(""))) (format nil "~s" (buffer-lines)))
(press #\a)
(press #\b)
(press #\Return)
(press #\c)
(press #\d)
(live-check "两行" (and (wait-text '("ab" "cd"))) (format nil "~s" (buffer-lines)))

(press #\_ eikonal.clim:+control-key+)
(live-check "第一次撤销：只撤掉第二行的字" (and (wait-text '("ab" "")))
            (format nil "~s" (buffer-lines)))
(press #\_ eikonal.clim:+control-key+)
(live-check "第二次撤销：换行也回去了" (and (wait-text '("ab")))
            (format nil "~s" (buffer-lines)))
(press #\_ eikonal.clim:+control-key+)
(live-check "第三次撤销：回到空缓冲区" (and (wait-text '("")))
            (format nil "~s" (buffer-lines)))

;;; ---------------------------------------------------------------------------
;;; 3. 重做一步一步走回来
;;; ---------------------------------------------------------------------------

(press #\? eikonal.clim:+control-key+)
(live-check "重做一次：ab" (and (wait-text '("ab"))) (format nil "~s" (buffer-lines)))
(press #\? eikonal.clim:+control-key+)
(live-check "重做两次：换行回来" (and (wait-text '("ab" "")))
            (format nil "~s" (buffer-lines)))
(press #\? eikonal.clim:+control-key+)
(live-check "重做三次：cd 回来" (and (wait-text '("ab" "cd")))
            (format nil "~s" (buffer-lines)))

;;; ---------------------------------------------------------------------------
;;; 4. 光标：撤销删除之后落在恢复出来的 item 右边（与审计里的规则一致）
;;; ---------------------------------------------------------------------------

(live-check "光标停在恢复出来的 cd 右边"
            (equal (on-frame-result
                    (lambda ()
                      (eikonal.editor.base::with-current-cursor (cursor)
                        (list (eikonal.cluffer:line-number cursor)
                              (eikonal.cluffer:cursor-position cursor)))))
                   '(1 2))
            (format nil "~s" (on-frame-result
                              (lambda ()
                                (eikonal.editor.base::with-current-cursor (cursor)
                                  (list (eikonal.cluffer:line-number cursor)
                                        (eikonal.cluffer:cursor-position cursor)))))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%"
        (- *live-checks* *live-failures*) *live-failures*)
(finish-output)
