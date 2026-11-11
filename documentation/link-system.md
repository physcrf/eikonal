# 链接系统（打开 / 跟随 / 编辑）设计与规划

> 状态：P0–P2、P3（eikon 侧）、P4（导航/历史）已落地；Markdown 编辑链接与 face 收口
> 未完成。最后核对：2026-11-04（§1 按 P0–P2 后的代码复核）。
> 本文是链接系统的规划稿：现状、缺口、目标行为、分阶段落地与验收。
> 当前能力与已知缺口以 [status.md](status.md) 为准；本文描述“要变成什么样”。
> 相邻设计见 [document-model.md](document-model.md)（`link-object`）、
> [help-system.md](help-system.md)（帮助链接）、[rich-text.md](rich-text.md)（text-run 属性）。
>
> 2026-10-27 更新（P2.5/W5 已落地）：`link-object`、`make-link`、`make-link-node`、
> `:link` kind 与渲染/查询/每窗状态已迁入 `eikonal.link`；`eikonal.api` 不再导出 link。
> 没有加载 link 包时 `.eikon` 把链接构造形式落成通用 `:foreign` 占位对象，页面照常
> 打开、保存时逐字写回原始形式；旧 `(eikonal.document:make-link ...)` 由核心兼容入口
> 转发。行为 P0–P4 已实现；§1.2 的交互矩阵保留为迁移前基线，最新能力以 status 为准。
> 迁移边界见 [包迁移（归档包）](archive/2026-11-archive-docs.tar.gz) §6。

## 0. 一句话

链接已经有三种数据形态：内置 `link-object`、text-run 上的 `:link`、帮助的
`help-link`。**只有“打开链接”这一层没有统一入口**：先做一个 `open-link` 和一套
布局级命中测试，让所有视图对同一根链接给出同一语义；默认复制到 kill ring，外部
打开是显式配置，不偷偷起进程。

## 1. 现状（2026-10-27 快照；P0–P2 后多数已解决）

> **2026-11-04 复核**：这一节是迁移前的基线。下面表格里 document 窗口的
> `link-object`（已能按 typeset 对象框命中）、主编辑区 surface、聊天 surface、
> `.eikon` 的插入/编辑命令（`eikon-insert-link` / `eikon-edit-object`）都已落地；
> 仍未解决的是 Markdown 编辑已有链接、下划线跟随 face、以及 LSP 级索引。

### 1.1 已经有的

| 形态 | 数据 | 产生方式 | 渲染 |
| --- | --- | --- | --- |
| `link-object` | label / url / title，document kind `:link` | `eikonal.link`、`.eikon` 页面、复制粘贴 | 蓝字 + 下划线（`DRAW-INLINE-OBJECT`） |
| text-run `:link` | 节点属性里一个 URL 或 `kill-ring-origin` | Markdown 链接/自动链接/裸 URL、kill ring 来源 | 蓝字 |
| `help-link` | 一个帮助主题目标 | `HELP-RENDER-OUTPUT` 的 span | 蓝字 + presentation |

具体已落地的部分：

- `make-link` / `link-object` / `make-link-node` 在 `eikonal.link`（API v5 起不再从
  `eikonal.api` 导出）；`link-object` 有 `make-load-form`，`.eikon` 里仍写作
  `(eikonal.document:make-link ...)`（核心兼容入口转发）并原样读回。
- Markdown：`[文字](URL)`、`[文字][ref]`、`<https://...>`、裸 URL 都解析成
  `:link` run，序列化时回到源标记；`C-c C-l` 把选区包成 `[文字](URL)`，只改
  源码 span，走 `session-edit`。
- 聊天投影：装了 `eikonal.link` 时无样式的链接变成 `link-object`，带粗体/斜体等
  样式的链接保留为 text-run + `:link`；没有 link 包时全部回落成 text-run + `:link`
  （纯文本链接，不报错）。
