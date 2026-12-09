# CG2 · CG1 补完：surface accept、聊天 cache、大文档 record、布局收尾（in-progress）

> 状态：in-progress；2026-12-09 开。来源：CG1 以「完成（带偏差）」结项并随
> [batch5](../archive/2026-12-archive-batch5.tar.gz) 归档后，作者要求按
> CG1.5 → CG1.4 → CG1.3 → CG1.6 的顺序把偏差补完。
> 相关：[CG1（batch5）](../archive/2026-12-archive-batch5.tar.gz)、
> [../clim-foundation.md](../clim-foundation.md)、[README.md](README.md)。

**一句话**：CG1 的机制已落地，但每条线都留了一个可数的缺口。本任务只补这些缺口，
不重做 CG1 已验收的部分；每片先写一个会红的探针，再改代码，最后删掉对应的旧副本。

---

## 1. 缺口清单（CG1 归档时明确记录的）

| 原切片 | 缺口 | 当前证据 |
| :--- | :--- | :--- |
| CG1.5 | surface 上的 CLIM `accept` 未接；焦点 input context 全链路未验证；拖拽 translator 未验证；自研 `presentation-accept` 保留 | `code/gui/clim-esa/presentation-accept.lisp` 428 行；`document-surface-pointer.lisp` 的 `presentation-accept-active-p` 分支 |
| CG1.4 | 聊天消息级 `:unique-id` cache 未做；跨帧持久 history 未做；transcript 仍整帧 record+replay | [../clim-foundation.md](../clim-foundation.md) 表 |
| CG1.3 | 大文档仍走 scene；record 没有大文档性能数据，scene 分支未删 | 同上 |
| CG1.6 | `%PLACE-WINDOWS` 保留为 placement adapter；状态栏 permission 图标仍是只读指示器 | 同上 |

「拖拽 translator」并入 CG2.1：surface 已经有真实 SDL 点击基础设施，先把 accept 与
焦点接上，再补拖拽（拖拽语义仍是编辑器选区，不强行改成 CLIM drag-and-drop）。

## 2. 切片与顺序

### CG2.1 = CG1.5：surface CLIM accept + 焦点 input context

1. 写 `dev/probes/check-surface-accept.lisp`：真实 SDL 点击 record 路径上的块
   presentation，`accept 'eikonal.presentation.types:block` 返回该 handle；再验证
   取消（Esc）与「点错类型不返回」。
2. 把 `read-presentation-argument` 从自研循环改为 CLIM `accept`；保留「输入路径/
   类型名」的回退只在 `accept` 不可用的 headless 场景。
3. 焦点：`port-keyboard-input-focus` + input context 表达编辑器/迷你缓冲焦点；
   删除点击后手工搬焦点的代码路径（先列点，再逐条改）。
4. 删除 `presentation-accept.lisp`（候选高亮改 presentation highlighting；若 CLIM
   高亮不满足视觉，再在 CLIM 侧补一个公共入口，不在应用里留第二份 accept）。
5. 判据：新探针 ≥6 项；`check-sdl-click-translator` 不回归；M-x 节点参数仍可用；
   Esc/前缀键/abort 不回归；`make test`、`make smoke`。

**拥有文件**：`code/gui/clim-esa/presentation-accept.lisp`（删）、
`extended-command-read.lisp`、`document-surface-pointer.lisp`、
`document-surface-paint.lisp`、`base/presentation.lisp`、
`eikonal.clim/toolkits/clim/presentations/*`、`toolkits/clim/frames/*`、
`toolkits/clim/panes/stream-panes.lisp`、`silex/windowing/*`、`esa/top-level/*`。

### CG2.2 = CG1.4：聊天消息级 cache + 持久 history

1. 每条消息一个 `updating-output`，`:unique-id` = 消息 id + revision，
   `:cache-value` = 渲染输入摘要；追加只重画新消息。
