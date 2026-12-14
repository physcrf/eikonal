# GE1 GUI 证据环与冷启动守卫：残影类一次取证，启动改动冷启动可验

> 状态：**GE1.2 / GE1.1 completed（2026-12-14）；2026-12-14 用户取消任务，不再
> 跟进（已完成记录与证据保留）**。GE1.1 收口口径经用户确认：
> 工具 + 活窗无残影 + 差集合成单测（历史基线红未复现，按此口径接受，见 §6）。

## 1. 为什么

2026-12-14 的两段真实过程说明，GUI 修复环路的成本不在「每次编辑等一次冷探针」：

- **残影（ticket `20261214-100923-5726`）**：6 轮假设、5 个提交（10:15–10:38）。前两轮
  还有父红/头绿的 L1 探针；后三、四轮的关键证据全在活镜像里**手挂的两层记录器**——
  `eikonal.clim.render::%notify-image-updated` 与 `backends/sdl2` 的
  `capture-mirror-frame`——数「画了哪些矩形」和「真正推上屏哪些矩形」，再配真滚轮与
  截图。每轮都要现写 wrapper、现拼对照；没有一条可复用的「画了什么 / 推了什么」查询。
- **启动崩溃（10:40）**：`eikonal.clim` `235463e` 的 `note-sheet-region-changed` 盖掉
  CLIM 的一元几何通知 generic，任何 `(setf sheet-region)` 都报
  `invalid number of arguments: 1`。它只有冷启动才暴露；`make smoke` 本来会撞上
  （`make-editor-frame` → `generate-panes`），但 smoke 不在日常回路，`repair-verify`
  也不会默认跑它。崩溃取证已经在 `2c641a6e` 补掉（信号时刻抓栈），「冷启动可验」仍缺。

这与 EM4（[batch15](../archive/2026-12-archive-batch15.tar.gz)）的结论一致：EM4 的杠杆
是「edit → probe 更快」，而今天的真 bug 是 GUI/重绘类，EM4 明确把这类留在冷路径；
它的真 bug 对照是 1.04× tokens / 1.24× steps，没有更省。今天缺的是**证据环**和
**冷启动守卫**，不是更便宜的探针。

## 2. 目标

两条能力，各自可验收：

- **GE1.1 一次调用给出 GUI 证据**：开启记录器后，一次
  `editor-act {op:"input", ...}`（或 `editor {op:"paint-report"}`）返回
  「notify 并集 / present 矩形 / painted − presented / paint-trace 最后落笔者」，
  不用每轮手写 wrapper。
- **GE1.2 冷启动可验**：一条离屏探针起完整 eikonal frame、等 panes、退出；
  GUI/启动改动跑一次，< 20 秒。
- **判据**：
  - 残影类 fixture 上，一次运行就能报出 `painted − presented` 非空（与今天手工证据
    等价，含两侧矩形）；修复后的 HEAD 上为空。
  - 冷启动探针在 `de152230` + `eikonal.clim 235463e` 上红（`invalid number of
    arguments: 1` / frame 起不来），当前 HEAD 绿；不写用户状态目录。
  - 记录器关闭时对绘制路径零影响；开启后一次流式刷新耗时增加 < 10%。

## 3. 切片

| # | 切片 | 目标 | 落点 | 判据 |
| - | --- | --- | --- | --- |
| GE1.1 | 画/推对照 | 记录 notify 并集与 SDL present 矩形，按 mirror 聚合；`editor {op:"paint-report"}` 返回结构化数据；`editor-act` 跑完可附同一份报告 | `code/gui/clim-esa/platform-command.lisp`（分派）、`code/gui/clim-esa/document-surface-paint.lisp`（已有 `*paint-trace*`，入口放一起）、`../eikonal.clim/extensions/render/backend/mirror.lisp`（notify）、`../eikonal.clim/backends/sdl2/staging.lisp`（present，跨仓） | 基线 `7a03ed10` + `eikonal.clim 8544a99` 上 `painted − presented` 非空；HEAD 空 |
| GE1.2 | 冷启动守卫 | 从 `dev/smoke.lisp` 抽出「起 frame → 等 panes → 退出」的离屏探针；`repair-verify` 对 `kind=ui|startup|repaint` 默认加它当回归 | `dev/probes/check-startup-frame.lisp`（新）、`code/chat/harness/harness-tool-registration-platform.lisp`（默认 regressions）、`dev/agent-eval/suite.lisp`（复用 offscreen frame） | `de152230` + clim `235463e` 红；HEAD 绿；< 20s |