- kill ring 的“来源”用 text-run 的 `:link` 挂 `kill-ring-origin`；查看器里点击
  来源能跳回原缓冲区。
- 帮助：`RET` 跟随、鼠标跟随、`Tab` / `S-Tab` 在链接间移动、`l` / `r` 后退前进、
  `s` 看源码；行视图与只读 document session 都有键盘路径。
- 独立 document 窗口：从 text box 命中 text-run 链接，调用
  `*open-link-function*`；没配置时把 URL 复制到 kill ring。

### 1.2 交互矩阵（现状）

| 位置 | 链接形态 | 现在的行为 |
| --- | --- | --- |
| 帮助 `C-h`（默认行视图） | `help-link` | ✅ `RET` / 鼠标跟随、`Tab` 选择、`l` / `r` 历史、`s` 源码 |
| 独立 document 窗口（`C-c C-v`） | text-run `:link` | ✅ 鼠标命中 → `*open-link-function*`，否则复制 URL |
| kill-ring 查看器（`C-c C-y`） | text-run `:link` + `kill-ring-origin` | ✅ 点击来源跳回原位置 |
| document 窗口里的 `link-object` | `.eikon` 链接对象 | ❌ 只记录文字框，不记录对象框，点不到 |
| 主编辑区 surface（txt/md/eik） | text-run `:link` | ❌ 点文字只移动光标 |
| 主编辑区 surface | `link-object` | ⚠️ 点击只选中；eik-mode 声明了 `:object.edit`，但 `link-object` 没有 `inline-object-click` 方法，选中后无动作 |
| 帮助只读 document session | `help-link` | ✅ 键盘 `Tab` / `RET` / `l` / `r`；鼠标路径还没有专门用例 |
| 聊天（旧 transcript 与新 surface） | Markdown 链接 | ❌ 只画成蓝色；旧窗格只把 `link` 存成布尔值，点击只落光标；新 surface 点对象只选中 |
| Markdown 源编辑 | 源码 | ✅/⚠️ `C-c C-l` 可插入；没有编辑已有链接 URL/label 的命令 |
| `.eikon` | `link-object` | ⚠️ 能往返、能整体复制粘贴；没有插入/编辑链接对象的用户命令 |

### 1.3 已确认的问题（迁移前；P0–P2 已解决）

> **2026-11-04 复核**：1（打开入口统一到 `open-link`）、2（`link-object` 已有
> `inline-object-click`）、3（surface/聊天按 typeset 盒命中）、4（外部打开器 +
> scheme 白名单）、5（`M-n`/`M-p` + 每窗历史）、6（eikon 的插入/编辑命令）、
> 8（`check-link-open`）都已落地；7（颜色）只做到前景，下划线仍硬编码。

1. **打开入口绑在 document 窗口上**：`document-window-open-link` 与
   `*open-link-function*` 都在 `document-window.lisp`，surface 和聊天没法复用。
2. **`link-object` 没有任何激活路径**：document 窗口不记对象框，surface 里
   `inline-object-click` 又没有 `link-object` 方法；`.eikon` 里的链接只能看/复制。
3. **surface / 聊天没有链接命中**：`document-surface-click` 只区分“对象/文字”，
   不看 box 的 `:link`；聊天旧窗格的 text box 把链接压成了布尔值，URL 已丢。
4. **没有统一的外部打开器**：`*open-link-function*` 默认 `NIL`，行为是复制到
   kill ring；没有 `xdg-open` / `open` / `start` 的默认实现，也没有 scheme 白名单。
5. **没有导航**：除帮助外没有“下一个/上一个链接”，也没有文档链接的后退/前进历史。
6. **不能插入/编辑链接对象**：`.eikon` 没有 `insert-link` / `edit-link`；Markdown
   只能改源码。
7. **颜色写死**：链接实际绘制用 `+blue+`，不查 `link` face；Markdown 行视图走
   `:markdown-link`，IME 组合下划线走 `:link`，三处不一致。