2. transcript 的 output history 跨帧持久（按会话存/取 record tree，或把历史消息
   保留在 output history 而不是每帧重建）；探针验证「重开窗口后 history 仍在」。
3. 判据：`check-chat-live` 不回归；新增 `check-chat-message-cache`（同内容重画
   AE=0、追加只重画 1 条）；持久 history 探针。

**拥有文件**：`code/gui/clim-esa/chat/*`、`code/typesetting/clim/*record*`。

### CG2.3 = CG1.3：大文档 record 性能或删除 scene 分支

先测：大文档（例如 40MB 级 fixtures / `dev/fixtures`）在 record 路径的打开与滚动
p95；若 record 路径可接受，删除 scene 分支与 `document-surface-scene`；若不可接受，
把 scene 明确降为 record 的只读缓存并记录数字。判据写在结果里，不靠感觉。

**拥有文件**：`code/gui/clim-esa/document-surface-paint.lisp`、`base/presentation.lisp`、
`document-surface-hit-test.lisp`、`code/typesetting/clim/*`。

### CG2.4 = CG1.6：移除 `%PLACE-WINDOWS` + 状态图标 gadget 化

1. 让 CLIM layout/allocate 独占 `SHEET-TRANSFORMATION`，删 `%PLACE-WINDOWS` 与
   manual rack 的 placement adapter；分窗/rotate/分隔条探针保持通过。
2. 状态栏 permission 图标改 `ICON-BUTTON-PANE`（或 presentation），删除只读指示器分支。
3. 判据：`check-split-layout`/`check-rotate-window`/`check-separator-drag` 不回归；
   新增 `check-status-bar-gadget`。

**拥有文件**：`code/gui/clim-esa/windows-layout.lisp`、`windows-tree.lisp`、
`gui-layout.lisp`、`ai-status-bar.lisp`、`eikonal.clim/toolkits/clim/panes/*`、
`toolkits/clim/gadgets/*`。

### CG2.5：收尾

全部切片完成后归档进新的 batch，更新 [README.md](README.md)、
[../README.md](../README.md)、[../archive/README.md](../archive/README.md)。

## 3. 共同约束

- 每片先写会红的探针；探针不是门禁，但结果必须写数字。
- 不重开 CG1 已完成的机制；只补上表四行。
- 改 `code/gui` 光标/公式文件时与其它窗口串行；一次只动一个所有权集合。
- 归档前 `make test` 与 `dev/probes/run-all.sh` 必须通过；`make smoke` 用于窗口栈改动。

## 4. 结果

### CG2.4（=CG1.6，2026-12-09：status 权限图标 presentation）

**完成：权限盾牌是 presentation 了**。`AI-STATUS-PIECE` 新增
`ICON-PRESENTATION` 槽；权限项的盾牌用
`WITH-OUTPUT-AS-PRESENTATION` 记成 `AI-STATUS-PERMISSION`（对象是权限模式），
并加了一个 `:SELECT` translator → `COM-AI-STATUS-PERMISSION-INFO`：点击在迷你缓冲
报当前档位和来源（档位由 dsh 后端配置，M-x 不能改）。文字仍是普通绘制，不动
persona 的 presentation。

探针 `dev/probes/check-status-permission.lisp`（5/0）：在状态栏 history 里画出权限
项，确认 presentation 类型/包围盒（14.4×14.5 px）与点击命令。`check-status-line`
10/0、`check-chat-live` 5/0、`make test` 383/0。

**未做：删 `%PLACE-WINDOWS`**。CG1.6 的 manual rack 就是为「让
`%PLACE-WINDOWS` 成为唯一 transform writer」而加的；CG1 的记录里 split 的
CLIM layout 会把两个 group 重置到同一位置（`(361 0)`/`(361 0)`）。删它等于重做
分窗 layout，先要一个能复现该重叠的探针，再用 `compose-space`/`allocate-space`
接管；本轮不动，避免把已验收的 split/rotate/分隔条打回去。


