# CLIM 作为 GUI 根基：所有权与 fork

> 状态：current；最后核对：2026-12-30。`eikonal.clim` 是个人 fork，不追上游；**CLIM 是
> GUI 的根基**：能用 CLIM 的关注点就回 CLIM，`eikonal` 只留 domain（document 模型、排版、
> 编辑语义、聊天协议）。

## 1. 判据与所有权

- **GUI 机制**（presentation / output record / `redisplay` / `accept` / input context /
  `accepting-values` / `menu-choose` / `notify` / layout protocol / gadget / minibuffer）
  归 `eikonal.clim`（或 `eikonal.clim.esa`）。
- **domain**（document 节点、断行/段距、编辑命令语义、聊天协议）留在 `eikonal`。

| 关注点 | 可写真相 | 禁止的第二真相 |
| :--- | :--- | :--- |
| 文档内容 | document 节点树 / buffer | 第二份正文 |
| 版面 | typeset layout | 手写 pane 坐标 |
| 显示 | CLIM output record tree | 第二棵记录树 / 段矩形表 |
| 交互 | presentation record | 自研段命中 / pending kind |
| 焦点 | input context + focused sheet | 全局 focus 标志 / 按帧切表 |
| 窗格几何 | pane tree + space requirement | 手写 pane 坐标（split 放置例外：`%PLACE-WINDOWS` + manual rack 写 `sheet-transformation`；surface/聊天转录的 `resize-sheet` 按自身尺寸写 `sheet-region`） |
| 光标 | `view-state-caret` | GUI 直写 point |

缓存只能由 owner 的变更事件失效；不导出 writer；跨层不反向写。`eikonal.clim` 是**懂
projection 生命周期**的 GUI 库，不是懂 document 的库：CLIM 只认 opaque position / region /
revision / role，document/cursor 语义留在 `eikonal.document` / `eikonal.focus`。

| 机制 | 唯一 owner | CLIM 入口 |
| --- | --- | --- |
| damage 队列 / repaint / paint lock | **eikonal.clim** | `damage-sheet`、`queue-repaint`、`repaint-sheet-region`、`repaint-region`、`flush-damage`、`with-pane-paint-lock` |
| projection 生命周期 | **eikonal.clim** | `projection-pane-mixin` + `projection-*` 泛型 |
| decoration 层 | **eikonal.clim** | `decoration-record`、`note-decoration`、`clear-decoration`、`invalidate-decoration`、`pane-decorations` |
| interaction target | **eikonal.clim** | `interaction-target`、`dispatch-target-gesture`、`dispatch-interaction-target` |
| focus API | **eikonal.clim** | `activate-sheet-input-focus`、`deactivate-sheet-input-focus`、`current-input-focus` |
| document 节点/内容、cursor/selection/goal | **eikonal** | 不进入 CLIM |
| focus-context 树、binding、active-path | **eikonal.focus** | 不进入 CLIM |

一个机制一个写者：damage 只有一个队列（`queue-repaint`/`damage-sheet` 都进
`%queue-damage`）、repaint 只有 `repaint-sheet-region`、decoration 只有一层、focus 只有
三个公共 API。CLIM 不新增 document/focus 类型；`eikonal.focus` 仍 `:depends-on ()`。

**当前状态**：accept/输入编辑、对话框、document output record、聊天 record、input context、
布局/gadget 与 ESA 收编已落地；显示走 output record，旧 scene 分支已删；交互分派走
`dispatch-interaction-target`。布局的 manual rack 是正式例外：`manual-hrack-pane`/
`manual-vrack-pane`（`allocate-space` 是 no-op）+ `%PLACE-WINDOWS` 是 editor split 的唯一
placement adapter，写的是 `sheet-transformation`；`resize-sheet` 仍按自身尺寸写
`sheet-region`（`document-surface.lisp` 的 surface 与 `chat-transcript-follow.lisp` 的
聊天转录各有一处），所以「唯一写点」只对布局放置成立；删该 adapter 前要先重做 split
pane 的 space requirement 与顺序。未做/有
偏差：消息级 cache/持久 history、拖拽 translator 验证、retained record 跨帧增量与独立
overlay pane、50 字 ≤2 块、图片仿射/device recording/拖拽。minibuffer accept 探针：
`dev/probes/check-minibuffer-accept.lisp`。

