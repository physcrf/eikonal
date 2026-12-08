# GUI 包边界（GP1.0 盘点）

> 2026-12-08。数据来自 `dev/tools/gui-package-inventory.lisp`（读每个文件的
> `in-package` 后按顶层定义/符号引用统计），原始数据在
> [gui-package-inventory.sexp](gui-package-inventory.sexp)。这是一张**地图**，
> 不是门禁：数量涨了要能说清原因。

```sh
sbcl --non-interactive --load dev/tools/gui-package-inventory.lisp            # 汇总
sbcl --non-interactive --load dev/tools/gui-package-inventory.lisp -- --write # 重写 sexp
```

## 1. 现状

| 项 | 数字 |
| :--- | ---: |
| `code/gui/clim-esa` 下的 `.lisp` 文件 | **218** |
| 同属 `eikonal.editor.base` 一个包 | 213（GP1 原记录） |
| 跨模块符号边（surface / chat / platform / chrome） | **11** |
| 两两互指的模块对（成环） | **5** |

分类是粗粒度的（按文件名/目录）：`chat*` 目录与 `chat-*` 文件 → `:chat`；
`document-surface*`、`*hit-test*`、`paint*`、`motion*`、`redisplay*`、`cursor*`
→ `:surface`；`eval*`、`platform*`、`editor-edit*`、`agent*`、`socket*`、
`slime*`、`devtools*` → `:platform`；其余 chrome/layout/help 等 → `:chrome`。

## 2. 跨模块边

| 从 → 到 | 符号数 | 代表符号 |
| :--- | ---: | :--- |
| chat → chrome | 58 | `define-command`、`editor-window`、`design-px`、`*ui-scale*`、`open-overlay`、`insert-characters` |
| chat → surface | 32 | `document-surface-*`、`frame-main-surface-pane`、`document-surface-session` |
| chat → platform | 2 | (`eval*`/bridge 辅助) |
| chrome → chat | 36 | `chat-*` 面板/输入框尺寸与状态 |
| chrome → platform | 36 | `eval-*`、`platform-*`、`editor-edit-*` |
| chrome → surface | 62 | surface 构造/刷新/命中 |
| platform → chrome | 45 | `define-command`、`bind-key`、`editor-window`、`focus-*` |
| platform → surface | 6 | `document-surface-*` |
| platform → chat | 3 | 聊天面板状态 |
| surface → chrome | 67 | chrome 的绘制/窗口/命令辅助 |
| surface → chat | 2 | 聊天面板尺寸 |

五个环：`chat ↔ chrome`、`chat ↔ platform`、`chat ↔ surface`、
`chrome ↔ platform`、`chrome ↔ surface`。**没有任何一对是单向的**——这正是
「先切包」不能直接按层拆分的原因：三块都在调用 chrome 的基础设施，chrome 又在
按名字操作三块的门面。

## 3. 边界决定（GP1.0 的产出）

1. **`eikonal.editor.base` 继续做共享核心**：命令表/键位/窗口与 pane 基础设施、
   `design-px`/`*ui-scale*`/字体、overlay、`editor-window`、`define-command`
   这些被三块共同调用的东西留在 base。它是 chrome，不是第四个功能模块。
2. **三个目标包只放「行为」**：
   - `eikonal.editor.surface`：document surface 的构造/绘制/命中/motion；
   - `eikonal.editor.chat`：聊天面板、输入框、折叠适配、questions 选择框；
   - `eikonal.editor.platform`：eval/socket/agent 工具/`editor-edit`/自省。
   每个包 `:import-from` base 的共享设施，再按第 2 节的清单显式导入另两个包。
3. **系统不按三包拆成三条依赖链**：5 对互指意味着任何「surface → chat →
   platform」的单向系统链都会成环。GP1.1 的做法是**一个系统装三包**（文件顺序
   仍在 `eikonal.editor.asd`），包边界先挡住「随手指到别的模块」的新代码；等某一块
   的互指清单降到 0，再把它拆成独立系统。这是零行为变更的切法。
4. **新代码放哪个包**（回答「新代码该 in-package 哪个包」）：
   - 画 document、算命中、管 caret/滚动 → `editor.surface`；
   - 聊天记录/输入/选择框/折叠 → `editor.chat`；
   - 跑 Lisp、socket、agent 工具、源码替换 → `editor.platform`；
   - 命令表、键位、窗口/pane 基建、字体尺度、overlay、帮助/包 UI → `editor.base`。

## 4. 下一步（GP1.1 的门槛）

- 从第 2 节清单里把 **chat → chrome（58）** 与 **surface → chrome（67）** 的符号
  按「基础设施」与「跨模块门面」二选一归类；基础设施留在 base 并导出，门面改成
  目标包自己的入口。
- 三包建立后，重新跑本清单：**环的数量应从 5 降到 0 或只剩 base 参与**。
- 验收沿用 GP1：`EIKONAL_RUN=0 ./run.sh` BUILD-OK、`make test`/`make smoke` 不变、
  `in-package #:eikonal.editor.base` 的文件数从 213 降到 <60。

## 5. 绑定审计（GP2.0）

**规则：一个包导出的名字，导入方应当能依赖它的绑定。** 函数/宏/变量/类三态全无
的导出是“兼容壳”，编译期不报错、运行到才 `undefined function`；BASE 在 GP1.1
拆包后积累了一批这样的名字。

```sh
# 报告模式：打印每个被审计包的 missing 数与明细，退出 0
sbcl --non-interactive --load dev/probes/check-package-bindings.lisp

# 严格模式：除 allowlist 外还有 missing 就非零退出（GP2 验收用）
CHECK_PACKAGE_BINDINGS_STRICT=1 sbcl --non-interactive --load dev/probes/check-package-bindings.lisp
```

审计范围：`EIKONAL.EDITOR.BASE` / `SURFACE` / `CHAT` / `PLATFORM` /
`EIKONAL.EDITOR.API` 的 external symbols。三态检查是 `fboundp`、`boundp`、
`find-class`；allowlist 只收**设计符**（CLIM 命令表、`slot-value` 的槽名、
presentation 类型名）——符号本身就是协议值，不需要绑定，每条在探针里写明理由。

2026-12-08（GP2）的结果：BASE `missing 123 → 0`，SURFACE `13 → 0`，CHAT /
PLATFORM / API 全 0；allowlist 41 条（含 SURFACE 重导的槽名）。删掉的 70 个
`:move` 壳（定义在 platform/surface/chat/clim）与 33 个 `:retired` 名字见
[archive 里的 GP2 任务文件](archive/2026-12-archive-batch4.tar.gz)（包内
`2026-12-GP2-package-export-cleanup.md`）。新增导出前先问：这个名字有没有
一个可执行/可读的绑定？没有就只是壳。
