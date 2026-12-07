# PS1 · 持久化与冒烟探针：最该保护的两层现在没有默认证据（design）

> 状态：**completed**（2026-12-08：PS1.0 chat store 24/24、PS1.1 autosave
> 9/0、PS1.2 smoke 22/22）。来源：日终评审——
> 30 天 44 个持久化/保存类提交、166 个 GUI 修复提交，而 `make test` 对
> `code/chat` 与 `code/gui` 的默认覆盖为 0；`make smoke` 只有 5 条。
> 相关：[../no-gates.md](../no-gates.md)、[../../dev/smoke.lisp](../../dev/smoke.lisp)、
> [../../code/chat/store.lisp](../../code/chat/store.lisp)、[../../code/gui/clim-esa/autosave.lisp](../../code/gui/clim-esa/autosave.lisp)。

**一句话**：不设门禁的前提下，把“最贵的失败”（会话/自动保存丢数据）做成
**秒级、可手动跑**的探针，并把 offscreen smoke 从“能开窗”扩到“常用路径不炸”。

## 0. 现状证据

| 观测 | 位置 | 结论 |
| :--- | :--- | :--- |
| 会话落盘是原子临时文件 + rename + `0600` + 绑死 `*print-length*`，但没有默认 round-trip 检查 | `code/chat/store.lisp:282-333` | 写坏了只有下次打开才知道 |
| 坏会话文件只 `warn` + 跳过，没有用户错误 id | `code/chat/store-load.lisp:26-47` | 用户可能看不到“少了一条对话” |
| 每条消息正文按设计截到 16K 字符 | `code/chat/store.lisp:247-262` | 有意的数据丢失，没有截断标记/边界检查 |
| autosave 有 v1/v2/v3、24M 字符上限、`:discard` restart，无 headless round-trip | `code/gui/clim-esa/autosave.lisp:119-144,220-228` | 恢复路径靠人工 |
| `make smoke` 只有 5 条（开/插入/撤销/存盘） | `dev/smoke.lisp:61-89` | GUI 占 54% 代码，自动证据 5 条 |
| 12-04 修过“删 `chats/` 后退出又写回” | `CHANGELOG.md`（2026-12-04） | 同类复活/覆盖问题缺回归 |

## 1. 工作项

### PS1.0 会话存储的纯层检查（1 窗）

- 新建 `code/chat/tests`（FiveAM 或现有 check 宏）：写→读 round-trip；
  16K 截断标记与 UTF-8 字符边界；坏文件跳过不崩；临时文件清理；
  文件权限 `0600`；删除 `chats/` 后不再写回旧文件。
- 接进 `make test`（数据不变量探针，不是新门禁）；不依赖 CLIM。
- 验收：`make test` 包含新套件且 0 失败；故意把截断长度改成 2 能红。

### PS1.1 autosave 的 headless 往返（0.5–1 窗）

- offscreen 或纯函数级：写快照 → 读回 → 内容相等；超过 24M 字符被拒绝；
  坏快照走 `:discard`；快照目录权限。
- 验收：三条各一个断言；不依赖真实窗口。

### PS1.2 smoke 扩到 20–30 条（1–2 窗）

- 追加：聊天面板带会话打开、`.eikon` 页面打开/保存、autosave→recover、
  主题切换、聊天里上下移动光标、代码块渲染、只读面拒绝编辑、分窗撤销归属。
- 保持 offscreen、秒级；失败打印场景名与最小复现步骤。
- 验收：`make smoke` 条数 ≥20 且 0 失败；任一条被人为破坏时能指出是哪条。

## 2. 不做

- 不做 GUI 像素级断言、不追求覆盖率数字、不新增 CI/门禁。
- 不重写 chat store 的格式；只补检查与失败可见性。
- 不把 `make smoke` 变成发布关卡；它仍是按需探针。

## 3. 依赖

PS1.0 独立；PS1.1 与 RF1.1 同窗更省（都在快照/图路径）；PS1.2 可与 PS1.0 并行。

## 4. 实施记录（2026-12-08）

### PS1.0 会话存储纯层检查（完成）

- 新套件 `eikonal.chat/tests`（`eikonal.chat.asd` 的 secondary system，fiveam，
  不加载 CLIM），`make test` 在 editor 之前跑；**24 checks / 0 failed**。
- 用例：
  1. 写→读 round-trip：会话 id、消息顺序、role、正文（含中文）；
  2. 16K 截断：`chat-store-truncate-text` 截在字符边界、带
     `…（已截断，原文 N 字）` 标记；落盘副本截断而内存消息保留全文；
     超长 CJK 仍读回 v2 记录（没有切坏字符）；
  3. 坏会话文件：恢复 0 条、不崩；
  4. 会话文件权限 `0600`、目录里不留 `.chats-*.tmp`；
  5. 删除 `chats/` 后加载 0 条，且不会把目录重新建出来。
- 每个用例把 `EIKONAL_STATE_DIR` 指向临时目录，结束后恢复/清除，绝不碰真实
  `~/.eikonal.d/`。

### PS1.1 autosave headless 往返（完成）

`dev/checks/check-autosave-roundtrip.lisp`（手动探针，**9/0**，不开窗口）
把 `EIKONAL_AUTOSAVE_DIR` 指到临时目录后验证：

1. 写快照 → 读回：正文（含中文）、`:text` 格式、原路径、记录写盘时间逐项相等；
   `autosave-files` 能列出它；
2. 目录权限 `0700`、快照文件 `0600`；
3. 默认上限断言为 **24,000,000** 字符；随后动态绑定一个小上限来跑同一行守卫，
   超限写快照发条件（不会写半份文件）；
4. 坏快照让 `autosave-entries` 发条件；调用它的 `:discard` restart 后删掉坏份、
   好快照仍在。

### PS1.2 第一遍（2026-12-08，15/15）

`dev/smoke.lisp` 从 5 条扩到 **15 条**，仍 offscreen、无模型：

- `.eikon` 页面打开与保存路径（重开断言由 TR1 探针承担）；
- 只读会话门：设置 `session-read-only-p` 后编辑被拒、标志可读回；
- autosave：写快照 → `autosave-pending-count` 数到 1 → `autosave-entries` 带正文
  → 删除后列表为空；
- 分窗后窗格数增加。

`冒烟检查数 = 15，失败数 = 0`。中途试过「打开第二个文本文件 + save-as」一块，
但 `.eikon` 页面之后 `open-path` 把 `BUFFERS` 路由到 document frame、够不到主
frame；这需要 files-open 的 tree-frame 处理，留到下一遍。

### PS1.2 第二遍（2026-12-08，22/22，收口）

在 15 条之上补：

- 第二个纯文本文件：打开、mode、save-as 到新路径、编辑后撤销复原。之前失败的原因
  是 `.eikon` 页面先把 `BUFFERS` 路由到了 document frame；把这段放在页面之前就
  走主 editor frame；
- 随树主题：`eikonal-light` 加载 → 启用（`theme-enabled-p` 真）→ 停用（假）。

`make smoke`（offscreen，无模型）：**冒烟检查数 = 22，失败数 = 0**。每条失败都打
自己的名字（`@@@ 失败 <名字>`），人为破坏一条能直接定位。

**PS1.2 与 PS1 至此完成**（PS1.0/1.1/1.2 全部落地）。未纳入本轮的：聊天面板带会话
打开、聊天里上下移动光标、代码块渲染、分窗撤销归属——它们需要聊天后端或更多 GUI
状态，留作后续探针，不阻塞本条验收。
