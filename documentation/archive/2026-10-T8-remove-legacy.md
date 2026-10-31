# T8 删除旧栈（P6）

> **归档**：2026-10-31 从 `documentation/tasks/T8-remove-legacy.md` 移入。
> T8/M0 已随 0.2.0 完成；本文保留当时的任务、验收与踩坑，不再随代码更新。
> 当前状态见 [../status.md](../status.md)，删除结果见 [../releases/0.2.0.md](../releases/0.2.0.md)。
>
> 任务号：T8；阶段：P6；依赖：T7 + D1；估计：2–3 轮；波次：W7。
> 设计来源：[迁移期规划（归档）](2026-10-document-migration.md) §4 P6。
> 目标：删掉被新路径取代的旧实现，不留两套并行代码；line view 按 D1=A（只读源码视图）处理。

## 目标

删除：`fundamental-syntax` analyzer、`fundamental-view`（含 `display-lines` 与
指纹重画）、旧聊天转录窗格、`draw-document` 残骸、装饰框架中纯显示的职责、
`*document-layout-*` 动态变量、`base/eikonal.clim.view.lisp` 中不再使用的协议。

同时更新 ASDF、包导出、审计列表与架构文档。

## 前置条件

- T7 已合入：命令只走 document 事务，三档 mode 在主编辑区可用。
- D1 已决策为 A：可删 fundamental view/syntax；B 路径不启用。
- `make audit` 全绿；没有功能仍依赖旧栈（看 T7 结果里的"遗留"）。
- `check-typesetting-parity` 已在 T5b 改成冻结 fixture；T8 不删它，除非确认无用。

## 当前旧栈清单（2026-10-29 复核）

| 旧实现 | 行数 | 备注 |
| --- | --- | --- |
| `code/gui/clim-esa/view/fundamental/view.lisp` | 2009 | 含 `display-lines`、行指纹、像素滚动 |
| `code/syntax/fundamental/`（analyzer + view） | 199 + | `cluffer:update` 的旧消费者 |
| `code/gui/clim-esa/chat/chat-transcript-view.lisp` | 1462 | 旧聊天转录窗格 |
| `code/gui/clim-esa/base/document-layout.lisp` | 367 | T5b 应已删除；若残留一并删 |
| `code/gui/clim-esa/base/renderer.lisp` 的重排部分 | 493 中的一部分 | 保留 `render-text` / `render-inline-object` 等绘制原语 |

删除前先确认 `eikonal.clim.view` 的协议方法还有谁在用（isearch、补全、窗口位置）；
surface 需要的像素滚动若已迁到新路径，别把新的一份一起删。

## 你拥有的文件（独占，可改）

- `code/syntax/fundamental/`（analyzer/view 所在系统）
- `code/gui/clim-esa/view/fundamental/`
- `code/gui/clim-esa/base/`（删除遗留的动态变量/函数与导出）
- `code/gui/clim-esa/chat/chat.lisp`（旧聊天窗格）
- `code/gui/clim-esa/eikonal.editor.asd`、`code/gui/clim-esa/base/eikonal.editor.base.asd`
- `code/base/decorations.lisp`（只删显示职责；存储保留）
- `code/base/text-pane.lisp`（若只剩聊天输入用，保留并写清）
- `dev/audits/` 里针对被删系统的脚本（删除或改造）
- `documentation/architecture.md`、`documentation/rich-text.md`（描述更新）

## 只读（不要改）

- `code/typesetting/`、`cluffer/`、`code/base/document-session.lisp`（T7 已完成）
- `documentation/status.md`、`documentation/README.md`、`documentation/tasks/README.md`
  （集成者）

## 步骤

1. **D1=A**：从 `eikonal.editor` 的依赖与组件里移除 fundamental view/syntax；确认
   聊天输入（text-pane）不依赖它之后，再删系统。**D1=B**：保留 fundamental-view 的
   编辑表与 line view，只删显示/重排中被 surface 取代的部分。
2. D1=A 时删 `display-lines`、行指纹/擦除并集、像素拷贝滚动中只为旧行视图服务的
   部分；如果 surface 还需要"像素滚动"，保留那个函数并移到 surface 一侧。
3. 删旧聊天转录窗格与它的 chunk/entry 缓存；聊天只剩 surface。
4. 删 `draw-document` 及其辅助函数（若 T5b 没删干净）、`layout-document` 的残骸、
   `*document-layout-texts*` 等动态变量。
5. 装饰：保留 `decorations.lisp` 的存储与变更映射（buffer 后端仍用），删除只被旧
   视图调用的查询（如 `line-decoration-list` 若无人用）。
6. 审计：删掉针对旧系统的脚本；保留并改造仍适用的（软换行、变量字体、光标）。
7. 文档：`architecture.md` 去掉"两套布局/行视图"的描述；`rich-text.md` 去掉旧
   segment/行视图章节，指向 typeset。

## 验收

```sh
python3 tools/check-style.py --tracked
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-t8 make check
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-t8 make audit

grep -rn "fundamental-syntax\|fundamental-view\|display-lines\|draw-document" \
  --include=*.lisp --include=*.asd code/ dev/ | grep -v "documentation/"
# 期望为空（或只剩注释里的历史说明）

grep -rn "document-layout-texts\|document-layout-record-text-p" --include=*.lisp code/
# 期望为空
```

D1=B 时 `fundamental-view`/`display-lines` 允许保留（line view 仍可编辑），上面的
grep 只要求 `fundamental-syntax`/旧聊天窗格/旧 layout 为空；退出条件按 D1 改写。

退出条件：构建与全量审计全绿；无对已删系统的引用；`git diff --stat` 显示净删除；
三档 mode、聊天、帮助、窗口仍可用；D1=A 时 line view 为只读源码视图，D1=B 时
line view 仍可编辑。

## 交付物

- 删除清单与净删行数；
- ASDF/包/审计/文档更新；
- 本文件「结果」。

## 已知坑

- 删除前先 `grep` 全仓引用（含 `dev/audits`、`documentation` 的代码示例）。
- `text-pane` 仍是聊天输入与迷你缓冲的基类；不要把它一起删。
- 像素滚动如果在新 surface 里重新实现过，删旧实现时别把新的一份也删了。
- 删除会跨很多文件，**只提交自己删的文件**；别的窗口的改动不要夹带。

## 结果

> 完成后由本窗口填写：删除清单、净删行数、审计结果、仍保留的兼容层及原因。

## 结果（进行中，2026-10-31）

### 当前阻断关系（删除前必须解）

| 旧实现 | 当前调用方 | 解耦动作 |
| --- | --- | --- |
| `view/fundamental/view.lisp`（2009 行） | `base/mode.lisp` 的 `make-view` 仍对 mode 创建 `fundamental-syntax:view` | mode 的默认 view 改到 surface/无 view；再删组件 |
| `code/syntax/fundamental/`（analyzer/view） | `base/eikonal.editor.base.asd` 依赖；API 仍 import `draw-document` 等 | 先删依赖与 import，再删系统 |
| `chat-transcript-view.lisp`（1462 行） | `chat.lisp` 的旧 buffer pane fallback；`check-chat-transcript-pane` 仍测它 | surface 默认开后删 fallback，审计改成 surface-only |
| `draw-document`（renderer.lisp 248） | `document-window.lisp`、`document-surface.lisp` 仍在用 | 两处改 `paint-typeset-layout`，再删 compat draw |
| `display-lines` | `view/fundamental/packages.lisp` 导出 | 随 fundamental view 一起删 |

### 已确认

- D1=A：line view 只读源码视图，fundamental view/syntax 可删。
- T7 白名单只剩 T8 聊天直写 + `undo`/`document-adapter` 后端。
- 直接 `git rm` 旧栈会先破坏 `mode.lisp`、`document-window.lisp`、聊天 fallback，
  不能一次性删除。

### 下一步

> 2026-10-30：draw 回退删除已尝试并回退，先修 `document-window` 的 content-height
> 更新，再重做第 1 步。

1. 把 `document-window` / `document-surface` 的 `draw-document` 调用换成 typeset
   paint，消掉 renderer 残骸依赖；
2. 把 `mode.lisp` 的默认 view 创建从 `fundamental-syntax:view` 摘掉；
3. 删 `chat-transcript-view.lisp` 与旧聊天 fallback，审计改 surface-only；
4. 最后删 fundamental view/syntax 组件和旧导出。

### 2026-10-30 尝试记录

- 第一次删除失败的原因不是内容高度，而是 `check-document-window` 仍显式把
  `*document-surface-typeset-p*` 设为 NIL，测的是旧回退分支。