8. **缺少打开路径的审计**：现有审计覆盖数据往返、帮助链接、document 窗口的
   text box 命中，但没有覆盖 surface/聊天/`link-object` 的打开行为。

### 1.4 文档与实现不一致（需要一并修正）

- [architecture.md](architecture.md) 第 3.2 节说链接“整体指认，
  `*open-link-function*` 打开”。实际只有 document 窗口的 text-run 链接走这条路；
  `link-object` 不会到达这个钩子。
- [status.md](status.md) 的能力矩阵说链接“显示、指认、复制粘贴都通”——这句仍然
  成立，但“打开”不在其中；本文落地时已在 §3.1 补了一条链接缺口，后续以 status
  为准。
- [theme.md](theme.md) 说链接已接线到 face：`link-object` 与帮助链接的**前景色**已经
  读 `:link` face；**下划线**仍是 `draw-line*` 硬画，text-run 的 `:link` 仍回落
  `+blue+`，这一层还没收口。

## 2. 边界与非目标

本规划负责：链接的**打开入口、命中测试、默认打开策略、`.eikon` 链接的插入/编辑、
导航与主题接线**。

**不负责**：

- 文档内锚点（`#section`）、wiki/org 风格双链、反向链接数据库；
- 链接预览卡、OG 抓取、站点图标、HTTP 校验/存活检查；
- 内嵌浏览器、DOM、页面渲染；
- 引用管理器（BibTeX/DOI）与 LaTeX 交叉引用——它们有自己的解析层；
- 剪贴板里的“智能链接”识别、拖放；
- 远程图片/远程资源的抓取（与 [image.md](image.md) 的边界一致）；
- **与 xref 合并**：xref 是代码符号的定义/引用导航（数据来自内省与源码扫描），
  链接是文档内容里的超链接；两者只共享「用户按了一下要跳走」的交互，不共享数据。

### 2.1 打开与历史的分工（2026-11-11）

- 打开入口只有 `open-link`（[base/link.lisp](../code/gui/clim-esa/base/link.lisp)）：
  字符串按策略（配置了 `*open-link-function*` 就用它，否则复制到 kill ring）、
  `kill-ring-origin` 跳回来源、文档对象按 `document-object-link-target` 分派。
  帮助链接**不**走这里，由 `help-follow` 处理（presentation 语义）。
- `*link-opened-hook*` 在**两条成功出口**都触发（外部打开器返回真、或复制到 kill
  ring）；打开器返回 NIL 视为失败、不记历史。以前只有复制分支触发，配置了
  `*open-link-function*` 反而没有历史——2026-11-11 修。
- **两套历史，边界写死**：
  * `link-back` / `link-forward`：**每窗 URL 会话历史**（`link-view-state`），
    服务「回到上一个打开/复制的链接」；目前只有 M-x，没绑键；
  * `M-,`（`help-xref-push-position` / `pop`）：**缓冲区 + 光标位置栈**，服务
    `M-.`、帮助 RET/`s` 等源码跳转；
  * 不合并：URL 历史表达不了「回到第 12 行」，位置栈表达不了「前进到下一个链接」。
    给 `link-back` / `link-forward` 绑键时避开 `M-,`。
- 文档里的 `file:line` 目标目前按普通字符串处理（复制或交外部打开器）；要让它在
  编辑器内跳转，应在 `open-link` 的字符串方法里识别后转 `help-open-source`
  （自然进 `M-,` 栈），而不是把 link 并进 xref。

## 3. 目标行为与不变量

1. **一个打开入口**：新增 `open-link`（公共 API），按链接值分派：
   `kill-ring-origin` → `open-kill-ring-origin`；`link-object` → 取其 `url`；
   URL 字符串 → 钩子/默认策略。`document-window-open-link` 保留为兼容包装。
2. **命中测试归布局**：`document-layout` 已经同时有文本框（带 `:link` 上下文）和
   对象框（带对象）；链接命中是布局上的纯函数，surface、document 窗口、测试共用，
   不再各写一套。
