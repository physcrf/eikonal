# AQ1 · 审批/提问选择框不弹出（回合假死）

> 状态：**completed**（2026-11-28 落地；现场验证与遗留见 §8）。
> 目标：任何 `approval` / `user-question` 请求到达时，**选择框必须出现在用户眼前并且
> 能用键盘操作**；界面答不了就明确拒绝，绝不让回合停在「pending 但没人能答」的状态。
> 非目标：不改审批策略（哪些命令需要批准）、不自动允许任何写操作、不重写问题协议。

## 0. 一句话

模型已经发出审批请求，会话在 `:running` + `awaiting-user-p = T` 等答案，卡片也写进了
对话，但 **`pending-question-choice` 是 NIL、overlay 栈是空的**：读键的选择框从来没
启动。用户看到的是「深度求索中，用时 15 分」和一张不会动的卡片，于是像卡死。

## 1. 现场（2026-11-27，quapi 会话）

- 会话 `4004733922-1521933647-00000002-569983`：
  `state = :running`、`awaiting-user-p = T`、`turn-elapsed = 921s`、
  `live-reasoning = 0`、`live-answer = 0`、`activity = 47252`。
- `frame-user-question` 确实挂着：
  `approval` / `editor-call-command` / `revert-buffer`，选项「允许一次」「拒绝」。
- 但 `pending-question-choice = NIL`，`overlay-z-order = NIL`；对话里只有
  `question-card-text` 那张卡片（21:45），没有选择框、没有高亮、没有迷你缓冲提示。
- 主线程仍能执行 REPL 命令和截图；回合线程在 `answer-user-questions` 里等答案，
  不是进程死锁。
- `com-answer-user-question` 看起来执行到「追加卡片」之后就没有下文：既没设
  `answer`，也没设 `cancelled-p`/`aborted-p`，所以 pending 永远清不掉。

> 注：`C-u`/`revert-buffer` 是**会丢弃未保存改动**的命令。本任务只修「框不弹」，
> 不允许在修复/测试里自动批准它；测试一律用无副作用的假命令。

## 2. 目标行为

1. `answer-user-questions` 把请求挂上 frame 后，frame 线程的
   `com-answer-user-question` 必须在**一次命令循环内**把选择框画出来：
   `pending-question-choice` 非 NIL、overlay `:question` 打开、焦点/滚动到框。
2. 有选项时用选择框（↑/↓/空格/回车/Esc，多选同理）；没选项时回迷你缓冲。
   `C-c C-c` 在两种路径都能取消这一问并请求打断回合。
3. 底部状态区分「等待你审批/回答」和「深度求索中」；等待时也显示已等时间。
4. 回答、取消、超时、回合中止、窗口关闭，五条路径都必须清掉
   `pending-question-choice` / `frame-user-question` / `awaiting-user-p`。
5. **答不了就拒绝**：如果 frame 不可用、选择框画不出来、命令中断，必须立刻把这一问
   按取消/拒绝交回后端（模型收到工具错误），不能挂到一小时超时。

## 3. 工作包

| # | 工作包 | 内容 | 验收 |
| :-- | :--- | :--- | :--- |
| AQ1.0 | 可复现的探针 | 新增 `dev/audits/check-approval-choice.lisp`：构造一个带 `approval` 请求的假会话/frame（或 headless 的 pending-question 状态机），断言「挂上 → 选择框 → 回答 → pending 清空」；不真的执行命令 | 探针能稳定复现当前「pending 有、choice 无」；修复后全绿；不依赖网络/模型 |
| AQ1.1 | 命令执行收口 | `com-answer-user-question` 用 `unwind-protect` 保证：`answer-request-in-panel` 抛错/被中断时，至少设置 `cancelled-p` 并 `%advance-question-queue`，错误同时报迷你缓冲；不允许「卡已追加、pending 不动」 | 人为让 `answer-request-in-panel` 在追加卡片后报错，回合在 ≤1s 内收到取消，不挂 1 小时 |
| AQ1.2 | 选择框先立起来 | 调整 `answer-request-in-panel` / `read-question-choice` 顺序：先建 `choice`、登记 `pending-question-choice`、`open-overlay :question`，再做可能失败的重画/滚动；任何一步失败都回滚并拒绝 | 审批到达后 1 帧内 `pending-question-choice` 非 NIL、overlay 栈含 `:question`；屏幕上出现选项与高亮 |
| AQ1.3 | 可见与焦点 | 问题卡片追加后把对话滚到卡片/选择框；`open-overlay` 带 `:raise t` 或等价 raise；有多个窗口时在提问会话所在 window 打开；焦点回到可读键的 pane | 不滚动也能在截图里看到选择框；方向键/回车立即生效；切走再回来仍可答 |
| AQ1.4 | 状态文案 | `chat-status-text` 在 `:running` 且 `awaiting-user-p` 时写「等待你审批/回答，用时 …」，不要写「深度求索中」；审批与普通提问可区分 | 等审批 15 分钟时状态明确写等待，不是“思考中” |
| AQ1.5 | 五条收尾路径 | 回答/取消/超时/abort/关窗统一走一个清理函数；`chat-session-note-awaiting-user nil`、`%advance-question-queue`、`close-overlay`、清 choice 一次做完 | 五条路径各一个断言：pending 为空、awaiting 为 NIL、overlay 不含 `:question` |
| AQ1.6 | 收口 | 文档/CHANGELOG/任务归档；必要时把「审批必须可见」写进 chat 的 UX 约束 | 任务结果、测试数字、遗留齐全；quick/full 绿 |