### CG2.3（=CG1.3，2026-12-09：大文档 record/scene 实测）

新增 `dev/probes/check-large-doc-record.lisp`：合成 **735KB** markdown（2000 节，
标题/段落/列表/代码块混排），同一窗格分别强制 record 与 scene，各测 8 次整块刷新
与 8 次 40px 滚动：

| 路径 | 整块刷新 p50 / p95 | 滚动 p50 / p95 |
| :--- | ---: | ---: |
| record | **15 / 17 ms** | **32 / 122 ms** |
| scene | **5 / 6 ms** | **11 / 14 ms** |

结论：

- 大文档的**整块刷新** record 路径可接受（p95 17ms），但**滚动** p95 122ms，
  是 scene 的 8.7 倍。滚动要清 history、重新记录可见内容再回放，
  而 scene 只画可见盒；这条差距不是调参数能消掉的。
- 所以 `*document-surface-record-path-max-text-length*` 的 6144 字 cutoff
  **保留**，大文档继续走 scene；CG1.3 的“删除 scene 分支”**不做**。理由是可复跑
  的数字，不是“怕动”。
- 小文档（≤6144 字）的 record 默认不变；`check-rd1-scene`/`check-records-replay`
  仍覆盖 record 路径。

**CG2.3 状态：完成（带偏差，2026-12-09）**——实测后决定保留 scene 分支，不删除。


### CG2.2（=CG1.4，2026-12-09：调查 + 基线）

**先量了再改**。新增 `dev/probes/check-chat-append-cost.lisp`（5/0）：在 50 条和
200 条消息处各追加一条，测整个 refresh 的墙钟时间、layout 时间与 transcript
history 的记录数。当前基线：

- 追加一条：50 条时 p50 **~155ms**、200 条时 p50 **~153ms**（最慢一次 333ms）。
- `document-surface-last-layout-ms` 为 **0**：版面已经按段落缓存命中，慢的不是排版。
- 成本在 record+replay 当前可见屏（history ~1969 条记录），与消息总数无关。

**试过并回退的方案**：把同一消息的所有 scene item 包进
`updating-output :unique-id (:message index)`、cache-value 只含该消息的节点身份与
几何，并让 `paint-scene-items` 按消息分组。结果：探针能证明消息级 cache key 稳定
（同内容重画不变、追加后旧消息不变、新消息索引出现），但**追加一次从 ~150ms 涨到
~1.5s**，而且是在现有“每帧 window-clear”路径里复用了上一帧的记录（位置/内容可能
是旧的）。已整体回退。

**结论**：消息级 cache 不能塞进现在的 clear-and-rerecord 路径。它需要先做记录生命
周期拆分：

1. 持久 history：块/消息记录不再每帧清掉；
2. 记录坐标改内容空间，回放时按当前 scroll 给 y-offset（滚动只改 offset）；
3. 背景/选区/光标这些每帧瞬态改直接画（`record nil`），不要进持久 history；
4. 追加时只让新消息 create，其余 select/modify；非追加（编辑/折叠/换宽）走全量
   失效。

这是下一步 CG2.2 的实现路线；`check-chat-append-cost` 留作 before/after 基线。

**又发现一层**：给 `document-surface-redraw-scene` 的记录路径加了
`last-clear/record/replay-ms` 后，聊天追加探针里三个值都是 **NIL**，而总时间是
150ms。说明 `refresh-chat-transcript` → `redisplay-frame-pane` **没有走
`document-surface-redraw-scene`**（record 路径只被显式 `document-surface-refresh`
走到，探针里那些 history 记录也是那次留下的）。所以 CG2.2 的第一步不是改缓存，
而是先把聊天刷新接到记录重画（或给 `redisplay-frame-pane` 一条增量路径）；
否则消息级记录在真实刷新里根本不会建立。

