# LF1：大文件拆分计划

> **已归档（2026-11-02）**：LF1 完成；8 个主目标全部拆完，allowlist 9 条，
> `make check` / `--full` / `packages` / `workspace` 全绿。以下保留原始计划与结果。


> 状态：planned；2026-11-02。**本期拆分 8 个主目标；ratchet 覆盖 `code/` 下全部
> 15 个 > 800 行的文件。** 目标不是“重写”，而是**行为不变地把一个文件拆成几个内聚
> 文件**；每个提取单独提交、单独跑门禁。等当前 GUI WIP 落地后再开始。
>
> 2026-11-02 按 review 修订：修 `help-commands` / `chat-lifecycle` 文件名冲突，ratchet
> 覆盖全部 15 个 > 800 行文件，钉死定义数口径，冻结改成逐文件短冻结，拆开原
> `harness-platform-tools` 的注册/部署混装。

## 0. 一句话

先拆 [harness.lisp](../../code/chat/harness/harness.lisp)（纯后端，和 GUI WIP 冲突最小），
再拆 [document-surface.lisp](../../code/gui/clim-esa/document-surface.lisp)，最后处理
`help/gui/chat` 与 `file-io/windows`；其余 7 个 > 800 行的文件本期只封顶，下一批按
churn 处理。拆完用文件大小 ratchet 防止再长回去。

## 1. 当前基线

快照：2026-11-02，HEAD `403b6b3` + 当前工作树 WIP。行号会随 WIP 移动，拆分时以
**section 标题和函数名**为准，不按死行号；Phase 5 的 allowlist 按当时实测重新生成。

**定义数口径**：只数列 0 开始的
`(defun|defmethod|defgeneric|defmacro|defclass|defstruct|define-*)`；不算
`defvar/defparameter/defconstant`，也不算缩进的局部定义。朴素数 `^(def|define)` 会把
变量和局部形式算进来（例如 harness 122、surface 117），不是本计划的口径。

| 文件 | 行数 | 顶层定义 | 本批 | 目标/说明 |
| --- | ---: | ---: | --- | --- |
| `code/chat/harness/harness.lisp` | 2,668 | 107 | **主目标 1** | < 1000 / < 30 |
| `code/gui/clim-esa/document-surface.lisp` | 1,622 | 115 | **主目标 2** | < 1000 / < 30（当前 WIP 值，Phase 5 重建） |
| `code/gui/clim-esa/help.lisp` | 1,386 | 80 | **主目标 3** | < 900 / < 25 |
| `code/gui/clim-esa/chat/chat.lisp` | 1,224 | 65 | **主目标 4** | < 900 / < 25 |
| `code/chat/chat.lisp` | 1,162 | 76 | **主目标 5** | < 900 / < 25 |
| `code/base/file-io.lisp` | 1,117 | 63 | **主目标 6** | 按读/写/原子/page 拆 |
| `code/gui/clim-esa/gui.lisp` | 1,093 | 39 | **主目标 7** | < 900 / < 25 |
| `code/gui/clim-esa/windows.lisp` | 902 | 32 | **主目标 8（黄区）** | 按布局/事件/持久化拆；时间紧可移到下期，ratchet 仍封顶 |
| `code/gui/clim-esa/chat/chat-commands.lisp` | 1,159 | 30 | 封顶 | 下一批 |
| `code/gui/clim-esa/chat/chat-input.lisp` | 1,004 | 42 | 封顶 | 红，下一批优先 |
| `code/api/packages.lisp` | 985 | 0 | 封顶 | 导出表，只卡行数 |
| `code/base/mode.lisp` | 943 | 86 | 封顶 | 红，下一批优先 |
| `code/gui/clim-esa/document-editor.lisp` | 863 | 57 | 封顶 | 红，下一批 |
| `code/base/document-session.lisp` | 819 | 52 | 封顶 | 红，下一批 |
| `code/gui/clim-esa/isearch.lisp` | 813 | 31 | 封顶 | 黄 |

判断标准：> 1500 行或 > 40 个定义 = 红；> 800 行或 > 25 个定义 = 黄。`file-io`
（1,117 / 63）是红区，不是“顺手带上的”；`windows`（902 / 32）是黄区，按窗口几何
耦合选入本期，时间紧可移到下期。行数不是唯一指标，**churn × 耦合**才是：
`document-surface` 正在被 WIP 改，风险最高；`harness` 最稳定，适合先拆。

## 2. 原则

1. **只搬，不改。** 不重命名函数、不改包、不改导出、不改行为；只调整文件边界。
2. **一段一提交。** 一个 section（或两个强相关 section）一个 commit；commit 只做移动，
   不混合功能修改。
3. **包不变。** 所有新文件仍 `in-package` 原包；需要新的 `defpackage` 时另开任务。
4. **ASDF `:serial t` 顺序就是依赖。** 先移被依赖的 section，再移依赖者；每次移动后
   立即 `asdf:load-system`，不要等全部拆完再编译。
5. **测试先行。** 提取前先跑一遍该文件的 targeted audits，记录基线；提取后跑同一组。
6. **不制造新的 800 行文件。** 如果某个 section 拆出来仍 > 600 行，继续按子主题拆。
7. **WIP 优先。** 目标文件有未提交改动时不动；等 WIP 提交、门禁绿后再开始。
8. **逐文件短冻结。** 某个文件只在它自己的提取进行期间冻结；提取提交后立即解冻，
   下一轮再冻。不要全局冻结 8 个文件 10–14 天——其中有 5 个正在活跃开发。

## 3. 前置条件（Phase 0）

- 当前 GUI WIP（`ui-scale`、`chat-surface`、`document-surface`、`ime` 等）提交，工作树干净。
- `make check`、`./dev/check-all.sh --full` 绿。
- 记录基线：
  ```sh
  git switch -c refactor/large-files
  ./dev/check-all.sh --full > /tmp/gate-before.log
  ```
- 建一个“当前冻结文件”：只包含正在拆的那一个（最多两个强相关文件）；该文件提取
  提交后立即解冻。其余主目标暂不冻结，等轮到它时再冻。

## 4. Phase 1：拆 `harness.lisp`（最优先）

文件：`code/chat/harness/harness.lisp`，2,668 行 / 107 个定义。按现有 section 边界拆：

| 新文件 | 源范围（约） | 内容 | 顺序 |
| --- | --- | --- | --- |
| `harness-backend.lisp` | 1–331 | 后端类、profile、空闲树回收、agent/interrupt 表、driver config/boot/dispose | 1 |
| `harness-delegation.lisp` | 332–425 | `+delegation-rows+`、`+workflow-rows+`、`+tree-patches+`、`install-delegation-rows` | 2 |
| `harness-workflow.lisp` | 426–585 | 原生 workflow 的 step 取值、输出、`run-workflow`、`%install-workflow-tool` | 3 |
| `harness-surface.lisp` | 586–711 | eikonal surface prompt、`register-eikonal-surface`、模型显示名 | 4 |
| `harness-interaction.lisp` | 712–867 | `ask_user_question` answerer、approval answerer | 5 |
| `harness-editor-tools.lisp` | 868–945 | 编辑器桥的三个工具 | 6 |
| `harness-platform-query.lisp` | 946–1117 | 平台查询的 op → 文本渲染（command/mode/buffer/selection/node/document/runtime） | 7 |
| `harness-tool-registration.lisp` | 1118–1515 | `register-editor-tools` + `%install-editor-tools`（约 398 行；先整体搬，之后再按工具族拆） | 8 |
| `harness-deployment.lisp` | 1516–1702 | deployment 持有/释放、context、resume/permission、backend open/close/interrupt | 9 |
| `harness-live-poll.lisp` | 1703–2013 | 回合中轮询已落盘 transcript、`emit-turn-rows` | 10 |
| `harness-live-stream.lisp` | 2014–2361 | `chat-backend-send`、`run-turn-streaming`、流式 reasoning/text 实时槽 | 11 |
| `harness-status.lisp` | 2362–末尾 | 消息耗时、AI 状态栏数据 | 12 |