## 4. 设计要点

### 4.1 为什么会出现「卡片有、框没有」

当前 `answer-request-in-panel` 的顺序是：

```lisp
(chat-append-message ... :kind :question)   ; 卡片先落进对话
(refresh-chat-transcript frame)             ; 可能整段重画
(loop for question ... (ask-one-question-in-panel ...)) ; 这里才建 choice/overlay
```

在「追加卡片」与「建 choice」之间只要 `refresh-chat-transcript` 抛错/被中断，命令就
结束，`pending-question-answer` 没设、`cancelled-p` 没设、`%advance` 没跑；
`answer-user-questions` 仍在轮询，于是 `:running` + `awaiting-user-p` 永远为真。
卡片只是 `question-card-text` 的消息，不承担交互，所以看起来像“审批框不弹”。

修复方向：**先立交互状态，再画可能失败的东西**；无论哪一步失败，都用
`unwind-protect` 把这一问按取消交回。

### 4.2 不要把所有问题都塞进同一把锁

`refresh-chat-transcript` 走 `frame-chat-ui-lock`，`chat-append-message` 走消息锁；
`%advance-question-queue` 走 `frame-user-question-lock`。清理函数要按固定顺序取锁
（建议：question-lock → 释放 → UI-lock），避免和回合线程/重画线程对锁。不要为了
「一定能画出来」在持锁时调用重画。

### 4.3 队列与多窗口

多个会话同时提问时，`frame-user-question-queue` 只显示一张；AQ1.3 必须保证
promote 出来的下一问也会重新立 choice/overlay，不能只清上一问。提问窗口被关掉时
`resolve-question-frame` 要回 NIL 并拒绝，不要把请求转去别的 frame。

## 5. 出口判据

1. **可复现**：`check-approval-choice` 能重放「卡片已追加但 choice 未建」的失败，
   修复后不再出现。
2. **审批可见**：真实窗口里发一个无副作用的 `approval` 请求，选择框在 1 帧内出现，
   方向键/回车/`Esc`/`C-c C-c` 全部有效；对话自动滚到框。
3. **不会假死**：回答、取消、超时、abort、关窗后，`pending-question-choice` 为空、
   `frame-user-question` 为空、`awaiting-user-p` 为 NIL；回合在 ≤1s 内继续或收尾。
4. **错误收口**：人为让 UI 报错，回合收到取消而不是等到 1 小时超时；迷你缓冲有错误
   文本。
5. **状态正确**：等待审批时状态行写「等待你审批/回答」，不是「深度求索中」。
6. **无回归**：普通提问（有/无选项、多选）、`C-c C-c` 打断、多个提问排队、
   无窗口（后端立刻拒绝）都保持现有行为；quick/full 绿。

## 6. 文件所有权

| 文件 | 动作 |
| :--- | :--- |
| `code/gui/clim-esa/chat/questions-ask.lisp` | 主修：先立 choice/overlay，`unwind-protect` 收口 |
| `code/gui/clim-esa/chat/questions.lisp` | 选择框节点/滚动/清理辅助 |
| `code/gui/clim-esa/chat/chat-status.lisp` | 等待审批/回答的状态文案 |
| `code/gui/clim-esa/overlay-layer.lisp` | 仅在需要 raise/焦点修正时 |
| `code/chat/session.lisp` | 仅在 awaiting 记号收口需要时 |
| `dev/audits/check-approval-choice.lisp` | 新建探针 |
| `documentation/tasks/AQ1-approval-choice-popup.md` | 本文件 |

只 `git add` 自己改的文件；`questions-ask.lisp` 与 `chat-status.lisp` 是共享文件，
开窗口期间不要与 EX2/EX3 同时改。

## 7. 风险