3. **只读点击打开，可编辑点击放光标**：只读视图（聊天、帮助只读 session、
   document 窗口）里 `mouse-1` 点链接即打开；可编辑 surface（`.eikon`）里 `mouse-1`
   仍然放光标/选对象，打开走 `C-c C-o`（`open-link-at-point`）。这样不破坏现有的
   光标、选区与对象选中语义。
4. **默认复制，外部打开显式配置**：`*open-link-function*` 未设置时，`open-link`
   复制 URL 到 kill ring 并显示消息。另提供 `open-link-externally`，由用户在 init
   文件里 `(setf *open-link-function* #'open-link-externally)` 启用；默认不启动
   外部进程。外部打开只接受 `http` / `https` / `mailto`（文件路径单独处理），
   其余 scheme 拒绝并提示。
5. **钩子只收 URL 字符串**：`link-object` 先取 `url` 再交给钩子，保持
   `*open-link-function*` 现有文档字符串的语义；需要对象本身的扩展走
   `open-link` 的分派方法，不把对象塞进钩子。
6. **不新增节点类型**：`link-object` 仍是 `:link`，text-run 仍是 `:link` 属性；
   `.eikon`、Markdown、kill ring、undo 不引入第二种链接真相。
7. **编辑走事务**：插入/修改链接对象通过 `insert-document-object` /
   `note-document-object-edit`（或等价的 document 事务），保证 `C-_` 可撤销、
   缓冲区正确变脏、`.eikon` 落盘形式更新。Markdown 的编辑仍走 `session-edit`。
8. **颜色走 face**：`link` face 的 foreground/underline 在 renderer、`link-object`
   绘制、帮助链接装饰三处统一解析；face 缺失时回退 `+blue+` + 下划线。
9. **帮助语义不变**：`help-link` 仍由 `help-follow` 处理，保留主题历史与 `:source`
   跳转；`open-link` 不接管帮助链接，避免把“主题后退栈”换成普通 URL 打开。
10. **同一根链接在任何视图里目标一致**：text-run 被样式/注解切成多个 box 时，
    每个 box 都带同一个 `:link`，点哪一段都打开同一目标。

## 4. 分阶段

> 按 P0 → P1 → P2 → P3 → P4 落地。P0/P1 是主体；P2 可与 P1 并行；P3/P4 独立。

### P0 — 统一打开入口（无用户可见变化）

- 新增 `code/gui/clim-esa/base/link.lisp`（包 `eikonal.editor.base`）：
  - 迁入 `*open-link-function*` 与 `open-link`；
  - `link-target`（实际在 `eikonal.link/commands.lisp`）把 `link-object` /
    `kill-ring-origin` / 字符串规范成可打开的值；`base/link.lisp` 里对应的是
    `link-value-at-position`；
  - `open-link` 按 §3.1 分派；默认复制与消息保持现状；
  - `document-window-open-link` 改为调用 `open-link` 的兼容包装；
  - 新文件登记进 `eikonal.editor.asd` 的组件表。
- `document-window.lisp` 只保留窗口职责，不再定义打开策略。
- 新增审计 `check-link-open`：分派表、默认复制、钩子只收字符串、未知类型不复制
  垃圾、帮助链接不被接管。
- **验收**：`make check`、`make audit` 全过；用户可见行为与现状完全一致。

### P1 — surface / 聊天点得开（核心）

- `document-surface-link-at`（+ `%typeset-link-at`）：从布局框找链接（文本框读 `context` 的 `:link`，对象框
  判 `link-object`），返回链接值；纯函数，可离屏测。
- `document-surface-link-at` + 鼠标处理：
  - 只读 session：命中即 `open-link`；
  - 可编辑 session：保持现在的光标/选中行为；
  - 不吞掉帮助链接的 presentation 点击（见 §6 风险）。
