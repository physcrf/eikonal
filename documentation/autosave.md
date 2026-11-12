# 自动保存与崩溃恢复

> 状态：current；最后核对：2026-11-12（补 `.md` 树文档不在范围的已知缺口）。
> 实现：[code/gui/clim-esa/autosave.lisp](../code/gui/clim-esa/autosave.lisp)；
> 审计：[dev/audits/check-main-surface.lisp](../dev/audits/check-main-surface.lisp) §9。

## 它解决什么

编辑中的文件缓冲区每 30 秒留一份快照。编辑器崩溃、SDL2 退出、机器断电后，下一次
开窗会提示有几份快照，`M-x recover-autosave` 把它们装回缓冲区；内容不会因为
「还没按 C-x C-s」而整段丢掉。

它不是版本控制，也不是备份：只保留**最近一份**，原文件保存成功就删掉。

## 范围

只拍同时满足这四条的缓冲区：

- 有文件路径（目录标签页、聊天输入框、无文件草稿不算）；
- 外部表示是 `:text`（`.md` 树文档、`.eikon` 页面、legacy `.eik` 都不拍：
  `.md` 是 `:document`，恢复后要按 document 重建；`.eikon` 是可执行 Lisp，
  对象 codec 也不在自动保存里复制一套）；
- 不是只读；
- 内容与上次读/写盘不同（`BUFFER-MODIFIED-P`）。

`.eikon` 页面（以及 legacy `.eik`）和无文件草稿是**明确不做**，不是漏了；要覆盖
它们得先定义恢复后落到哪个缓冲区、对象怎么重建。见下面「边界」。

## 什么时候拍

- 只在开窗运行时启用（`EIKONAL_RUN=1`，`run.sh` 的默认）；审计/离屏 frame 不启用。
- 每 30 秒一拍，走 CLIM 的 `SCHEDULE-EVENT` + `TIMER-EVENT`，在 frame 线程上跑，
  不额外起线程，也不和编辑抢缓冲区。
- 缓冲区 revision 没变就跳过，不会每 30 秒重写一份没改过的文件。

## 快照在哪、长什么样

默认 `$XDG_CACHE_HOME/eikonal/autosave/`（没有就是 `~/.cache/eikonal/autosave/`），
可用 `EIKONAL_AUTOSAVE_DIR` 覆盖。目录 `0700`、文件 `0600`。

**刻意不放 `~/.eikonal.d/`**：那里常被软链到同步盘（本机是 Nutstore），每 30 秒改
一份草稿会把云同步也带着跑；草稿是缓存，不是长期状态。

一个快照一个文件，三行头 + 原文：

```
;;; eikonal-autosave v1
;;; path: /home/me/notes/todo.md
;;; saved-at: 1760000000
<原文>
```

写盘走同目录临时文件 + 原子 rename；崩溃在写的中途不会毁掉上一份。

## 恢复

- 启动时如果发现快照，迷你缓冲只提示条数，不自动改缓冲区。
- `M-x recover-autosave` 把每个快照装成 `<文件名> [autosave]` 缓冲区；文件路径仍
  指向原文件，正文是快照内容，算「已修改」。
- 检查后按 `C-x C-s` 写回原文件；保存成功后 `AFTER-SAVE-HOOK` 删掉对应快照。
- 不想恢复就关掉那个缓冲区；快照会留着，下次启动还会提示。目前没有自动清理。

## 开关与调参

| 变量 | 作用 |
| --- | --- |
| `EIKONAL_AUTOSAVE=0` | 无条件关掉（即使 `EIKONAL_RUN=1`） |
| `EIKONAL_AUTOSAVE_DIR` | 换快照目录（审计用它指到临时目录） |
| `+AUTOSAVE-INTERVAL-SECONDS+` | 间隔，默认 30；可在 `~/.eikonal.d/config.lisp` 改 |
| `+AUTOSAVE-MAX-CHARACTERS+` | 超过就不拍，默认 2,000,000 字符 |

## 边界（明确不做）

- **`.eikon` 页面不拍（legacy `.eik` 同）**：页面里是对象图，纯文本快照会把
  公式/图片变成占位符；要拍得复用 `WRITE-BUFFER-TO-STREAM` 的 codec，恢复时再
  `LOAD-DOCUMENT-FROM-STREAM`。
- **`.md` 树文档不拍**：它是 `:document`，纯文本快照会丢块/对象；要拍得用
  `markdown-tree-serialize`，恢复时按 tree document 装回（当前未做）。这是主编辑
  模式之一，崩溃/断电会丢掉未保存的 Markdown 草稿，属于当前已知缺口。
- **无文件草稿不拍**：恢复后没有文件路径可写回，需要另一套「恢复成匿名缓冲区」的
  交互。
- **不做多实例合并**：两个编辑器开同一个文件会各写各的快照，后写的覆盖先写的。
- **不按原文件写盘时间自动丢弃快照**：外部程序可能刚改过文件，而缓冲区里还有更新
  的未保存内容；那时快照是唯一一份。只在「我们自己的保存成功」时删。

## 安全

`.eikon` 页面本身是可执行 Lisp（legacy `.eik` 同）；自动保存只处理 `:text`，不读也
不执行快照。恢复出来的缓冲区仍是普通文本缓冲区，保存前不会自动写回原文件。
缓存目录 `0700`、快照 `0600`，不会跟着 `~/.eikonal.d/` 进同步盘。

## 验证

- `check-main-surface` §9：快照写出/读回、恢复缓冲区的名字/正文/路径/modified、
  未修改/页面缓冲区（`.eikon` / legacy `.eik`）/无文件三类不拍、保存后删除、
  `EIKONAL_AUTOSAVE=0` 关掉、
  定时事件必须是 `TIMER-EVENT`（普通 `EVENT` 带不了 `:sheet`）。
- **未覆盖**：`.md` 树文档（`:document`）不在自动保存范围，也没有对应断言；
  这是当前已知缺口，见 §范围。
- 定时器到落盘：离屏 frame 上实测 `SCHEDULE-EVENT → HANDLE-EVENT → 快照文件`。
- 默认门禁 `./dev/check-all.sh` 与 `check-style.py --tracked` 全绿；具体数字以命令
  输出为准。
