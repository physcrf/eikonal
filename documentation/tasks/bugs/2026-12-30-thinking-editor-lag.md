# 2026-12-30 思考流运行时编辑卡顿

- 状态：verified（离屏探针通过；待用户真窗确认）
- 用户报告：作者 2026-12-30 在 RD10 推送后报告「思考的时候，编辑面板还是会变的卡顿，之前没有把两者分开吗？」。同一症状在 2026-11-16、11-24、12-17 已做过几次让路/限流修补。
- 种类：perf / ui
- 目标：模型正在流式输出思考或回答时，编辑区的移动/输入不被聊天刷新、动画或 GC 拖慢；不改变对话布局、实时正文显示和回合行为。

## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | Chat 与 Editor 已按执行单元分开，思考不应影响编辑 | 对照 APP1 任务记录（已归档，历史见 git）与 `code/gui/clim-esa/top-level-apps.lisp`；模型回合在 agent 线程（HN1.5.2） | **否**。APP1 只把 Chat/Editor 拆成同一 frame 里的两个 app 对象，明确不新增 CLIM frame、不拆进程；CLIM 绘制与命令循环仍在一个 frame 线程，GC 仍是同一进程全局 | 保留这个事实；不是「分开了但没生效」 |
| 2 | 实时思考/回答每来一片就 `concatenate` 一次整串，长思考产生 O(n²) 分配并触发全局 GC | `.scratch/bench-live-append.out`：20k 字分 5k 片分配 200MB、分 10k 片 400MB、128k 字分 2k 片 512MB；GC 时间随片数增长 | **确认，已修**：实时投影改为存分片引用，追加 O(1)，长度 O(1)，显示只取尾巴 | 运行时只对需要整串的文档窗口/消息节点生成快照 |
| 3 | 分片到达回调即使限流，也每片往 frame 线程排一条刷新命令 | `.scratch/probe-thinking-gc-profile4-whale.out`（修前）对比 `.scratch/probe-thinking-gc-after-fix.out`（修后）：`COM-CHAT-REFRESH-LIVE` 日志 10346 → 1849 行（每次调用+执行各一行） | **确认，已修**：用户活动窗口内分片回调不再排命令；50ms 钟仍照常看到长度变化并走补拍 | — |
| 4 | 回合时钟的 20fps 鲸鱼与 0.25s 状态刷新不随输入让路，抢同一个 frame 线程和同一扇窗口的 present | 同两份 profile：`COM-CHAT-ANIMATE-WHALE` 561 → 124 行，`COM-CHAT-REFRESH-STATUS` 110 → 22 行；离屏单条命令本身很轻（鲸鱼/状态命令近 0ms，状态 p95 约 5ms） | **已改**：用户活动时鲸鱼和时钟状态停更，安静 0.4s 后恢复；真窗 present 影响仍需真窗确认 | 若真窗仍卡，量 present 面积/帧率 |
| 5 | 实时窗格首次展开/收起会让聊天列变高/变矮，触发转录区整段重排，造成一次长停顿 | `probe-thinking-editor-latency2` / `...-after-fix` 里 clock-only 样本出现 max 307ms、1382ms 的等待；代码注释记 2600 条消息显示约 430ms、隐藏约 260ms | **真问题，未在本条修**。它属于聊天列重排，忙碌时会被 0.4s 让路门挡住；用户停顿超过窗口仍可能撞上 | 下一步可让实时窗格不参与聊天列高度（overlay/固定槽），或把聊天 UI 拆到独立 frame |
| 6 | 实时正文的读取也因每轮拿整串而二次分配；状态钟/实时框其实只需要长度/尾部 | 审查调用点，只有消息节点和文档窗口要整串快照 | **已改**：新增长度/尾部接口；原整串接口保留为独立快照，避免共享可变字符串 | — |

## 现场

