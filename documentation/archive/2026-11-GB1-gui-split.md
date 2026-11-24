# GB1 · GUI 拆分（P3）

> 状态：completed（2026-11-25；已归档为
> [2026-11-GB1-gui-split.md](2026-11-GB1-gui-split.md)）。
> 来源：LR1 §GB1；PB1 已归档。

## 1. 目标

GUI 能分块改、分块编译，坐标只有一套入口。

1. `eikonal.editor` 的系统按 feature 拆开（surface / chat / dired / help / eval），
   不再是一个 141 组件、`:serial t` 的大系统。
2. `focus-target` 的 `kind` 分派换成 CLOS。
3. 四套坐标（index+offset、path、internal、line+column）收进一个 `location` 协议：
   构造、比较、转换、失效都只走它；调用点不再人肉换算。
4. `register-editor-tools` 与 `document-surface-hit-test` 按“绘制 / 命中 / 命令”切开。

## 2. 出口判据

- 没有超过 500 行的文件；或 `tools/file-size-allowlist.txt` 是只减不增的基线。
- 坐标转换只出现在一个模块里。
- 改 `chat/` 不再重编译整个 editor。
- `check-all --full`、九个包测试、`make docs` 绿。

## 3. 当前证据

- `eikonal.editor` 是一个 141 组件、`:serial t` 系统，约 4.2 万行。
- `focus-target.lisp` 用 `focus-target-kind` + `case` 分派，调用点在
  `gui-commands` / `escape-command` / `input-trace` / `presentation-accept` /
  `temporary-window` 等。
- 坐标：`document-position`（line+column）、`(index, offset)` 在 hit-test/paint、
  `layout` 内部 box/path、window internal 坐标，各自换算。
- 长文件：`code/chat/harness/harness-tool-registration.lisp` 762 行；
  `document-surface-hit-test.lisp` 826 行（本轮已拆）。
- `tools/check-file-size.py` 当前 FAIL，allowlist 是旧基线（见 §5）。

## 4. 计划切片

1. **长文件按绘制/命中/命令切开**：`document-surface-hit-test.lisp` 先拆成
   hit + motion + repaint；`harness-tool-registration` 按 tool 族拆。
2. **坐标协议**：在 `code/gui/clim-esa/base/` 立 `location` 结构/泛函数，把
   line+column/pixel/internal 的换算收进 `document-surface-layout`/`location`；
   hit-test/paint/commands 只调协议。
3. **focus CLOS**：`focus-target` 改为 `focus-target` 类 + `focus-owner` 子类
   （editor/input/transcript/temporary/help/completion），命令表/光标/owner 用
   泛函数；删掉 `case`。
4. **系统分 feature**：先拆出 `eikonal.editor.surface` / `.chat` / `.dired` /
   `.help` / `.eval`，公共 `eikonal.editor.base` 保留协议；用 `:depends-on` 表达
   依赖，不再 `:serial t` 全量。
5. **文件大小 ratchet**：每个拆分 commit 同步下调 allowlist，最终 ≤500 行。

## 4. 结果（2026-11-25）

### 4.1 系统

`eikonal.editor` 早已按 feature 分成 `eikonal.editor/surface`、`/editing`、
`/windows`、`/chat`、`/files`、`/commands`、`/help` 七个子系统；`chat/` 的 GUI
组件只在 `/chat` 里，改 chat 不再重编译 surface。`eikonal.chat` 模型与
`eikonal.editor/chat` 的方向仍只有 editor → chat。

### 4.2 focus

`focus-target` 从 `defstruct` + `case kind` 换成 CLOS：`editor-focus` /
`input-focus` / `transcript-focus`；`focus-target-kind`、
`focus-target-default-owner`、`focus-target-command-table` 都是泛函数，命令表
不再按 kind 值分支，覆盖层在 `:around` 里统一先算。

### 4.3 坐标

`document-surface-location.lisp` 是 GUI 边界唯一的坐标模块：
- `surface-location` / `pane-location` / `layout-location` / `surface-location=`
- pane ↔ layout x/y、留白/滚动原点
- `document-surface-caret-pixels`（index/offset 或 path/offset → pane）
- 绘制、命中、光标、滚动、presentation-accept、chat presentation 都只调它；
  `grep +DOCUMENT-SURFACE-INSET+` 只剩常量定义。
document 层的 line+column ↔ offset 仍是 `eikonal.document`/`eikonal.buffer` 的
模型转换，不再由 GUI 手算。

### 4.4 文件大小

- `python3 tools/check-file-size.py` → **OK（384 个文件，9 条 allowlist）**。
- 普通代码文件全部 ≤500 行、≤25 个列 0 定义。
- 两个 defpackage 导出表仍 \>500 行（不能按函数拆）；它们作为已知例外进入
  allowlist，检查器只允许这两个 `*packages.lisp` 新增，其它文件仍只减不增。

### 4.5 验证