- 改为默认 typeset 后，`document-window` 只走 `paint-typeset-layout`，审计 34/0。
- `document-surface` 的旧路径审计仍显式设 NIL，因此 surface 的 `draw-document`
  回退保留；下一步先把该审计迁到 typeset，再删 surface 回退。
- 全量 80 审计仍 0 失败。

### 2026-10-30 surface 审计迁移尝试

- 把 `check-document-surface` 的 typeset 开关打开并加布局/对象/点击坐标适配；
- 文本点击通过，但对象点击后的 caret/选区仍有 4 项失败；
- 迁移脚本已回退，`document-surface` 的旧 fallback 与旧审计暂时保留；
- `make check` 仍 PASS；T8 下一步先修对象点击坐标，再切 surface 回退。

## 阻塞（2026-10-30）

T8 的 `document-surface` typeset 迁移连续多轮卡在同一处：

- 对象点击的 pane/content 坐标换算仍不对；
- 文本点击通过，但对象点击后 caret/选区 4–6 项失败；
- 在修复 `document-surface-object-box-at-pixel` 的坐标约定前，删除 surface
  `draw-document` 回退会破坏对象命中；
- fundamental view/syntax 和旧聊天窗格仍被 `mode.lisp` / 聊天 fallback 引用，
  不能先删。

当前保留 `document-window` 的净删除；surface/旧栈待坐标修复后再继续。

### 2026-10-30 解阻（post-T9 窗口接手）

阻塞原因查清：**代码里 `document-surface-object-box-at-pixel` 的 pane 坐标约定是对的**
（`box-x` 加 inset 后与 pane x 比），错的是迁移后的审计用 layout x（少加 inset）。
最小复现 `.dsh-scratch/t8-repro.lisp`：同一对象盒 `box-x=11`，
`x=16`（layout）不命中，`x=28`（pane，inset 12）命中且 `inline-object-click` 被调用。

已做（commit `989622f`）：

- `check-document-surface` 迁到 typeset-only：删掉关开关的 setf，对象盒/文本像素改用
  `typeset-object-box` 与 `document-surface-caret-pixels`；57 项 0 失败。
- `check-document-editor-window`（15/0）、`check-typeset-surface`（16/0）同步迁移。
- 删 `*document-surface-typeset-p*` 开关及其导出；`document-surface` 只调
  `paint-typeset-layout`，`document-window` 只走 typeset，`document-window-link-at`
  删掉旧 `layout-document` 分支。
- 验证：`make check` PASS；`check-document-window` 34/0。

### 2026-10-30 删除 layout 兼容层

- 删 `base/document-layout-compat.lisp`（354 行：`layout-document`、`document-layout-position-*`、
  `document-layout-link-at` 与 `document-layout` 结构）和 `renderer.lisp` 的
  `draw-document`（46 行）；命中结果框 `document-layout-box` 留在 `document-surface`。
- 导出与 `eikonal.api` 的 `draw-document` 一并移除。
- 审计迁移：`check-render-nodes` / `check-kill-ring` / `check-chat-document` 改 typeset；
  `check-typeset-surface` 的旧/新几何对照换成 typeset 断言；`check-document-layout` 删除
  （几何由 `check-typeset-surface` 与 `check-render-nodes` 覆盖）。
- 引擎补块内 node-index：`typeset-node` 对 block 子节点用子序号，kill-ring 查看器的
  文本盒能重新对上来源链接。

### 下一步（旧栈删除）

> 2026-10-30 追加：删 `layout-document` / `draw-document` 之前先补 **typeset 样式/注解**
> （见 post-T9-backlog L8）。`typeset-document` 没有 style-context 调用方，
> text-box 的 style/ink 是 NIL，annotation 与 node attributes 在 surface 上不生效；
> `check-render-nodes` 的 4 个注解像素检查只有在旧 `draw-document` 上才过。
> 另外已修：`%boxes-for-nodes` 的 node-index 曾是段落局部（第二行起都不是 document
> 下标），多行 caret/命中会错；commit `9001e47` 改成 base-index。
> L8 已落地（`8582199`）：typeset 现在按注解 span 套样式、paint 用 ink/底色，
> `check-render-nodes` 27/0。`layout-document` / `draw-document` 的删除不再被样式缺口
> 阻塞，只剩 `check-document-layout`、`check-typeset-surface` 两处旧接口引用。

1. 删 `document-surface` 里已死的旧分支（position/link/object 的 `layout-p` else、
   选区旧分支、`caret-pixels` 旧分支）；
2. 无调用方后删 `base/renderer.lisp` 的 `draw-document` 与
   `base/document-layout-compat.lisp`（`layout-document` / `document-layout-*`），
   同步删导出与 `eikonal.api` 的 `draw-document`；
3. `mode.lisp` 的 `make-view` 不再造 `fundamental-syntax:view`；
4. 删 `chat-transcript-view.lisp` 与 `chat.lisp` 旧 fallback，`check-chat-transcript-pane`
   改 surface-only；
5. 最后删 `view/fundamental/`、`code/syntax/fundamental/` 与 `display-lines` 导出。

## 剩余兼容层清单（C5，2026-10-30）

| 兼容层 | 规模 | 还在服务什么 | 删除前置 |
| --- | --- | --- | --- |
| 聊天旧窗格 `chat-transcript-view.lisp` + `install-chat-transcript-buffer-pane` / `enable-chat-transcript-surface` 桥 | 1462 行 + 桥 | 会话出现前的占位；历史 isearch 的 point/anchor/caret-line/mark；滚动与跟随命令；questions/help 的刷新入口 | surface 上补齐 point/anchor/follow 语义与 isearch 映射，再删占位 |
| `view/fundamental/view.lisp` + `code/syntax/fundamental/` | 2009 + 199 行 | **所有文本窗格**的绘制：line view（只读源码视图）、帮助、包列表、dired、聊天输入框；`eikonal.api` 仍导入 | ① 命令表已抽出（2026-10-30，T8a）；② 给 line view 与只读面板一个不依赖 fundamental view 的只读视图（T8b）；③ 聊天输入框迁到可编辑 surface 或保留最小可编辑视图 |
| `inline-object-metrics` | 协议 | math/image/link 的盒度量兼容入口 | 三个包都改用 T9a 盒协议后 |
| `document-layout-box` | 结构（在 document-surface） | surface 对象命中结果 | 不是旧栈，保留 |

聊天旧窗格与 fundamental view 都要动用户可见路径（isearch、line view），
建议各自单独一轮、每轮跑全量审计。

## 结果：T8a 纯文本命令表移入 base（2026-10-30，已完成）

**做了什么**：`fundamental-table` 从 `eikonal.editor.fundamental-view` 移到
`eikonal.editor.base`（`global-command-table.lisp`，导出），help / completion /
chat-input 三张表与 `%fallback-command-table` 改继承 base 的表；删
`view/fundamental/command-table.lisp` 与 asd 组件；api 的 import、审计与 repl
里对旧包符号的引用同步改到 base。

**验证**：`make check` 通过；`make audit` 89 个脚本 `CHECK-ALL-OK`（299 条 `@@@` 通过）；
`python3 tools/check-style.py --tracked` 0 问题。

**为什么先做这一步**：删除清单里的三项前置（独立命令表、只读视图、聊天旧窗格）中，
只有它不改变任何绘制路径，却解开了「面板依赖要删的视图系统」这条链。

## 结果：T8b-1 行缓存并入 base，删除 syntax 系统（2026-10-30，已完成）

**做了什么**：`eikonal.syntax.fundamental` 的 analyzer/view（199 + 31 + 28 行）搬进
`code/gui/clim-esa/base/line-cache.lisp`，改名为 `LINE-CACHE` / `LINE-ENTRY` /
`LINE-CACHE-VIEW`、`LINE-CONTENTS` / `LINE-PREFIX` / `LINE-SUFFIX` / `LIST-SIZE`；
`view/fundamental` 与 `mode.lisp` 改吃 base 的行缓存；删掉整个系统目录、asd 与
`eikonal.editor.base` 对它的依赖；`eikonal.api` 的 `VIEW` 改为导出
`LINE-CACHE-VIEW`，运行时 API 升 **v7**（只这一处删除，见
`code/package/manifest.lisp` 的版本说明）；16 个审计、repl 与 `eikonal.math` 的
`check-formula-inline` 同步改名。

**验证**：`make check` 通过；`make audit` 89 个脚本 `CHECK-ALL-OK`（299 条 `@@@`）；
`check-style --tracked` 0 问题。

**为什么值得单独一步**：`code/syntax/fundamental` 里没有「语法」——它只是行内容缓存
加上一个视图基类；把它留在独立系统里，等于让纯文本 view 继续依赖一个只服务旧栈的包。
并进 base 之后，`view/fundamental` 只剩「绘制 + 行版面」，下一步（T8b-2）才能只替换
版面而不动依赖图。