ASDF 里把 `(:file "harness")` 换成上述有序列表；`packages.lisp` 不动。注意 946–1702
不是一个大 section：946–1117 是纯渲染，1118–1515 是工具注册，1516 之后是 deployment
与 backend 方法；按这三段拆，避免制造一个 757 行的新文件。

**每步验证：**
- `asdf:load-system "eikonal.chat.harness"`；
- `check-chat-harness`、`check-chat-stream`、`check-chat-live-reasoning`、
  `check-chat-render-cache`、`check-ai-status-bar`、`check-chat-questions`、
  `check-approval-bridge`、`check-platform-query`、`check-platform-write`、
  `check-chat-store`；
- 每个 section 移动后 `git diff --color-moved` 确认只有搬移。

**注意：** `harness-backend` 最早，因为后面的工具/订阅都引用后端类和 profile；
`delegation` 与 `workflow` 之间没有直接依赖（`+workflow-rows+` 由
`install-delegation-rows` 自己使用），真正的跨段依赖是 `deployment`：
`ensure-harness-deployment`（约 1553）调 `install-delegation-rows`，
（约 1563）调 `%install-workflow-tool`，所以 deployment 必须最后。

`live` 段原本存在 `chat-backend-send` ↔ `run-turn-streaming` 的双向引用；拆分时把
`chat-backend-send`（2014 起）一起放进 `live-stream`，只留 `live-poll` 提供
`emit-turn-rows`，于是依赖变成单向的 stream → poll，`:serial t` 下不会出现 forward
reference 的 style-warning。

## 5. Phase 2：拆 `document-surface.lisp`

文件：`code/gui/clim-esa/document-surface.lisp`，1,622 行 / 115 个定义（当前 WIP；
Phase 5 重新生成）。按 section：

| 新文件 | 源范围（约） | 内容 | 顺序 |
| --- | --- | --- | --- |
| `document-surface-core.lisp` | 1–198 + 1133–1138 | pane 类、当前 session/view-state、editable 判定 + `define-command-table document-surface-table` | 1 |
| `document-surface-layout.lisp` | 199–287 | 布局缓存、typeset metrics、annotation key | 2 |
| `document-surface-caret.lisp` | 288–474 | 光标、选区、normalize、copy | 3 |
| `document-surface-scroll.lisp` | 475–540 | 滚动上限/定位/跟随 | 4 |
| `document-surface-paint.lisp` | 541–855 | 选区/光标/文本/对象绘制 | 5 |
| `document-surface-hit-test.lisp` | 856–1012 | 像素 → box/position、链接/对象命中 | 6 |
| `document-surface-motion.lisp` | 1013–1128 + 1283–1597 | 光标移动原语 + 行/词/段移动与命令（两段合并） | 7 |
| `document-surface-commands.lisp` | 1129–1282（命令表定义除外） | 链接/对象命令、命令表接线 | 8 |
| `document-surface-pointer.lisp` | 1598–末尾 | `handle-event`、拖选、滚轮、右键 | 9 |

**顺序硬约束**：`define-command-table document-surface-table` 当前在 1133（commands 段），
而 motion 的 1283–1597 里有多个 `define-internal-command ... :command-table
document-surface-table`。`:serial t` 下如果 motion 先加载，表还不存在，load 直接失败。
所以**把 1133–1138 的命令表定义提前到 core**；motion 仍可在 commands 之前。只移动这
一小段，不改内容。

ASDF 顺序按上表；`document-surface-core` 必须最先。

**每步验证：**
- `check-document-surface`、`check-main-surface`、`check-document-editor`、
  `check-document-editor-window`、`check-window-switch`、`check-layout-incremental`；
- 离屏 SDL：`SDL_VIDEODRIVER=offscreen`；
- 提取后跑一次 `check-document-surface` 连跑 3 次，排除“文件边界改变了初始化顺序”的
  间歇失败。

## 6. Phase 3：`help` / `gui` / 两个 `chat`

这三个是黄红区，等 Phase 1/2 稳定后再拆；目标不是一次到底，而是先切断最明显的职责。

### 6.1 `help.lisp`（1,386 行）

已有 `help-data.lisp`（纯数据）和 `help-commands.lisp`（C-h 命令族）；**不要再建同名
`help-commands.lisp`**。继续拆：
- `help-render.lisp`：chunks → buffer、标题/链接/装饰；
- `help-topics.lisp`：describe-function/variable/key/mode 等 topic 渲染；
- `help-document.lisp`：document view/frame、Tab/链接；
- 剩余 C-h 用户入口：继续迁入**既有的** `help-commands.lisp`，不新建文件。
先移 `help-render`，再移 topics；命令入口最后并入既有文件。

### 6.2 `gui.lisp`（1,093 行）

按 frame 构建 / pane 布局 / 事件 / 命令接线拆：
- `gui-frame.lisp`：frame 类、尺寸、窗格构建；
- `gui-layout.lisp`：place-windows、宽度同步、窗口几何；
- `gui-events.lisp`：handle-event、配置变更；
- `gui-commands.lisp`：命令表接线、M-x 入口。

### 6.3 `code/gui/clim-esa/chat/chat.lisp`（1,224 行）

GUI chat 目录已经有 `chat-commands`、`chat-input`、`chat-presentation`、
`chat-lifecycle`、`chat-transcript-render` 等；**不要新建 `chat-lifecycle.lisp`，也不要用
容易和 `chat-transcript-render.lisp` 混淆的 `chat-transcript.lisp`**。主文件只留：
- `chat-transcript-follow.lisp`：构建/刷新/跟底（与既有 render 文件分开）；
- `chat-session-switch.lisp`：frame/会话切换；
- 关闭/teardown 继续留在既有 `chat-lifecycle.lisp`；
- `chat-hit-test.lisp`：消息/折叠/链接命中。

### 6.4 `code/chat/chat.lisp`（1,162 行）

模型层（`code/chat/` 现有文件都是无前缀命名，新文件沿用；`store.lisp` 已存在，
不重复）：
- `session.lisp`：会话/锚点/后端协议；
- `message.lisp`：消息、状态、错误（不要和既有 `message-node.lisp` 混）；
- `editor-bridge.lisp`：editor bridge 的查询/写入口。

## 7. Phase 4：`file-io` / `windows`

