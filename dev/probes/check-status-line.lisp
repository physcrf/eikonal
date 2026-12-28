;;; 底部状态栏：行号跟着上下移动刷新，且不再把 NIL 当缓冲区（用户 2026-12-04 报）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-status-line.lisp
;;;
;;; 两个报告：
;;;
;;; 1. 「编辑面板下方显示错误 1」：`.eikon` 页面（tree 文档，没有 buffer）按 Esc 走到
;;;    ESCAPE-COMMAND 的 `(chats-buffer-p (current-buffer))`，NIL 照样去问
;;;    BUFFER-MODE，NO-APPLICABLE-METHOD 被 WITH-NOTED-ERRORS 记进错误收件箱，
;;;    当时底部就画红字「错误 1」（2026-12-28 起内部 noted error 不再占底栏）。
;;; 2. 「光标上下移动的时候行数不变，需要左右移动一下才刷新」：上下移动命令在命令
;;;    边界关掉了整帧重画（COMMAND-INHIBITS-FRAME-REDISPLAY-P），底部 info 窗格于是
;;;    停在旧值；左右在编辑区走的是另一条命令（不抑制），所以一按左右就"好"了。
;;;
;;; 判据都在离屏 frame 里取：错误收件箱计数、info 窗格 display-function 的调用次数
;;; 与它算出来的行标签。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun wait-until (predicate &key (seconds 15))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defparameter *dir*
  (uiop:ensure-directory-pathname
   (merge-pathnames "eikonal-status-line/" (uiop:temporary-directory))))
(defparameter *page* (merge-pathnames "four-lines.eikon" *dir*))