## 2. fork 锁点与本地改动

基线事实以 `dev/deps.sexp` 的「三份 checkout」表为准；当前 HEAD 用
`git -C ../eikonal.clim rev-parse --short HEAD`，pin 与 HEAD 是否相等读
`check-compatibility.py`。核对方式（只报告，不判定）：

```sh
python3 dev/probes/check-compatibility.py
# eikonal.clim 行显示 baseline 与 HEAD 的差；不相等是信息，先决定是否重跑探针
```

换锁点（cherry-pick、手动修、重新裁剪）后必须：更新 `dev/deps.sexp` 的 `eikonal.clim` 行
→ 跑探针确认 `same` → 跑最小冒烟 → 在本节记一行改了什么。

以下两条是**历史记录**（当时锁定的 pin 与验证结果）；当前 pin 只看 `dev/deps.sexp`，
本节不维护当前值。

2026-12-18（历史记录，当时锁点）：eikonal `eb829cad` / eikonal.clim `5ade304` /
harness `0709981`。
这一锁点组合跑过 `make test`、`make smoke`、eikonal.clim 测试套件与字体/设备探针；
本地字体回退跳过 `zpb-ttf` 不支持的 TTC/OTC 集合、打开失败时关闭自开流，图片填充按
裁剪包围盒收窄。

2026-12-21（历史记录，当时锁点）：前移到 eikonal `586cc1be` / eikonal.clim `c36d34c` /
harness `4e41c31`。这一轮退役 SDL2（eikonal.clim `c36d34c`、eikonal `26054dbf`），
SDL3 成为唯一窗口后端；该组合跑过 eikonal.clim 四套件、`make test-fast`、
`make normal-check`（5/5）与 `check-clim-capabilities`（20/0）。

`eikonal.clim` 是 **McCLIM 的单后端裁剪 fork**，改名/精简后不打算合回上游；逐条提交用
`git -C ../eikonal.clim log --oneline` 读。主要类别：系统/包统一 `eikonal.clim*` 并删无
消费者后端/兼容 alias；SDL3 成为唯一窗口后端、SDL2 后端/绑定已退役；SDL 事件循环/teardown
竞态、字体（FreeType/zpb-ttf、`:bold-italic`、位图通道）、输入法 caret 与
composition、迷你缓冲本地宏、`LAYOUT-FRAME` 按窗口现有尺寸排、`stream-input-wait` 与
`with-input-focus` 的焦点处理、`manual-hrack/vrack-pane` 作 split placement adapter。

**ESA 收编**：原 `eikonal/esclados/` 的 12 个模块已搬到 CLIM 仓的 `esa/`，包名统一为
`eikonal.clim.esa.*`；`eikonal` 仓不再有 `esclados/`。
`../eikonal.clim/esa/eikonal.clim.esa.asd` 是**一个**系统，按原顺序装入 12 个模块的 29 个
源文件（无模块级 `.asd`），`tests/tests.lisp` 由 `eikonal.clim.esa/tests` 单独装入（整个
`esa/` 共 30 个 `.lisp`）；ESA 只依赖 `eikonal.clim`，eikonal 侧只依赖
`eikonal.clim.esa`。

**冒烟**：窗口栈冒烟（离屏；条数以输出为准）：

```sh
make smoke     # SDL_VIDEODRIVER=offscreen；frame 起、开/插入/撤销/存回盘上
# @@@ SMOKE-OK
```

这是唯一需要窗口栈的检查，不进 `make test`。纯加载冒烟（没有 SDL 的机器）：

```sh
sbcl --non-interactive --load dev/bootstrap.lisp \
  --eval '(ql:quickload "eikonal.clim" :silent t)'
```

**决定：冻结，不跟上游**。树已改名/裁剪，与上游 McCLIM 的差异是结构性的，合并或定期
rebase 会把改名/删模块翻出来且没有第二个消费者；上游 bug 按「明确收益 + 上述冒烟」手动
cherry-pick。`sdl3/` 是 vendored fork，换绑定版本等同于换锁点。

## 3. 相关

- 基线表：../dev/deps.sexp
- CLIM 能力清单：`../../eikonal.clim/documentation/clim-capabilities.md`
- 架构取舍：[architecture.md](architecture.md) §1
- 文档/交互模型：[document-model.md](document-model.md)、interaction-state.md