- `file-io.lisp`：拆 `file-io-read.lisp`（读/编码）、`file-io-write.lisp`（保存/备份/
  原子替换）、`file-io-page.lisp`（`.eik`/页面序列化）。
- `windows.lisp`：拆 `windows-layout.lisp`（分/合窗格）、`windows-events.lisp`
  （事件/持久化；不要和既有单数 `window-position.lisp` 混）、`windows-commands.lisp`。

## 8. Phase 5：大小 ratchet

新增 `tools/check-file-size.py`，规则必须一次说清：

1. **allowlist 覆盖 `code/` 下全部 15 个 > 800 行的文件**，不是只覆盖本期 8 个；
2. 每项是 `(max-lines, max-defs)`；**初始上限在 Phase 5 建表时按当时实测生成**
   （不抄本文 §1 的 2026-11-02 快照，WIP 会漂）；之后只减不增，同一提交不允许多项上调；
3. 任何 `code/**.lisp` 不在 allowlist 且 > 800 行 / > 25 个定义 → 失败；
4. `api/packages.lisp` 是导出表，`max-defs` 固定 0，只卡行数；
5. 定义数按 §1 的口径（列 0 的 `defun/defmethod/defgeneric/defmacro/defclass/
   defstruct/define-*`），不按 `^(def|define)` 朴素计数。

初始 allowlist（参考值；Phase 5 以实测重建）：

| 文件 | max-lines | max-defs |
| --- | ---: | ---: |
| `code/chat/harness/harness.lisp` | 2,668 | 107 |
| `code/gui/clim-esa/document-surface.lisp` | 1,622 | 115 |
| `code/gui/clim-esa/help.lisp` | 1,386 | 80 |
| `code/gui/clim-esa/chat/chat.lisp` | 1,224 | 65 |
| `code/chat/chat.lisp` | 1,162 | 76 |
| `code/gui/clim-esa/chat/chat-commands.lisp` | 1,159 | 30 |
| `code/base/file-io.lisp` | 1,117 | 63 |
| `code/gui/clim-esa/gui.lisp` | 1,093 | 39 |
| `code/gui/clim-esa/chat/chat-input.lisp` | 1,004 | 42 |
| `code/api/packages.lisp` | 985 | 0 |
| `code/base/mode.lisp` | 943 | 86 |
| `code/gui/clim-esa/windows.lisp` | 902 | 32 |
| `code/gui/clim-esa/document-editor.lisp` | 863 | 57 |
| `code/base/document-session.lisp` | 819 | 52 |
| `code/gui/clim-esa/isearch.lisp` | 813 | 31 |

这样本期没拆的 7 个文件也被封顶，不会“逃出 ratchet”；每次拆分后只下调对应项。

## 9. 验证矩阵

| 阶段 | 快速验证 | 提交前 |
| --- | --- | --- |
| 每个提取 | `make check` + 该文件 targeted audits | `git diff --color-moved` 只含搬移 |
| Phase 1 结束 | 上表 harness 审计 | `./dev/check-all.sh --full` |
| Phase 2 结束 | surface/window 审计 | `--full` + 离屏连跑 3 次 |
| Phase 3 结束 | help/gui/chat 审计 | `--full` |
| Phase 4 结束 | file-io/window 审计 | `--full` + `make packages`（若 API 有变） |
| 全部结束 | ratchet 绿 | `make check` + `--full` + `make workspace` |

## 10. 风险与回滚

| 风险 | 处理 |
| --- | --- |
| ASDF 顺序错，编译期找不到宏/变量 | 按 section 依赖排序；每次只移一段，立即 load |
| `defmethod` 特化类在别文件未定义 | 先移类/结构定义，再移方法 |
| `*special*` 变量在文件间共享 | 变量留在最早的文件，或建 `*-vars.lisp`；不要复制 |
| 命令表/宏在加载时注册 | 命令表**定义**放最前（core）；命令注册/绑定文件放最后；宏定义放依赖它的文件之前 |
| CLIM 编译期需要类元数据 | 保持 `:serial t`；必要时加 `eval-when`，但不改语义 |
| 提取后行为漂移 | 只搬不改；targeted audits 对比；`git diff --color-moved` |
| WIP 冲突 | 目标文件有未提交改动时暂停；不跨 WIP 拆 |
| 长时间冻结拖住活跃文件 | 逐文件短冻结：只在该文件提取期间冻结，提交后立即解冻 |

**回滚**：每个提取一个 commit；失败就 `git revert <sha>`，不要在一个 commit 里拆两个
section。拆分分支不合并功能改动，回滚成本最低。

## 11. 时间与顺序

按每天 2–3 小时、配合 AI 估计：

| 阶段 | 估计 |
| --- | --- |
| Phase 0 基线/冻结 | 0.5 天 |
| Phase 1 harness（12 个文件） | 4–5 天 |
| Phase 2 document-surface（9 个文件） | 2–3 天 |
| Phase 3 help/gui/chat | 3–4 天 |
| Phase 4 file-io/windows | 1–2 天 |
| Phase 5 ratchet | 0.5 天 |
| **合计** | **11–15 个工作日**（全职 + AI 约 6–8 天） |

顺序不能反：**harness 先做**（纯后端，和 GUI WIP 冲突最小），surface 等 WIP 落地，
help/gui/chat 在 surface 稳定后，file-io/windows 最后。

## 12. 完成定义

- 本期 8 个主目标都 < 1000 行、< 30 个顶层定义（理想 < 800 / < 25）；
- 其余 7 个 allowlist 项不超过初始上限；没有新文件 > 800 行 / > 25 个定义；
- `tools/check-file-size.py` 接进门禁，allowlist 只减不增；
- `make check`、`./dev/check-all.sh --full`、`make packages`、`make workspace` 绿；
- `git log` 每个提取一个 commit，diff 可看出是搬移；
- 架构/文档里的文件地图同步（`documentation/architecture.md` §2、`documentation/README.md`）。

## 13. 进度记录

| 阶段 | 状态 | 提交 | 备注 |
| --- | --- | --- | --- |
| Phase 0 基线 | 完成 | — | WIP 落地后 `make check` / `--full` / `packages` / `workspace` 全绿 |
| Phase 1 harness | 完成 | `18383ea..3415db7` | 12 个 section 文件，最大 402 行；每次提取后 load + `check-chat-harness` 65/0 |
| Phase 2 document-surface | 完成 | `5dd63e4` | 1,731/119 → 9 个文件，最大 354 行 / 25 定义；6 个 targeted audits 绿 |
| Phase 3 help/gui/chat | 完成 | `99a03e4`、`37e6be0`、`f055760`、`a0d6c9e` | 模型层 chat / help / gui / GUI chat 全部拆完 |
| Phase 4 file-io/windows | 完成 | `49679b7`、`041be81` | file-io 6 个文件、windows 6 个文件；两个 target 都做完 |
| Phase 5 ratchet | 完成 | `23d9f97`、`1c52229`、`598ca52` | allowlist 9 条；`size` 已接进 `dev/check-all.sh` |

**执行顺序（2026-11-02）**：Phase 2/3 的 GUI 文件先被另一个窗口的 WIP 占用，
期间先做了 README 中的下一批与 Phase 4；WIP 落地后按 Phase 2 → 3 → 5 收尾。
所有提交都在本节各小节的表里。

