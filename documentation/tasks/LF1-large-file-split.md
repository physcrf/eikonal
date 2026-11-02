# LF1：大文件拆分计划

> 状态：planned；2026-11-02。范围：`code/` 下超过约 1500 行 / 40 个顶层定义的文件。
> 目标不是“重写”，而是**行为不变地把一个文件拆成几个内聚文件**；每个提取单独提交、
> 单独跑门禁。等当前 GUI WIP 落地后再开始。

## 0. 一句话

先拆 [harness.lisp](../../code/chat/harness/harness.lisp)（纯后端，和 GUI WIP 冲突最小），
再拆 [document-surface.lisp](../../code/gui/clim-esa/document-surface.lisp)，最后处理
`help/gui/chat` 与 `file-io/windows`；拆完用文件大小 ratchet 防止再长回去。

## 1. 当前基线

快照：2026-11-02，HEAD `403b6b3` + 当前工作树 WIP。行号会随 WIP 移动，拆分时以
**section 标题和函数名**为准，不按死行号。

| 文件 | 大小 | 行数 | 顶层定义 | 目标 |
| --- | ---: | ---: | ---: | --- |
| `code/chat/harness/harness.lisp` | 154 KB | 2,668 | 107 | < 1000 行 / < 30 |
| `code/gui/clim-esa/document-surface.lisp` | 80 KB | 1,566 | 89 | < 1000 / < 30 |
| `code/gui/clim-esa/chat/chat.lisp` | 74 KB | 1,224 | 65 | < 900 / < 25 |
| `code/chat/chat.lisp` | 69 KB | 1,162 | 76 | < 900 / < 25 |
| `code/gui/clim-esa/gui.lisp` | 69 KB | 1,093 | 33 | < 900 / < 25 |
| `code/gui/clim-esa/help.lisp` | 65 KB | 1,386 | 75 | < 900 / < 25 |
| `code/base/file-io.lisp` | 56 KB | — | — | 按读/写/原子/page 拆 |
| `code/gui/clim-esa/windows.lisp` | 53 KB | — | — | 按布局/事件/持久化拆 |

判断标准：> 1500 行或 > 40 个顶层定义 = 红；> 800 行或 > 25 个定义 = 黄。
行数不是唯一指标，**churn × 耦合**才是：`document-surface` 正在被 WIP 改，风险最高；
`harness` 最稳定，适合先拆。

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
8. **一进一出。** 拆分期间这些文件冻结新功能；新代码只能进新文件。

## 3. 前置条件（Phase 0）

- 当前 GUI WIP（`ui-scale`、`chat-surface`、`document-surface`、`ime` 等）提交，工作树干净。
- `make check`、`./dev/check-all.sh --full` 绿。
- 记录基线：
  ```sh
  git switch -c refactor/large-files
  ./dev/check-all.sh --full > /tmp/gate-before.log
  ```
- 建一个“冻结清单”：上面 8 个文件，拆分期间禁止新增顶层定义；确实要加，先写进
  计划里的“新文件候选”。

## 4. Phase 1：拆 `harness.lisp`（最优先）

文件：`code/chat/harness/harness.lisp`，2,668 行 / 107 个定义。按现有 section 边界拆：

| 新文件 | 源范围（约） | 内容 | 顺序 |
| --- | --- | --- | --- |
| `harness-backend.lisp` | 1–331 | 后端类、profile、空闲树回收、agent/interrupt 表、driver config/boot/dispose | 1 |
| `harness-delegation.lisp` | 332–425 | `+delegation-rows+`、`install-delegation-rows` | 2 |
| `harness-workflow.lisp` | 426–585 | 原生 workflow 的 step 取值、输出、`run-workflow`、`%install-workflow-tool` | 3 |
| `harness-surface.lisp` | 586–711 | eikonal surface prompt、`register-eikonal-surface`、模型显示名 | 4 |
| `harness-interaction.lisp` | 712–867 | `ask_user_question` answerer、approval answerer | 5 |
| `harness-editor-tools.lisp` | 868–945 | 编辑器桥的三个工具 | 6 |
| `harness-platform-tools.lisp` | 946–1702 | 平台查询 → 工具/文本渲染；若 > 600 行再按 query/render 拆 | 7 |
| `harness-live-poll.lisp` | 1703–2137 | 回合中轮询已落盘 transcript | 8 |
| `harness-live-stream.lisp` | 2138–2361 | 流式 reasoning/text 实时槽 | 9 |
| `harness-status.lisp` | 2362–末尾 | 消息耗时、AI 状态栏数据 | 10 |

