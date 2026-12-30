;;;; chat-live-pane.lisp --- 实时思考/回答的独立小窗格。
;;;;
;;;; 流式期间（模型还在吐 reasoning/text 分片）只在块小窗格里重画，转录区的 document
;;;; 不再每片都重投影、整篇重排。转录区只在「一步落成消息」时刷新（一回合几次）。
;;;;
;;;; 这样做的理由见 CHAT-LIVE-REFRESH 的测量：402 条消息时一次整段刷新 62~84ms
;;;; （会话投影 19~27ms + 整篇重排/重放 37~45ms），而 60ms 就排一次 —— frame 线程被
;;;; 占满，打字/移光标全在排队。小窗格只重画自己那几行，与历史长度无关。
(cl:in-package #:eikonal.editor.chat)

(defparameter +chat-live-line-count+ 4
  "实时小窗格显示几行正文（取最新的几行）。")

;;; 实时行高度改读 (UI-AI-LINE-HEIGHT)，见 APPEARANCE-UI.LISP。

(defparameter +chat-live-gap+ (round (* 6 *ui-scale*))
  "正文离窗格上/下沿的留白（像素）。")

(defun chat-live-height ()
  "小窗格展开时的高度：四行正文 + 下沿留白（随 :AI-LINE-HEIGHT 设置变）。"
  (+ (* +chat-live-line-count+ (ui-ai-line-height)) +chat-live-gap+))

(defparameter +chat-live-side-margin+ eikonal.editor.chat:+chat-transcript-side-margin+
  "实时正文离聊天列左右沿的空白：与转录区正文同一条左沿。")

(defparameter +chat-live-max-chars+ 2000
  "最多折多少字符（从末尾取）：思考可能几千字，小窗格只显示最新的几行，不必全折。")

(defparameter +chat-live-silence-warning-seconds+ 90.0
  "多久没有新的可见思考/回答分片后，在实时窗格里提示模型已经多久无新输出。

只做提示，不中断请求：模型偶尔会停顿几十秒才继续吐字；这个提示让人分得清
「模型没发新内容」和「eikonal 没刷新」。")

(defparameter +chat-live-hide-grace-seconds+ 6.0
  "实时正文清空后，小窗格先保留多久（秒）再收起。

回合里每完成一步都会先清空实时正文，下一步思考很快又填回来。若每次都立刻收起、
再展开，聊天列高度会反复变化，转录区每步都要整块重排/重画（2600 条消息实测
显示 ~430ms、隐藏 ~260ms，用户 2026-12-17 报「思考时依然卡顿」）。留一个宽限期
让相邻步骤的思考共用同一个展开状态；长工具调用超过宽限期后仍把空间还给转录区。")

(defvar *chat-live-hide-at* (make-hash-table :test #'eq)
  "FRAME -> 实时小窗格保留到什么时候（内部时间单位）；最后一个实时正文清空后计时。")

(declaim (ftype (function (t t) t) chat-live-schedule-hide-check))
(declaim (ftype (function () t) chat-warning-ink))

;;; ---------------------------------------------------------------------------
;;; 窗格
;;; ---------------------------------------------------------------------------

(defclass chat-live-pane (eikonal.clim:application-pane)
  ((width-cache :initform (make-hash-table)
                :accessor chat-live-pane-width-cache
                :documentation "字符 -> 宽度（像素）。跨帧复用：每帧只量新出现的字。")
   (width-cache-key :initform nil
                    :accessor chat-live-pane-width-cache-key
                    :documentation "缓存对应的字体（family/face/size）；换字体就清空。"))
  (:default-initargs
   :background eikonal.clim:+white+
   :display-function 'display-chat-live
   ;; 与转录区/状态行一样只在显式刷新时画（见 CHAT.LISP 里 :DISPLAY-TIME 那段长注释）。
   :display-time t
   :incremental-redisplay t
   :end-of-line-action :allow
   :end-of-page-action :allow)
  (:documentation
   "聊天列里实时思考/回答的那块小窗格：固定四行，显示最新几行，不参与转录区的版面。

有内容时展开成 +CHAT-LIVE-HEIGHT+；回合没在跑时 COMPOSE-SPACE 报 0 高，整块从
聊天列里消失，空间还给转录区。实时正文刚清空时还会保留
+CHAT-LIVE-HIDE-GRACE-SECONDS+ 秒，避免相邻步骤反复收起/展开导致转录区每步重排。"))

(defmethod eikonal.clim:compose-space ((pane chat-live-pane) &key width height)
  "展开着就报固定高度，否则 0 —— 空窗格（过了宽限期）不占地方。"
  (declare (ignore width height))
  (multiple-value-bind (current-width)
      (eikonal.clim:bounding-rectangle-size pane)
    (let* ((frame (with-noted-errors () (eikonal.clim:pane-frame pane)))
           (shown (and (typep frame 'eikonal) (frame-chat-live-shown-p frame)))
           (h (if shown (chat-live-height) 0)))
      (eikonal.clim:make-space-requirement
       :width (if (and (realp current-width) (plusp current-width))
                  current-width
                  *window-width*)
       :min-width 1
       :max-width eikonal.clim:+fill+
       :height h :min-height h :max-height h))))

;;; ---------------------------------------------------------------------------
;;; 内容：最新一段实时正文（回答优先，其次思考）
;;; ---------------------------------------------------------------------------

(defun chat-live-text (session)
  "小窗格该显示的内容；返回 (VALUES 文本 :TOOL / :ANSWER / :REASONING)，都没有给 NIL。

工具执行期间先显示工具名和参数预览（bash 就是命令），这样长 bash 的时候思考框
不是在等一段思考，而是直接交代现在跑的哪条命令。

只取实时槽的尾巴（比 +CHAT-LIVE-MAX-CHARS+ 多一个字符，让 `CHAT-LIVE-TAIL` 仍能
按换行切掉半行）。不读整串：长思考时每拍都拼整串会把 frame 线程拖进 O(n²)。"
  (let ((tool (eikonal.chat:chat-session-waiting-tool session))
        (preview (eikonal.chat:chat-session-waiting-tool-preview session))
        (answer-length (eikonal.chat:chat-session-live-answer-length session))
        (reasoning-length (eikonal.chat:chat-session-live-reasoning-length session)))
    (cond
      (tool (values (if preview (format nil "~a · ~a" tool preview) tool) :tool))
      ((plusp answer-length)
       (values (eikonal.chat:chat-session-live-answer-suffix
                session (1+ +chat-live-max-chars+))
               :answer))
      ((plusp reasoning-length)
       (values (eikonal.chat:chat-session-live-reasoning-suffix
                session (1+ +chat-live-max-chars+))
               :reasoning))
      (t (values nil nil)))))

(defun chat-live-format-silence (seconds)
  "把模型无新输出的秒数写成人看的样子。"
  (let ((seconds (max 0 (floor seconds))))
    (if (< seconds 60)
        (format nil "~d 秒" seconds)
        (multiple-value-bind (minutes rest) (floor seconds 60)
          (format nil "~d 分 ~2,'0d 秒" minutes rest)))))

(defun chat-live-silence-seconds (session)
  "距离最近一次可见实时分片的秒数；没有记录给 NIL。"
  (let ((at (and session (eikonal.chat:chat-session-live-output-at session))))
    (and at (eikonal.chat:chat-seconds-since at))))

(defun chat-live-silence-tick (session)
  "模型已经超过阈值没有新输出的整秒数；没到阈值给 NIL。"
  (let ((seconds (chat-live-silence-seconds session)))
    (when (and seconds (>= seconds +chat-live-silence-warning-seconds+))
      (floor seconds))))

(defun chat-live-silence-warning (session kind)
  "实时窗格该显示的「模型多久没有新输出」提示；不需要提示给 NIL。"
  (when (and session
             (eq (eikonal.chat:chat-session-state session) :running)
             (null (eikonal.chat:chat-session-waiting-tool session))
             (not (eikonal.chat:chat-session-awaiting-user-p session))
             (member kind '(:reasoning :answer) :test #'eq))
    (let ((tick (chat-live-silence-tick session)))
      (when tick
        (format nil "模型已 ~a无新输出" (chat-live-format-silence tick))))))

(defun chat-live-active-p (frame)
  "现在是不是该展开实时小窗格：回合跑着，而且确实有实时正文。

正文刚清空时在 `+CHAT-LIVE-HIDE-GRACE-SECONDS+` 内仍算展开，并把收起检查排在
宽限期到点；这样工具步骤之间的空档不会反复改变聊天列高度。"
  (let ((session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (if (and session
             (eq (eikonal.chat:chat-session-state session) :running))
        (multiple-value-bind (text kind)
            (chat-live-text session)
          (declare (ignore kind))
          (if (and text (plusp (length text)))
              (progn
                (setf (gethash frame *chat-live-hide-at*)
                      (+ (get-internal-real-time)
                         (round (* +chat-live-hide-grace-seconds+
                                   internal-time-units-per-second))))
                t)
              (let ((deadline (gethash frame *chat-live-hide-at*)))
                (if (and deadline (< (get-internal-real-time) deadline))
                    (progn
                      (when (fboundp 'chat-live-schedule-hide-check)
                        (with-noted-errors ()
                          (chat-live-schedule-hide-check frame deadline)))
                      t)
                    (progn
                      (remhash frame *chat-live-hide-at*)
                      nil)))))
        (progn
          (remhash frame *chat-live-hide-at*)
          nil))))

;;; ---------------------------------------------------------------------------
;;; 显示：把最新的几行折好、贴着底边画
;;; ---------------------------------------------------------------------------

(defun chat-live-char-width (pane character cache)
  "一个字符的宽度（像素），按字符缓存。

CACHE 跨帧复用（见 CHAT-LIVE-PANE 的 WIDTH-CACHE），所以一帧通常只需要量新出现的几个
字 —— 474 字的尾巴第一帧约 10ms，之后每帧一两毫秒。量不出来（窗格还没接上）时返回 0
且**不写缓存**，等接上再量。"
  (multiple-value-bind (width found)
      (gethash character cache)
    (if found
        width
        (let ((measured (with-noted-errors ()
                          (eikonal.clim:stream-character-width
                           pane (string character)))))
          (if measured
              (setf (gethash character cache) measured)
              0)))))

(defun chat-live-fit-line (pane text start width cache)
  "从 START 起折一行；返回 (VALUES 行尾下标 下一行起点)。

宽度按字符宽度累计。能在空白处断就在空白处断（英文词不劈开）；汉字没有空白，逐字断。
换行符本身不进正文。"
  (let* ((n (length text))
         (i start)
         (line-width 0)
         (last-space nil)
         (end nil))
    (loop while (< i n)
          do (let ((ch (char text i)))
               (cond
                 ((member ch '(#\Newline #\Return))
                  (setf end i)
                  (return))
                 ((and (plusp line-width)
                       (> (+ line-width (chat-live-char-width pane ch cache)) width))
                  (setf end (if (and last-space (< last-space i))
                                last-space
                                i))
                  (return))
                 (t
                  (incf line-width (chat-live-char-width pane ch cache))
                  (when (char= ch #\Space)
                    (setf last-space (1+ i)))
                  (incf i))))
          finally (setf end n))
    (let ((end (max (1+ start) end)))
      ;; 断在换行符上时跳过它；断在空白上时下一行从空白之后起。
      (values end (min n (max (1+ start) end))))))

(defun chat-live-wrap-lines (pane text width &optional cache)
  "把 TEXT 按 WIDTH 折成行（空行不占行）—— 只用于小窗格，不做全文排版。

CACHE 是字符宽度缓存（见 CHAT-LIVE-CHAR-WIDTH）；不给就为这一次折行建一个。"
  (let ((cache (or cache (make-hash-table)))
        (lines '())
        (start 0)
        (n (length text)))
    (loop while (< start n)
          do (multiple-value-bind (end next)
                 (chat-live-fit-line pane text start (max 1 width) cache)
               (let ((line (string-trim '(#\Space #\Tab)
                                        (subseq text start end))))
                 (unless (zerop (length line))
                   (push line lines)))
               (setf start next))
             ;; 断点处的空白/换行不留在下一行开头。
             (loop while (and (< start n)
                              (member (char text start)
                                      '(#\Space #\Tab #\Newline #\Return)))
                   do (incf start)))
    (nreverse lines)))

(defun chat-live-tail (text)
  "取 TEXT 的末尾一段（到 +CHAT-LIVE-MAX-CHARS+ 为止），从换行处起，避免半行。"
  (let ((n (length text)))
    (if (<= n +chat-live-max-chars+)
        text
        (let* ((start (- n +chat-live-max-chars+))
               (newline (position #\Newline text :start start)))
          (subseq text (or newline start))))))

(defun display-chat-live (frame pane)
  "小窗格的显示函数：画最新几行实时正文，贴着底边（最新一行在最下）。

思考用次要信息墨色（灰），正式回答用正文黑 —— 与转录区里「思考」行的观感一致。
"
  (declare (ignore frame))
  (let* ((frame (with-noted-errors () (eikonal.clim:pane-frame pane)))
         (session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (when (and session (frame-chat-live-shown-p frame))
      (multiple-value-bind (text kind)
          (chat-live-text session)
        (when (and text (plusp (length text)))
          (let* ((pane-width (eikonal.clim:bounding-rectangle-width pane))
                 (pane-height (eikonal.clim:bounding-rectangle-height pane))
                 (width (max 1 (- pane-width (* 2 +chat-live-side-margin+)))))
            ;; 太窄时不画：宽度 1 会把尾巴折成几千个单字行，白费功夫（布局刚开始时
            ;; 窗格宽还是 0/1）。
            (when (> width 24)
              (let* ((style (eikonal.editor.surface:document-surface-base-text-style pane))
                     (style-key (list (eikonal.clim:text-style-family style)
                                      (eikonal.clim:text-style-face style)
                                      (eikonal.clim:text-style-size style)))
                     (cache (chat-live-pane-width-cache pane)))
                (unless (equal style-key (chat-live-pane-width-cache-key pane))
                  (clrhash cache)
                  (setf (chat-live-pane-width-cache-key pane) style-key))
                (let* ((warning (chat-live-silence-warning session kind))
                       (max-lines (if warning
                                      (max 1 (1- +chat-live-line-count+))
                                      +chat-live-line-count+))
                       (lines (last (chat-live-wrap-lines
                                     pane (chat-live-tail text) width cache)
                                    max-lines))
                       (count (length lines))
                       (warning-lines (if warning 1 0))
                       (ascent (eikonal.clim:text-style-ascent style pane))
                       (top (- pane-height +chat-live-gap+
                             (* (+ count warning-lines) (ui-ai-line-height))))
                       (ink (if (member kind '(:reasoning :tool))
                                (eikonal.editor.chat:chat-meta-ink)
                                eikonal.clim:+black+)))
                (when (or warning (plusp count))
                  ;; CG1.4：实时窗格用 updating-output；内容/宽度/字体没变时
                  ;; CLIM 选旧记录，不重画这四行。
                  ;; 缓存键按内容比（EQUAL）：实时文本现在每次都是新的尾巴串，
                  ;; 用默认的 EQL 会每帧都 miss；KIND 决定思考灰/回答黑，也要进键。
                  (eikonal.clim:updating-output
                      (pane :unique-id :chat-live
                            :cache-value (list text width count style-key warning kind)
                            :cache-test #'equal)
                    (eikonal.clim:with-drawing-options
                        (pane :text-style style)
                      (when warning
                        (eikonal.clim:draw-text*
                         pane warning
                         +chat-live-side-margin+
                         (+ top ascent)
                         :ink (chat-warning-ink)))
                      (eikonal.clim:with-drawing-options
                          (pane :ink ink)
                        (loop for line in lines
                              for index from 0
                              do (eikonal.clim:draw-text*
                                  pane line
                                  +chat-live-side-margin+
                                  (+ top
                                     (* (+ warning-lines index)
                                        (ui-ai-line-height))
                                     ascent))))))))))))))))

;;; ---------------------------------------------------------------------------
;;; 显示 / 隐藏与重画
;;; ---------------------------------------------------------------------------

;; 转录区的刷新在本文件之后（CHAT-SURFACE-SUPPORT.LISP）；显隐要从那边同步进来。
(declaim (ftype (function (t &key (:follow t) (:force-follow t) (:full t) (:immediate t)) t) eikonal.editor.chat:refresh-chat-transcript))

(defvar *chat-live-relayout-guard* nil
  "从转录区刷新里同步显隐时绑成 T：重排由调用方接在后面重画，不再递归刷新一次。")

(defun chat-live-relayout (frame)
  "实时窗格的显隐变了：只重排聊天这一列，把高度在转录区与小窗格之间让出来。

和 CHAT-COMPOSER-RELAYOUT 同一条路（`:RESIZE-FRAME` 必须为 NIL，否则会去重设整个
窗口）：先清掉窗格自己的空间要求缓存，再按当前矩形重排聊天列。重排之后转录区换了
高度，让它自己重画一次，免得留下上一帧的墨迹 —— 这只在展开/收起时各发生一次，
不在每片分片上。

从 `CHAT-TRANSCRIPT-SURFACE-REFRESH` 同步进来时（GUARD 为真）不在这里重画：调用方
正在刷新转录区，重排完接着画的就是新尺寸。"
  (let ((pane (frame-chat-live-pane frame))
        (rack (frame-chat-rack frame)))
    (when (and pane (eikonal.clim:sheet-grafted-p pane))
      (with-noted-errors ()
        (eikonal.clim:change-space-requirements pane :resize-frame nil))
      (when rack
        (multiple-value-bind (width height)
            (eikonal.clim:bounding-rectangle-size
             (eikonal.clim:sheet-region rack))
          (when (and (plusp width) (plusp height))
            (with-noted-errors ()
              (eikonal.clim:allocate-space rack width height)))))
      ;; 转录区已经排了一次重画（一步落成消息时 NOTE-CHAT-MESSAGE-LIVE 会排）就
      ;; 别再补一次：那条命令排在这次后面，重排完它会按新高度画。没有排才自己补。
      (let ((queued (eikonal.clim.sys:with-lock-held ((frame-chat-ui-lock frame))
                      (frame-chat-refresh-queued frame))))
        (unless (or *chat-live-relayout-guard* queued)
          (with-noted-errors () (eikonal.editor.chat:refresh-chat-transcript frame)))))))

(defun chat-live-set-shown (frame shown)
  "把实时窗格设成展开/收起；真的变了才重排。"
  (when (and (typep frame 'eikonal)
             (not (eq (frame-chat-live-shown-p frame) shown)))
    (setf (frame-chat-live-shown-p frame) (and shown t))
    (with-noted-errors () (chat-live-relayout frame))))

(defun chat-live-sync-shown (frame)
  "按当前会话同步实时窗格的显隐（切会话 / 回合收尾都会走到）。

由 `REFRESH-CHAT-TRANSCRIPT` 开头调用：那时还没重画转录区，先按需重排，然后同一次
刷新就按新高度画出来。"
  (when (typep frame 'eikonal)
    (let ((*chat-live-relayout-guard* t))
      (chat-live-set-shown frame (chat-live-active-p frame)))))

(defun refresh-chat-live-pane (frame)
  "重画实时小窗格（必要时展开/收起）。**不碰转录区的 document。**

流式分片、回合状态变化都走这里；每片只折几行字、画四行，与历史长度无关。"
  (when (typep frame 'eikonal)
    ;; 对话区上方那条「当前任务」卡片跟着回合状态走（见 CHAT-TASK-HEADER.LISP）。
    ;; 任务卡在另一个文件里（CHAT-TASK-HEADER.LISP，排在后面加载），这里只是运行期调用。
    (with-noted-errors () (chat-task-header-sync frame))
    (chat-live-set-shown frame (chat-live-active-p frame))
    (let ((pane (frame-chat-live-pane frame)))
      (when (and pane
                 (frame-chat-live-shown-p frame)
                 (eikonal.clim:sheet-grafted-p pane))
        (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))
  nil)

(defun install-chat-live-pane (frame)
  "造（或复用）实时小窗格；它从第一帧就挂在聊天列里，没内容时高度为 0。"
  (or (frame-chat-live-pane frame)
      (let ((pane (eikonal.clim:make-pane 'chat-live-pane
                                          :text-style *chat-text-style*)))
        (setf (frame-chat-live-pane frame) pane)
        pane)))