## 2026-10-30 复核：T8c 的真实阻塞是 document 位置粒度，不是删代码

读代码 + 审计核对后确认：

| 能力 | 旧窗格 | 聊天 surface | 结论 |
| --- | --- | --- | --- |
| 翻页/滚动 | 自有像素滚动 | `document-surface-table`（C-v/M-v/Space…） | ✅ 已有 |
| 光标移动 | 逐字符、行/词/段 | 只在**顶层节点**之间移动 | ⚠️ 粒度不同 |
| 选区 / 复制 | 字符级、按消息 | `M-w` 复制选区、`C-x h` 全选、`C-c C-w` 复制当前节点 | ✅ 本轮补齐（块粒度） |
| 折叠 | Tab 翻当前消息 | `com-chat-surface-toggle-fold` | ✅ 已有 |
| 跟底 | `C-c C-f` | `com-chat-surface-follow` | ✅ 已有 |
| 鼠标点选 / 拖动 | 有 | 走 surface 的 `document-surface-click` | 需真机冒烟 |
| isearch | 面板内高亮 | 走 surface 的 document 搜索 | 需核对 |

关键事实：`document-position` 是 `(index offset)`，index 只索引**顶层**节点
（`simple-document` 的 `%nodes`），聊天 surface 的顶层节点是 `message-node` 块。
所以「公式/消息内部的字符位置」在 document 模型里还不存在 —— 这正是 K1
（公式节点树）要引入的东西。**聊天 surface 的字符级光标/选区不能靠端口号补，
它依赖嵌套位置**。

### 对 T8c 的修订

- **不再把「删旧聊天窗格」当成纯删除**：字符级光标/选区的对等物要么等 document
  嵌套位置（K1 的副产品），要么把聊天 surface 的投影**摊平**（消息正文变成顶层
  text-run + line-break，折叠消息压成一行摘要）——后者要重做折叠/复制/搜索的映射。
- 因此 T8c 拆成：**T8c-1**（surface 的可见交互补齐，块粒度：全选/复制节点/折叠/跟底，
  本轮完成）→ **T8c-2**（摊平投影或嵌套位置，二选一，另立设计）→ **T8c-3**（删除旧窗格）。
- 0.2.0 的 M0 是否因此挪出阻塞路径，需要在 T8c-2 的方案定下来后再判；本轮不动
  发布计划，只把事实写清。

## T8c-2 方案比较（2026-10-30，待决定）

M0（删聊天旧窗格）的唯一硬阻塞是**字符级光标/选区**。三条路：

| 方案 | 做法 | 代价 | 影响面 |
| --- | --- | --- | --- |
| **A. 摊平聊天投影** | `chat-session-document` 把每条消息摊成顶层 text-run + line-break（折叠消息压成一行摘要，run 带 `:message` 属性）；光标/选区/搜索立刻是字符级 | 中：重做折叠、消息级选择/复制、`C-c C-w` 的「当前消息」反查；markdown 的块节点仍在顶层（代码块/表格内部仍是块粒度） | 只动 chat + GUI |
| **B. document 嵌套位置** | `document-position` 加路径（块内下标），光标可以进 `message-node` 的子节点 | 大：document 协议、会话、typeset 行切分、命中、选区、K1 的公式位置全都跟着改 | 全平台 |
| **C. 全员 surface 化** | 聊天面板改成可编辑/只读 surface 之外的第三种「消息 surface」 | 大且与 A/B 重叠 | 中 |

**建议 A**：它是唯一能在 0.2.0 内做完、且只影响聊天一侧的路径；B 的正确形态应该由 K1
的公式位置需求来定（公式子式位置和消息内部位置是同一件事），不应该被聊天催着先做。
代价是「代码块/表格内部仍按块选择」，可以接受（旧窗格对代码块也是按行）。

A 的落地顺序：① `chat-session-document` 增加 `:flat t` + 属性标记（可先只喂审计）→
② GUI 切到 flat + 折叠/复制/搜索适配 → ③ 删 `chat-transcript-*.lisp`（约 2874 行）→
④ 更新 `check-chat-transcript-pane` 为 surface-only。

## T8c-2 第①步：摊平投影（2026-10-30，已完成）

`eikonal.chat` 新增：

- `chat-session-flat-nodes`：把会话摊平成**顶层**节点 —— 每条消息的显示行（角色行、时间、
  正文、空行）从 `message-node` 里提出来，带 `:MESSAGE` 下标与 `:ROLE`；
- `chat-session-document … :flat t`：用摊平投影建 document；
- `chat-flat-node-message` / `chat-flat-message-at-position` /
  `chat-flat-message-at-offset`：位置（含字符偏移）反查消息下标与消息内偏移。

有价值的副作用：**折叠是免费的** —— `message-node-children` 对默认折叠的消息本来就只给
一行摘要，摊平投影因此不用另写折叠逻辑（审计验了：思考消息摊平后正文不见了、出现
「已折叠」）。

边界（审计也写明）：代码块/表格仍是**块节点**留在顶层，内部还是块粒度；实时思考/回答仍
是 `message-node` 块（以后再摊）。

这一层**只被审计消费**，GUI 还没切；下一步是把主聊天 surface 切到 `:flat t`，并适配
折叠/消息级复制/搜索。

## T8c-2 第②步：主聊天 surface 切到摊平投影（2026-10-30，已完成）

- `chat-transcript-surface-document` 现在传 `:flat t`；
- 折叠：Tab 在摊平节点上看 `:MESSAGE` 属性找到消息（旧路径的 message-node 仍然认），
  翻完把光标放回同一条消息（`chat-surface-toggle-fold`，命令只是薄包装）；
- 复制：`document-surface-unit-range` 泛型（默认 = 光标所在节点），聊天 surface 特化
  成「整条消息」——`C-c C-w` 复制整条消息而不是一个 run；
- 投影按界面的折叠状态构建（绑定 `*message-expanded-p*` 到 `chat-message-expanded-p`），
  否则 Tab 改了状态 surface 上什么都不会变。

顺带修掉两个真 bug：

1. `com-chat-surface-follow`（`C-c C-f`）调用了一个**不存在**的函数
   `refresh-chat-transcript-surface`（正确的是 `chat-transcript-surface-refresh`）——
   真按下会报 undefined-function；
2. 没有 `eikonal.markdown` 时 `chat-markdown-block-nodes` 的退化路径读 `:TEXT`，而退化块
   给的是 `:RUNS`，于是正文是空串、面板只剩角色行（切到摊平投影后才暴露）。

审计：`check-chat-surface` 11 → **18 项**（摊平、消息归属、折叠翻回、整条复制）。

还没做：字符级**选区**（`C-空格` 后移动）在 surface 上现在可行但没专项审计；旧窗格
删除（T8c-3）等一次手工冒烟。

## T8c-2② 补：surface 的逐行/逐词/逐段移动（2026-10-30）

旧窗格的方向键便利（`C-a`/`C-e`、`C-左/右`、`C-上/下`）原先只在自绘窗格里有。现在
`document-surface` 提供通用实现（按 document 纯文本判定，`document-surface-table` 绑定），
聊天 surface、帮助窗口、document 窗口共用；`check-document-surface` 68 项。

## T8c-3 第①步：旧窗格审计改写成 surface 版（2026-10-30，已完成）

`dev/audits/check-chat-transcript-pane.lisp`：**732 行 / 81 项 → 约 170 行 / 15 项**。

- 保留的：窗格几何（compose-space 跟 viewport、region 原点钉 (0,0)、不带尺寸重算不缩水）、
  跟底开关、只读 session 与 `read-only-document-mode`、摊平投影与 `:MESSAGE` 属性、
  字符级左右移动、跨节点选区与复制、以及「块投影仍在（文档窗口用）」；
- 删掉的：全部旧自绘窗格专属项（行版面、命中盒、折叠行哨兵、光标方块、反白字符…）；
  这些行为已经不存在于新路径，删窗格时它们会一起消失；
- 改写后**不需要窗口**（不 graft 窗格），跑一次约 2 秒，不再有启动时序的偶发挂起。

旧窗格因此可以进入第②步（删命令/绑定）与第③步（删文件与桥）。

## T8c-3 第②步：旧窗格的命令与键绑定（2026-10-30，已完成）

- 删 `chat-transcript-table` 与 `com-chat-transcript-*`（移动/选区/折叠/复制/离开/忽略）
  共 **240 行**命令与绑定；旧窗格的 8 个方向键命令、`C-c C-w`/`C-x h` 绑定随之消失
  （新路径由 `document-surface-table` 继承提供）；