计时变量：`*document-surface-last-clear-ms*` / `-record-ms*` / `-replay-ms*`
（仅 instrumentation 为真时写）。

**接上记录重画（2026-12-09，完成）**：`CHAT-TRANSCRIPT-SURFACE-REFRESH` 最后的
`redisplay-frame-pane :force-p t` 改成 `DOCUMENT-SURFACE-REFRESH`。追加一条的
时间从 **~150ms 降到 ~90ms**（50/200 条消息都是），拆开是：

| 阶段 | 毫秒 |
| :--- | ---: |
| clear（清 history + 擦底） | 2 |
| record（记录可见内容） | 11 |
| replay（回放记录到介质） | 61 |
| 合计 | ~88–93 |

版面仍是 0ms（段落缓存命中）。`check-chat-transcript-records` 4/0、
`check-chat-live` 5/0、`check-chat-context`、`make test` 383/0 不回归。

这也修正了 CG2.2 的判断：消息级缓存最多省掉 record 的 11ms；真正的瓶颈是
replay 61ms（把可见记录逐条画到介质）。下一步的优化要针对 replay（部分重画/
位图平移），而不是继续加消息级 cache。

**试过并回退：位图平移快速路径（2026-12-09）**。跟底纯追加时把旧画面
`COPY-AREA` 上移 delta，只重画底部新增带。速度确实到 **16ms**，但探针截图与整块
刷新差 **AE 24691**：拷贝的旧文字与重新栅格化的文字在子像素上不同（整片文字都是
淡差异），而且 band 边界出现重影（新消息文本画在旧像素上）。已整体回退；安全版本
需要真正的滚动位图语义（按行的精确位移 + 重绘顺序）或重画后 idle 全量校正，风险
大于收益，暂不做。

**CG2.2 状态：完成（带偏差，2026-12-09）**。

- 落地：聊天刷新走记录重画，追加 ~150ms → **~91–101ms**（clear 2 / record 11 /
  replay 64–74）。
- 偏差：消息级跨帧 cache / 持久 history **未做**。不是偷懒，是数据不支持：
  record 只占 11ms，replay 64–74ms 才是滚动后重画的成本；消息级 cache 最多省
  11ms。唯一能省 replay 的位图平移快速路径（16ms）有 1px 级字形差异与 band
  重影，已回退。除非做真正的滚动位图语义（framebuffer blit + 精确相位），否则
  这一项没有可测量的收益。
- 结论：CG1.4 的“追加只重画新增块”在当前 record/scene 架构里只能靠滚动位图
  实现；消息级 record cache 不是有效路径。

### CG2.1（2026-12-09，进行中）

**已完成：surface 上的 CLIM `accept`**

- 新增 `dev/probes/check-surface-accept.lisp`：真实 SDL 点击 record 路径的块
  presentation，`accept 'eikonal.presentation.types:block` 返回该 handle
  （`:KIND :BLOCK`、`:PATH #(2)`）；点 text presentation 不满足 block accept。
  探针 **6/0**。
- 根因与修复在 `eikonal.clim`（commit `90f79b1` 与 `cd05178`）：
  1. `STREAM-READ-CHAR` / `-NO-HANG` 原来显式传
     `:pointer-button-press-handler nil`。`accept` 对没有专门方法的类型走
     `ACCEPT-USING-READ` → `read` → `read-char`，所以 surface 点击全被丢掉；
     改为传当前 `*POINTER-BUTTON-PRESS-HANDLER*`。
  2. `STREAM-INPUT-WAIT` 收到 pointer press 时原来直接 `handle-event` 到事件
     sheet。现在最内层 input context 既不是 pointer-only `T`、也不是 command
     context 时，先走 `FRAME-INPUT-CONTEXT-BUTTON-PRESS-HANDLER`；命中就 throw
     到 accept 的 continuation，没命中再照旧 dispatch。throw 外层绑定
     `*PRESENTATION-CLICK-EVENT*`，点击 translator 保留原坐标。