### 13.1 Phase 1 结果（2026-11-02）

`harness.lisp`（2,668 行 / 107 个定义）按 §4 的表拆成 12 个文件，`harness.lisp`
删除：

| 文件 | 行数 |
| --- | ---: |
| `harness-backend.lisp` | 333 |
| `harness-delegation.lisp` | 98 |
| `harness-workflow.lisp` | 164 |
| `harness-surface.lisp` | 130 |
| `harness-interaction.lisp` | 160 |
| `harness-editor-tools.lisp` | 82 |
| `harness-platform-query.lisp` | 176 |
| `harness-tool-registration.lisp` | 402 |
| `harness-deployment.lisp` | 191 |
| `harness-live-poll.lisp` | 315 |
| `harness-live-stream.lisp` | 352 |
| `harness-status.lisp` | 311 |

验证：

- 逐字节核对：12 个文件的正文拼回去与拆分前的 `harness.lisp` 完全一致，107 个顶层
  定义一个不少；新增的只有每个文件 3 行 `in-package`/provenance 注释。
- 每次提取后 `asdf:load-system "eikonal.chat.harness"` 成功，`check-chat-harness`
  65 项全过；最后一次拆完后同一组仍 65/0。
- Phase 1 的 10 个 targeted audits 全过：`check-chat-harness` 65、`check-chat-stream`
  16、`check-chat-live-reasoning` 14、`check-chat-render-cache` 11、`check-ai-status-bar`
  9、`check-chat-questions` 47、`check-approval-bridge` 17、`check-platform-query`
  122、`check-platform-write` 28、`check-chat-store` 51，失败均为 0。
- 未跑 `./dev/check-all.sh --full`：工作树里有别的窗口正在改 GUI/document，门禁
  红绿不能归因到本次拆分；`make check` 留到 WIP 落地后补。
- 回滚：每个 section 一个 commit（12 个），`git revert <sha>` 即可单段回退。

### 13.2 Phase 4a 结果：file-io（2026-11-02）

`file-io.lisp`（1,117 行 / 63 个定义）拆成 6 个文件，`file-io.lisp` 保留为入口：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `file-io.lisp` | 176 | 11 | 格式表、`DOCUMENT` 类、缓冲区正文/改动 |
| `file-io-page.lisp` | 235 | 17 | 缓冲区 → 页面元素 → 可运行形式 |
| `file-io-scan.lisp` | 253 | 15 | 顶层形式扫描（字符串/注释/字符/`#.` 等） |
| `file-io-foreign.lisp` | 293 | 14 | 缺包/旧构造名、token 改写、占位求值 |
| `file-io-read.lisp` | 91 | 3 | 版本检查、从流/文件载入页面 |
| `file-io-write.lisp` | 92 | 3 | 页面写流、纯文本写流、原子替换 |

比 §7 的三文件多出 `scan`/`foreign`：缺包占位那一节本身 537 行 / 31 个定义，塞进
`file-io-read` 会制造一个超 25 定义的新文件，按原则 6 继续按子主题拆开。

验证：

- 逐字节核对：6 个文件的区段恰好覆盖原 1–1,117 行且不重叠，63 个顶层定义一个不少；
  新增的只有入口的 3 行 provenance 注释与每个新文件的 3 行头注释。
- `asdf:load-system "eikonal.base"` 成功。
- `check-file-io` 51/0；`check-document-eik` 36/0；`check-document-write-paths` 12/0；
  `check-document-format-retire` 2/0。首次跑 `check-file-io` 撞到 eikonal.image
  `+PNG-SIGNATURE+` 的 `DEFCONSTANT-UNEQL`（并发窗口重编译缓存所致，与拆分无关），
  重跑即绿。
- 全量 `--full` 仍未跑：GUI/document WIP 还在工作树里，红绿不能归因。

### 13.3 Phase 3.4 结果：模型层 chat（2026-11-02）

`code/chat/chat.lisp`（1,162 行 / 76 个定义）拆成 7 个文件：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `chat.lisp` | 34 | 0 | 文件头与跨文件 `declaim`（必须先编译） |
| `message.lisp` | 122 | 5 | 消息结构、构造、打印/describe |
| `session.lisp` | 339 | 22 | 会话类、消息序列、实时槽、活动/等人记号 |
| `session-registry.lisp` | 105 | 10 | 会话登记表与锚点继承 |
| `backend.lisp` | 222 | 23 | 后端协议、登记表、自带假后端 |
| `editor-bridge.lisp` | 98 | 8 | 编辑器桥的查询/写入口 |
| `turn.lisp` | 269 | 8 | 回合开始/收尾/中止/发送/打断、问人钩子 |

比 §6.4 的三文件多：`session` + 后端协议 + 回合加起来 53 个定义，按原则 6 继续
按职责切开，新文件都不超过 23 个定义。

验证：

- 逐字节核对：7 个文件的区段恰好覆盖原 1–1,162 行、无重叠，76 个顶层定义一个不少。
- `asdf:load-system "eikonal.chat"` 成功。
- `check-chat-store` 51/0、`check-chat-history` 43/0、`check-chat-fold` 62/0、
  `check-chat` 72/0、`check-chat-send` 5/0、`check-chat-questions` 47/0。
- 同一 asd 上另一个窗口的 `eikonal.fold` depends-on 改动没有进这个 commit；拆分提交
  本身只加 components，仍按 HEAD 的 `fold.lisp` 构建。
- 全量 `--full` 仍未跑：GUI/document WIP 还在工作树里。

### 13.4 Phase 4b 结果：windows（2026-11-02）

`code/gui/clim-esa/windows.lisp`（902 行 / 32 个定义）拆成 6 个文件：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `windows.lisp` | 66 | 4 | 文件头、基础窗口谓词、`REPLACE-CHILD` |
| `windows-layout.lisp` | 375 | 10 | 尺寸、宽度同步、分区 rack 的摆放 |
| `windows-tree.lisp` | 153 | 7 | 聊天列拆/接、显隐、布局后重排/重画 |
| `windows-ops.lisp` | 172 | 7 | 分窗/关窗/只留一块 |
| `windows-commands.lisp` | 66 | 0* | 分/关窗与编辑区开合的命令、按键 |
| `windows-events.lisp` | 93 | 4 | 缩放去抖、顶层配置事件 |

\* `windows-commands.lisp` 里是 6 个 `eikonal.editor.base:define-{internal,user}-command`
（包限定形式，不是列 0 的 `(define-…`），按 §1 的计数口径不计入定义数。

验证：

- 逐字节核对：6 个文件的区段恰好覆盖原 1–902 行、无重叠，32 个列 0 定义一个不少。
- `asdf:load-system "eikonal.editor"` 成功。
- `check-window-position` 5/0、`check-window-switch` 50/0、`check-layout-incremental` 7/0、
  `check-main-surface` 77/0、`check-document-window` 33/0。
- 同一 asd 上另一个窗口的 `eikonal.fold` / `chat-fold-state` 改动没有进这个 commit。
- 全量 `--full` 仍未跑：GUI/document WIP 还在工作树里。