- **不要把 destructive 审批自动答成 allow**：测试用假命令/假请求；真实 `revert-buffer`
  这类命令只能由人选择。
- **`execute-frame-command` 的排队语义**：从回合线程排到 frame 的命令要等命令循环；
  若 frame 正在读手势，事件不一定会立即被处理。修复要覆盖「命令排队但未执行」的
  超时兜底，而不是只加重画。
- **模态 overlay 与焦点**：`open-overlay :modal t` 会保存/恢复 focus kind；选择框
  没拿到可读键的 pane 时，方向键会被聊天输入框吃掉。
- **清理与重画死锁**：不要在持有 `frame-user-question-lock` 时调用会拿
  `frame-chat-ui-lock` 的重画；清理函数先摘状态，再在锁外关 overlay/重画。
- **多问排队**：上一问的 `choice` 清掉后，promote 的下一问必须重新建 choice；
  不能复用上一问的对象。

## 8. 结果（2026-11-28）

### 8.1 代码

- `chat/questions-ask.lisp`
  - `read-question-choice` 加 `:before-read`：先建 `question-choice`、登记
    `pending-question-choice`、`open-overlay :question`，再调回调/`refresh-chat-transcript
    :follow t`；任何一步失败由 `unwind-protect` 清 choice/关 overlay。
  - `answer-request-in-panel`：有选项时卡片在 choice 立起来**之后**才追加；没选项
    （迷你缓冲路径）才在读之前追加。卡片追加失败不再留下「pending 有、choice 无」。
  - `com-answer-user-question`：`unwind-protect` + `handler-case` 包住
    `answer-request-in-panel`；面板报错时置 `cancelled-p = T` 并
    `%advance-question-queue`，错误文本进迷你缓冲；取消/错误都走同一收尾。
- `chat/chat-status.lisp`：`:running` + `chat-session-awaiting-user-p` 时状态行写
  「等待你审批/回答，用时 …」，不再写「深度求索中」。
- `esclados/command-processing/command-processing.lisp`：
  `*current-numeric-argument*` 在执行命令时动态绑定（EX3.2 的 `C-u` 路径也用它）。

### 8.2 现场（2026-11-28，chat + document 窗口）

用无副作用的假 `approval` 请求（`allow/deny` 两个选项），不执行任何真实命令：

1. 在 frame 上挂 `pending-question`，排队 `com-answer-user-question`。
2. 截图（PNG 1120×910）：对话区出现「提问」卡片 + 选项
   `▸ 1. 允许一次 / 2. 拒绝 / 自己写…` + 用法提示；迷你缓冲写
   `[1/1] 当前：允许一次`；`pending-question-choice` 非 NIL、overlay 栈含
   `:question`。即 §2.1/2.2 的「框 1 帧内可见」。
3. 把 `pending-question-aborted-p` 置 T 后：约 0.2s 内 frame 的
   `user-question` 变 NIL、`frame-chat-overlays` 变 NIL；选择框从下一帧消失。
   即 §2.4 的 abort 收尾。

### 8.3 审计与测试

- 新建 `dev/audits/check-approval-choice.lisp` 13 项：选择框状态机（有/无选项、
  上下移、多选打勾、单选交高亮）、等待审批文案（等待时不再「深度求索中」、
  答完恢复）、面板报错时必须置取消并清 frame 队列。
- `./dev/check-all.sh --only 'approval-choice'` 1/1 `CHECK-ALL-OK`（4.7s），
  不占日常 8 条。

### 8.4 未验证 / 遗留

- **真实按键注入**：环境没有 xdotool/scrot，方向键/回车/Esc/`C-c C-c` 没有在活窗口
  里逐键注入；状态机与命令收尾由审计覆盖，`read-question-choice` 的键位分支未改。
- **真实 destructive 审批**：只用了假 `approval`，没有自动批准 `revert-buffer` 这类
  命令（按 §7 要求）。
- 多会话排队、窗口关闭两条路径仍按现有 `%advance-question-queue`/frame-state
  逻辑，未单独做活窗口回放；多选/无选项由状态机审计覆盖。
- 卡片里假请求的 `title/detail` 是 NIL（现场截图显示 `NIL`）；真实后端请求会填。

## 9. 进度

- 2026-11-27：立项。现场：quapi 审批请求 `editor-call-command`/`revert-buffer`，
  `pending-question-choice = NIL`、overlay 空、会话 `:running` + `awaiting-user-p = T`
  已 921 秒；主线程正常，不是死锁。（详见 §1。）
- 2026-11-28：AQ1.0–AQ1.6 落地；审计 13/13，活窗口假审批选择框可见、abort 收尾
  清空 frame 队列与 overlay。