- 回归：`check-sdl-click-translator` **6/0**（caret 0→4、translator 2、右键
  describe 1）；`check-minibuffer-accept` 16/0、`check-minibuffer-pane-accept`
  11/0、`check-command-accept` 8/0；`make test` **383/0**。

**取消与焦点（同日补完）**

- ESC 不是本应用的 abort 手势（`cmd:*abort-gestures*` 只有 C-g），所以
  `accept-using-read` 不会因 ESC 退出；探针改用真实 SDL C-g（scancode 10 /
  keysym 103 / LCTRLMOD）。
- 取消后仍卡住的根因是焦点：点击 surface 时 `distribute-event` 派发
  `window-manager-focus-event`，`clim.stream-pane` 的处理把
  `port-keyboard-input-focus` 从迷你缓冲抢到 surface，后续 C-g 送错窗格。
  修法是给 port 加 `keyboard-input-focus-lock` 计数：`WITH-INPUT-FOCUS` 只在
  `*INPUT-CONTEXT*` 活动时加一、退出时减一并恢复旧焦点；锁定期间
  `(setf port-keyboard-input-focus)` 忽略指针驱动的焦点变更。顶层循环的
  `WITH-INPUT-FOCUS` 不在 input context 里，所以不锁——ASK-PANE 打开时仍能
  主动拿键盘（`check-ask-pane` 11/0）。这样 accept 期间键盘焦点留在接受输入的
  流上，正是 CG2.1 的“焦点 input context”。
- `STREAM-READ-CHAR` 还要把 `*INPUT-WAIT-TEST*` / `*INPUT-WAIT-HANDLER*` 一起
  传下去；只传 pointer handler 时，handle-event 收下的手势不会被 wait test 看见。
- 探针现在 **8/0**：block 点击返回 handle、text 不满足 block、C-g 取消、
  取消后命令循环仍能执行排队命令。

**当日终态验证**：`dev/probes/run-all.sh` **51/51**；`make test` **383/0**；
`check-surface-accept` 8/0、`check-sdl-click-translator` 6/0、
`check-minibuffer-accept` 16/0、`check-minibuffer-pane-accept` 11/0、
`check-command-accept` 8/0、`check-ask-pane` 11/0。

**收尾：M-x 参数与删除自研 accept（同日完成）**

- `READ-PRESENTATION-ARGUMENT` 改为 CLIM `accept`：在 `extended-command-read.lisp`
  里直接用 `(accept type :stream (frame-standard-input frame) :prompt ...)`，
  拿到的 handle 交给 `PRESENTATION-ARGUMENT-VALUE`；headless / 非节点类型仍返回
  `AVAILABLE=NIL` 走文本回退。
- `presentation-accept.lisp`（428 行）整体删除；`eikonal.editor.asd`、
  base/surface 的包导出/导入、pointer 的 pending-accept 分支、paint 的候选高亮
  调用一并删掉。`PANE-PRESENTATION-SEGMENTS` 只剩只读记录（handle/测试用）。
- 顺手修了 handle 的 kind 校验：画 block 时用通用 `:block`，节点实际是
  `:code-block`；`PRESENTATION-HANDLE-KIND-VALID-P` 原来要求 exact，导致
  `PRESENTATION-ARGUMENT-VALUE` 对刚点中的块报“handle 已失效”。默认方法改为
  “节点 kind 是 handle kind 的子类型就匹配”，与 accept 的语义一致。
- 探针扩到 **10/0**：block 点击返回 handle 且 `valid-p`、text 不满足 block、
  C-g 取消、取消后命令循环可用、M-x 块参数经 CLIM accept 返回块节点。

**CG2.1 状态：完成（2026-12-09）**。surface accept、取消/焦点、M-x 节点参数、
删除自研副本都已验收。

**剩余（非阻塞）**

- 拖拽 translator 仍未单独验证（编辑器选区语义保留）。