- 新增 `open-link-at-point` 命令，绑 `C-c C-o`，加进 `document-surface-table`
  （`chat-surface-table` 继承它）：光标在 `link-object` 上、或所在 text-run 有
  `:link`、或覆盖光标的注解有 `:link` 时打开。
- document 窗口补对象框：`draw-document` 记录带链接的 `link-object` 框，或窗口改用
  `document-layout` 命中；先做前者，保持现有绘制路径。
- 聊天旧 transcript：text box 的第 9 位从布尔值改成链接目标（URL 或对象），点击
  走 `open-link`；新 surface 由 `document-surface` 覆盖。
- 帮助只读 session：补一条鼠标点击用例，确认 presentation 路径仍然生效。
- **验收**：聊天里点链接默认复制（配置钩子则调用钩子）；`C-c C-o` 在 surface /
  聊天 / `.eikon` 可用；可编辑 surface 的鼠标放光标行为不回归；`.eikon` 的
  `link-object` 在 document 窗口可点。

### P2 — 外部打开器与安全

- `open-link-externally`（公共 API）：Linux `xdg-open`、macOS `open`、Windows
  `cmd /c start`；用参数列表启动，不拼 shell 字符串；启动失败返回 `NIL` 并提示。
- `open-link` 保持“钩子优先，否则复制”；不因为装了外部打开器就改变默认。
- 未做（可选）：`M-x open-link-externally-at-point` 作为一次性入口；目前只有
  `open-link-externally` 函数，通过 `*open-link-function*` 启用。
- 文档：在 [extending.md](extending.md) 或本文补 init 示例；明确 headless 环境下
  不要默认启用。
- **验收**：审计 mock 启动函数，确认默认路径不启动进程；非白名单 scheme 被拒绝；
  失败时仍复制并给出可读消息。

### P3 — 插入与编辑链接

- `.eikon`：
  - 实际命令是 `eikon-insert-link`（`C-c C-l`）：读 label/URL 造 `link-object`；
  - `eikon-edit-object`（`C-c C-e`，含 link 分支）：可改 label/URL/title，走
    `document-object-edit`，撤销/变脏/保存都有；
  - 两个命令绑在 `global-table`（eikon 模式里以模式命令表为准），不是
    `document-surface-table`。
- Markdown：
  - `edit-link-at-point`：解析光标处内联/引用式/自动链接的源码 span，提示新
    URL（可选新 label），用 `session-edit` 替换；`C-c C-l` 保持插入语义。
- **验收**：插入、编辑、撤销、保存、`.eikon`/Markdown round-trip；审计覆盖“编辑后
  撤销回到原文”和“只改目标字面量、未触碰区域逐字不变”。

### P4 — 主题、导航与历史（可选）

- `:link` face 接进 renderer（`%node-ink` / `%node-text-style`）、`link-object`
  绘制、帮助链接装饰；下划线跟随 face。
- 只读 document 的 `link-goto-next` / `link-goto-previous`，实际绑 `M-n` / `M-p`，
  在聊天、帮助只读 session、document 窗口统一。
- 文档链接的后退/前进历史：用的是每个窗口 `link-view-state` 自带的
  history/forward（`link-back` / `link-forward`），没有抽通用栈，也不影响帮助历史。
- **验收**：换主题后链接颜色变化（下划线暂不跟随 face）；导航在长聊天与帮助里可用；
  帮助历史不回归。

## 5. 审计计划

| 审计 | 覆盖 | 阶段 |
| --- | --- | --- |
| `check-link-open`（新增） | `open-link` 分派、默认复制、钩子只收字符串、帮助链接不接管、scheme 白名单 | P0 / P2 |
| `check-document-surface`（扩展） | 文本框 `:link`、对象框 `link-object`、被样式切开的链接命中 | P1 |
| `check-document-surface`（扩展） | 只读/可编辑点击差异、`C-c C-o`、帮助 presentation 不回归 | P1 |
| `check-document-window`（扩展） | `link-object` 对象框命中、打开钩子 | P1 |
| `check-chat-document` / `check-chat-surface`（扩展） | 聊天 surface 的链接命中与点击打开 | P1 |
| `tests/check-eikon-mode.lisp`（eikon 包内） | `eikon-insert-link` / `eikon-edit-object`、撤销、落盘 | P3 |
| `check-help`（回归） | `RET` / `Tab` / `l` / `r` / `s` 与鼠标路径不变 | P1 / P4 |