### 13.5 Phase 3.1 结果：help（2026-11-02）

`code/gui/clim-esa/help.lisp`（1,386 行 / 80 个定义）拆成 5 个文件：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `help.lisp` | 211 | 12 | 文件头、帮助命令表/模式、链接结构、名字查找 |
| `help-render.lisp` | 236 | 22 | chunks 拼装、定义来源 |
| `help-keys.lisp` | 116 | 8 | 按键扫描与手势格式 |
| `help-topics.lisp` | 487 | 20 | 函数/变量/类/模式/按键/绑定/lossage 主题与 apropos |
| `help-document.lisp` | 355 | 18 | 帮助缓冲区、整窗布局、document 视图、主题切换 |

验证：

- 逐字节核对：5 个文件的区段恰好覆盖原 1–1,386 行、无重叠，80 个顶层定义一个不少。
- `asdf:load-system "eikonal.editor"` 成功。
- `check-help` 65/0、`check-info` 21/0、`check-keybindings` 0 失败、
  `check-command-layer` 36/0。
- 同一 asd 上另一个窗口的 `eikonal.fold` / `chat-fold-state` 改动没有进这个 commit。
- 首次 load 撞到 `files.lisp` 的一次性 stale-fasl 编译失败（`COM-WRITE-FILE` 的既有
  warning），重跑即过；与 help 拆分无关。
- 全量 `--full` 仍未跑：GUI/document WIP 还在工作树里。

### 13.6 下一批提前做：document-session（2026-11-02）

Phase 2/3 的 GUI 目标仍被 WIP 占用，趁等待拆了下一批里干净的
`code/base/document-session.lisp`（819 行 / 52 个定义）：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `document-session.lisp` | 204 | 13 | 条件、view state、session 类、能力检查 |
| `document-session-positions.lisp` | 127 | 7 | 对象命中、位置/节点规范化 |
| `document-session-tree.lisp` | 265 | 10 | SIMPLE-DOCUMENT 写路径与注解平移 |
| `document-session-edit.lisp` | 238 | 22 | backend 分发、SESSION-EDIT、codec、撤销/重做 |

验证：

- 逐字节核对：4 个文件的区段恰好覆盖原 1–819 行、无重叠，52 个顶层定义一个不少。
- `asdf:load-system "eikonal.base"` 成功。
- `check-session-undo` 14/0、`check-document-transaction` 52/0、
  `check-document-model` 222/0、`check-document-write-paths` 12/0。
- 全量 `--full` 仍未跑：GUI/document WIP 还在工作树里。

### 13.7 下一批提前做：mode（2026-11-02）

`code/base/mode.lisp`（943 行 / 86 个定义）拆成 7 个文件：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `mode.lisp` | 204 | 19 | 文件头、MODE/MINOR-MODE 类、状态泛函数、注册表 |
| `mode-state.lisp` | 128 | 14 | 缓冲区 mixin、MODE-ENTER/LEAVE、状态丢弃 |
| `mode-active.lisp` | 110 | 12 | 全局 minor 表、组合顺序、摘要、命令表失效 |
| `mode-hooks.lisp` | 73 | 6 | 钩子与 minor mode 开/关/切换 |
| `mode-variables.lisp` | 76 | 7 | 编辑器变量与缩进扩展点 |
| `mode-document.lisp` | 173 | 18 | document 能力关键字与 codec 默认实现 |
| `mode-define.lisp` | 206 | 10 | DEFINE-MODE / DEFINE-MINOR-MODE 等 |

验证：

- 逐字节核对：7 个文件的区段恰好覆盖原 1–943 行、无重叠，86 个顶层定义一个不少。
- `asdf:load-system "eikonal.base"` 成功。
- `check-modes` 54/0、`check-text-mode` 57/0、`check-document-editor` 16/0、
  `check-session-undo` 14/0、`check-document-model` 222/0。
- 全量 `--full` 仍未跑：GUI/document WIP 还在工作树里。

### 13.8 Phase 5 部分：文件大小 ratchet（2026-11-02）

新增：

- `tools/check-file-size.py`：按 §8 的五条规则检查 `code/**.lisp`；
- `tools/file-size-allowlist.txt`：29 条 `path max-lines max-defs`，按当前工作树
  实测生成（含 WIP 中的 `document-surface.lisp` 1731 行）；
- `make size`：单独跑这条检查。

验证：

- `make size` → `file-size ratchet: OK（187 个文件，29 条 allowlist）`。
- 负向测试：临时造一个 900 行 / 900 个定义的 `code/zz-size-probe.lisp`，工具
  以退出码 1 报「> 800 lines / > 25 defs and not in allowlist」；删除后恢复绿。
- 还没接进 `check` / `dev/check-all.sh`：当前工作树里 GUI/document WIP 仍在增长，
  现在接线会让别人的半成品卡在 ratchet 上；等 Phase 2/3 落地后把 `size` 加进
  `check` 的前置，并把 WIP 期间的实测上限下调。

### 13.9 下一批提前做：typesetting engine（2026-11-02）

`code/typesetting/engine.lisp`（749 行 / 39 个定义）拆成 3 个文件：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `engine.lisp` | 224 | 13 | 盒上下文、节点排版、文本盒生成 |
| `engine-lines.lisp` | 283 | 15 | CJK/拆盒/贪心与最优断行 |
| `engine-document.lisp` | 253 | 11 | 段落与 document 排版、缓存失效 |

验证：

- 逐字节核对：3 个文件的区段恰好覆盖原 1–749 行、无重叠，39 个顶层定义一个不少。
- `asdf:test-system "eikonal.typesetting"` 92/92 通过。
- `check-typesetting-parity` 11/0、`check-typesetting-pages` 9/0、
  `check-typesetting-blocks` 7/0。
- 同一 commit 里从 `tools/file-size-allowlist.txt` 删掉了 `engine.lisp` 的
  749/39 条目；allowlist 现在 28 条，`make size` 绿。

### 13.10 下一批提前做：completion（2026-11-02）

`code/base/completion.lisp`（513 行 / 30 个定义）拆成 2 个文件：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `completion.lisp` | 330 | 23 | 位置/spec、一轮会话、provider、匹配 |
| `completion-sources.lisp` | 189 | 7 | 写回、缓冲区词源、文件路径源 |

验证：

- 逐字节核对：2 个文件的区段恰好覆盖原 1–513 行、无重叠，30 个顶层定义一个不少。
- `asdf:load-system "eikonal.base"` 成功；`check-completion` 56/0。
- 同一 commit 里删掉 allowlist 的 `completion.lisp 513 30` 条目；allowlist 现在
  27 条，`make size` 绿。

### 13.11 下一批提前做：theme faces（2026-11-02）

`code/theme/faces.lisp`（522 行 / 35 个定义）拆成 3 个文件：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `faces.lisp` | 177 | 14 | FACE 结构、错误条件、规格规范化、显示条件 |
| `faces-resolve.lisp` | 213 | 21 | 注册/查询、颜色与 text style、用户覆盖 |
| `faces-builtin.lisp` | 143 | 0 | 内置 face 的 `defface` 数据 |

验证：

