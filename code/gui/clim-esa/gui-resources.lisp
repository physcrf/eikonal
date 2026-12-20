;;;; gui-resources.lisp --- 按需仪表盘（B10）：输入延迟、重画时间、内存、fd、线程、错误数。
;;;;
;;;; 不设常驻 HUD：数据只在 M-x eikonal.editor.platform:show-resources 时读一次。输入延迟与重画时间用
;;;; HANDLE-EVENT / HANDLE-REPAINT 的 :around 采样（每帧一个环形样本表），
;;;; 资源数字直接读 /proc 与 SBCL 运行时；读不到就少画一项，不猜。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 采样环
;;; ---------------------------------------------------------------------------

(defparameter *resource-sample-limit* 256
  "输入延迟/重画时间各保留多少个样本（每帧）；够算 p95，又不攒常驻内存。")

(defvar *resource-samples* (make-hash-table :test #'eq)
  "frame -> (:input MS… :repaint MS…)，newest-first，每个列表最多 LIMIT 条。")

(defvar *resource-samples-lock*
  (eikonal.clim.sys:make-lock "eikonal resource samples")
  "红显示线程与命令线程都会写；读侧复制一份再算。")

(defun %resource-now-ms ()
  (round (* 1000 (/ (get-internal-real-time)
                    internal-time-units-per-second))))

(defun %resource-note-sample (frame kind ms)
  "记一条 KIND（:input/:repaint）样本；FRAME 为空时丢弃。"
  (when frame
    (eikonal.clim.sys:with-lock-held (*resource-samples-lock*)
      (let* ((entry (gethash frame *resource-samples*))
             (samples (cons ms (getf entry kind)))
             (limit *resource-sample-limit*))
        (when (> (length samples) limit)
          (setf samples (subseq samples 0 limit)))
        (setf (getf entry kind) samples
              (gethash frame *resource-samples*) entry)))))

(defun %resource-percentile (sorted fraction)
  "SORTED 升序，取 FRACTION 分位（最近秩）。"
  (let ((count (length sorted)))
    (when (plusp count)
      (nth (min (1- count)
                (floor (* fraction (1- count))))
           sorted))))

(defun %resource-summary (samples)
  "MS 列表（newest-first）→ (:samples :p50 :p95 :max)；空表给 NIL。"
  (when samples
    (let ((sorted (sort (copy-list samples) #'<)))
      (list :samples (length sorted)
            :p50 (%resource-percentile sorted 0.50)
            :p95 (%resource-percentile sorted 0.95)
            :max (car (last sorted))))))

(defun %resource-frame-samples (frame kind)
  (eikonal.clim.sys:with-lock-held (*resource-samples-lock*)
    (copy-list (getf (gethash frame *resource-samples*) kind))))

(defun input-latency-summary (&optional (frame eikonal.clim:*application-frame*))
  "当前 FRAME 的输入处理耗时（ms）的 p50/p95/max；没有样本给 NIL。"
  (%resource-summary (%resource-frame-samples frame :input)))

(defun repaint-time-summary (&optional (frame eikonal.clim:*application-frame*))
  "当前 FRAME 的重画耗时（ms）的 p50/p95/max；没有样本给 NIL。"
  (%resource-summary (%resource-frame-samples frame :repaint)))

(defmethod eikonal.clim:handle-event :around
    ((sheet eikonal.clim:sheet) (event eikonal.clim:key-press-event))
  "B10：键事件从分发到处理完的耗时；只采样，不改变行为。"
  (let ((start (get-internal-real-time)))
    (unwind-protect (call-next-method)
      (%resource-note-sample
       (eikonal.editor.surface:%input-trace-frame sheet) :input
       (round (* 1000 (/ (- (get-internal-real-time) start)
                         internal-time-units-per-second)))))))

(defmethod eikonal.clim:handle-event :around
    ((sheet eikonal.clim:sheet) (event eikonal.clim:pointer-button-press-event))
  "B10：指针按下同键事件一样采样（一次点击也算输入延迟）。"
  (let ((start (get-internal-real-time)))
    (unwind-protect (call-next-method)
      (%resource-note-sample
       (eikonal.editor.surface:%input-trace-frame sheet) :input
       (round (* 1000 (/ (- (get-internal-real-time) start)
                         internal-time-units-per-second)))))))

(defmethod eikonal.clim:handle-repaint :around
    ((sheet eikonal.clim:sheet) region)
  "B10：一次 HANDLE-REPAINT 的耗时（按窗格记，p95 反映最慢的那批重画）。"
  (declare (ignore region))
  (let ((start (get-internal-real-time)))
    (unwind-protect (call-next-method)
      (%resource-note-sample
       (eikonal.editor.surface:%input-trace-frame sheet) :repaint
       (round (* 1000 (/ (- (get-internal-real-time) start)
                         internal-time-units-per-second)))))))

;;; ---------------------------------------------------------------------------
;;; 资源快照
;;; ---------------------------------------------------------------------------

(defun %resource-file-string (path)
  ; swallow-ok: 资源诊断/状态采样；读不到就少显示一项
  (ignore-errors
    (with-open-file (in path :direction :input :external-format :ascii)
      (with-output-to-string (out)
        (loop for character = (read-char in nil nil)
              while character
              do (write-char character out))))))

(defun %resource-rss-mb ()
  "/proc/self/statm 的 resident 页数 × 页大小；读不到给 NIL。"
  (let ((text (%resource-file-string #p"/proc/self/statm")))
    (when text
      (let ((fields (uiop:split-string text :separator '(#\Space #\Tab #\Newline))))
        (when (second fields)
          ; swallow-ok: 资源诊断/状态采样；读不到就少显示一项
          (ignore-errors
            (round (* (parse-integer (second fields))
                      4096)
                   1048576)))))))

(defun %resource-fd-count ()
  "/proc/self/fd 的条目数（含目录自身）；读不到给 NIL。"
  ; swallow-ok: 资源诊断/状态采样；读不到就少显示一项
  (ignore-errors (length (directory #p"/proc/self/fd/*"))))

(defun %resource-thread-count ()
  (length (sb-thread:list-all-threads)))

(defparameter *resource-history-limit* 128
  "F4：长会话资源采样的条数上限（约每小时 120 条 @30s 间隔）。")

(defparameter *resource-sample-interval-seconds* 30
  "两次资源采样之间的最小间隔；状态栏每帧都会调 RECORD-RESOURCE-SAMPLE，
  真正记录由这个间隔节流，所以采样本身很便宜。")

(defvar *resource-history* '()
  "Newest-first 资源样本：(:TIME :RSS-MB :FDS :THREADS :ERRORS)。
  进程级（不是每帧）：fd/线程/内存是进程的资源，会话共享同一条曲线。")

(defun clear-resource-history ()
  "清空长会话资源曲线（drill/测试用），返回清掉的条数。"
  (eikonal.clim.sys:with-lock-held (*resource-samples-lock*)
    (let ((count (length *resource-history*)))
      (setf *resource-history* '())
      count)))

(defun record-resource-sample (&key force)
  "记一条进程资源样本；FORCE 绕过 30s 节流。返回是否记录。

  F4 的「长会话内存曲线」：只在状态栏重画时被调用，不新开线程；节流后每秒
  多次重画也只记一条。RSS/fd/线程读不到时该项为 NIL，不做假数字。"
  (let ((now (get-universal-time)))
    (eikonal.clim.sys:with-lock-held (*resource-samples-lock*)
      (let ((last (first *resource-history*)))
        (if (and (not force)
                 last
                 (< (- now (getf last :time)) *resource-sample-interval-seconds*))
            nil
            (progn
              (push (list :time now
                          :rss-mb (%resource-rss-mb)
                          :fds (%resource-fd-count)
                          :threads (%resource-thread-count)
                          :errors (eikonal.conditions:error-inbox-count))
                    *resource-history*)
              (when (> (length *resource-history*) *resource-history-limit*)
                (setf *resource-history*
                      (subseq *resource-history* 0 *resource-history-limit*)))
              t))))))

(defun resource-history-summary ()
  "长会话资源曲线的摘要：样本数、跨度、RSS 首/末/峰、fd/线程首末。"
  (eikonal.clim.sys:with-lock-held (*resource-samples-lock*)
    (when *resource-history*
      (let* ((oldest (car (last *resource-history*)))
             (newest (first *resource-history*))
             (rss (loop for entry in *resource-history*
                        for value = (getf entry :rss-mb)
                        when value collect value)))
        (list :samples (length *resource-history*)
              :span-seconds (- (getf newest :time) (getf oldest :time))
              :rss-first (getf oldest :rss-mb)
              :rss-last (getf newest :rss-mb)
              :rss-peak (and rss (reduce #'max rss))
              :fds-first (getf oldest :fds)
              :fds-last (getf newest :fds)
              :threads-first (getf oldest :threads)
              :threads-last (getf newest :threads))))))

(defun turn-thread-rows ()
  "B5.1：正在跑聊天回合的线程，只读清单。

  Reads the live session slots instead of keeping a second registry: the turn
  thread is already stored per session, and a supervisor view does not need a new
  source of truth.  A session whose thread died without cleanup would show up as
  absent here; the B5.3 self-check will turn that into a repair."
  (let ((rows '()))
    ; swallow-ok: 资源诊断/状态采样；读不到就少显示一项
    (dolist (session (ignore-errors (eikonal.chat:all-chat-sessions)) (nreverse rows))
      ; swallow-ok: 资源诊断/状态采样；读不到就少显示一项
      (let ((thread (ignore-errors (eikonal.chat:chat-session-turn-thread session))))
        ; swallow-ok: 资源诊断/状态采样；读不到就少显示一项
        (when (and thread (ignore-errors (bt:thread-alive-p thread)))
          (push (list :session session
                      :thread thread
                      ; swallow-ok: 资源诊断/状态采样；读不到就少显示一项
                      :state (ignore-errors (eikonal.chat:chat-session-state session)))
                rows))))))

(defun resource-snapshot ()
  "B10 的一次性读数：内存/fd/线程/错误数，加上输入与重画的 p50/p95。"
  (list :rss-mb (%resource-rss-mb)
        :dynamic-space-mb (round (sb-ext:dynamic-space-size) 1048576)
        ; swallow-ok: 资源诊断/状态采样；读不到就少显示一项
        :bytes-consed-mb (ignore-errors
                           (round (sb-ext:get-bytes-consed) 1048576))
        :fds (%resource-fd-count)
        :threads (%resource-thread-count)
        :errors (eikonal.conditions:error-inbox-count)
        :input (input-latency-summary)
        :repaint (repaint-time-summary)))

;;; ---------------------------------------------------------------------------
;;; 帮助页与命令
;;; ---------------------------------------------------------------------------

(defun help-render-resources (out)
  "B10 仪表盘：资源数字 + 输入/重画 p50/p95。没有样本的项写「还没有样本」。"
  (help-out-title out "仪表盘（按需）")
  (let ((snapshot (resource-snapshot)))
    (help-out-field out "RSS"
                    (or (getf snapshot :rss-mb) "（读不到）"))
    (help-out-field out "动态空间"
                    (format nil "~a MiB" (getf snapshot :dynamic-space-mb)))
    (help-out-field out "已 cons"
                    (or (getf snapshot :bytes-consed-mb) "（读不到）"))
    (help-out-field out "打开 fd" (or (getf snapshot :fds) "（读不到）"))
    (help-out-field out "线程" (or (getf snapshot :threads) "（读不到）"))
    (help-out-field out "error inbox" (getf snapshot :errors))
    (help-out-title out "回合线程（B5 登记）")
    (let ((rows (turn-thread-rows)))
      (if rows
          (dolist (row rows)
            (help-out-field out
                            (format nil "~a" (getf row :state))
                            (format nil "~a" (getf row :thread))))
          (help-out-field out "—" "没有正在跑的回合线程")))
    ; swallow-ok: 资源诊断/状态采样；读不到就少显示一项
    (let ((stale (ignore-errors (eikonal.chat:chat-stale-turn-sessions))))
      (help-out-field out "陈旧回合"
                      (if stale
                          (format nil "~d 个（M-x eikonal.editor.platform:repair-stale-turns）"
                                  (length stale))
                          "无（:running 但线程已不在的会话）")))
    (let ((trend (resource-history-summary)))
      (help-out-line out "")
      (help-out-field out "长会话曲线"
                      (if trend
                          (format nil "~d 样本 / ~ds；RSS ~a→~a MB（峰 ~a）；fd ~a→~a；线程 ~a→~a"
                                  (getf trend :samples) (getf trend :span-seconds)
                                  (getf trend :rss-first) (getf trend :rss-last)
                                  (getf trend :rss-peak)
                                  (getf trend :fds-first) (getf trend :fds-last)
                                  (getf trend :threads-first) (getf trend :threads-last))
                          "还没有样本（状态栏重画时每 30s 记一条）")))
    (dolist (kind '(:input :repaint))
      (let ((summary (getf snapshot kind)))
        (help-out-line out "")
        (help-out-field
         out (if (eq kind :input) "输入延迟（ms）" "重画时间（ms）")
         (if summary
             (format nil "p50 ~a / p95 ~a / max ~a（~a 次采样）"
                     (getf summary :p50) (getf summary :p95) (getf summary :max)
                     (getf summary :samples))
             "还没有样本（先敲几个键/重画几次）")))))
  (help-out-line out "")
  (help-out-line out "数据只在打开本页时读取；不常驻 HUD，也不写盘。")
  out)