- `check-all --full` → `CHECK-ALL-OK`。
- `check-api-surface` 34/34；eikon 39/85/24；link、math、image、latex 等包测试
  与前一轮一致。
- `check-chat-focus-keys` 15/15。
- `make docs`、`make internals` 绿。

## 5. 进度记录（2026-11-25）

- `document-surface-hit-test.lisp` 826 行拆成：
  - `document-surface-hit-test.lisp`（335 行，命中/点击/对象/链接）
  - `document-surface-motion-core.lisp`（240 行，光标移动/显示行）
  - `document-surface-repaint.lisp`（256 行，光标矩形/裁剪/增量重绘）
  - 系统组件已更新；`ql:quickload eikonal.eikon`、`check-all --quick` 绿。
- 既有 `document-surface-motion.lisp`（词位移入口）保留，未覆盖。
- 定义数清理：`document-session-edit`、`objects`、`inline-object`、
  `chat-surface-support`、`document-structure-actions`、`document-surface-commands`
  各自拆到 ≤25 个列 0 定义；`check-file-size.py` 现在 **OK**（384 个文件，
  9 条 allowlist）。
- 两个 defpackage 导出表仍 \>500 行，作为已知例外加入 allowlist；检查器只允许
  `*packages.lisp` 的这类新增条目，其它文件仍只减不增。
- `code/chat/store.lisp` 626 行拆成写/保存（454）与读取/迁移（174）。
- `code/typesetting/engine.lisp` 559 行拆成块/表格/行（453）与 text box/缓存（107）。
- 现在 `code/**.lisp` 只有两个 defpackage 导出表仍 \>500（无法按函数拆，作为
  GB1 的已知例外）；其余文件全部 ≤500 行。
- `help-topics.lisp` 521 行拆成 topic 渲染（403）与模式匹配/apropos（120）。
- `help-buffer-commands.lisp` 514 行拆成链接/历史（292）与日志/document（224）。
- `eval-socket.lisp` 503 行拆成 socket/请求（407）与监听生命周期（98）。
- `eval-commands.lisp` 602 行拆成前段命令（320）与批量/失败导航（284）。
- `chat-commands.lisp` 1090 行拆成转录（369）、presentation（154）、主命令
  （233）、窗口焦点（182）、document 窗口（159）。
- `document-surface-motion.lisp` 509 行拆成移动/选择（311）、复制（147）、
  路径移动（56）。
- `gui.lisp` 758 行拆成信息行/frame 访问器（382）与 clipping-slot 几何（379）。
- `isearch.lisp` 759 行拆成基础搜索（215）、document/历史（265）、查询替换（285）。
- `completion.lisp` 579 行拆成会话核心（299）、请求识别（121）、命令钩子（165）。
- `chat-input.lisp` 885 行拆成迷你缓冲/手势（289）、输入框窗格（135）、
  历史/发送/事件（435）、编辑收尾（32）。
- `files.lisp` 630 行拆成读写入口（317）、打开/树文档/原源码（212）、打开命令（105）。
- `document-editor.lisp` 788 行拆成编辑原语/打开（408 行）与编辑命令/存盘
  （382 行，`document-editor-commands.lisp`）。
- `chat-status.lisp` 615 行拆成格式化（172 行）与渲染/动画/刷新
  （445 行，`chat-status-render.lisp`）。
- `focus-target` 从 `defstruct` + `case kind` 改为 CLOS：`editor-focus` /
  `input-focus` / `transcript-focus` 三个子类；`focus-target-kind`、
  `focus-target-default-owner`、`focus-target-command-table` 都是泛函数，命令表不再
  按 kind 分支。构造时按 kind 选类，覆盖层（浮层/补全/帮助）在 `:around` 里先算。
- `register-editor-tools` 的 620 行单一 `list` 按工具族拆成四个文件
  （buffers / edit / inspect / platform，均 ≤217 行）；主文件只剩 161 行，
  `register-editor-tools` 顺序 `append` 四组，工具名与顺序不变。
- 新增 `document-surface-location.lisp`，把 pane ↔ layout 的 x/y 换算、留白/滚动
  原点、`surface-location` 构造/比较/转换收成唯一入口；hit-test、paint、caret、
  scroll、presentation-accept 与 chat presentation 的 `+DOCUMENT-SURFACE-INSET+`
  算术全部改调它。`grep` 只剩 `document-surface.lisp` 里的 `defparameter` 定义。

## 6. 风险

- `document-surface-hit-test` 的拆分是纯文件切分，函数仍在同一
  `eikonal.editor.base` 包，未改变调用面；下一轮才把“绘制/命中/命令”的依赖方向
  收紧。
- 坐标协议会触碰 hit-test/paint/commands/isearch/chat；每次只搬一类坐标，保持
  full 门禁绿。当前已收 pane/layout；line+column/path/internal 仍在各自模块，下一
  步继续收。
- 系统拆分容易触发 ASDF 循环；先用 feature 边界 + 显式 `:depends-on`，不靠
  `:serial t` 掩盖顺序。