- 逐字节核对：3 个文件的区段恰好覆盖原 1–522 行、无重叠，35 个顶层定义一个不少。
- `asdf:load-system "eikonal.theme"` 成功；`check-theme` 43/0。
- 同一 commit 删掉 allowlist 的 `faces.lisp 522 35` 条目；allowlist 现在 26 条，
  `make size` 绿。

### 13.12 下一批提前做：package registry（2026-11-02）

`code/package/registry.lisp`（536 行 / 33 个定义）拆成 4 个文件：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `registry.lisp` | 159 | 11 | 运行时表、注册/查询、生命周期函数 |
| `registry-state.lisp` | 63 | 5 | 禁用/启用状态落盘 |
| `registry-define.lisp` | 80 | 3 | `DEFINE-RUNTIME-PACKAGE`、已知声明、启动时的状态/发现 |
| `registry-load.lisp` | 249 | 14 | 列举、API 检查、加载/禁用/卸载 |

验证：

- 逐字节核对：4 个文件的区段恰好覆盖原 1–536 行、无重叠，33 个顶层定义一个不少。
- `asdf:load-system "eikonal.package"` 成功；`check-runtime-registry` 46/0。
- `check-package-runtime` 仍是基线里的 149 项 / 1 失败（内置包 image 的既有问题），
  拆分前后数字一致，没有新增失败。
- 同一 commit 删掉 allowlist 的 `registry.lisp 536 33` 条目；allowlist 现在 25 条，
  `make size` 绿。

### 13.13 下一批提前做：document protocol（2026-11-02）

`code/document/protocol.lisp`（491 行 / 67 个定义）拆成 4 个文件：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `protocol.lisp` | 139 | 12 | 错误条件、基础 NODE 协议 |
| `protocol-nodes.lisp` | 125 | 24 | text-run / line-break / inline-object / block |
| `protocol-position.lisp` | 109 | 12 | 位置/范围与编辑后的映射 |
| `protocol-document.lisp` | 133 | 19 | DOCUMENT 协议与默认写方法 |

验证：

- 逐字节核对：4 个文件的区段恰好覆盖原 1–491 行、无重叠，67 个顶层定义一个不少。
- `asdf:load-system "eikonal.document"` 成功；`check-document-model` 222/0、
  `check-document-transaction` 52/0。
- 同一 commit 删掉 allowlist 的 `protocol.lisp 491 67` 条目；allowlist 现在 24 条，
  `make size` 绿。

### 13.14 下一批提前做：decorations（2026-11-02）

`code/base/decorations.lisp`（403 行 / 26 个定义）拆成 2 个文件：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `decorations.lisp` | 170 | 15 | DECORATION 结构、buffer mixin、增删/查询 |
| `decorations-edit.lisp` | 239 | 11 | 插入/删除、拆行/合行、区间映射 |

验证：

- 逐字节核对：2 个文件的区段恰好覆盖原 1–403 行、无重叠，26 个顶层定义一个不少。
- `asdf:load-system "eikonal.base"` 成功；`check-decoration-editing` 失败数 0。
- 同一 commit 删掉 allowlist 的 `decorations.lisp 403 26` 条目；allowlist 现在 23 条，
  `make size` 绿。

### 13.15 下一批提前做：document objects（2026-11-02）

`code/document/objects.lisp`（272 行 / 26 个定义）拆成 2 个文件：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `objects.lisp` | 165 | 15 | RICH-TEXT / FOREIGN 对象、对象 kind 词汇表 |
| `objects-resolve.lisp` | 113 | 11 | inline resolver、details/link-target/plain-text、`MAKE-LINK` |

验证：

- 逐字节核对：2 个文件的区段恰好覆盖原 1–272 行、无重叠，26 个顶层定义一个不少。
- `asdf:load-system "eikonal.document"` 成功；`check-document-model` 222/0、
  `check-link-open` 退出码 0。
- 同一 commit 删掉 allowlist 的 `objects.lisp 272 26` 条目；allowlist 现在 22 条，
  `make size` 绿。

### 13.16 下一批提前做：package lock（2026-11-02）

`code/package/lock.lisp`（495 行 / 29 个定义）拆成 2 个文件：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `lock.lisp` | 257 | 17 | 锁数据、时间/序列化、读写 |
| `lock-verify.lisp` | 244 | 12 | 比较、报告、启动检查 |

验证：

- 逐字节核对：2 个文件的区段恰好覆盖原 1–495 行、无重叠，29 个顶层定义一个不少。
- `asdf:load-system "eikonal.package"` 成功；`check-package-lock` 37/0。
- 同一 commit 删掉 allowlist 的 `lock.lisp 495 29` 条目；allowlist 现在 21 条，
  `make size` 绿。

### 13.17 下一批提前做：chat message-node（2026-11-02）

`code/chat/message-node.lisp`（378 行 / 27 个定义）拆成 2 个文件：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `message-node.lisp` | 196 | 16 | MESSAGE-NODE 的节点投影 |
| `message-node-session.lisp` | 188 | 11 | 会话 → document、live/扁平节点 |

验证：

- 逐字节核对：2 个文件的区段恰好覆盖原 1–378 行、无重叠，27 个顶层定义一个不少。
- `asdf:load-system "eikonal.chat"` 成功；`check-chat` 72/0、
  `check-chat-markdown` 退出码 0。
- 同一 commit 删掉 allowlist 的 `message-node.lisp 378 27` 条目；allowlist 现在
  20 条，`make size` 绿。
- asd 的 components hunk 单独暂存；另一个窗口的 `eikonal.fold` WIP 仍未提交。

### 13.18 下一批提前做：delete-table（2026-11-02）

`code/gui/clim-esa/base/delete-table.lisp`（413 行 / 26 个定义）拆成 2 个文件：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `delete-table.lisp` | 311 | 17 | kill 区间、删除命令、空白整理 |
| `delete-table-kill.lisp` | 108 | 9 | copy/yank/append-next-kill、系统剪贴板 |

验证：

- 逐字节核对：2 个文件的区段恰好覆盖原 1–413 行、无重叠，26 个顶层定义一个不少。
- `asdf:load-system "eikonal.editor"` 成功（首次撞到 `files.lisp` 的既有
  `COM-WRITE-FILE` stale-fasl warning，重跑即过）；`check-kill-ring` 76/0、
  `check-command-layer` 36/0。
- 同一 commit 删掉 allowlist 的 `delete-table.lisp 413 26` 条目；allowlist 现在
  19 条，`make size` 绿。

### 13.19 下一批提前做：help-commands（2026-11-02）

`code/gui/clim-esa/help-commands.lisp`（784 行 / 51 个定义）拆成 3 个文件：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `help-commands.lisp` | 87 | 4 | 帮助的按键序列读取 |
| `help-describe-commands.lisp` | 220 | 25 | C-h 命令族（describe-* / where-is / apropos） |
| `help-buffer-commands.lisp` | 488 | 22 | 链接导航、lossage、帮助模式键 |

验证：

- 逐字节核对：3 个文件的区段恰好覆盖原 1–784 行、无重叠，51 个顶层定义一个不少。
- `asdf:load-system "eikonal.editor"` 成功（首次仍是 `files.lisp` 的既有
  `COM-WRITE-FILE` stale-fasl warning，重跑即过）；`check-help` 65/0。
