;;; 缓冲区里的补全（M1 的补全逻辑 + M2 的会话与候选浮层）。
;;;
;;; 这一层负责：问 BASE 要 spec、取候选、开一轮 **会话**、把选中的候选写回去，以及
;;; 在会话期间把按键表换成 `COMPLETION-TABLE`。候选框由补全会话的呈现路径画
;;; （`COMPLETION-SESSION-REPAINT`），这里只把会话挂到 frame 上。
;;;
;;; 会话的生命周期：
;;;
;;;   * C-M-i / M-TAB 开始或推进一轮；
;;;   * 会话期间 RET 接受、TAB 补公共前缀（没得补就下一个）、C-n/C-p（M-n/M-p）上下选、
;;;     ESC 取消；浮层由 VIEW 画在光标下方；
;;;   * 打字/删除会让 `AFTER-COMMAND-HOOK` 重新问 provider 并把候选表收窄；光标离开
;;;     那一行、缓冲区换了、或者别的命令（移动、存盘、切标签）就把会话收掉。
;;;
;;; 为什么不用临时 minor mode 换表：本树已经有「按焦点决定命令表」的机制
;;; （GUI.LISP 的 FRAME:FIND-APPLICABLE-COMMAND-TABLE 对聊天面板就是特例）。会话挂在
;;; frame 上，查表时直接返回 COMPLETION-TABLE，不用往缓冲区上挂一个会出现在模式行里
;;; 的临时模式。
(cl:in-package #:eikonal.editor.base)

(defparameter +completion-visible-items+ 8
  "候选浮层一次显示几行。会话里的 `SCROLL` 跟着选中项走。")

(defun completion-session-active-p (session buffer point)
  "SESSION 是否还能接着用：同一个缓冲区、同一行、光标在已插入文本末尾、文本没被动过。"
  (and session
       (eq buffer (base:completion-session-buffer session))
       (= (edit:cursor-line-number point)
          (base:completion-session-line session))
       (= (edit:cursor-column point)
          (+ (base:completion-session-start-column session)
             (length (base:completion-session-prefix session))))
       (let ((text (base:completion-region-string
                    buffer
                    (base:completion-session-line session)
                    (base:completion-session-start-column session)
                    (edit:cursor-column point))))
         (and text (string= text (base:completion-session-prefix session))))))

(defun completion-message (control &rest arguments)
  (apply #'display-message control arguments))

(defun completion-session-pane (session)
  (base:completion-session-pane session))

(defun completion-session-repaint (session)
  "记下「这个窗格要重画」，实际重画放到命令末尾（见 COMPLETION-AFTER-COMMAND）。

**不能在命令里直接 DISPATCH-REPAINT**：`EXECUTE-FRAME-COMMAND :AROUND` 之后还会跑
`MOVE-VIEWPORT-TO-CURSOR`，候选框会先按挪动前的坐标画一版，视口一滚就留下第二份。
命令末尾用 `REDISPLAY-FRAME-PANE :FORCE-P T` 强制整块重画：背景擦掉旧框，REPLAY 再
按最终位置画一次。"
  (let* ((pane (completion-session-pane session))
         (frame (and pane (eikonal.clim:pane-frame pane))))
    (when frame
      (setf (frame-completion-repaint-pane frame) pane))))

(defun completion-session-scroll (session)
  "把选中项滚进可见的那几行。"
  (let* ((count (length (base:completion-session-items session)))
         (index (max 0 (base:completion-session-index session)))
         (scroll (base:completion-session-scroll session))
         (limit (max 0 (- count +completion-visible-items+))))
    (cond ((< index scroll) (setf scroll index))
          ((>= index (+ scroll +completion-visible-items+))
           (setf scroll (- index (1- +completion-visible-items+)))))
    (setf (base:completion-session-scroll session)
          (max 0 (min scroll limit)))))

(defun completion-session-spec (session point)
  "会话当前区间 [起点, 光标) 的 spec；候选表就是会话里的那一份。"
  (let ((line (base:completion-session-line session))
        (start (base:completion-session-start-column session)))
    (base:make-completion-spec
     :start (base:make-completion-position line start)
     :end   (base:make-completion-position
             line (edit:cursor-column point))
     :collection (base:completion-session-items session)
     :kind :completion-session)))

(defun completion-run-exit (spec candidate)
  (let ((exit (and spec (base:completion-spec-exit spec))))
    (when exit (funcall exit candidate))))

(defun completion-session-select (frame session index)
  "把会话的选中项换成 INDEX，并把那段文本换成它。"
  (declare (ignore frame))
  (let* ((buffer (base:completion-session-buffer session))
         (point (and (eq buffer (eikonal.clim.esa.frame:current-buffer)) (edit:point buffer)))
         (items (base:completion-session-items session))
         (count (length items)))
    (when (and point (plusp count))
      (let* ((index (mod index count))
             (item (nth index items))
             (spec (completion-session-spec session point)))
        (base:replace-completion-region buffer spec item)
        (setf (base:completion-session-index session) index
              (base:completion-session-prefix session) item)
        (completion-session-scroll session)
        (completion-session-repaint session)
        (completion-message "补全：~a（~d/~d）" item (1+ index) count)))))

(defun completion-session-step (frame session delta)
  "选中项往前/往后挪 DELTA 个。公共前缀阶段（INDEX -1）第一次按给第一个/最后一个。"
  (let* ((items (base:completion-session-items session))
         (count (length items))
         (index (base:completion-session-index session)))
    (when (plusp count)
      (completion-session-select
       frame session
       (cond ((minusp index) (if (plusp delta) 0 (1- count)))
             (t (mod (+ index delta) count)))))))

(defun completion-end-session (frame)
  "把这一轮会话收掉，并让窗格重画（擦掉候选框）。"
  (let ((session (frame-completion-session frame)))
    (when session
      (let ((async (base:completion-session-async session)))
        (when async (eikonal.focus:async-session-cancel async)))
      (setf (frame-completion-session frame) nil)
      (let ((pane (completion-session-pane session)))
        (when (and pane (eikonal.clim:pane-frame pane))
          ;; CH1-E：补全作为正式浮层登记；关闭时从栈里摘掉。
          (close-overlay (eikonal.clim:pane-frame pane) :completion)))
      (completion-session-repaint session))))

(defun completion-session-show (session)
  (let ((pane (completion-session-pane session)))
    (when (and pane (eikonal.clim:pane-frame pane))
      ;; CH1-E：补全浮层入栈（非模态；它不抢焦点，只叠在 PRESENT-PANE 上）。
      (open-overlay (eikonal.clim:pane-frame pane) :completion :pane pane)))
  (let* ((items (base:completion-session-items session))
         (index (base:completion-session-index session))
         (item (and (>= index 0) (nth index items))))
    (cond ((base:completion-session-pending session)
           (completion-message "补全：正在查找…"))
          (item (completion-message "补全：~a（~d/~d，RET 接受，C-n/C-p 选）"
                                    item (1+ index) (length items)))
          (t (completion-message "补全：~{~a~^  ~}~:[~;  …~]（C-n/C-p 选，TAB 补前缀）"
                                 (subseq items 0 (min 8 (length items)))
                                 (> (length items) 8))))))

(defvar *completion-token-counter* 0
  "异步补全请求的令牌发号器。旧结果回来时对不上就丢。")

(defun completion-deliver (frame token candidates)
  "把异步源交回来的 CANDIDATES 投给这一轮会话；令牌/会话对不上就丢掉。"
  (let* ((session (and frame (frame-completion-session frame)))
         (buffer (and session (base:completion-session-buffer session)))
         (point (and buffer (eq buffer (eikonal.clim.esa.frame:current-buffer))
                     (edit:point buffer))))
    (when (and session
               (eql token (base:completion-session-token session))
               (base:completion-session-pending session))
      (cond
        ((not (and point (completion-session-active-p session buffer point)))
         (completion-end-session frame))
        (t
         (let ((filtered (base:completion-filter
                          candidates
                          (base:completion-session-prefix session)
                          :styles (base:completion-styles buffer))))
           (let ((async (base:completion-session-async session)))
             (when async
               (eikonal.focus:async-session-settle async filtered)))
           (if (null filtered)
               (completion-end-session frame)
               (progn
                 (setf (base:completion-session-items session) filtered
                       (base:completion-session-index session) -1
                       (base:completion-session-scroll session) 0)
                 (completion-session-scroll session)
                 (completion-session-repaint session)
                 (completion-session-show session)))))))))

(defun completion-request (frame session spec prefix)
  "向异步 SPEC 要候选；结果通过 `COM-COMPLETION-DELIVER` 回到 frame 线程。"
  (let* ((async (or (base:completion-session-async session)
                    (setf (base:completion-session-async session)
                          (make-instance 'eikonal.focus:async-session))))
         (token (eikonal.focus:async-session-begin async)))
    (setf (base:completion-session-items session) '()
          (base:completion-session-index session) -1
          (base:completion-session-scroll session) 0)
    (completion-message "补全：正在查找…")
    (completion-session-repaint session)
    (handler-case
        (base:completion-request-candidates
         spec prefix
         (lambda (candidates)
           ;; 可能从另一个线程来：投一条命令回 frame 线程；frame 已经没了就忽略。
           (handler-case
               (eikonal.clim:execute-frame-command
                frame (list 'com-completion-deliver frame token candidates))
             (error () nil))))
      (error (condition)
        (let ((async (base:completion-session-async session)))
          (when async (eikonal.focus:async-session-cancel async)))
        (completion-message "补全源出错：~a" condition)
        (completion-end-session frame)))
    session))

(defun completion-session-start (frame buffer point spec prefix)
  "开一轮新会话。同步源：唯一候选直接插入、多个补公共前缀；异步源：先挂 pending 会话，
结果回来再填候选。"
  (declare (ignore point))
  (if (base:completion-spec-async spec)
      (let ((session (base:make-completion-session
                      :buffer buffer
                      :pane (eikonal.clim.esa.frame:present-window frame)
                      :line (base:completion-position-line
                             (base:completion-spec-start spec))
                      :start-column (base:completion-position-column
                                     (base:completion-spec-start spec))
                      :spec spec
                      :prefix prefix
                      :items '()
                      :index -1
                      :pending t)))
        (setf (frame-completion-session frame) session)
        (completion-request frame session spec prefix))
      (let ((candidates (base:completion-candidates
                         spec prefix :styles (base:completion-styles buffer))))
        (cond
      ((null candidates)
       (eikonal.clim:beep)
       (completion-message "没有以 ~s 开头的候选" prefix)
       nil)
      ((null (cdr candidates))
       (let ((candidate (first candidates)))
         (base:replace-completion-region buffer spec candidate)
         (completion-run-exit spec candidate)
         (completion-message "补全：~a" candidate)
         nil))
      (t
       (let* ((common (base:completion-common-prefix candidates))
              (first (first candidates))
              ;; 公共前缀比已经打的长就先补到那里；否则先放第一个候选。两条路都让
              ;; 「再按一次」有事可做。
              (text (if (> (length common) (length prefix)) common first))
              (index (if (string= text first) 0 -1)))
         (base:replace-completion-region buffer spec text)
         (let ((session (base:make-completion-session
                         :buffer buffer
                         :pane (eikonal.clim.esa.frame:present-window frame)
                         :line (base:completion-position-line
                                (base:completion-spec-start spec))
                         :start-column (base:completion-position-column
                                        (base:completion-spec-start spec))
                         :spec spec
                         :prefix text
                         :items candidates
                         :index index
                         :scroll 0)))
           (setf (frame-completion-session frame) session)
           (completion-session-scroll session)
           (completion-session-repaint session)
           (completion-session-show session)
           session)))))))

(defun completion-session-refresh (frame session)
  "用户又打了字/删了字：重新问 provider，把候选表收窄。没得补就收掉会话。"
  (let* ((buffer (base:completion-session-buffer session))
         (point (and (eq buffer (eikonal.clim.esa.frame:current-buffer)) (edit:point buffer)))
         (line (base:completion-session-line session))
         (start (base:completion-session-start-column session)))
    (when (and point
               (= (edit:cursor-line-number point) line)
               (>= (edit:cursor-column point) start))
      (multiple-value-bind (spec prefix)
          (base:completion-at-point buffer point)
        (cond
          ((null spec)
           (completion-end-session frame))
          ((base:completion-spec-async spec)
           (setf (base:completion-session-line session)
                 (base:completion-position-line
                  (base:completion-spec-start spec))
                 (base:completion-session-start-column session)
                 (base:completion-position-column
                  (base:completion-spec-start spec))
                 (base:completion-session-spec session) spec
                 (base:completion-session-prefix session) prefix)
           (completion-request frame session spec prefix))
          (t
           (let ((candidates (base:completion-candidates
                              spec prefix
                              :styles (base:completion-styles buffer))))
             (if (null candidates)
                 (completion-end-session frame)
                 (let ((new-line (base:completion-position-line
                                  (base:completion-spec-start spec)))
                       (new-start (base:completion-position-column
                                   (base:completion-spec-start spec))))
                   (setf (base:completion-session-line session) new-line
                         (base:completion-session-start-column session) new-start
                         (base:completion-session-spec session) spec
                         (base:completion-session-prefix session) prefix
                         (base:completion-session-items session) candidates
                         ;; 光是收窄，还没有把哪个候选写进缓冲区：选中项回到「没有」。
                         (base:completion-session-index session) -1
                         (base:completion-session-scroll session) 0)
                   (completion-session-scroll session)
                   (completion-session-repaint session)
                   (completion-session-show session))))))))))

;;; ---------------------------------------------------------------------------