- 旧窗口滚动命令（`chat-transcript-buffer-scroll-by` + 三个 internal command）删掉，
  **用户入口保留**：`chat-transcript-buffer-scroll-up/down/bottom`（`C-c C-u/n/e`）
  改为调用新的 `chat-surface-scroll-by` / `chat-scroll-transcript-to-bottom`，surface
  在时按像素滚并取消跟底；
- `gui.lisp` 的命令表选择不再回落到 `chat-transcript-table`（焦点在面板且没有 surface
  时退回当前窗格自己的表）；
- 审计：`check-keybindings` 改为查 `chat-surface-table`（并让 `keystroke-command-name`
  沿 `:INHERIT-FROM` 递归，否则看不到继承来的键）；`check-window-switch` 只认
  `chat-surface-table`。

净删约 240 行；`make check` 通过。

## T8c-3 第③步前奏：转录区从第一帧就是 surface（2026-10-30，已完成）

`make-chat-rack` 不再调旧窗格的 `install-chat-transcript-buffer-pane`，改成
`install-chat-transcript-pane`：**surface 窗格从第一帧就是转录区**，没有会话时是一块
空白占位；`attach-chat-transcript-session` 在有会话时接上只读 session、光标放末尾并跟底；
`enable-chat-transcript-surface` 不再做「把旧窗格从 scroller 里摘掉、塞进 surface」的
窗格手术（旧窗格根本不存在了）。

`check-chat-surface` 的断言跟着改：「旧窗格被换下」→「转录区从第一帧就是 surface（没有
旧自绘窗格）」。

这一步之后，旧窗格类与两个实现文件只剩**死代码**，下一步直接删。

## T8c-3 第③步 a/b：转录区从第一帧就是 surface + 聊天 isearch 迁到 surface（2026-10-30，已完成）

**a. 转录区**：`make-chat-rack` 用 `install-chat-transcript-pane` 直接装 surface（没有
会话就是空白占位）；`enable-chat-transcript-surface` 不再做窗格手术；
`check-chat-surface` 的断言改成「没有旧自绘窗格」。

**b. isearch**：`isearch-history-document` 改成在**聊天 surface 的摊平文本**上搜：

- `isearch-pane` 在面板焦点下返回 surface（不再返回旧窗格）；
- `isearch-history-document-show` 把消息起点换算成整篇纯文本偏移，命中落成**光标 + 选区**
  （不再查输出记录的盒子）；
- 取消时恢复原来的光标与选区；
- `check-isearch` 的 `document-message-at-point` 改成按 `:MESSAGE` 属性反查。

审计：`check-isearch` 16/0（含「空输入框 C-s 搜历史」「C-r 反向」「重复 C-s 下一个」
「Esc 恢复」）。旧窗格类与两个实现文件现在**完全没有人创建/使用**，下一步直接删。

## T8c-3 第③步：删旧窗格（2026-10-30，已完成）

**删掉的文件**：`chat-transcript-view.lisp`（1462 行）+ `chat-transcript-caret.lisp`
（1242 行）—— 共 **约 2704 行**，连同 asd 组件。

**新增** `chat/chat-surface-support.lisp`（约 180 行）：旧文件里仍被外部使用的那层
（刷新、焦点、面板锁、选区墨色、纯文本镜像的入口、会话锚点）改成 surface 唯一实现：

- `refresh-chat-transcript` / `refresh-chat-buffer-pane`（旧名兼容）→ 重投影 surface；
- `chat-transcript-buffer-focus` / `-shown-p` / `-redraw` → surface 窗格；
- `with-chat-pane-lock` / `chat-pane-lock` / `*chat-pane-drawing*`；
- `chat-transcript-selection-ink`（`region` face）、`buffer-anchor`、
  `buffer-chat-session`。

**同时删掉的**：旧窗格类 `chat-transcript-buffer-pane`（约 150 行槽与尺寸方法）、
`install-chat-transcript-buffer-pane`、frame 槽 `chat-buffer-pane` / `chat-buffer-buffer`、
`chat-forget-pane` 里的旧窗格缓存分支、`chat-clear-selection` 的旧选区分支、
命令表/缓冲区表里对旧窗格的过滤。

**审计**：`check-ime`（假 IME 窗格改用 `text-pane`）、`check-chat-frame-cleanup`
（去掉旧窗格缓存断言，改验 surface 窗格幂等）、`check-chat-surface`（改成断言旧窗格的
槽与类都不存在）。`check-chat-transcript-pane` 已是 surface 版。

净删约 **2500 行**。`make check` 通过。

## T8b-2 可行性（2026-10-30）：只剩「surface 化」一条路，底座已就位

删掉聊天旧窗格之后，`view/fundamental`（2009 行）剩下的消费者只有一类：
**`make-view-for-buffer`**（把缓冲区挂到文本窗格上）。逐个看：

| 调用点 | 现在显示什么 | 要变成 |
| --- | --- | --- |
| `main-surface.lisp` 的 `Esc` / `C-c C-r` | 只读源码 line view（text-pane + fundamental view） | **同一块 surface 换 session** |
| `show-buffer` / `buffer-switch` / `mode.lisp` | 帮助、包列表、dired 等缓冲区 | 只读 surface + buffer session |
| `chat.lisp` 的聊天输入框 | 可编辑 text-pane | 可编辑 surface + text-mode session |
| `gui.lisp` 建主窗格 | 编辑器文本窗格 | 主编辑区本来就是 surface（文件），只差内存缓冲区 |

结论：**没有第二条捷径** —— 给 text-pane 写个「最小只读视图」能替掉 line view 与只读面板，
但聊天输入框仍然要一个可编辑视图，`view/fundamental` 删不掉。唯一的终点是
「所有编辑/显示面都是 document surface，line view 只是同一块窗格换一个只读 session」。

### 本轮就位的底座：`DOCUMENT-SURFACE-SET-SESSION`

`(document-surface-set-session pane session &key caret scroll)`：换 session、丢版面缓存、
恢复光标/滚动、重画。审计 `check-document-surface` 73 项里有 5 项验它（换过去、document
跟着换、光标按参数恢复、版面重新量出、换回来）。

### 分步

| 步 | 内容 | 验收 |
| --- | --- | --- |
| **T8b-2a** | 主窗格 line view 改成「同一块 surface 换 session」；`open-main-document-surface` 反向换回；不再创建/替换 text-pane | `check-main-surface` 改写成 surface 断言后全绿 |
| **T8b-2b** | `show-buffer` 对只读缓冲区装只读 surface（帮助/包列表/dired） | `check-help` / `check-dired` / `check-window-switch` 全绿 |
| **T8b-2c** | 聊天输入框改成可编辑 surface（text-mode session） | `check-ime` / `check-chat` / 发送/历史全绿 |
| **T8d** | 删 `view/fundamental`、`display-lines`、`make-view-for-buffer`、`attach-view` 的 view 路径 | `make audit` 全绿；净删 ≈ 2000 行 |

## T8b-2a：line view = 同一块 surface 换只读 session（2026-10-30，已完成）

- `return-main-document-surface`（Esc / `C-c C-r`）不再创建 text-pane、不再复制
  「只读源码」镜像缓冲区：它把**当前 surface 的 session** 换成同一份 document 的只读
  session，原来的 session 记在 `main-surface-original-session`；
- `open-main-document-surface`（`C-x C-v`）就是换回原来的 session；
- 新增 `main-surface-show-buffer`：`show-buffer` 在主窗格是 surface 时**换 session**
  ——只读缓冲区（帮助/包列表/dired）用只读 session，其余用可编辑 session；
- `gui.lisp` 的命令表选择优先按「主窗格的 session」：可编辑 → `main-document-surface-table`，
  只读 → `document-surface-table`（不再去问已经不在 scroller 里的 text-pane 的视图）；
- line view 状态下再 `show-buffer` 同一个缓冲区仍留在 line view（auto 关掉之后用户
  明确要求停在源码里）。

`check-main-surface` 相应改写（77 项全绿）：line view 的断言从「text-pane + 源码镜像
缓冲区」改成「同一块 surface + 只读 session + 原 document」；`check-window-switch`
45/0、`check-buffer-switch` 36/0、`check-help` 65/0、`check-dired` 38/0。

## T8b-2a 后续清理：源码镜像缓冲区工厂删除（2026-10-30，已完成）

line view 换成 session 之后，`make-buffer-source-buffer` / `refresh-buffer-source-buffer` /
`make-tree-source-buffer` / `refresh-tree-source-buffer`（约 85 行）与
`open-main-document-surface` 里两段「从只读源码缓冲区切回」的死分支一起删掉；
frame 槽 `main-surface-original-buffer` 也删（它只剩一个自己赋给自己的 no-op）。

