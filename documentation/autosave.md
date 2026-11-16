# 自动保存与崩溃恢复

> 状态：current；最后核对：2026-11-14（`.md` / `.eikon` 树文档纳入；`.eik` 已退役）。
> 实现：[code/gui/clim-esa/autosave.lisp](../code/gui/clim-esa/autosave.lisp)；
> 审计：[dev/audits/check-main-surface.lisp](../dev/audits/check-main-surface.lisp) §9、
> [dev/audits/check-buffer-switch.lisp](../dev/audits/check-buffer-switch.lisp) §6。

## 它解决什么

编辑中的文件每 30 秒留一份快照。编辑器崩溃、SDL2 退出、机器断电后，下一次开窗会
提示有几份快照，`M-x recover-autosave` 把它们恢复出来；内容不会因为「还没按
`C-x C-s`」而整段丢掉。

它不是版本控制，也不是备份：只保留**最近一份**；原文件保存成功就删掉对应快照。

## 范围

拍两类同时满足「有文件路径、不是只读、内容与上次读/写盘不同」的对象：

- **`:text` 缓冲区**：普通文本文件；快照存 `BUFFER-TEXT`。
- **`:document` 树文档**：`.md` 树文档、`.eikon` 页面；快照走 mode 的
  `MODE-SERIALIZE-DOCUMENT`，保住 Markdown raw span 与页面对象。树文档是
  document session（不是 `FRAME:BUFFERS` 里的缓冲区），所以 `AUTOSAVE-NOW` 同时
  遍历主 surface / 额外分窗的 session。

目录标签页、聊天输入框、无文件草稿、只读投影不拍。

## 什么时候拍

- 只在开窗运行时启用（`EIKONAL_RUN=1`，`run.sh` 的默认）；审计/离屏 frame 不启用。
- 每 30 秒一拍，走 CLIM 的 `SCHEDULE-EVENT` + `TIMER-EVENT`，在 frame 线程上跑，
  不额外起线程，也不和编辑抢缓冲区；`DISABLE-FRAME` 的 `:AROUND` 在关窗前再拍一次（eikonal 与独立 document-editor
  tree frame 都覆盖）。
- document revision / tree document 的落盘形式没变就跳过，不重写没改过的文件。

## 快照在哪、长什么样

默认 `$XDG_CACHE_HOME/eikonal/autosave/`（没有就是 `~/.cache/eikonal/autosave/`），
可用 `EIKONAL_AUTOSAVE_DIR` 覆盖。目录 `0700`、快照 `0600`。

**刻意不放 `~/.eikonal.d/`**：那里常被软链到同步盘（本机是 Nutstore），每 30 秒改
一份草稿会把云同步也带着跑；草稿是缓存，不是长期状态。

一个快照一个文件，六行头 + 原文：

```
;;; eikonal-autosave v3
;;; path: /home/me/notes/todo.md
;;; format: DOCUMENT
;;; saved-at: 1760000000
;;; file-write-time: 1759999999
<原文>
```

- v1（三行头，没有 `format`）和 v2（五行头，没有 `file-write-time`）仍可读；
  v1 按 `:text` 处理。
- `format` 是 `TEXT` 或 `DOCUMENT`；读侧解析成 `:text` / `:document`。
- `file-write-time` 是拍快照时缓冲区记的「盘上那份」写盘时间（未知写 0，读回退回
  `saved-at`）。恢复 :text 快照后第一次保存拿它判外部改动，不能拿快照时刻顶替。
- 写盘走同目录临时文件 + 原子 rename；崩溃在写的中途不会毁掉上一份。

## 恢复

启动时只提示条数，不自动改缓冲区；`M-x recover-autosave` 恢复：

- **`:text`**：装成 `<文件名> [autosave]` 缓冲区；文件路径仍指向原文件，正文是快照
  内容，算「已修改」。检查后 `C-x C-s` 写回；保存成功后 `AFTER-SAVE-HOOK` 删快照。
- **`:document`**：先原子写到 `autosave/recovered/<名字>-<哈希>-<时间>.<原后缀>`，
  再用正常 tree 打开路径打开这个 sidecar（`.md` / `.eikon` 各走自己的 codec）。
  **原文件不动**；确认后 `C-x C-w` 写回原路径。sidecar 写成功后删快照；打不开就保留
  快照并报错，不会把损坏内容写回正文。
- 不想恢复就关掉恢复出来的缓冲区/窗口；text 快照会留着，下次启动还会提示。
  目前没有自动清理。

## 开关与调参

| 变量 | 作用 |
| --- | --- |
| `EIKONAL_AUTOSAVE=0` | 无条件关掉（即使 `EIKONAL_RUN=1`） |
| `EIKONAL_AUTOSAVE_DIR` | 换快照目录（审计用它指到临时目录） |
| `+AUTOSAVE-INTERVAL-SECONDS+` | 间隔，默认 30；可在 `~/.eikonal.d/config.lisp` 改 |
| `+AUTOSAVE-MAX-CHARACTERS+` | 超过就不拍，默认 2,000,000 字符 |

## 边界（明确不做）

- **不是版本控制/备份**：只留最近一份；不做历史、不做多实例合并（两个编辑器开同一
  个文件会各写各的，后写覆盖先写）。
- **不按原文件写盘时间自动丢弃快照**：外部程序可能刚改过文件，而缓冲区里还有更新
  的未保存内容；那时快照是唯一一份。
- **无文件草稿不拍**：恢复后没有文件路径可写回，需要另一套「恢复成匿名缓冲区」的
  交互。
- **不做自动清理**：恢复出来的 text 缓冲区不关，快照就一直在。
- **旧 `.eik` 不在范围**：后缀已退役，按普通纯文本处理；不是页面格式。

## 安全

- text 快照只是原文，不读也不执行。
- document 快照是页面源码；恢复时用正常 tree 打开路径解析。`.eikon` 页面本身是
  可执行 Lisp，信任模型与直接打开该文件相同——只该恢复自己编辑过的文件。
- 缓存目录 `0700`、快照 `0600`，不跟着 `~/.eikonal.d/` 进同步盘；恢复写 sidecar
  同样是 `0700`/`0600`。

## 验证

- `check-main-surface` §9（121 → 133 项）：text 快照写出/读回/恢复/保存后删除（含
  `file-write-time` 基准）；tree session
  的 `:document` 快照、`format` 头、源文本、sidecar 写出与逐字内容；
  以及 sidecar → 独立 tree frame 的 end-to-end 恢复（快照在打开后删除）；未修改/无文件
  不拍；`EIKONAL_AUTOSAVE=0`；定时事件必须是 `TIMER-EVENT`。
- `check-buffer-switch` §6（关闭确认）：Cancel/Discard/Save、Save 真的写盘、只读
  不问、总开关旁路；`check-main-surface` §10 另钉「程序化关闭不弹确认」。
  `CLOSE-BUFFER` 的 `:CONFIRM` 只由 `C-M-W` 打开；包在提交完自己的
  修改后程序化关缓冲区（如 ebib entry → list）不弹窗，否则非交互审计会挂住。
- 定时器到落盘：离屏 frame 上实测 `SCHEDULE-EVENT → HANDLE-EVENT → 快照文件`。
- 默认门禁 `./dev/check-all.sh`、`check-style.py --tracked` 全绿；数字以命令输出为准。