(defun write-fixture ()
  "四段各一行的页面：上下移动一次就是换一个视觉行。

  正文必须写限定名（无前缀的 `document` 会 intern 到页面包，整页读成占位）。"
  (ensure-directories-exist *page*)
  (with-open-file (out *page* :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (write-string "(preamble :version 1 :requires ())
(document
\"one\"
:line
\"two\"
:line
\"three\"
:line
\"four\")
"
                  out)))

(defvar *frame* nil)
(defvar *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal status line probe"))

(defun on-frame (thunk)
  "在 frame 线程上跑 THUNK（命令执行、焦点、重画都只能在那里做）。"
  (eikonal.editor.platform:editor-call-on-frame
   *frame*
   (lambda ()
     (handler-bind ((error (lambda (condition)
                             (format t "~&@@@ 探针内部错误：~a~%" condition)
                             (sb-debug:print-backtrace :count 20))))
       (funcall thunk)))
   :seconds 20))

(defun surface () (eikonal.editor.api:frame-main-surface-pane *frame*))
(defun info-pane () (eikonal.editor.base::frame-editor-info *frame*))
(defun caret-line ()
  "光标所在逻辑行（1 起）：数 document 里光标 index 之前的 line-break 节点。"
  (let* ((pane (surface))
         (session (eikonal.editor.surface:document-surface-session pane))
         (document (and session (eikonal.base:session-document session)))
         (caret (eikonal.editor.surface:document-surface-caret pane)))
    (when (and document caret)
      (let* ((index (eikonal.document:document-position-index caret))
             (nodes (eikonal.document:document-nodes document)))
        (1+ (loop for i below (min index (length nodes))
                  count (typep (elt nodes i)
                               'eikonal.document:line-break)))))))

(defun count-presentations (record)
  "递归数 RECORD 里的 presentation 记录；info 条的错误数要走这个命中路径。"
  (let ((count (if (typep record 'eikonal.clim:presentation) 1 0)))
    (map nil (lambda (child) (incf count (count-presentations child)))
         (eikonal.clim:output-record-children record))
    count))

;; 「移动期间 info 窗格被重画了几次」——由 frame 线程上的 shim 写，探针线程读。
(defvar *info-calls* 0)
(defvar *info-segments* nil)

(defun move-down-and-count ()
  "在 frame 线程里：光标回到第一行，装 shim，走一次 :DOWN，拆 shim，记下计数。

  shim 在 THUNK 返回前拆掉：`editor-call-on-frame` 外面还套着一条不抑制重画的
  命令（COM-EDITOR-BRIDGE-READ），它自己会在命令边界把状态栏刷一遍 —— 那一刷不
  属于「按一下下」的成本，也不算这条判据的证据。"
  (on-frame
   (lambda ()
     (let* ((eikonal.clim:*application-frame* *frame*)
            (pane (info-pane))
            (original (eikonal.clim.internals::pane-display-function pane))
            (calls 0)
            (segments nil))
       (eikonal.editor.surface:document-surface-goto-position
        (surface) (eikonal.document:make-document-position 0 0) :direction :up)
       (unwind-protect
            (progn
              (setf (eikonal.clim.internals::pane-display-function pane)
                    (lambda (frame pane)
                      (incf calls)
                      (setf segments
                            (multiple-value-list
                             (eikonal.editor.base::editor-status-segments frame)))
                      (funcall original frame pane)))
              (eikonal.editor.surface:document-surface-move-caret (surface) :down))
         (setf (eikonal.clim.internals::pane-display-function pane) original)
         (setf *info-calls* calls
               *info-segments* segments))))))

(unwind-protect
     (progn
       (check "离屏 frame 起来了"
              (and (wait-until (lambda () (and *frame* (surface))))
                   (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes *frame*))))))
       (write-fixture)
       (let ((eikonal.clim:*application-frame* *frame*))
         (eikonal.editor.api:open-path (namestring *page*)))
       (check "打开了四行测试页"
              (wait-until
               (lambda ()
                 (let* ((pane (surface))
                        (session (and pane
                                      (eikonal.editor.api:document-surface-session pane)))
                        (document (and session
                                       (eikonal.editor.api:session-document session)))
                        (layout (and pane
                                     (eikonal.editor.surface:document-surface-layout pane))))
                   (and document
                        (= 7 (length (eikonal.document:document-nodes document)))
                        layout
                        (= 4 (length (eikonal.typesetting:layout-lines layout)))))))
              (namestring *page*))
       ;; 用户 2026-12-05：「编辑面板 info 的 emoji 我记得是一个写字板？但是现在
       ;; 显示的是 </>」。`.eikon` 页是树文档、主模式名 `eikon`，早先的模式表把它
       ;; 划进代码，info 栏于是画了尖括号。这里在真 frame 上钉一次。
       (check "info 栏给 .eikon 页面画文档图标（写字板，不是 </>）"
              (eq :document (eikonal.editor.base::status-icon-kind *frame*))
              (format nil "~s" (eikonal.editor.base::status-icon-kind *frame*)))

       (on-frame (lambda ()
                   (let ((eikonal.clim:*application-frame* *frame*))
                     (eikonal.editor.surface:focus-frame-on *frame* :editor))))
       (check "光标在页面第一行" (= 1 (or (caret-line) 0)) (caret-line))

       ;; 抑制表里确实有上下移动命令 —— 这就是「命令自己重画、命令边界不重画」的来源，
       ;; 也是为什么状态栏只能由光标移动这一侧补刷。
       (check "com-document-surface-down 抑制整帧重画"
              (eikonal.clim.esa.frame:command-inhibits-frame-redisplay-p
               *frame* (list 'eikonal.editor.surface:com-document-surface-down)))

       ;; 编辑命令也走 %DOCUMENT-EDITOR-AFTER-EDIT 的局域重画，并自己刷了底栏；
       ;; 命令边界再整帧重放一次会拖慢连续退格/删行（后面的方向键排队等）。
       (check "文档编辑命令抑制整帧重画"
              (every (lambda (command)
                       (eikonal.clim.esa.frame:command-inhibits-frame-redisplay-p
                        *frame* (list command)))
                     '(eikonal.editor.surface:com-document-editor-backspace
                       eikonal.editor.surface:com-document-editor-insert
                       eikonal.editor.surface:com-document-editor-kill-whole-line)))

       ;; 报告 2：移动本身要把 info 窗格刷成新的行号。
       (move-down-and-count)
       (check "下移后状态栏重画了" (>= *info-calls* 1)
              (format nil "calls=~d" *info-calls*))
       (check "状态栏算出的行标签是 L2 50%（行号 + 全文百分比）"
              (equal "L2 50%" (fourth *info-segments*))
              (format nil "~s" (fourth *info-segments*)))
       (check "光标真的到了第二行" (= 2 (or (caret-line) 0)) (caret-line))

       ;; 报告 1：NIL 不是缓冲区，谓词应当直接答 NIL，不往错误收件箱记东西。
       (let ((before (eikonal.conditions:error-inbox-count)))
         (check "chats-buffer-p NIL 答 NIL"
                (null (eikonal.editor.chat:chats-buffer-p nil)))
         (check "chats-buffer-p NIL 不记错误"
                (= before (eikonal.conditions:error-inbox-count))
                (format nil "~d -> ~d" before
                        (eikonal.conditions:error-inbox-count))))

       ;; 底栏「错误 N」只数用户可见错误：WITH-NOTED-ERRORS 吞掉的内部失败不占
       ;; 底栏（2026-12-28：与用户无关就不再显示）；用户可见错误才占。同时确认
       ;; info 条直接绘制后 presentation 历史没丢：有用户错误时保留，清掉后一起清掉。
       (if (member :errors (eikonal.editor.base::ui-info-bar-segments))
           (progn
             (eikonal.conditions:clear-error-inbox)
             (eikonal.base:clear-user-error-inbox)
             (eikonal.conditions:with-noted-errors ("check-status-line presentation")
               (error "check-status-line presentation probe"))
             (on-frame (lambda ()
                         (eikonal.editor.base::refresh-editor-info-pane *frame*)))
             (check "内部 noted error 不占 info 栏错误数"
                    (zerop (count-presentations
                            (eikonal.clim:stream-output-history (info-pane)))))
             (eikonal.base:present-user-error
              :eval
              :detail "check-status-line presentation probe"
              :show nil)
             (on-frame (lambda ()
                         (eikonal.editor.base::refresh-editor-info-pane *frame*)))
             (check "用户可见错误在 info 条留下 presentation 记录"
                    (plusp (count-presentations
                            (eikonal.clim:stream-output-history (info-pane)))))
             (eikonal.base:clear-user-error-inbox)
             (on-frame (lambda ()
                         (eikonal.editor.base::refresh-editor-info-pane *frame*)))
             (check "清掉用户可见错误后 info 条不再保留 presentation 记录"
                    (zerop (count-presentations
                            (eikonal.clim:stream-output-history (info-pane)))))
             (eikonal.conditions:clear-error-inbox))
           (format t "~&@@@ 跳过错误 presentation 检查：info-bar-segments 不含 :errors~%"))

       ;; 成本：状态栏那一小块自己重画的耗时（抑制表就是为按键成本加的，不能把
       ;; 30ms 换成另一种 30ms）。连跑 50 次取平均，别拿 1ms 的时钟粒度当结论。
       (if (fboundp 'eikonal.editor.base::refresh-editor-info-pane)
           (let* ((count 50)
                  (start (get-internal-real-time))
                  (elapsed
                    (progn
                      (on-frame
                       (lambda ()
                         (dotimes (i count)
                           (eikonal.editor.base::refresh-editor-info-pane *frame*))))
                      (- (get-internal-real-time) start)))
                  (per-call (* 1000.0 (/ elapsed count internal-time-units-per-second))))
             ;; 数字只作信息：这台机器/离屏环境不同，2ms 旧阈值会偶发波动，
             ;; 功能性检查才是本探针的判据。
             (format t "~&@@@ 状态栏单次重画平均 ~,2f ms（~d 次，信息）~%"
                     per-call count))
           (check "有状态栏局部重画的入口"
                  (fboundp 'eikonal.editor.base::refresh-editor-info-pane)
                  "REFRESH-EDITOR-INFO-PANE 还没定义")))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*))
    (ignore-errors
      (wait-until (lambda () (not (eikonal.clim:frame-state *frame*))) :seconds 5)))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:disown-frame
                    (eikonal.clim:frame-manager *frame*) *frame*)))
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (uiop:delete-directory-tree *dir* :validate t)))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ STATUS-LINE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ STATUS-LINE-FAILED~%") (uiop:quit 1)))