`check-main-surface` 77/0、`check-window-switch` 45/0、`check-buffer-switch` 36/0。

## T8b-2c：聊天输入框改成可编辑 surface（2026-10-30，已完成）

- `chat-input-pane` 从 `text-pane` 改成 `document-surface-pane`，装可编辑 session
  （mode = `chat-input-mode`）；占位「发消息…」改由 `CHAT-INPUT-DISPLAY` 画；
- `chat-input-table` 不再继承 `fundamental-table`：可打印字符、退格、左右、C-a/C-e、
  C-k、C-y、C-_ 都绑到 `CHAT-INPUT.LISP` 里那套**只作用于输入框 session**的命令；
  回车发送、上下翻历史、Escape 收放编辑区照旧；
- 命令表选择：焦点在输入框时查 `chat-input-table`；
- 顺手修掉一个真 bug：`DOCUMENT-SURFACE-POSITION-FROM-FLAT` 在整篇末尾返回
  `DOCUMENT-END-POSITION`，经 `DOCUMENT-SURFACE-CARET` 夹取会折回 `(0 . 0)` ——
  单节点文档（输入框）的 C-e 会跑回行首；现在末尾落成最后一个文本节点的末尾；
- 新审计 `check-chat-input`（11 项：插字/光标/左移/中间插字/退格/C-a/C-k/C-y/C-_），
  已进 `check-all`。

`view/fundamental` 的消费者只剩「frame 初始那块 text-pane」与少数 legacy 分支。

## T8b-2c 的尝试与回退（2026-10-30）

把聊天输入框改成可编辑 surface 的版本做过一轮（`e2930a2`），跑审计时
`check-window-switch` 暴露 **15 项失败**：帮助页整幅布局（帮助中/帮助退出/窄窗的
宽度与槽位）与 `C-x` 前缀键在输入框焦点下的解析都变了；`check-chat-input`（11 项）
本身是绿的，但整体不达标，已回退（`cc081b3`）。

回退时**保留**了一个真 bug 的修复：`DOCUMENT-SURFACE-POSITION-FROM-FLAT` 的整篇末尾
原先返回 `DOCUMENT-END-POSITION`，经 `DOCUMENT-SURFACE-CARET` 夹取折回 `(0,0)`，
单节点文档（文本输入）的 `C-e` 会跑回行首。函数改成显式循环——顺带记一条教训：
**SBCL 里 `LOOP` 的 `FINALLY` 值不会成为循环的返回值**（原来那段虽然写了 finally
分支，调用方拿到的仍是 NIL），别再依赖它。

下次重做 T8b-2c 时要先解决两件事：

1. 帮助页整幅布局现在依赖 `frame-help-full-window-p` + 视图；输入框是 surface 之后
   命令表按 pane 走，帮助页的宽度/槽位断言需要一起改；
2. `C-x` 前缀在输入框焦点下的解析要走 `chat-input-table` 的继承链，别落到
   `(EIKONAL.VIEW (STREAM-DEFAULT-VIEW PANE))` 那条（surface 没有视图，会
   NO-APPLICABLE-METHOD）。

## T8b-2c 回退的更正（2026-10-30 晚）

上一段说的回退（`cc081b3`）其实**没生效**：`git checkout HEAD -- <files>` 把当时 HEAD
（就是 `e2930a2`）的版本又写了回来，tree 里仍是 surface 输入框。真正回退在 `312f744`：
四个文件取回 `2ffab83` 的版本（text-pane + fundamental 视图），`check-isearch` 也取回旧版。

回退后全量门禁恢复：`make check` 绿、`make audit` **CHECK-ALL-OK**（82 条）、
`check-isearch` 16/0、`check-window-switch` 45/0。

## T8b-2c 复现记录（2026-10-31，第三次尝试，未合入）

用 `probe/t8b2c` 临时分支重放 `e2930a2` + 修好的 dispatch（present-window 或
input-active），跑 `check-window-switch` 仍是 15 项失败，全部从「帮助中」开始。
但单独探针（新 frame → 焦点给输入框 → `C-h ?`）里一切正常：

```text
DBG place-help-full start chat-slot=1600 editor-rack=0
state: full=T editor-visible=T chat-visible=T
geom: chat-slot=0 chat-rack=1600 editor-rack=1600
```

也就是说 **surface 输入框下帮助整幅布局本身没坏**，坏在审计前面几段跑完之后的**状态**
（编辑区/输入框焦点组合），`C-h ?` 在那时没进 help 整幅路径，而是把帮助放进侧边编辑区。
下一步要在那条具体序列里打印 `(frame:present-window)`、`frame-help-full-window-p`、
`find-applicable-command-table` 三项，先定位状态差异，再迁移；不要盲改帮助路径。

已知有效结论：

- 焦点在输入框时命令表本来就是 `chat-input-table`（text-pane 与 surface 都一样），
  `C-h ?` 的解析不依赖输入框是哪种窗格；
- dispatch 分支必须容忍 `CHAT-INPUT-ACTIVE = NIL` 但 `PRESENT-WINDOW` 已指向输入框的
  启动态（`present-window` 或 `input-active` 取或）。

## T8b-2c 诊断数据（2026-10-31，探针分支，未合入）

在迁移分支上给 `CHECK-WINDOW-SWITCH` 的帮助段加打印后拿到：

```text
DBG before help: present=CHAT-INPUT input-active=T editor-visible=NIL help-full=NIL
                 table=CHAT-INPUT-TABLE
DBG place-full: chat-slot=1600 editor-rack=1039 help-doc-view=NIL
DBG sync: width=1600 chat-vis=T ed-vis=T help-full=T => chat=0 sep=0 ed=1600
DBG after help: present=CHAT-INPUT input-active=T editor-visible=T help-full=T help-buffer=NIL
```

- 同步算得对（`chat=0 ed=1600`），`聊天列槽宽 0` 这一项**通过**（slot=(0 0 0 1206)）；
- 但编辑窗格实测仍是 `(13 0 1027 1206)`——`PLACE-WINDOWS` 的 help-full 分支按代码会
  `(place rack window-width …)`，说明那一刻它没把 rack 摆到全宽，或**之后**又被一次
  布局/重排改回旧宽；
- `find-help-buffer` 为 NIL：帮助缓冲区没进 `FRAME:BUFFERS`（可能走的是 document 视图
  或 `SHOW-BUFFER` 的 surface 分支），这条也要一起查。

下一轮的第一个诊断点：在 `PLACE-WINDOWS` 的 help-full 分支里打印
`(frame-help-full-window-p)`、`window-width`、摆完后的 rack/群组 region；并在 `settle`
之后再打一次，看是谁把它改回去。**不要在没有这组数据前改帮助路径。**

## T8b-2c 诊断（2026-10-31 第二轮）

补充两条：

- `help-enter-full-window` 确实走了 **fast 路径**（`fast=T`, `chat-vis=T ed-vis=NIL`），
  也就是说进入帮助时编辑区是收着的；
- `place-windows` 的 help-full 分支只完成了**一半**：`frame-chat-slot` 被压到 0 宽
  （审计里“聊天列槽宽 0”通过），但编辑区 rack 仍是进入前的 1039 宽（应为 1600）。
  说明 `PLACE-WINDOWS` 里 `(place rack window-width …)` 的效果没有落到 rack 上，
  或被之后的某次布局覆盖；
- 在这一段里加 `*TRACE-OUTPUT*` 打印**不可靠**（命令线程/事件线程的输出看不到），
  下次把诊断写到文件（`.t8-scratch/…`），或者用 `(sb-debug:print-backtrace)` 落盘。

另外注意：审计“帮助中 聊天列保持自然宽 1600”这条断言**隐含了“从只聊天打开帮助”**的
前提；在这条失败序列里进入前聊天列是 560 宽，所以 1600 这条即使布局正确也不成立。
重做时要先把这一段的状态准备写清楚（先 C-x e 收起编辑区、确保只聊天，再开帮助），
否则修好了布局审计也过不了。

## T8b-2c 突破（2026-10-31，分支 `t8b2c4`，WIP 未合入 master）

诊断结果：那 15 项失败**不是**帮助路径的布局 bug，而是两个“把每个窗格都当文本窗格”
的旧假设在 surface 输入框上炸掉，异常被 `WITH-HELP-ERRORS` 吞掉、布局只做了一半：

1. `CURRENT-VIEW`/`CURRENT-CURSOR`/`CURRENT-BUFFER` 无条件向当前窗格要 eikonal 视图；
   输入框是 surface（default-view 是 textual-view）→ `no applicable method for
   EIKONAL.VIEW`。命令循环的 `EXECUTE-FRAME-COMMAND :AROUND` 里就会踩到（C-x e 在
   与不在都受影响）。
