# G5 剩余部分：agent 结果里的可点 presentation（设计笔记，2026-11-11）

> 现状：块这一层的「键盘 / 鼠标 / agent 同参」已经成立（路径是共同 handle，见
> `check-block-arguments` 17 项）。缺的是**聊天结果里的节点**：agent 说「把第三行
> 那张表删了」时，结果文本里的块能不能直接点。

## 1. 现在的结果怎么到聊天里

- harness 的工具结果是一条**文本**（`chat-message-text`），聊天把它按
  `【工具 <名字>】` 加正文画出来（`chat-commands.lisp` 的转录缓存）；
- 渲染层有一条硬约束：harness 渲染**只读 plist 字段**，不从文本反解析
  （`check-platform-same-source` 会扫 `search`/`parse-integer`/`read-from-string`）；
- 所以「从结果文本里认出路径」是被现有约束禁止的路，不能走。

## 2. 三个可行方向

| 方向 | 改动 | 代价 |
| --- | --- | --- |
| A. 工具结果带结构化 `:paths` | harness 的工具返回 plist 加 `(:paths ((:block #(1)) ...))`；聊天工具消息把它存成消息字段；渲染时按 path 记 presentation | 跨仓（harness 协议 + eikonal 消息模型 + 聊天绘制），估计 3–5 天 |
| B. `editor-bridge` 的 `present` 动作 | agent 显式调 `present`（path + 类型），编辑器在聊天里插一条「可点结果」消息 | 跨仓（bridge 协议 + 消息类型），2–3 天；优点是不用改所有工具 |
| C. 只做命令入口 | agent 继续用 `describe-block`/`copy-block` 的路径参数，不做可点 | 0 天；但 G5 的判据「结果可点」不成立 |

## 3. 推荐

先做 **B**：`present` 是一个显式动作，只有想给用户「指回去」的工具才调用，避免
改所有工具的结果协议；消息类型加一个 `:presentation`（path + 类型），聊天绘制时
用 G2b 已有的 `present-block-path` 记 presentation。判据：

- agent 调 `present` 后，聊天里出现一条可点的块；
- 点它 → 与右键/`C-h .`/M-x 走同一个 `describe-block`（同一个 handle）；
- `present` 有审计（结果消息字段 + presentation 记录，后者受 frame 夹具限制，
  先断言消息字段）。

## 4. 触发条件

- harness 侧的 `editor-bridge` 能加动作时（需要确认 bridge 的协议版本策略）；
- 或者用户明确要「聊天里的块能点」这个体验，再按 B 落地。

在此之前，agent 侧的可指认由路径参数保证（A 类工作不做，避免为所有工具改结果协议）。
