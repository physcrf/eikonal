# GUI 包边界

> 状态：current；最后核对：2026-12-17。这是一张**地图**，不是门禁：数量涨了要能说清原因。

## 1. 现状与切片

GUI 代码在 `code/gui/clim-esa/`：`eikonal.editor.base` 是共享核心（命令表/键位/窗口与 pane
基础设施、`design-px`/`*ui-scale*`/字体、overlay、`editor-window`、`define-command`），也是
chrome。功能代码按 `:surface` / `:chat` / `:platform` / `:chrome` 归类；模块间高度互指，因此
**一个系统装三包**——文件顺序仍在 `eikonal.editor.asd`，包边界先挡住「随手指到别的模块」的
新代码。

## 2. 边界决定

1. **`eikonal.editor.base` 继续做共享核心**：被三块共同调用的基础设施留在 base。
2. **三个目标包只放「行为」**：`eikonal.editor.surface`（document surface 的构造/绘制/命中/
   motion）；`eikonal.editor.chat`（聊天面板、输入框、折叠适配、questions 选择框）；
   `eikonal.editor.platform`（eval/socket/agent 工具/`editor-edit`/自省）。每个包
   `:import-from` base 的共享设施，再显式导入另两个包。系统暂不按三包拆开（会成环）；等某块
   互指清单降到 0 再拆。
3. **新代码放哪个包**：document 绘制、命中、caret/滚动 → `editor.surface`；聊天记录、输入、
   选择框、折叠 → `editor.chat`；跑 Lisp、socket、agent 工具、源码替换 → `editor.platform`；
   命令表、键位、窗口/pane 基建、字体尺度、overlay、帮助/包 UI → `editor.base`。

## 3. 绑定审计

**规则：一个包导出的名字，导入方应当能依赖它的绑定。** 函数/宏/变量/类三态全无的导出是
“兼容壳”，编译期不报错、运行到才 `undefined function`。新增导出前先问：这个名字有没有一个
可执行/可读的绑定？

```sh
# 报告模式：打印 missing 数与明细，退出 0
sbcl --non-interactive --load dev/probes/check-package-bindings.lisp

# 严格模式：除 allowlist 外还有 missing 就非零退出
CHECK_PACKAGE_BINDINGS_STRICT=1 sbcl --non-interactive --load dev/probes/check-package-bindings.lisp
```

审计范围：`EIKONAL.EDITOR.BASE` / `SURFACE` / `CHAT` / `PLATFORM` / `EIKONAL.EDITOR.API` 的
external symbols；三态检查是 `fboundp`、`boundp`、`find-class`。allowlist 只收**设计符**
（CLIM 命令表、`slot-value` 槽名、presentation 类型名）——符号本身就是协议值，不需要绑定。
allowlist 与已清理的壳/退役名字见 git 历史。