ASDF 里把 `(:file "harness")` 换成上述有序列表；`packages.lisp` 不动。

**每步验证：**
- `asdf:load-system "eikonal.chat.harness"`；
- `check-chat-harness`、`check-chat-stream`、`check-chat-live-reasoning`、
  `check-chat-render-cache`、`check-ai-status-bar`、`check-chat-questions`、
  `check-approval-bridge`、`check-platform-query`、`check-platform-write`、
  `check-chat-store`；
- 每个 section 移动后 `git diff --color-moved` 确认只有搬移。

**注意：** `harness-backend` 最早，因为后面的工具/订阅都引用后端类和 profile；
`delegation` 和 `workflow` 都改 `config`，顺序不能反；`live-stream` 引用
`live-poll` 的实时槽，先 poll 后 stream。

## 5. Phase 2：拆 `document-surface.lisp`

文件：`code/gui/clim-esa/document-surface.lisp`，1,566 行 / 89 个定义。按 section：

| 新文件 | 源范围（约） | 内容 | 顺序 |
| --- | --- | --- | --- |
| `document-surface-core.lisp` | 1–198 | pane 类、当前 session/view-state、editable 判定 | 1 |
| `document-surface-layout.lisp` | 199–287 | 布局缓存、typeset metrics、annotation key | 2 |
| `document-surface-caret.lisp` | 288–474 | 光标、选区、normalize、copy | 3 |
| `document-surface-scroll.lisp` | 475–540 | 滚动上限/定位/跟随 | 4 |
| `document-surface-paint.lisp` | 541–806 | 选区/光标/文本/对象绘制 | 5 |
| `document-surface-hit-test.lisp` | 807–963 | 像素 → box/position、链接/对象命中 | 6 |
| `document-surface-motion.lisp` | 964–1072 + 1227–1541 | 光标移动原语 + 行/词/段移动（两段合并） | 7 |
| `document-surface-commands.lisp` | 1073–1226 | 只读命令表、编辑命令表接线 | 8 |
| `document-surface-pointer.lisp` | 1542–末尾 | `handle-event`、拖选、滚轮、右键 | 9 |

ASDF 顺序按上表；`document-surface-core` 必须最先。`document-surface-commands` 引用
motion，所以 motion 在 commands 之前。

**每步验证：**
- `check-document-surface`、`check-main-surface`、`check-document-editor`、
  `check-document-editor-window`、`check-window-switch`、`check-layout-incremental`；
- 离屏 SDL：`SDL_VIDEODRIVER=offscreen`；
- 提取后跑一次 `check-document-surface` 连跑 3 次，排除“文件边界改变了初始化顺序”的
  间歇失败。

## 6. Phase 3：`help` / `gui` / 两个 `chat`

这三个是黄红区，等 Phase 1/2 稳定后再拆；目标不是一次到底，而是先切断最明显的职责。

### 6.1 `help.lisp`（1,386 行）

已有 `help-data.lisp`（纯数据）。继续拆：
- `help-render.lisp`：chunks → buffer、标题/链接/装饰；
- `help-topics.lisp`：describe-function/variable/key/mode 等 topic 渲染；
- `help-document.lisp`：document view/frame、Tab/链接；
- `help-commands.lisp`：C-h 命令表与用户入口。
先移 `help-render`，再移 topics；`help-commands` 最后。

### 6.2 `gui.lisp`（1,093 行）

按 frame 构建 / pane 布局 / 事件 / 命令接线拆：
- `gui-frame.lisp`：frame 类、尺寸、窗格构建；
- `gui-layout.lisp`：place-windows、宽度同步、窗口几何；
- `gui-events.lisp`：handle-event、配置变更；
- `gui-commands.lisp`：命令表接线、M-x 入口。

