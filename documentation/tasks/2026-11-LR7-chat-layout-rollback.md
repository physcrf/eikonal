# LR7 · 聊天列显隐的布局回滚

> 状态：completed（2026-11-30 开窗并完成）。
> 来源：LR2 遗留的布局项——`set-chat-visible` 先改标志再 attach/detach；
> `attach-chat-column` 会先摘掉主行所有孩子，中途报错就留下“标志说聊天列在、
> 编辑区却不在树里”的半截状态。

## 0. 目标

`set-chat-visible` 变成 all-or-nothing：出错时把主行/info 行的孩子顺序、聊天/编辑
可见标志与焦点都放回调用前，再重新抛原错误。不重写三套布局，只给最危险的那一步
加事务边界。

## 1. 改动

- `code/gui/clim-esa/windows-tree.lisp`：
  - `restore-pane-children`：按快照重接一个 sheet 的孩子（先从现 parent 摘干净）。
  - `call-with-chat-layout-rollback`：快照主行/info 行孩子、可见标志、焦点；
    异常时恢复并跑一次 `layout-after-change`（不再刷新内容），然后重新抛错。
  - `set-chat-visible` 的整个 body 包进它。

## 2. 出口判据

- `eikonal.editor` 编译/加载通过。
- `EIKONAL_RUN=0 ./run.sh` 仍 `BUILD-OK`。
- 正常路径（无错误）行为不变；出错路径恢复快照后重新抛原错误。

## 3. 结果

改了：

- `code/gui/clim-esa/windows-tree.lisp`：新增两个函数，`set-chat-visible` 包进
  `call-with-chat-layout-rollback`。

跑过：

- 加载 `eikonal.editor`：无编译错误。
- `EIKONAL_RUN=0 ./run.sh`：见提交记录。

遗留：本环境没有真实窗口，未人为制造 `SHEET-ALREADY-HAS-PARENT` 来走回滚路径；
代码路径已编译，真实窗口验收留给下一次开窗。