GE1.1 的记录器默认关；开启只记录，不改绘制。GE1.2 只验「起得来」，不验像素——像素类
仍要真窗口 L3。

> 依赖与冲突：GE1.1 会碰 `document-surface-paint.lisp` 与
> `../eikonal.clim/backends/sdl2/staging.lisp`，与残影票 `20261214-100923-5726`、LP1.2
> 同文件。按 [README §1.1](README.md) 的共享文件规则：GE1.2 可以立刻开；GE1.1 等
> 100923 收口，且改 `eikonal.clim` 后要 `make pin` 并冷启动一次。

## 4. 约束与风险

- **不新增门禁**：GE1.2 是 `repair-verify` 的工具默认回归，不是 CI、不是提交钩子；
  GE1.1 是可开关的记录器，不是常驻开销。
- **不要第二份真相**：present 矩形必须来自 SDL staging 实际推的那一块，painted 来自
  mirror 的 dirty region / 重画入口；报告只做两侧的差集，不自己推断像素。
- **跨仓**：改动 `eikonal.clim` 的 `mirror.lisp` / `staging.lisp` 属于端口层，必须
  `make pin` + 冷启动复验；`eikonal.clim` 是共享 checkout，注意与其它会话的
  `_eikonal-fasl` 冲突。
- **记录器开销**：只允许在开关打开时记录；不得每次 notify/present 都分配大列表；
  超过 N 条截断并标记 `:truncated`（与 `paint-trace` 同一口径）。
- **离屏环境**：冷启动探针用 `SDL_VIDEODRIVER=offscreen`，`EIKONAL_STATE_DIR` 指临时
  目录（不写 `~/.eikonal.d/`），`EIKONAL_AUTOSAVE=0`；结束后确保 frame 退出。
- **范围**：不做「自动判断残影根因」，只给结构化证据；不做 GUI 探针的 live 化
  （那需要真实 SDL 输入与像素，仍走活窗口 L3）。

## 5. 验证

| 切片 | 探针/命令 | 判据 | 父提交/基线必须红 |
| - | --- | --- | --- |
| GE1.1 | `dev/probes/check-gui-paint-report.lisp`（新） | 基线 `painted − presented` 非空、HEAD 空 | 基线 `7a03ed10` + clim `8544a99` |
| GE1.2 | `dev/probes/check-startup-frame.lisp`（新） | 基线退出非 0（帧起不来/参数个数），HEAD exit 0 | `de152230` + clim `235463e` |
| 回归 | 开启记录器前后各 100 次流式刷新 | 耗时增加 < 10% | — |

- 回归：`make test`、`make test-fast`；改了系统/文件头按需 `make index`。
- L3：残影类仍要真滚轮 + 截图；GE1.1 的报告要和截图对得上（同一次 scene）。
- 冷启动探针只算 L1/L2；启动首帧的像素仍按 `editor {op:"scene"}` + 截图验收。

## 6. 结果

### GE1.2 completed（2026-12-14）

改了哪些文件：

- `dev/probes/check-startup-frame.lisp`（新）：离屏起完整 editor frame → 等 window /
  panes / 聊天转录窗格 → 退出；4 项检查（frame 起来、没有抛错、panes 齐、启动 < 20s）。
  `CLIM_REV=<rev>` 让探针把 `../eikonal.clim` 的该 rev 检出到临时 worktree 并用 asdf
  中央仓库**压在 source registry 前面**加载，这样「当前 eikonal + 旧 clim」能红；
  默认不碰用户状态目录（`EIKONAL_STATE_DIR` 没给时用临时目录并在退出时清掉）。
- `code/chat/harness/harness-tool-registration-platform.lisp`：`repair-verify` 的
  `kind=ui|startup|repaint` 默认把 `check-startup-frame.lisp` 加进 regressions
  （`%verify-default-regressions`；和 `probe` 同名时不重复跑）。

跑过的命令与数字：