- 同一 commit 删掉 allowlist 的 `help-commands.lisp 784 51` 条目；allowlist 现在
  18 条，`make size` 绿。

### 13.20 下一批提前做：package UI packages（2026-11-02）

`code/gui/clim-esa/packages.lisp`（780 行 / 79 个定义）拆成 5 个文件：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `packages.lisp` | 163 | 14 | 包管理高层命令 |
| `packages-menu.lisp` | 230 | 19 | 可标记的包菜单与渲染辅助 |
| `packages-menu-commands.lisp` | 85 | 16 | 菜单命令与按键绑定 |
| `packages-document.lisp` | 192 | 12 | 只读 document session 与命令表 |
| `packages-commands.lisp` | 129 | 18 | 用户入口与 document 菜单命令 |

验证：

- 逐字节核对：5 个文件的区段恰好覆盖原 1–780 行、无重叠，79 个顶层定义一个不少。
- `asdf:load-system "eikonal.editor"` 成功（首次仍是 `files.lisp` 的既有
  `COM-WRITE-FILE` stale-fasl warning，重跑即过）；`check-packages` 53/0。
- 同一 commit 删掉 allowlist 的 `packages.lisp 780 79` 条目；allowlist 现在 17 条，
  `make size` 绿。

### 13.21 Phase 5 加固：allowlist 只减不增（2026-11-02）

`tools/check-file-size.py` 现在默认对比 `HEAD` 的 allowlist：

- 已有条目的 `max-lines` / `max-defs` 上调 → 失败；
- 新增 allowlist 条目 → 失败（只能删条目或下调既有条目）；
- 删条目、下调 → 通过；
- `--no-base` 跳过对比，`--base REV` 指定基准。

负向测试：

- 把 `document-surface.lisp` 的 `1731 119` 改成 `1800 119` → 退出码 1，
  报「max-lines 1800 > HEAD 的 1731（上限只能下调）」；
- 追加假条目 `code/zz-not-real.lisp 1 1` → 退出码 1，报「新增 allowlist 条目」；
- 恢复后 `make size` 绿（209 个文件，17 条 allowlist）。

门禁接线仍未做：当前 GUI/document WIP 仍在增长，等 Phase 2/3 落地后再把
`size` 加进 `check` / `dev/check-all.sh`。

### 13.22 下一批提前做：platform（2026-11-02）

`code/gui/clim-esa/platform.lisp`（486 行 / 31 个定义）拆成 2 个文件：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `platform.lisp` | 320 | 21 | 只读查询面与命令元数据 |
| `platform-command.lisp` | 172 | 10 | 命令调用、provider、page/query 分派 |

验证：

- 逐字节核对：2 个文件的区段恰好覆盖原 1–486 行、无重叠，31 个顶层定义一个不少。
- `asdf:load-system "eikonal.editor"` 成功；`check-platform-query` 122/0、
  `check-platform-command` 10/0。
- 同一 commit 删掉 allowlist 的 `platform.lisp 486 31` 条目；allowlist 现在 16 条，
  `make size` 绿。

### 13.23 下一批提前做：main-surface（2026-11-02）

`code/gui/clim-esa/main-surface.lisp`（492 行 / 28 个定义）拆成 2 个文件：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `main-surface.lisp` | 431 | 25 | view state 桥、主 surface 安装/打开/返回 |
| `main-surface-commands.lisp` | 67 | 3 | surface 内 yank / isearch 命令 |

验证：

- 逐字节核对：2 个文件的区段恰好覆盖原 1–492 行、无重叠，28 个顶层定义一个不少。
- `asdf:load-system "eikonal.editor"` 成功（首次仍是 `files.lisp` 的既有
  `COM-WRITE-FILE` stale-fasl warning，重跑即过）；`check-main-surface` 77/0、
  `check-isearch` 21/0。
- 同一 commit 删掉 allowlist 的 `main-surface.lisp 492 28` 条目；allowlist 现在
  15 条，`make size` 绿。

### 13.24 下一批提前做：extended-command（2026-11-02）

`code/gui/clim-esa/extended-command.lisp`（595 行 / 32 个定义）拆成 2 个文件：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `extended-command.lisp` | 250 | 18 | 命令名/按键显示、M-x provider、历史 |
| `extended-command-read.lisp` | 351 | 14 | 浮层宿主、状态目录、回落选择器、参数读取 |

验证：

- 逐字节核对：2 个文件的区段恰好覆盖原 1–595 行、无重叠，32 个顶层定义一个不少。
- `asdf:load-system "eikonal.editor"` 成功（首次仍是 `files.lisp` 的既有
  `COM-WRITE-FILE` stale-fasl warning，重跑即过）；`check-extended-command`
  失败数 0、`check-extended-command-fallback` 退出码 0。
- 同一 commit 删掉 allowlist 的 `extended-command.lisp 595 32` 条目；allowlist
  现在 14 条，`make size` 绿。

### 13.25 下一批提前做：chat questions（2026-11-02）

`code/gui/clim-esa/chat/questions.lisp`（589 行 / 26 个定义）拆成 2 个文件：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `questions.lisp` | 329 | 18 | 问题卡片/选择框的渲染 |
| `questions-ask.lisp` | 266 | 8 | frame 线程读答案、队列推进、超时、answerer 入口 |

验证：

- 逐字节核对：2 个文件的区段恰好覆盖原 1–589 行、无重叠，26 个顶层定义一个不少。
- `asdf:load-system "eikonal.editor"` 成功（首次仍是 `files.lisp` 的既有
  `COM-WRITE-FILE` stale-fasl warning，重跑即过）；`check-chat-questions` 47/0。
- 同一 commit 删掉 allowlist 的 `questions.lisp 589 26` 条目；allowlist 现在
  13 条，`make size` 绿。

### 13.26 下一批提前做：dired（2026-11-02）

`code/gui/clim-esa/dired.lisp`（514 行 / 42 个定义）拆成 2 个文件：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `dired.lisp` | 254 | 22 | session、打开/刷新/导航/排序 |
| `dired-actions.lisp` | 266 | 20 | 标记、删除/复制/改名/建目录、用户入口 |

既有的 `dired-ops.lisp` 是**文件系统层**（不依赖 frame），不参与这次拆分；
新文件因此叫 `dired-actions`，避免与它重名。

验证：

- 逐字节核对：2 个文件的区段恰好覆盖原 1–514 行、无重叠，42 个顶层定义一个不少。
- `asdf:load-system "eikonal.editor"` 成功（首次仍是 `files.lisp` 的既有
  `COM-WRITE-FILE` stale-fasl warning，重跑即过）；`check-dired` 38/0。
- 同一 commit 删掉 allowlist 的 `dired.lisp 514 42` 条目；allowlist 现在 12 条，
  `make size` 绿。

### 13.27 Phase 5：size 接进 release-check（2026-11-02）

- `Makefile` 的 `release-check` 现在先跑 `size`（`make -n release-check` 的第一条
  就是 `python3 tools/check-file-size.py`）。