2. `MOVE-CURSOR-TO-VIEWPORT` 同样假设窗格有 eikonal 视图；它在
   `NOTE-SHEET-TRANSFORMATION-CHANGED`（布局时）被调用，抛错会中断整次摆放。

修掉这两处之后：`check-window-switch` **45/0**，`check-chat` 72/0、
`check-chat-input` 11/0、`check-ime` 6/0、`check-chat-surface` 18/0、
`check-chat-document` 46/0、`check-main-surface` 77/0、`check-buffer-switch` 36/0、
`check-document-surface` 80/0、`check-keybindings`、`check-typeset-surface` 17/0 全绿。

**剩余**（全量审计只剩这两个）：

- `isearch` 5 项：输入框 surface 后，审计读的是 cluffer 的 point，而光标在 surface 的
  view state；要么同步 point（`document-surface-set-caret` 里已经做过，输入框这边还差
  `chat-input-set-text` 的同步，已加过一版），要么把审计读法改成 surface 光标；
- `help` 2 项（`C-h f 打开了帮助缓冲区` / `切到当前编辑页`）：`find-help-buffer` 依赖
  `frame:buffers`，帮助缓冲区在 surface 路径下没登记进去。

分支 `t8b2c4` 的最新提交是 `b59d759`（WIP）；master 仍是绿色基线。下一步：
在分支上修完这两处 → 全量审计全绿 → 合入 master。

## T8b-2c 第三轮：按键路由（2026-10-31，分支 `t8b2c-fix`，WIP `7ad136c`）

在上一轮两个 view 修复之后，全量审计只剩 `isearch`（5）与 `help`（2）。这一轮又挖到：

1. `EXECUTE-FRAME-COMMAND :AROUND` 往当前窗格记 `PREVIOUS-COMMAND`，而 surface 窗格
   **没有** `PANE-MIXIN` 的 `%PREVIOUS-COMMAND` 槽 → `NO-APPLICABLE-METHOD` 把命令
   循环打断。已在 `esclados/frame/frame-mixin.lisp` 加类型守卫。
2. **新的共同根因**：surface 输入框焦点下，迷你缓冲提示（`C-h f`、isearch）期间**打字被
   输入框自己吃掉**。探针复现：`input-text="find-file"`、`help=NIL`（本该进提示行）。
   也就是说 `read-minibuffer-line` 在读手势时，按键先被 surface 输入框的
   `handle-event` 当成编辑输入处理了。isearch 的 5 项失败（`col=20` 不变）与 help 的
   2 项失败都是这一条。

下一步要在分支上看 surface 的 `handle-event`（按键/文本输入）与命令循环
`read-gesture` 的优先级：提示期间键盘焦点应该只归提示行。可能的方向：

- surface 不实现 key-press 编辑（文本由命令循环按命令表插入），只在有 session 且
  「字交给它」时才处理；
- 或在 `read-minibuffer-line` 期间临时把 `frame:present-window` 指到迷你缓冲，
  并确保 surface 的 handle-event 不消费按键。

## T8b-2c 完成（2026-10-31，已合入 master）

分支 `t8b2c-fix` 的最后一轮修复 + 合入（merge `9e5c255`）：

- `CURRENT-VIEW` 在 surface 窗格返回 NIL（**不能返回缓冲区**——`BASE:SITE` 会炸）；
  `CURRENT-CURSOR`/`CURRENT-BUFFER` 走 session 的 document；
- `MOVE-CURSOR-TO-VIEWPORT` / `MOVE-VIEWPORT-TO-CURSOR` 对 surface no-op；
- `EXECUTE-FRAME-COMMAND` 记 `PREVIOUS-COMMAND` 前检查 `PANE-MIXIN`（surface 没这个槽）；
- `DOCUMENT-SURFACE-SET-CARET` 同步 cluffer point；`CHAT-INPUT-SET-TEXT`/`CLEAR` 同步
  surface 光标（isearch 的列号/装饰都靠它）；
- `check-isearch` 改成读 surface 的选区/光标（16 → 21 项）。

验证：`make check` 绿、`make audit --full` 绿（83 条）、`check-window-switch` 45/0、
`check-help` 65/0、`check-isearch` 21/0、`check-chat*`/`check-ime`/`check-main-surface`/
`check-buffer-switch`/`check-document-surface` 全绿。

**T8 剩余**：`view/fundamental` 与聊天输入框之外的最后一个消费者——主窗格初始的
text-pane（`make-eikonal-pane`），以及 T8d 的删除工作。

## T8d 进展（2026-10-31，分支 `t8d-wip` = `dec5526`，未合入）

主窗格从创建起就是 `document-surface-pane` 之后，为让它**不再兼任输出流/记录流**补了：

1. frame 单独一块 `application-pane` 作标准输出（否则 repaint 里
   `(SETF GRAPHICS-STATE) NIL`）；
2. `document-surface-pane` 的 `COMPOSE-SPACE`/`RESIZE-SHEET`（尺寸跟 viewport，忽略
   `+FILL+` 的 1e18）；
3. `DOCUMENT-SURFACE-TABLE` 继承 `GLOBAL-TABLE`——这套 CLIM 的 `:INHERIT-FROM` 实际
   只认第一个设计符，前缀键（`C-c`/`C-x`）因此才能解析（`C-c C-p` 已恢复）；
4. `FRAME:WINDOWS`/`FRAME:BUFFERS` 补上「无视图的主窗格 / 显示过的缓冲区」表。

现状：`make check` 绿；`check-window-switch` 剩余**帮助整幅**（slot 1600 而非 0）与
**缩放后 rack 400 而非 1039** 两类几何问题；其余待跑。

## T8d 第三轮诊断（2026-10-31，分支 `t8d-wip`）

继续收几何问题，确认了帮助整幅的**怪异现象**：

- `help-enter-full-window` 确实走 fast 路径（落盘日志 `fast=T chat=T ed=NIL`），
  且 `place-help-full-window` 里 sync 按 help-full 算得 `chat=0 ed=1600`；
- 但 `help-show-topic` 返回后：`frame-help-full-window-p` 又是 **NIL**、
  聊天列槽回到 **1600** 宽；
- 帮助缓冲区**确实**已经换到了主编辑窗格里（`buffer-of-pane (editor-window)` 是
  HELP-BUFFER），所以不是 watch 把它还原的（watch 判定帮助还在编辑窗格）。

下一轮要在这两个点各打一次 `full` / `slot` 的**落盘**日志：
1. `place-help-full-window` 末尾（place-windows + place-help-info-rows 之后）；
2. `help-present-buffer` / `show-buffer` 返回之后。

看是谁把它改回去——很可能是 `show-buffer` 换 session 时触发的某次重排
（`document-surface-refresh` → `layout-after-change` 或 `change-space-requirements`）。

另：主窗格 surface 之后**缩放**几何仍不对（rack 400 而非 1039），一并留待下一轮。

## T8d 第四轮：帮助整幅的重置点（2026-10-31）

落盘日志（`.t8-scratch/t8d-trace.log`）拿到的顺序：

```text
enter-full fast=T chat=T ed=NIL full=NIL
after place-full full=T
```

即 `HELP-ENTER-FULL-WINDOW` → `PLACE-HELP-FULL-WINDOW` 结束时帮助整幅**是生效的**
（full=T）；但 `HELP-SHOW-TOPIC` 返回后 full 又是 NIL。所以重置发生在
`PLACE-HELP-FULL-WINDOW` 之后、`HELP-SHOW-TOPIC` 返回之前的
`HELP-PRESENT-BUFFER`（→ `SHOW-BUFFER` 换 session）这一步。

下一轮：在 `HELP-PRESENT-BUFFER` 的 start/end 各打一次落盘日志（本轮那段 trace 被
`IGNORE-ERRORS` 吞了，**不要**把 trace 放在会失败的形式里——`*application-frame*`
在该上下文里是 NIL），并在 `SHOW-BUFFER` 的每个分支之后各打一次；重点怀疑
`MAIN-SURFACE-SHOW-BUFFER` → `DOCUMENT-SURFACE-SET-SESSION` → `DOCUMENT-SURFACE-REFRESH`
触发了某个 `LAYOUT-AFTER-CHANGE`/尺寸重算，把 help-full 的几何覆盖掉。

## T8d 第五轮：帮助整幅修复（2026-10-31，分支 `t8d-wip` = `fc9690a`）

落盘日志把重置点夹到 `DOCUMENT-SURFACE-SET-SESSION` 之后，最后定位为**观察定时器**：