- HEAD 绿：`SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load
  dev/probes/check-startup-frame.lisp` → 4/0，`@@@ STARTUP-FRAME-OK`；
  进程 → panes 就绪 **525 ms**，整个探针（含冷加载/编译）**10.5 s**（本机实测，
  `time` 的 real）。
- 基线红：eikonal `de152230` 的 worktree + `CLIM_REV=235463e` + 真实工作区的
  harness → 4/4 红，`@@@ 参考：frame-state=:DISOWNED window=NIL panes=NIL
  error=invalid number of arguments: 1`，`@@@ STARTUP-FRAME-FAILED`（复现了
  2026-12-14 10:40 的启动崩溃）。
- `make test`：383 项 / 0 失败。
- 分派自检：`%verify-default-regressions` 在 `ui` 上返回
  `("check-startup-frame.lisp" "a.lisp")`、`pure` 上返回 `NIL`、probe 自己就是
  该文件时不重复、显式 regressions 已含时不重复。

偏差 / 遗留：

- **没改 `dev/agent-eval/suite.lisp`**：它的 `start-frame`/`stop-frame` 已经是同一种
  offscreen 形态（等 window+panes），本切片只加了探针；为两处 20 行抽跨目录公共
  helper 会引入加载顺序耦合，先不抽。要复用时再抽。
- **级别 L1/L2**：探针只验「起得来」，没在冷启动真实窗口里按键（L3）；启动首帧的
  底色/版面仍按 `editor {op:"scene"}` + 截图验收。
- GE1.1（一次调用给出 notify / present / 差集）未开工：落点
  `document-surface-paint.lisp` 与残影票 `20261214-100923-5726` 同文件，按 §3 的
  冲突规则等它收口。



### GE1.1 in-progress（2026-12-14）：记录器与 paint-report 落地，基线复现未达

已改：

- **eikonal.clim `4734aa1`**（记录器）：`%NOTIFY-IMAGE-UPDATED` 与
  `CAPTURE-MIRROR-FRAME` 各记一条有界记录（`:notify` / `:present`，只存
  `:everywhere` 或圆整 bbox），默认关；公开
  `paint-recorder-start / stop / clear / entries / enabled-p`。关闭时绘制路径只多
  一次全局读。
- **eikonal**：新工具 `editor {op:"paint-report"}`（`editor-paint-report`，
  `harness-devtools` 的 op 表同步）。一次给出：
  - `PAINTED`：paint-trace 每个 (pane region source) 的最后落笔，映射到窗口坐标；
  - `PRESENTED`：staging 真正拷过的矩形（记录器 `:present`）；
  - `NOTIFY`：渲染器被告知变了的矩形与并集；
  - `PENDING`：当前脏区（= 下次 present 会推的那块）；
  - `UNPRESENTED`：`PAINTED` 未被 `PRESENTED ∪ PENDING` 覆盖的部分。
  `enable:true` 先开记录器（清旧），`clear:true` 只清。`record-paint-event` 多存
  `:pane-object`（一行，供坐标映射；`:pane` 仍是类型，文本 paint-trace 不变）。
- **探针** `dev/probes/check-gui-paint-report.lisp`：200 条消息的转录区 → 滚一下 →
  只排一条 14x30 的 `:REFRESH` damage（残影手势）→ flush → 读 pending/报告。

验证（HEAD）：

- 探针 7/0：`PENDING (-1 -15 1120 910)` 覆盖窗格 `(0 32 1120 721)`，
  报告 `UNPRESENTED` 空，`enable` 前记录器关，`enable` 后开；
- `make test` 383/0；`check-startup-frame` 4/0；
- `make pin` 记 clim `4734aa1`（eikonal 侧 commit 见下）。

**未达成**：原判据要求基线 `7a03ed10 + clim 8544a99` 上 `painted − presented`
非空。在 `7a03ed10` 的 detached worktree 上跑同一个探针，窄带 `:REFRESH` 之后
`PENDING` 仍覆盖整窗（`(-1 -15 1120 910)`）——`f3f8b6a3` 的「`:refresh` 换掉
damage 裁剪」已经在 7a03ed10 里，合成的窄带 damage 复现不出 round 5/6 的 present
差。那一轮的残影需要**活窗口的流式刷新路径**（follow/display-only），离屏合成
fixture 到不了。

