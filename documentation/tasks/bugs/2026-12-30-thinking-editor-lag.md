# 2026-12-30 思考流运行时编辑卡顿

- 状态：verified（离屏探针通过；待用户真窗确认）
- 用户报告：作者 2026-12-30 在 RD10 推送后报告「思考的时候，编辑面板还是会变的卡顿，之前没有把两者分开吗？」。同一症状在 2026-11-16、11-24、12-17 已做过几次让路/限流修补；作者随后表示真窗不好测试，让继续优化。
- 种类：perf / ui
- 目标：模型正在流式输出思考或回答时，编辑区的移动/输入不被聊天刷新、动画或 GC 拖慢；不改变对话内容、实时正文语义和回合行为。为保证编辑响应，实时窗格的显隐/占位节奏按假设 5 调整。

## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | Chat 与 Editor 已按执行单元分开，思考不应影响编辑 | 对照 APP1 任务记录（已归档，历史见 git）与 `code/gui/clim-esa/top-level-apps.lisp`；模型回合在 agent 线程（HN1.5.2） | **否**。APP1 只把 Chat/Editor 拆成同一 frame 里的两个 app 对象，明确不新增 CLIM frame、不拆进程；CLIM 绘制与命令循环仍在一个 frame 线程，GC 仍是同一进程全局 | 保留这个事实；不是「分开了但没生效」 |
| 2 | 实时思考/回答每来一片就 `concatenate` 一次整串，长思考产生 O(n²) 分配并触发全局 GC | `.scratch/bench-live-append.out`：20k 字分 5k 片分配 200MB、分 10k 片 400MB、128k 字分 2k 片 512MB；GC 时间随片数增长 | **确认，已修**：实时投影改为存分片引用，追加 O(1)，长度 O(1)，显示只取尾巴 | 运行时只对需要整串的文档窗口/消息节点生成快照 |
| 3 | 分片到达回调即使限流，也每片往 frame 线程排一条刷新命令 | `.scratch/probe-thinking-gc-profile4-whale.out`（修前）对比 `.scratch/probe-thinking-gc-after-fix.out`（修后）：`COM-CHAT-REFRESH-LIVE` 日志 10346 → 1849 行（每次调用+执行各一行） | **确认，已修**：用户活动窗口内分片回调不再排命令；50ms 钟仍照常看到长度变化并走补拍 | — |
| 4 | 回合时钟的 20fps 鲸鱼与 0.25s 状态刷新不随输入让路，抢同一个 frame 线程和同一扇窗口的 present | 同两份 profile：`COM-CHAT-ANIMATE-WHALE` 561 → 124 行，`COM-CHAT-REFRESH-STATUS` 110 → 22 行；离屏单条命令本身很轻（鲸鱼/状态命令近 0ms，状态 p95 约 5ms） | **已改**：用户活动时鲸鱼和时钟状态停更，安静 0.4s 后恢复；真窗 present 影响仍需真窗确认 | 若真窗仍卡，量 present 面积/帧率 |
| 5 | 实时窗格展开/收起会让聊天列变高/变矮，转录 scroller resize 时重录整段 | `.scratch/probe-chat-live-relayout-parts-100.out` 把耗时拆开：`change-space-requirements` 约 0ms；`allocate-space` 显示 113ms / 89MB、隐藏 179ms / 128MB；`refresh-chat-transcript` 仅 8/15ms（录页/回放约 1/6–12ms） | **确认，已修（2026-12-30 续）**：回合跑着时实时窗格固定占四行；只在回合开始/结束改高度；用户活动时（`CHAT-CARET-BUSY-P`）保持现状，0.25s 补拍等安静后再切换。旧 6s 宽限期/收起检查删除 | 行为变化：回合内没有实时正文时窗格是空白。若要省回这四行，下一层是 overlay/固定槽（不参与转录 scroller resize） |
| 6 | 实时正文的读取也因每轮拿整串而二次分配；状态钟/实时框其实只需要长度/尾部 | 审查调用点，只有消息节点和文档窗口要整串快照 | **已改**：新增长度/尾部接口；原整串接口保留为独立快照，避免共享可变字符串 | — |
| 7 | 忙碌结束后的补拍会真正切换显隐，而不是只在手动刷新时生效 | `.scratch/probe-chat-live-busy-timer3.out`：idle+忙时 shown 保持，0.8s 补拍后自动收起；running+忙且隐藏的窗格在忙结束后由补拍自动显示。`.scratch/probe-chat-live-busy-hold.out` 另覆盖同步状态机：忙时保持、空闲时切换 | **通过** | — |

## 现场

- 第一轮（2026-12-30 白天）修复前后对比（离屏 SDL）：
  - `.scratch/bench-live-append.out` → `.scratch/bench-live-append-after.out`：5k×4 字 200.2MB → 0.4MB；10k×2 字 400.4MB → 0.9MB；2k×64 字 512.4MB → 0.2MB；耗时约 90ms → 几毫秒。
  - `.scratch/probe-thinking-gc-profile4-whale.out` → `.scratch/probe-thinking-gc-after-fix.out`（真实会话 100 条、带鲸鱼、编辑活跃 ping）：流式思考阶段 p95 1–3ms → 1ms 左右；`*gc-run-time*` 176ms → 86ms；流式线程自身 consed 1050.6MB → 257.4MB、GC 385.0ms → 102.4ms。
  - `.scratch/probe-thinking-editor-latency2.out` → `.scratch/probe-thinking-editor-latency-after-fix.out`（真实移动光标）：思考期间 p50/p95 3/6ms → 2/3ms；流式线程 consed 1088.5MB → 375.4MB、GC 232.4ms → 113.7ms。