- 修复前/后的直接对比（离屏 SDL，`derivations`/plain text 均同机）：
  - `.scratch/bench-live-append.out` → `.scratch/bench-live-append-after.out`：5k×4 字 200.2MB → 0.4MB；10k×2 字 400.4MB → 0.9MB；2k×64 字 512.4MB → 0.2MB；耗时约 90ms → 几毫秒。
  - `.scratch/probe-thinking-gc-profile4-whale.out` → `.scratch/probe-thinking-gc-after-fix.out`（真实会话 100 条、带鲸鱼、编辑活跃 ping）：流式思考阶段 p95 1–3ms → 1ms 左右；`*gc-run-time*` 176ms → 86ms；流式线程自身 consed 1050.6MB → 257.4MB、GC 385.0ms → 102.4ms。
  - `.scratch/probe-thinking-editor-latency2.out` → `.scratch/probe-thinking-editor-latency-after-fix.out`（真实移动光标）：思考期间 p50/p95 3/6ms → 2/3ms；流式线程 consed 1088.5MB → 375.4MB、GC 232.4ms → 113.7ms。修复后样本里仍有单次 clock-on 长等待（1382ms），对应假设 5。
- 请求路径：
  - `code/gui/clim-esa/chat/chat-status-render.lisp` 的 20fps 鲸鱼命令与每 5 拍状态命令；`code/gui/clim-esa/chat/chat-live-refresh.lisp` 的让路/补拍。
  - `code/chat/event-log.lisp` 的实时投影、`code/chat/session.lisp` 的实时槽读写。
- 回归检查时发现 `check-chat-live.lisp` 现有一条 `same=1551` 失败，差异只在聊天输入配置提示区、像素差最大 27。把本次改动 stash 后在原 HEAD（`264d44a8`）重跑同样得到 `same=1551`，因此是既有问题，不归因于本次改动（`.scratch/check-chat-live-head.out`）。

## 验收

- probe：`make test`（388/0；document 515/0、typesetting 6465/0、chat 83/0、focus 539/0）、`make test-fast`（539/0）；`check-chat-task-header` 14/0、`check-chat-append-cost` 5/0、`check-chat-live-silence` 8/0、`check-chat-stream-cancel`、`check-formula-retained-translation`、RD10 的 formula/caret 探针；`make doc-refs`。
- 父提交：`264d44a8`（RD10 推送后的 HEAD）。
- 证据：
  - `.scratch/bench-live-append*.out`：实时投影分配从 O(n²) 转 O(1)。
  - `.scratch/probe-thinking-*.out`：编辑活跃时刷新命令数、GC 与光标延迟的前后对比。
  - `.scratch/check-chat-live-head.out`：既有 `same=1551` 在父提交上复现。
- commits：本提交（eikonal；见 git log）。

## 结论与遗留

- **「之前没有把两者分开吗」的答案**：没有按执行单元分开。APP1 只拆了同一 frame 内的 `chat-app` 和 `editor-app` 两个逻辑对象；HN1.5.2 把模型回合放到 agent 线程，但聊天/编辑的 UI 绘制还都在同一个 frame 线程，内存与 GC 也在同一个 Lisp 进程。因此思考仍能通过 frame 线程和全局 GC 影响编辑。
- 本次做的分离是「输入优先」：用户活动时聊天动画、状态计时、逐片刷新命令让路；同时把实时正文投影的 O(n²) 分配和整串读取去掉。实测思考流不再制造 GB 级垃圾，编辑期间的命令延迟保持低水平。
- 仍未解决：
  1. 实时窗格展开/收起、状态行高度变化引起的聊天列整段重排（假设 5），在用户停顿超过 0.4s 后仍可能触发；大对话里这是长停顿的主要嫌疑。
  2. 真正的进程/线程隔离（单独 frame 或单独进程跑聊天渲染）不在本次范围；若作者要求的正是这个，需要另立架构任务。
  3. `check-chat-live` 的 `same=1551` 为既有抗锯齿差异，另行处理。