⇒ GE1.1 保持 **in-progress**：工具与 HEAD 验证已就位，判据未过。

**第二轮尝试（同日）**：补了 round 7 的 display-only 场景与 `CLIM_REV` 支持：

- 探针第二个场景：停跟底、改滚动量、只调 `document-surface-display`（不排
  `:refresh`）；
- `document-surface-display` 在滚动量变过（整块内容平移）时记一条 `:display`
  paint event，`paint-report` 的 PAINTED 认它 —— 这样「follow/滚轮只走 display、
  没有整块 refresh」这一路也能进报告；
- 基线重跑：`7a03ed10` worktree，分别配**当前 clim** 与 **`CLIM_REV=8544a99`**，
  同一探针**都绿**：窄带 `:REFRESH` 与 display-only 之后 pending 都是整窗
  `(-1 -15 1120 910)`。`f3f8b6a3` 的「`:refresh` 换掉 damage 裁剪」已经在
  7a03ed10 里，合成 fixture 造不出「只标一条带」的状态。

结论：这个 fixture 不能把历史残影重放出来；要过原判据只剩两条路：
1. 活窗口 L3：重启后真滚轮/流式，用 `editor {op:"paint-report", enable:true}`
   先开记录器、做手势、再读；
2. 另造一个绕过绘制路径的 fixture：直接把镜像 dirty 区设成一条带再 present，
   单测报告的差集逻辑（不是现象复现，只能验工具）。

工具本身在 HEAD 上 8/0：PAINTED/PENDING/PRESENTED/NOTIFY/UNPRESENTED 都按预期
工作，记录器默认关、`enable:true` 才开。


**第三轮（2026-12-14）**：给探针加了差集逻辑的合成单测（离屏没有真正 presenter，
`CAPTURE-MIRROR-FRAME` 会因 fresh 而 stage 整帧，所以直接往记录器写一条 14x30 的
「窄带 present」）：

```
presented = ((8 40 22 70))          ; 窄带（窗口坐标）
painted   = (0 32 1120 721)         ; 整块窗格
UNPRESENTED = ((0 32 1120 721))     ; 报告正确给出非空差集，两侧矩形都在
```

探针 HEAD **10/0**。这验证了工具的差集逻辑与「一次运行报出 painted − presented 非空、
含两侧矩形」的输出形状；**历史残影现象**本身仍只能等活窗 L3（或另造能造出窄脏区的
fixture）。GE1.1 因此仍是 in-progress，但工具逻辑这部分已不是未知数。


**回归事故（2026-12-14，同日）**：GE1.1 的 clim 记录器把 `capture-mirror-frame`
的 staging 分支写成 `(progn (%stage-frame ...) (note-mirror-paint ...))`，记录器
关闭时尾值变成 NIL，调用方（`medium-finish-output` / `port-force-output`）因此
**从不上传/present** —— 打开后整窗停在初始清屏色、拖大新区域是黑的，而 mirror
与 frame 线程都正常（C-c 栈停在 input wait）。

修：clim `5d7b8e5` 把 staging 分支改回 `(prog1 (prog1 (%stage-frame ...)
(note-mirror-paint ...)) ...)`，返回值仍是 T；pin 同步，构建通过。

约束补充：**记录器是旁路，不得改变被观测函数的返回值或控制流**。GE1.1 的记录器/
探针本身不受影响，但这条要作为它后续改动的硬约束。


**收口（2026-12-14，用户确认「接受」）**：GE1.1 按以下口径标 completed：

- clim 记录器 + `editor {op:"paint-report"}` 可用，探针 HEAD **10/0**（含差集合成
  单测：painted=整块、presented=14x30 窄带、UNPRESENTED=整块，两侧矩形都在）；
- 活窗实测（冷启动、恢复 2515 条会话、真 SDL 滚轮）：
  `PRESENTED (0 0 1120 910)`、`UNPRESENTED NIL`，截图无叠印；
- 历史基线 `7a03ed10 + clim 8544a99` 上 `painted − presented` 非空这一条**未能复现**
  （基线本身 pending 已覆盖整窗），经用户确认按「工具 + 活窗证据 + 合成单测」接受；
- 后续若再遇真实残影，直接用 `paint-report` 现场取证，不需要再手挂 wrapper。