新增审计要进 [dev/audits/README.md](../dev/audits/README.md) 的索引和
`dev/check-all.sh --full`；数字以脚本输出为准，不写死在文档里。

## 6. 风险与开放问题

**风险**

1. **事件顺序**：`document-surface-pane` 的 `handle-event` 目前直接消费按键，
   可能抢在 CLIM presentation 之前；帮助链接的鼠标路径要专门测，必要时先在
   surface 的点击处理里识别 presentation/帮助 span。
2. **点击语义**：可编辑 surface 里 `mouse-1` 打开链接会妨碍把光标放进链接文字；
   本文选择“可编辑只放光标、打开走 `C-c C-o`”。如果用户更想要“鼠标直接打开”，
   需要再定一个修饰键（例如 `S-mouse-1`）。
3. **默认打开器的安全/环境**：headless、SSH、无 `xdg-open` 的环境下启动失败要静默
   回退；默认不启动进程可以避免意外。
4. **两套窗口实现**：document 窗口与 document surface 各自有滚动/命中；P1 先补
   对象框，避免为链接再写第三套几何。长期应让 document 窗口也用 `document-layout`。
5. **流式聊天**：布局框会随流式输出重算；点击打开要用当前 document 的链接，不能
   缓存旧 URL。命中测试每次从当前布局读，缓存按 revision + 编辑序号失效。
6. **Markdown face 与 surface**：surface 的 renderer 目前只认 `:bold`/`:italic`/
   `:code`，不解析 decoration 的 `:face`；`link` face 接线时一并考虑，避免只改了
   一条路径。

**开放问题**

1. 可编辑 surface 是否也要 `mouse-1` 直接打开（还是只 `C-c C-o`）？
2. `file:` / `ftp:` / `elisp:` 等 scheme 是否进白名单？本文建议先只做
   `http`/`https`/`mailto`，文件路径单独处理。
3. 默认打开器要不要做成“首次点击时询问”？本文建议不要，保持可预测。
4. 文档内锚点（`#section`）与反向链接是否进入下一轮？本文暂列为非目标。
5. 链接历史是否值得抽成通用栈？帮助已有历史；先只读 document 试用，再决定是否
   统一。

## 7. 验收清单

- [x] `open-link` 是唯一打开入口，`document-window-open-link` 只是包装。
- [x] 只读视图点链接打开；可编辑视图点链接放光标，`C-c C-o` 打开。
- [x] 聊天 surface、帮助只读 session、document 窗口、`.eikon` surface 的
      链接行为一致。
- [x] 默认复制到 kill ring；显式配置 `*open-link-function*` 才外部打开。
- [x] `.eikon` 能插入/编辑链接对象，撤销、变脏、保存正确。
- [x] 链接颜色跟随 `link` face（**下划线仍硬编码**，见 §1.3 第 7 条）。
- [ ] `make check`、`make audit`、`make workspace` 全过；新审计进 `--full`。
- [ ] [status.md](status.md)、[architecture.md](architecture.md)、
      [theme.md](theme.md) 的表述与实现一致。

## 8. 建议的落地顺序

先做 **P0 + P1**：它们把“打开”这件事从 document 窗口里解耦出来，并让聊天和
`.eikon` 真正可用，改动集中在 `base/link.lisp`、`document-layout`、
`document-surface` 与两个聊天视图，审计可以离屏覆盖。**P2** 是独立的小步，等
P1 稳定后再接。**P3** 依赖 P1 的命中/事务基础设施，但只碰 `.eikon`/Markdown 包。
**P4** 是体验收尾，可最后做。