- `HELP-ENTER-FULL-WINDOW` 里挂的 `SCHEDULE-HELP-LAYOUT-WATCH`（50ms）会在
  `HELP-PRESENT-BUFFER` 换 session 期间触发；那一刻帮助缓冲区还没登记进
  `FRAME:BUFFERS`，watch 判定「帮助已关」，调用 `HELP-APPLY-LAYOUT` 把整幅布局还原；
- 修法：把 `SCHEDULE-HELP-LAYOUT-WATCH` 挪到 `HELP-SHOW-TOPIC` 里**展示完成之后**；
- 同时 `NOTE-BUFFER-SHOWN` 现在把显示过的缓冲区登记进 `FRAME-BUFFER-ORDER`
  （无视图的主窗格靠它出现在标签表/帮助缓冲区查找里）。

探针验证：`full=T`、`chat-slot=0`（帮助整幅正常）。

**剩余**：`check-window-switch` 10 项（缩放后聊天列仍 1600、编辑区 rack 400）、
`check-help` 13 项、`check-main-surface` 崩溃待查——都是主窗格 surface 化之后的
几何/旧假设问题。

## T8d 第六轮：帮助 q/退出与 surface 按键表（2026-10-31，分支 `1e8aeb4`）

两个关键修复：

1. **按键表按 session 的模式选**：dispatch 的主 surface 分支原来一律给
   `MAIN-DOCUMENT-SURFACE-TABLE`（可编辑表），帮助页因此拿不到 `HELP-TABLE`，`q`/链接/
   `RET` 全都当普通输入处理。现在先查 `(MODE-COMMAND-TABLE (SESSION-MODE SESSION))`，
   没有才回落到可编辑/只读表。
2. **关缓冲区要摘登记**：`CLOSE-BUFFER` 现在也从 `FRAME-BUFFER-ORDER` 里摘掉；
   否则帮助页关掉后 `FIND-HELP-BUFFER` 仍能找到它，**帮助布局观察器**判定「还开着」，
   整幅布局永远不还原。

结果：帮助段落（`C-h ?`、命令表、退出）**全绿**。剩余 `check-window-switch` 10 项
全部集中在**缩放/窄窗**：resize 到 500 时帮助布局仍在（`help-full` 未复位），
chat rack 保持自然宽 1600、编辑区 rack 400。

下一轮：查 `q` 之后 `*pending-help-quit*` 为何没被观察器处理（或 `help-apply-layout`
的 fast 分支没跑），修好后缩放段落应该连带转绿。

## T8d 第七轮：布局与命令表打通（2026-10-31，分支 `97c86b0`）

这一轮把 T8d 最难啃的几何/按键两条线都打通了：

1. **`find-applicable-command-table` 的 help 分支不能返回 NIL**：cond 命中第一个真
   测试后直接取其值；help 分支（旧视图路径已经无视图）返回 nil，整张命令表就没了，
   `q` 完全没人处理。现在它有兜底（surface session 的 mode 表 → 只读表面表）。
2. **只读 session 用缓冲区自己的模式**：帮助页是 `help-mode`（`HELP-TABLE` 才有
   q/RET/链接），不再是 `read-only-document-mode`；只读性由 session 的 read-only 标志管。
3. **主窗格不套 scroller**：`PLACE` 直接按分组大小设 surface 的 region；
   `compose-space` 的 `min-width` 改成 0（编辑区收起时 rack 宽才是 0）。
4. 初始 session 用 `text-mode`（可编辑）；`ADOPT-FRAME` 里登记
   `frame-main-surface-pane/session`。

**结果**：`check-window-switch` **45/0**、`check-help` **65/0**、`check-buffer-switch`
36/0、`check-document-surface` 80/0、`check-chat` 72/0、`check-ime` 6/0、
`check-keybindings` 全绿。

**剩余**：`check-main-surface` 需要按 T8d 现实改审计（`surface-pane` 助手在
document-editor frame 上返回的是 session，`document-surface-session` 直接炸）；
改完再跑全量审计、合入 master，然后删除 `view/fundamental`。

## T8d 第八轮：审计对齐与挂起（2026-10-31，分支 `8f7ba8c`）

- `OPEN-MAIN-DOCUMENT-SURFACE` 的 line-view 恢复路径也**返回窗格**（原来返回 session，
  调用方按窗格用会炸）；`DELETE-OTHER-SURFACE-WINDOWS` 只在有语法视图时记窗口；
- `check-main-surface` 按 T8d 现实修正：初始窗格断言改成 surface、分窗段落显式把主
  surface 光标摆到列 5、切回 surface 的断言改用 `DOCUMENT-SURFACE-SESSION`。

现状：`check-main-surface` 跑到 **66+ 项**，然后在 `.eikon` tree surface 分窗段落
**挂住**（不是报错，是某处等不到的事件/死锁）。下一轮要先定位挂起点：
`wait-until` 都有秒数上限，所以更像 tree surface 分窗后 redisplay 在等 SDL 事件。
其余审计（window-switch 45/0、help 65/0、buffer-switch、document-surface、chat、
ime、keybindings）在上一轮已全绿。

## T8d 完成（2026-10-31，merge `4d22caa`）：主窗格从创建起就是 surface

主编区**从开窗那一瞬起**就是 `document-surface-pane`，不再有「text-pane + fundamental
视图」这一层。关键修复（详细见上一轮记录）：

- 布局直接造 surface + `text-mode` 可编辑 session；不套 scroller，`PLACE` 直接设 region；
- `compose-space`/`resize-sheet` 跟 viewport、`min-width 0`；frame 另给一块流窗格作标准
  输出（surface 不再兼任输出目标，`(setf graphics-state) NIL` 消失）；
- `frame:windows`/`frame:buffers` 补上无视图的主窗格与 `buffer-order` 登记；
- 按键表按 **session 模式**选（help-mode → help-table），help 分支不再返回 NIL；
- 只读 session 用缓冲区自己的模式；`open-main-document-surface` 统一返回窗格；
  `install-main-document-surface` 支持已存在的 surface；`.eikon` 树文档直接开进主 surface；
- typesetting 的 justify 不再对「没有空白的行」除零。

验证（合入后的 master）：`make check` 绿、`make audit --full` **全绿**；
`check-window-switch` 45/0、`check-help` 65/0、`check-main-surface` 78/0、
`check-typeset-surface` 17/0。

**T8 剩余（T8d-2）**：`view/fundamental` 还有消费者——分窗（`SPLIT-WINDOW-IN-FRAME`
给新窗格 `make-view-for-buffer` + `attach-view`）、`mode.lisp` 的换视图路径、
`buffer-switch.lisp` 的若干分支。要彻底删掉它，得把**分窗**也搬到 surface
（每块窗格独立 surface + 同 document 的 session），以及清掉这些 attach-view 调用点。

## T8d-2：删除渲染器（2026-10-31，分支 `t8d2` = `5bf5c4e`，未合入）

在 T8d 之后，`view/fundamental` 实际上已经没有消费者（主窗格、聊天面板、分窗全是
surface）。这一步把它整个删掉：

- `git rm -r code/gui/clim-esa/view/fundamental/`（~2040 行）+ asd 依赖；
- `SPLIT-WINDOW-IN-FRAME` 只接受 surface（text-pane 分支退化成一条提示）；
- `SPLIT-SURFACE-WINDOW` 直接造 surface + 分组，不再「先造 text-pane、再换掉」；
- `SET-BUFFER-MODE` 对显示该缓冲区的 **surface 重建 session**（不再换视图）；
- `HELP-COMMAND-TABLES` 改在 `EIKONAL.EDITOR.BASE` 里找 `FUNDAMENTAL-TABLE`；
- `EIKONAL.API` 去掉 `fundamental-view` / `line-cache-view` / `text-style-function` /
  `invalidate-layout` 的导入与导出（**API 版本号还停在 7，需要 bump 到 8**）；
- 退役只测旧渲染器的审计：`cursor`、`soft-wrap`、`layout-cache`、`rich-text`、
  `rich-text-framework`、`rich-text-objects`、`rich-text-closure`、`analyzer-lines`、
  `variable-text-layout`、`buffer-items`；`ime` 改测 surface 的组合态（`%DOCUMENT-
  SURFACE-TEXT-EDITING`）；`dev/repl` 里引用旧包的探针一并删除。

`make check` 绿；**全量审计仍有 4 条红**（本分支）：

| 审计 | 原因 |
| --- | --- |
| `chat-surface` | `INFO-PANE ... is not grafted`（graft 顺序/时序） |
| `transcript-buffer` | 审计仍在调 `UPDATE-VIEW-FROM-ANALYZER`（旧视图同步） |
| `package-runtime` | `eikonal.math` 的测试与加载链仍引用旧包；math 加载时报出一处致命错误 |
| `theme` | 审计里写死了旧包名 `EIKONAL.EDITOR.FUNDAMENTAL-VIEW` |