### 6.3 `code/gui/clim-esa/chat/chat.lisp`（1,224 行）

GUI chat 目录已经有 `chat-commands`、`chat-input`、`chat-presentation` 等；主文件只留
transcript 生命周期与刷新：
- `chat-transcript.lisp`：构建/刷新/跟底；
- `chat-lifecycle.lisp`：frame/会话切换/关闭；
- `chat-hit-test.lisp`：消息/折叠/链接命中。

### 6.4 `code/chat/chat.lisp`（1,162 行）

模型层：
- `chat-session.lisp`：会话/锚点/后端协议；
- `chat-message.lisp`：消息、状态、错误；
- `chat-editor-bridge.lisp`：editor bridge 的查询/写入口；
- `chat-store.lisp` 已有，不重复。

## 7. Phase 4：`file-io` / `windows`

- `file-io.lisp`：拆 `file-io-read.lisp`（读/编码）、`file-io-write.lisp`（保存/备份/
  原子替换）、`file-io-page.lisp`（`.eik`/页面序列化）。
- `windows.lisp`：拆 `windows-layout.lisp`（分/合窗格）、`windows-position.lisp`
  （已有 `window-position.lisp`，只留事件/持久化）、`windows-commands.lisp`。

## 8. Phase 5：大小 ratchet

新增 `tools/check-file-size.py`：

- 维护 `allowlist`：当前 8 个文件各自的**上限**（初始为当前行数，之后只减不增）；
- 文件超过上限、或有新文件 > 800 行 / > 25 个定义 → 失败；
- 接进 `dev/check-all.sh`，和 `check-doc-facts.py` 并列；
- 每次拆分后把上限下调，不允许多文件同时上调。

这样拆分不是一次性运动，而是“只减不增”的长期约束。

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
| 命令表/宏在加载时注册 | 命令表放最后；宏定义放依赖它的文件之前 |
| CLIM 编译期需要类元数据 | 保持 `:serial t`；必要时加 `eval-when`，但不改语义 |
| 提取后行为漂移 | 只搬不改；targeted audits 对比；`git diff --color-moved` |
| WIP 冲突 | 目标文件有未提交改动时暂停；不跨 WIP 拆 |

**回滚**：每个提取一个 commit；失败就 `git revert <sha>`，不要在一个 commit 里拆两个
section。拆分分支不合并功能改动，回滚成本最低。

## 11. 时间与顺序

按每天 2–3 小时、配合 AI 估计：

| 阶段 | 估计 |
| --- | --- |
| Phase 0 基线/冻结 | 0.5 天 |
| Phase 1 harness（10 个文件） | 3–4 天 |
| Phase 2 document-surface（9 个文件） | 2–3 天 |
| Phase 3 help/gui/chat | 3–4 天 |
| Phase 4 file-io/windows | 1–2 天 |
| Phase 5 ratchet | 0.5 天 |
| **合计** | **10–14 个工作日**（全职 + AI 约 5–7 天） |

顺序不能反：**harness 先做**（纯后端，和 GUI WIP 冲突最小），surface 等 WIP 落地，
help/gui/chat 在 surface 稳定后，file-io/windows 最后。

## 12. 完成定义

- 8 个目标文件都 < 1000 行、< 30 个顶层定义（理想 < 800 / < 25）；
- 没有新文件 > 800 行 / > 25 个定义；
- `tools/check-file-size.py` 接进门禁，allowlist 只减不增；
- `make check`、`./dev/check-all.sh --full`、`make packages`、`make workspace` 绿；
- `git log` 每个提取一个 commit，diff 可看出是搬移；
- 架构/文档里的文件地图同步（`documentation/architecture.md` §2、`documentation/README.md`）。

## 13. 进度记录

| 阶段 | 状态 | 提交 | 备注 |
| --- | --- | --- | --- |
| Phase 0 基线 | 待做 | — | 等 GUI WIP 落地 |
| Phase 1 harness | 待做 | — | 先做 |
| Phase 2 document-surface | 待做 | — | 等 surface WIP |
| Phase 3 help/gui/chat | 待做 | — | |
| Phase 4 file-io/windows | 待做 | — | |
| Phase 5 ratchet | 待做 | — | |
