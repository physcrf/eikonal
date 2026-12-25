;;; 聊天面板底下那行状态：回合计时、token 用量、「回到底部」箭头。
;;;
;;; 从 chat.lisp 拆出来：状态行只读会话槽与 frame 上的状态，和对话绘制是两件事。
;;; 状态函数在 chat.lisp 之后加载；chat.lisp 里对它们的调用有 ftype 声明。
(cl:in-package #:eikonal.editor.chat)

;;; ---------------------------------------------------------------------------
;;; 底下那行状态：这一回合跑了多久 / 上一个回合的 token 用量
;;; ---------------------------------------------------------------------------

(defun chat-format-duration (seconds)
  "秒数写成人看的样子：不到一分钟「12.3 秒」，到了就「1 分 05 秒」。"
  (let ((seconds (max 0 seconds)))
    (if (< seconds 60)
        (format nil "~,1f 秒" seconds)
        (multiple-value-bind (minutes rest) (floor seconds 60)
          (format nil "~d 分 ~2,'0d 秒" minutes (round rest))))))

(defun chat-format-usage (usage)
  "token 用量写成一段话：输入 / 输出 / 合计（有思考与缓存那几项也带上）。NIL 给 NIL。"
  (when usage
    (format nil "~@[输入 ~:d~]~@[ / 输出 ~:d~]~@[ / 合计 ~:d~]~@[ / 思考 ~:d~]~@[ / 缓存读 ~:d~]~@[ / 缓存写 ~:d~]"
            (getf usage :uncached-input-tokens)
            (getf usage :output-tokens)
            (getf usage :total-tokens)
            (getf usage :reasoning-tokens)
            (getf usage :cache-read-tokens)
            (getf usage :cache-write-tokens))))

(defun chat-format-compact-tokens (count)
  "Token 数写成紧凑的 `1.2k` / `1.5M`；整数原样。"
  (cond ((null count) nil)
        ((< count 1000) (format nil "~d" count))
        ((< count 1000000) (format nil "~,1fk" (/ count 1000.0)))
        (t (format nil "~,1fM" (/ count 1000000.0)))))

(defun chat-format-speed (usage elapsed)
  "输出速度（tok/s）：OUTPUT / ELAPSED；缺一项就不写。"
  (let ((output (and usage (getf usage :output-tokens))))
    (when (and output (plusp output) elapsed (plusp elapsed))
      (format nil "~,1f tok/s" (/ output (float elapsed 1.0d0))))))

(defun chat-format-cache-hit (usage)
  "缓存命中百分比：CACHE-READ / (UNCACHED + CACHE-READ + CACHE-WRITE)。

没有缓存读数、或分母为 0 就给 NIL；四舍五入到整数，满 100 不写成 99.9。"
  (let* ((read (and usage (getf usage :cache-read-tokens)))
         (billed (and read
                      (+ (or (getf usage :uncached-input-tokens) 0)
                         read
                         (or (getf usage :cache-write-tokens) 0)))))
    (when (and read billed (plusp billed))
      (let ((percent (* 100.0 (/ read billed))))
        (if (>= percent 99.95) 100 (round percent))))))

(defun chat-format-context-percent (context)
  "上下文占用的整数百分比：`:USED` / `:WINDOW`；缺一项就不写。

照 dsh web 的 `contextOccupancy'：`Math.min(100, Math.round(…))' —— 封顶 100。
分子是**最后一次请求**的 prompt 侧 token（见 HARNESS.LISP 的 TURN-LAST-PROMPT-TOKENS），
本来就不该超过窗口；封顶只是防投影/取整把它顶出去（多步回合的**合计**曾经被误当分子，
那种算法会真超出去）。"
  (let ((used (and context (getf context :used)))
        (window (and context (getf context :window))))
    (when (and used window (plusp window))
      (min 100 (round (* 100.0 (/ used window)))))))

(defparameter +chat-context-warning-percent+ 20
  "上下文占用达到这个百分比就把「上下文N%」画成警告黄。

这是状态行的显示阈值，和自动压缩阈值无关（Eikonal 自开发档的压缩阈值也是 0.2，
但其他档可能是别的值）。只影响显示。")

(defparameter +chat-context-urgent-percent+ 80
  "上下文占用达到这个百分比就把「上下文N%」画成错误红。")

(defun chat-context-warning-p (context)
  "上下文占用是否达到黄色提示线（默认 20%）。

CONTEXT 是 `(:USED N :WINDOW M)`；缺项或窗口为 0 时不算。"
  (let ((percent (chat-format-context-percent context)))
    (and percent (>= percent +chat-context-warning-percent+))))

(defun chat-context-urgent-p (context)
  "上下文占用是否已经告急（达到红色提示线，默认 80%）。

CONTEXT 是 `(:USED N :WINDOW M)`；缺项或窗口为 0 时不算。"
  (let ((percent (chat-format-context-percent context)))
    (and percent (>= percent +chat-context-urgent-percent+))))

(defun chat-status-context-span (text)
  "在状态行 TEXT 里找「上下文N%」这一段，返回 (VALUES START END)；没有给 NIL。

只找第一个；统计行里上下文只出现一次。END 是 `%` 之后的位置，方便调用方
把前缀/红色段/后缀分开画。"
  (when (stringp text)
    (let ((start (search "上下文" text)))
      (when start
        (let ((percent (position #\% text :start start)))
          (when percent (values start (1+ percent))))))))

(defun chat-format-clock-time (universal-time)
  "UNIVERSAL-TIME 的本机墙上时间，`HH:MM`；NIL 给 NIL。"
  (when universal-time
    (multiple-value-bind (second minute hour)
        (decode-universal-time universal-time)
      (declare (ignore second))
      (format nil "~2,'0d:~2,'0d" hour minute))))

(defparameter +chat-status-hint+ "Enter 发送 · C-c C-c 打断"
  "状态行还没有任何回合数据时显示的灰色操作提示（不是状态本身；见 DISPLAY-CHAT-STATUS）。")

(defparameter +chat-status-whale-drop+
  (- 4 (max 1 (round (* +chat-icon-box+ 0.06))))
  "状态行鲸鱼在「窗格垂直居中」之外的垂直微调（负值 = 上移）。

原来是 0.28（18px 方框约 5px），来自 2026-11-04「折叠行图标都略微靠上，包括鲸鱼尾巴」。
2026-12-15 用户报「思考的时候，鲸鱼尾巴的位置有点靠下」：鲸鱼墨迹（APNG/SVG 的上下留白
并不对称）比方框矮，收回到行首图标基线后仍偏高 1px，再收到基线 − 1px。

2026-12-16 用户仍报「还是偏低」。在实时窗口镜像（1120×910，18px 方框，28px 状态窗格）
上逐行数墨迹：drop=+1 时鲸鱼墨迹在 825–839、正文「深度求索中」在 824–837（低 1–2px）；
drop=−1 时鲸鱼 823–837、正文 824–837 —— 底边齐平。因为正文 CJK 墨迹在行盒里偏上，
鲸鱼墨迹又比方框中心高约 1px，方框要放到窗格中线以上 1px 底边才和正文齐平。

2026-12-22 用户报「深度求索中的鲸鱼尾巴位置稍微高了一点」：在 2026-12-16 的
−1px（18px 方框）上再下移 1px —— 18px 方框现在 drop=0，较大方框按同一规律少上移
1px（-2→-1）。目标是把顶边再放低 1px；是否足够由用户在实际窗口确认。

2026-12-23 用户仍报「鲸鱼尾巴位置还是偏高」。当前离屏 1120×910 实测（18px 方框）
鲸鱼墨迹在 730–744、正文「深度求索中」在 734–748；两者墨迹高度都是 15px，中心
仍高 4px。整只鲸鱼再下移 4px（18px 方框 drop=+4，较大方框同规律 +3）。

2026-12-25 用户又报「太靠下」并说像在滑动。逐帧画完 APNG 的 60 帧后：记录锚点
x/y 不变，尾巴根部（底 3 行）逐帧一致，顶上/侧边 1–2px 变化是鳍的摆动，不是
图标整体漂移，动画保留。+4 帧上鲸鱼墨迹 713–728、正文 713–727（18px 方框），
底边比正文低 1px；回到 drop=+3，让底边齐平、尾尖仍可高出 1–2px。")

(defparameter +chat-status-icon-gap+ (round (* 10 *ui-scale*))
  "跑着时鲸鱼方框与「深度求索中」之间留多少像素。

原来是 6（照 dsh web `.runningContent` 的 `gap: 6px` 抄的），可那边图标只有 14px，这边
方框是 +CHAT-ICON-BOX+（26 × UI 缩放）—— 6 摆在 26px 的图标旁边看着贴太近（用户
2026-10-20 要「深度求索中几个字稍微右移一点」）。10 与 web 那边「缝约等于图标高的四分之
一」的观感相当；1.0 缩放下比原来的 6 只多 4 像素。")

;;; 回合结束后那排统计（`56步 · 28.3 tok/s · 1.5k tok · 缓存命中99% · 上下文19% · 18:42'）
;;; 用小一档的字，但**别小到看不清**（用户 2026-10-19 报「字体太小」，16pt 比正文 26 小
;;; 太多）。dsh web 的统计行是 12px、正文 14px，取同一个比例：26 × 12/14 ≈ 22。
;;;
;;; 22pt 只在面板铺满整幅（编辑区收起，默认状态）时放得下；编辑区开出来时面板只有 560
;;; 像素，统计行会超出页区、折到下一行被裁掉。所以字号**按当下页区宽度挑**：从 22 往下降
;;; 到 14，取第一档放得下的（见 CHAT-STATUS-STATS-STYLE）。窄面板里仍回到 16/14，宽面板
;;; 里就是 22 —— 不再为了 560 那一档把整条行永远钉在 16pt。
(defparameter +chat-status-stats-max-font-size+ (max 14 (round (* 22 *ui-scale*)))
  "统计行最大字号（正文 26 的 12/14，照 dsh web 的 12px / 14px）。")

(defparameter +chat-status-stats-min-font-size+ (max 10 (round (* 14 *ui-scale*)))
  "统计行最小字号：再窄（页区不足 14pt 的行宽）就按这一档画，宁可尾巴被裁也不缩成蚂蚁。")

(defun chat-status-stats-max-size (pane)
  "统计行的**最大**字号 = 状态行自己的字号。

  跑着的那行（`深度求索中，用时 12.3 秒'）是用窗格默认字号画的；统计行如果另挑一档更
  大的字号，回合结束那一瞬间整行字会突然变大（用户 2026-12-14 报「思考完之后，输入框上
  面 AI 用量条字体突然变很大」：窗格 14pt，统计行按 +CHAT-STATUS-STATS-MAX-FONT-SIZE+
  挑了 22）。上限跟着窗格自己的 TEXT-STYLE 走，窄面板才往下缩。量不出来时退回那个常量。"
  ; swallow-ok: 聊天状态栏格式/样式回落；只影响展示
  (or (ignore-errors
        (let ((size (eikonal.clim:text-style-size
                     (eikonal.clim:medium-text-style pane))))
          (and size (max 1 (round size)))))
      +chat-status-stats-max-font-size+))

(defun chat-status-stats-style (pane text available)
  "在 PANE 里画统计行 TEXT，从最大档往下降，取第一档放得进 AVAILABLE 像素的。
AVAILABLE 为 NIL（页区还没量出来）就用最大档。

最大档是窗格自己的字号（见 CHAT-STATUS-STATS-MAX-SIZE），最小档是
+CHAT-STATUS-STATS-MIN-FONT-SIZE+；一档都放不下就按最小档画，尾巴裁掉也不缩成蚂蚁。

**按像素挑，不按字数**：`缓存命中99%` 与 `18:42` 的宽度差得远，而面板可能是 1600（编辑区
收起）也可能是 560（编辑区开着）；同一个字号在前者太窄、在后者刚好。"
  (flet ((style (size) (eikonal.clim:make-text-style :ui :roman size)))
    (let ((max-size (max +chat-status-stats-min-font-size+
                         (chat-status-stats-max-size pane))))
      (or (loop for size from max-size downto +chat-status-stats-min-font-size+
                for candidate = (style size)
                when (or (null available)
                         (<= (eikonal.clim:with-text-style (pane candidate)
                               (eikonal.clim:stream-string-width pane text))
                             available))
                  return candidate)
          (style +chat-status-stats-min-font-size+)))))

(defun chat-status-text (session)
  "底下那行状态写什么。**纯函数**，审计直接调它。

- 没有会话、或者一次回合都还没跑过 → 空串（那行就空着）；
- 回合跑着 → `深度求索中，用时 12.3 秒'（每 0.25 秒重算一次，所以数字是走的；文案照 dsh web
  的 `chat.deepDivingFor`）；已经按过 C-c C-c 请求打断就写 `打断中…… 12.3 秒'（见
  CHAT-INTERRUPT-TURN 与那个记号）；
- 跑完 → `输入 … / 输出 … / 合计 …，用时 45.6 秒'；后端没报用量就只写用时。收尾后那行
  不写「已打断」—— 是不是真打断了以会话里那条打断说明为准（见 DSH 后端）。"
  (when session
    (let ((elapsed (eikonal.chat:chat-session-turn-elapsed session)))
      (cond
        ((null elapsed) "")
        ((eq (eikonal.chat:chat-session-state session) :running)
         (cond
           ;; AQ1.4：等审批/回答时不是「深度求索中」；模型没在跑，人在想。
           ((eikonal.chat:chat-session-awaiting-user-p session)
            (format nil "等待你审批/回答，用时 ~a" (chat-format-duration elapsed)))
           ((eikonal.chat:chat-session-interrupt-requested-p session)
            (format nil "打断中…… ~a" (chat-format-duration elapsed)))
           (t
            (format nil "深度求索中，用时 ~a" (chat-format-duration elapsed)))))
        (t
         (let* ((usage (eikonal.chat:chat-session-turn-usage session))
                (steps (eikonal.chat:chat-session-turn-steps session))
                (context (eikonal.chat:chat-session-turn-context session))
                (end (eikonal.chat:chat-session-turn-ended-at session))
                (speed (chat-format-speed usage elapsed))
                (cache (chat-format-cache-hit usage))
                (context-percent (chat-format-context-percent context))
                (total (and usage (getf usage :total-tokens)))
                (parts '()))
           (when steps
             (push (format nil "~d步" steps) parts))
           ;; **跑完要把用时写出来**：dsh web 的统计行里「用时」是主角，这儿原来只在
           ;; 没有其它统计（假后端）时才写 —— 真回合永远看不到自己跑了多久（用户
           ;; 2026-11-02 报）。放在步数后面，读起来是「3步 · 用时 45.6 秒 · 12.3 tok/s …」。
           (push (format nil "用时 ~a" (chat-format-duration elapsed)) parts)
           (when speed
             (push speed parts))
           (when total
             (push (format nil "~a tok" (chat-format-compact-tokens total)) parts))
           (when cache
             ;; 照 dsh web 的 `stats.cacheHit`：写「缓存命中 N%」，别只写「缓存N%」。
             (push (format nil "缓存命中~d%" cache) parts))
           (when context-percent
             (push (format nil "上下文~d%" context-percent) parts))
           (when end
             (push (chat-format-clock-time end) parts))
           (if parts
               (format nil "~{~a~^ · ~}" (nreverse parts))
               (format nil "用时 ~a" (chat-format-duration elapsed)))))))))