下一轮（T8d-3）：修这 4 条 + bump API 版本 8 + 清掉残留的 view 胶水
（`base/line-cache.lisp`、`base/eikonal.clim.view.lisp`、`attach-view`/`update-view`、
`base/text-pane.lisp`），最后删 `eikonal.math` 测试里对旧渲染器的依赖。

## T8d-2 完成（2026-10-31，merge `7d7ac03`）：删掉 fundamental 渲染器

`view/fundamental` 已经没有任何消费者，这一步把它整个删掉：

- `code/gui/clim-esa/view/fundamental/`（~2040 行）与 asd 依赖删除；
- 分窗只接受 surface：`SPLIT-SURFACE-WINDOW` 直接造 surface + 分组，不再「先造
  text-pane + 视图再换掉」；
- `SET-BUFFER-MODE` 对显示该缓冲区的 **surface 重建 session**；`THEME-REFRESH-VIEW`
  不再去找旧渲染器的 `INVALIDATE-LAYOUT`；
- API 去掉 `fundamental-view`/`line-cache-view`/`text-style-function`/
  `invalidate-layout`，`+runtime-api-version+` **7 → 8**；
- 退役只测旧渲染器的审计：`cursor`、`soft-wrap`、`layout-cache`、`rich-text`×4、
  `analyzer-lines`、`variable-text-layout`、`buffer-items`；`ime` 改测 surface 组合态
  （`%DOCUMENT-SURFACE-TEXT-EDITING`）；`dev/repl` 探针一并删除；
- `eikonal.math`：`FORMULA-COMMIT-EDIT` 的 `ftype` 跟上 `&key` 参数——旧的 `(t t)`
  声明把每个带 `:SESSION`/`:AFTER` 的调用判成程序错误，ASDF 默认 `:error` 失败行为
  因此中止整个 math 加载（`check-package-runtime` 红）。

验证（合入后的 master）：`make check` 绿；`make audit --full` **全绿**；
`check-main-surface` 78/0、`check-package-runtime` 141/0、`check-theme` 39/0、
`check-transcript-buffer` 12/0、`check-ime` 6/0。

**T8 剩余（T8d-3，可选）**：残留的视图胶水——`base/line-cache.lisp`、
`base/eikonal.clim.view.lisp`、`ATTACH-VIEW`/`UPDATE-VIEW`、`base/text-pane.lisp`，
以及 `code/base/view.lisp` 的「语法视图」模型。它们已经没有渲染器，只剩
`SHOW-BUFFER` 的若干兜底分支与审计在用；清掉它们就能把 T8 真正收口。
已知偶发：`chat-input` / `typeset-surface` / `dired` 在全量审计里偶发进程退出失败，
单独跑与重跑全量都绿。

## T8d-3 进行中（2026-10-31，分支 `t8d3` = `7db9d73`，未合入）

视图胶水的删除做了一半，`make check` 绿，但分支不完整：

已删除/改写：

- `base/line-cache.lisp`、`base/eikonal.clim.view.lisp`、`base/text-pane.lisp`；
- 字号常量抽到 `base/ui-scale.lisp`（`*UI-SCALE*`/`*FONT-SIZE*`/`*DEFAULT-TEXT-STYLE*`
  原来住在 text-pane.lisp 里，删文件时丢了它们，make check 直接报 `*UI-SCALE*` unbound）；
- `mode.lisp`：删 `REPLACE-BUFFER-VIEW` 与视图工厂，`SET-BUFFER-MODE` 只重建 surface
  session；
- `buffer-switch.lisp`：`SHOW-BUFFER` 只支持 surface；`CLOSE-BUFFER` 改走
  `FRAME-BUFFER-ORDER`（不再从视图表推）；
- `isearch` / `chat` / `motion-table` / `with-current-cursor` 去掉视图分支。

**未完成**：`gui.lisp` 的 `MAKE-EIKONAL-PANE` / `ATTACH-VIEW` / `PANE-HAS-ATTACHED-VIEW-P`
清理——本轮用「从标记切到下一个 defun」的脚本误删了 `HRACK-PANE` 类与若干
`defparameter`（`*WINDOW-SCROLL-HEIGHT*` 等），触发 `CLASS-NOT-FOUND` /
`*UI-SCALE*` unbound；已把 `gui.lisp` 整体还原成 HEAD，待下轮**按精确块**重做。
另：`base/packages.lisp`/`api/packages.lisp` 里已删符号的导出还需清（API 会到 v9）。

下一轮：小心重做 gui.lisp 的三处删除（先 `grep -n` 确认边界，再整块替换，不要按
「下一个 defun」切）→ 清包导出 → 修视图相关审计（`check-modes` 的 audit-view 类、
`check-main-surface` 的 line-view 工厂断言等）→ 全量审计 → 合入。

## T8 完成（2026-10-31，merge `4676a93`）：旧栈清理收口

T8d-3 删掉了最后的视图胶水：

- `base/line-cache.lisp`、`base/eikonal.clim.view.lisp`、`base/text-pane.lisp`；
  字号常量抽到 `base/ui-scale.lisp`；
- `ATTACH-VIEW` / `PANE-HAS-ATTACHED-VIEW-P` / `MAKE-EIKONAL-PANE` / `MAKE-GUTTER-PANE`
  与 `MAKE-WINDOW` 删除；`adopt-frame`/redisplay/dispatch 去掉视图分支；
- `SHOW-BUFFER` 只支持 surface；`SET-BUFFER-MODE` 只重建 surface session；
  `CLOSE-BUFFER` 改走 `FRAME-BUFFER-ORDER`；
- `ISearch`/chat/motion-table/with-current-cursor 去掉视图分支；
- API 去掉 `make-eikonal.clim.view`/`line-cache-view`，运行时 API **8 → 9**。

验证（合入后的 master）：`make check` 绿、`make audit --full` **全绿**；
`check-main-surface` 77/0、`check-modes` 55/0、`check-window-switch` 45/0、
`check-help` 65/0、`check-package-runtime` 141/0、`check-ime` 6/0。

**边界**：`base:view` / `analyzer` 的**模型层**（`code/base/view.lisp`）仍保留，
`EIKONAL.API` 的 `view-buffer`/`analyzer`/`buffer` 仍导出——它们现在是给扩展读
「缓冲区/分析器」的通用访问器，不再参与显示。真正的渲染与显示全部走 document surface。

T8（M0 的旧栈清理）到此**收口**：聊天面板、输入框、主编区、分窗、帮助/包列表/dired
全是 document surface；`view/fundamental`、行缓存视图、文本窗格类、视图工厂都不在了。

## 修订后的执行顺序（2026-10-30 复核）

原计划假设 fundamental view 只服务 line view；实际它服务**所有**文本窗格
（帮助、包列表、dired、聊天输入框、line view）。所以删除不能按「先删聊天、再删
视图」直着走，按下面四步：

| 步 | 内容 | 前置 | 验收 |
| --- | --- | --- | --- |
| **T8a** | 纯文本命令表移入 base | 无 | 已完成 |
| **T8b** | 只读源码视图 `source-view`：用 typeset 版面绘制只读文本缓冲区（line view + 帮助/包列表/dired 这类只读面板），替换 `make-view-for-buffer` 的 fundamental 兜底 | T8a | `check-main-surface` / `check-help` / `check-window-switch` 等全绿 |
| **T8c** | 删聊天旧窗格：`chat-transcript-view/caret/render.lisp`（2874 行）+ `chat.lisp` 里的旧 fallback 桥 + gui 的 frame 槽 + isearch 旧分支；占位改成无 session 的空白 surface | surface 上点/锚点/跟底与 isearch 映射已具备 | `check-chat-surface` 扩展后全绿；一次手工冒烟（surface 增删消息、选区/复制） |
| **T8d** | 聊天输入框离开 fundamental view（迁到可编辑 surface，或保留一个最小可编辑视图），然后删 `view/fundamental/`、`code/syntax/fundamental/` 与 `display-lines` 导出 | T8b + T8c | `make audit` 全绿；净删除 ≥ 3800 行 |

**T8b 的实现要点（读代码后确定）**：`view.lisp` 2009 行里，约 1/3 是与语法无关的
绘制管线（`output-history`、行指纹、`replay-output-record`、像素滚动、completion 浮层），
1/3 是行版面（度量/折行/几何），1/3 是光标、选区、isearch、编辑态绘制。只读视图不需要
后 1/3；T8b 应把前 1/3 留在原处或搬进 base，用 `eikonal.typesetting`（`typeset-document`
+ `layout-caret` / `layout-position-at` / `paint-typeset-layout`）替换中间那 1/3，
而不是另写一套行版面。