- 第二轮（2026-12-30 晚，实时窗格占位与显隐）：
  - `.scratch/probe-chat-live-relayout-parts-100.out`：100 条消息的聊天里，显示一次 `allocate-space` 约 **113ms / 89MB**、隐藏约 **179ms / 128MB**；`refresh-chat-transcript` 仅 8/15ms。因此长停顿的主因是转录 scroller 被 resize，而不是转录文档刷新。
  - `.scratch/probe-chat-live-reserve-after-busy2.out`：回合进行中重复清空/补入实时正文 5 轮；`FRAME-CHAT-LIVE-SHOWN-P` 始终为 T，实时窗格 116px、转录区 515px 不变，单次刷新 3–7ms。
  - `.scratch/probe-chat-live-busy-hold.out`：同步状态机逐项通过——`running/idle` 切换在忙碌时保持当前显隐，空闲时切换。
  - `.scratch/probe-chat-live-busy-timer3.out`：不手动刷新，只让 0.25s 补拍链运行；idle+忙的窗格在停手后自动收起，running+忙且隐藏的窗格在停手后自动显示。
- 请求路径：
  - `code/gui/clim-esa/chat/chat-status-render.lisp` 的 20fps 鲸鱼命令与每 5 拍状态命令；`code/gui/clim-esa/chat/chat-live-refresh.lisp` 的让路/补拍与新的状态检查补拍。
  - `code/gui/clim-esa/chat/chat-live-pane.lisp` 的 `CHAT-LIVE-ACTIVE-P`/`CHAT-LIVE-RELAYOUT`；第二轮的占位和忙碌保持在这里。
  - `code/chat/event-log.lisp` 的实时投影、`code/chat/session.lisp` 的实时槽读写。
- 回归检查时发现 `check-chat-live.lisp` 现有一条 `same=1551` 失败，差异只在聊天输入配置提示区、像素差最大 27。把第一轮改动 stash 后在原 HEAD（`264d44a8`）重跑同样得到 `same=1551`，因此是既有问题，不归因于这两轮改动（`.scratch/check-chat-live-head.out`）。

## 验收

- probe：`make test`（388/0；document 515/0、typesetting 6465/0、chat 83/0、focus 539/0）、`make test-fast`（539/0）；`check-chat-task-header` 14/0、`check-chat-append-cost` 5/0、`check-chat-live-silence` 8/0、`check-chat-stream-cancel` 全部通过；`check-formula-retained-translation`、RD10 的 formula/caret 探针；`make doc-refs`。
- 第二轮探针：`probe-chat-live-relayout-parts-100.out`（拆分 resize 成本）、`probe-chat-live-reserve-after-busy2.out`（回合内高度不变）、`probe-chat-live-busy-hold.out`（忙碌保持状态机）、`probe-chat-live-busy-timer3.out`（补拍自动切换）。
- 父提交：`264d44a8`（第一轮对照基线）；`9b978ec3`（第一轮修复）。
- 证据：
  - `.scratch/bench-live-append*.out`：实时投影分配从 O(n²) 转 O(1)。
  - `.scratch/probe-thinking-*.out`：编辑活跃时刷新命令数、GC 与光标延迟的前后对比。
  - `.scratch/probe-chat-live-*.out`：聊天列 resize 成本、回合内固定占位与忙碌保持的探针。
  - `.scratch/check-chat-live-head.out`：既有 `same=1551` 在父提交上复现。
- commits：`9b978ec3`（第一轮）；本轮续修见本次提交（git log）。

## 结论与遗留

- **「之前没有把两者分开吗」的答案**：没有按执行单元分开。APP1 只拆了同一 frame 内的 `chat-app` 和 `editor-app` 两个逻辑对象；HN1.5.2 把模型回合放到 agent 线程，但聊天/编辑的 UI 绘制还都在同一个 frame 线程，内存与 GC 也在同一个 Lisp 进程。因此思考仍能通过 frame 线程和全局 GC 影响编辑。
- 两轮修复：
  1. 实时思考/回答投影改为分片引用，O(n²) 整串拼接改为 O(1) 追加；状态钟/实时框只读长度/尾巴。
  2. 用户活动时鲸鱼动画、时钟状态与逐片刷新命令让路；实时窗格在整个回合固定占四行，只在回合开始/结束改高度，且忙碌时保持当前显隐、由 0.25s 补拍在停手后切换。
- 仍未解决：
  1. 行为取舍：回合内没有实时正文时，实时窗格固定占四行（空窗格）；旧版 6 秒后回收空间的行为已移除。若要既省空间又不 resize 转录，下一层是 overlay/固定槽，让实时窗格不参与转录 scroller 的高度。
  2. 回合开始/结束（用户空闲时）仍会发生一次聊天列 resize；状态行/任务头高度变化也还没单独让路。用户正在操作时实时窗格的切换会等空闲，但状态行/任务头的直接刷新路径仍需下一步处理。
  3. 真正的进程/线程隔离（单独 frame 或单独进程跑聊天渲染）不在本次范围；若作者要求的正是这个，需要另立架构任务。
  4. `check-chat-live` 的 `same=1551` 为既有抗锯齿差异，另行处理。