- 日常 `check` / `dev/check-all.sh` 暂时不接：当前 GUI/document WIP 仍在增长，
  接进去会让半成品卡在 ratchet 上；等 Phase 2/3 落地后再加。
- 同时把 `documentation/extension-protocol.md` 工作树里被带出来的
  `mode.lisp#L641-L652` 旧链接恢复成 HEAD 里的 `mode-document.lisp#L71-L83`，
  避免另一个窗口提交时把已修好的链接改回去。

### 13.28 全量门禁基线与归属（2026-11-02）

跑了 `./dev/check-all.sh --full`（当前工作树含其他窗口的 WIP）：

- **我们引入的 1 个失败已修**：`layout-authority` 的静态检查仍读
  `typesetting/engine.lisp`，而 `document-nodes` 已随 engine 拆分移到
  `engine-document.lisp`；审计路径已更新，重跑 7/0（`f4a3e41`）。
- **其余失败都归因于当前 WIP，不是本轮拆分**：
  - `isearch` / `help` / `window-switch`：编译 `chat/chat-whale-apng.lisp` 时
    `EIKONAL.CLIM:COLOR-RGBA` 不存在（兄弟 checkout 的中间状态）；
  - `chat-icons`：3 个离屏帧断言（WIP 的 UI scale/聊天绘制）；
  - `package-runtime`：内置包 image 的既有失败（拆分前就是 149/1）；
  - `layout-authority`：已按上一条修掉。
- 其余审计（含我们改过的 help/platform/packages/dired/chat/mode/file-io/
  typesetting 等）都通过。

这条基线用于等 WIP 落地后复跑：只要那几条 WIP 失败消失，全量门禁应恢复绿，
再执行 Phase 5 的 `check` 接线与 allowlist 下调。

### 13.29 Phase 2 结果：document-surface（2026-11-02）

WIP 落地后，`code/gui/clim-esa/document-surface.lisp`（1,731 行 / 119 个定义）
拆成 9 个文件：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `document-surface.lisp` | 215 | 17 | layout box、pane 类、frame/session 访问器、命令表 |
| `document-surface-layout.lisp` | 97 | 5 | 布局缓存 |
| `document-surface-caret.lisp` | 191 | 13 | 光标与选区 |
| `document-surface-scroll.lisp` | 70 | 4 | 滚动上限/定位/跟随 |
| `document-surface-paint.lisp` | 354 | 19 | 绘制 + 动画图片局部重绘 |
| `document-surface-hit-test.lisp` | 343 | 16 | 像素/链接/对象命中 + 光标移动 |
| `document-surface-commands.lisp` | 148 | 18 | 导航/滚动命令 |
| `document-surface-motion.lisp` | 319 | 25 | 行/词/段移动与选区命令 |
| `document-surface-pointer.lisp` | 29 | 2 | 指针事件 |

关键顺序：`DOCUMENT-SURFACE-TABLE` 的定义提前到 core；`-motion` 里的
`define-internal-command ... :command-table document-surface-table` 必须有它。

验证：

- 逐字节核对：9 个文件的区段恰好覆盖原 1–1,731 行、无重叠，119 个顶层定义一个不少。
- `asdf:load-system "eikonal.editor"` 成功。
- `check-document-surface` 90/0、`check-main-surface` 77/0、
  `check-document-editor` 16/0、`check-document-editor-window` 15/0、
  `check-window-switch` 50/0、`check-layout-incremental` 7/0。
- 额外修掉一个被这次重编译暴露的既有 bug（`ae977a7`）：`save-buffer` /
  `write-file` 用位置参数调 `&key buffer` 的内部命令，SBCL 报
  `COM-WRITE-FILE is called with odd number of keyword arguments`，整个
  `files.lisp` 的 WARNING 会让 ASDF 把重编译当失败；改成 `:buffer buffer`。
- allowlist 现在 11 条，`make size` 绿。

### 13.30 Phase 3.2 结果：gui（2026-11-02）

`code/gui/clim-esa/gui.lisp`（1,093 行 / 39 个定义）拆成 4 个文件：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `gui.lisp` | 614 | 18 | 常量、info/minibuffer、pane 类、frame 定义、槽构造 |
| `gui-events.lisp` | 115 | 6 | 滚动/框架事件、光标可见性、编辑区几何 |
| `gui-frame.lisp` | 135 | 7 | present-window、windows/buffers、编辑器桥 |
| `gui-commands.lisp` | 244 | 8 | 启动、命令执行、重画、命令表/高亮 |

验证：逐字节覆盖 1–1,093 行、39 个定义；`check-window-switch` 50/0、
`check-layout-incremental` 7/0、`check-main-surface` 77/0、`check-chat-surface`
34/0、`check-document-surface` 90/0。

### 13.31 Phase 3.3 结果：GUI chat（2026-11-02）

`code/gui/clim-esa/chat/chat.lisp`（1,091 行 / 46 个定义）拆成 4 个文件：

| 文件 | 行数 | 顶层定义 | 内容 |
| --- | ---: | ---: | --- |
| `chat.lisp` | 181 | 4 | 状态/输入/对话 surface 窗格类 |
| `chat-transcript-follow.lisp` | 248 | 16 | 构造、切换、滚动到底、刷新、跟随 |
| `chat-composer.lisp` | 392 | 14 | rack、composer 卡片、输入框重绘 |
| `chat-draw.lisp` | 285 | 12 | ink、折叠摘要、宽度、目录/model 行 |

验证：逐字节覆盖 1–1,091 行、46 个定义；`check-chat-surface` 34/0、
`check-chat` 72/0、`check-chat-transcript-pane` 15/0、`check-chat-presentation`
17/0、`check-chat-fold` 通过。

### 13.32 Phase 5 结果与完成核对（2026-11-02）

- `tools/check-file-size.py` 接进 `dev/check-all.sh`（`598ca52`），
  `make check` / `--full` / `release-check` 都会跑；allowlist 现在 **9 条**：
  除 `code/api/packages.lisp`（导出表，只封顶）外，都是本期不拆的下一批文件。
- 8 个主目标的最终形态（全部 ≤ 614 行 / ≤ 25 个定义）：
  - harness：12 个文件，最大 402 / 20；
  - document-surface：9 个文件，最大 354 / 25；
  - help：5 个文件，最大 488 / 25；
  - GUI chat：4 个文件，最大 392 / 16；
  - 模型层 chat：7 个文件，最大 339 / 22；
  - file-io：6 个文件，最大 293 / 14；
  - gui：4 个文件，最大 614 / 18；
  - windows：6 个文件，最大 375 / 10。
- 门禁：`make check`、`./dev/check-all.sh --full`、`make packages`、
  `make workspace` 全部 exit 0；`make size` 229 个文件 / 9 条 allowlist。
- 拆分本身引入的静态审计误报共三处，均已修：typesetting engine 的
  `document-nodes`、gui 的 `execute-frame-command`、document-surface 的
  `typeset-document` 路径；另外修了 `save-buffer` / `write-file` 的
  `:buffer` 关键字调用（`ae977a7`）。
- 文件地图/文档：extension-protocol、dired、platform-roadmap 的路径已同步；
  本文件归档到 `documentation/archive/2026-11-LF1-large-file-split.md`。
