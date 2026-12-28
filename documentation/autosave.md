# 自动保存与崩溃恢复

> 状态：current；最后核对：2026-12-21（快照上限 24M 字符；`.md`/`.eikon` 树文档纳入）。实现：
> [code/gui/clim-esa/autosave.lisp](../code/gui/clim-esa/autosave.lisp)；检查：
> `dev/checks/check-autosave-roundtrip.lisp`。

## 它解决什么

编辑中的文件每 30 秒留一份快照。崩溃、SDL 退出、断电后，下次开窗提示有几份快照，
`M-x recover-autosave` 恢复；内容不会因「还没按 `C-x C-s`」整段丢掉。它不是版本控制/
备份：只保留**最近一份**，原文件保存成功就删对应快照。

## 范围

拍两类同时满足「有文件路径、不是只读、内容与上次读/写盘不同」的对象：

- **`:text` 缓冲区**：普通文本文件；快照存 `BUFFER-TEXT`。
- **`:document` 树文档**：`.md` 树文档、`.eikon` 页面；快照走 mode 的
  `MODE-SERIALIZE-DOCUMENT`，保住 Markdown canonical 内容与页面对象（source 模式直接
  存文本）。树文档是 document session（不在 `FRAME:BUFFERS`），所以 `AUTOSAVE-NOW`
  同时遍历主 surface / 额外分窗的 session，以及 frame 标签表里的后台 tree/builder
  页面；同一页面不会被可见 session 再拍一次。

目录标签页、聊天输入框、无文件草稿、只读投影不拍。

## 什么时候拍

- 只在开窗运行时启用（`EIKONAL_RUN=1`，`run.sh` 默认）；审计/离屏 frame 不启用。
- 每 30 秒一拍，走 CLIM 的 `SCHEDULE-EVENT` + `TIMER-EVENT`，在 frame 线程上跑，不
  额外起线程；`DISABLE-FRAME` 的 `:AROUND` 在关窗前再拍一次（eikonal 与独立
  document-editor tree frame 都覆盖）。
- document revision / tree document 落盘形式没变就跳过，不重写没改过的文件。

## 快照在哪、长什么样

默认 `$XDG_CACHE_HOME/eikonal/autosave/`（否则 `~/.cache/eikonal/autosave/`），可用
`EIKONAL_AUTOSAVE_DIR` 覆盖；目录 `0700`、快照 `0600`。**刻意不放 `~/.eikonal.d/`**：
那里常被软链到同步盘，每 30 秒改草稿会把云同步带着跑；草稿是缓存，不是长期状态。

一个快照一个文件，五行头 + 原文：

```
;;; eikonal-autosave v3
;;; path: /home/me/notes/todo.md
;;; format: DOCUMENT
;;; saved-at: 1760000000
;;; file-write-time: 1759999999
<原文>
```

v1（三行头，无 `format`，按 `:text` 处理）与 v2（四行头，无 `file-write-time`）仍
可读；`format` 行落盘是 `TEXT` 或 `DOCUMENT`（无冒号），读回转成关键字 `:TEXT` /
`:DOCUMENT`。`file-write-time` 是拍快照时缓冲区记的「盘上
那份」写盘时间（未知写 0，读回退回 `saved-at`），恢复 `:text` 快照后第一次保存拿它判
外部改动。写盘走同目录临时文件 + 原子 rename。

## 恢复

启动时只提示条数，不自动改缓冲区；`M-x recover-autosave` 恢复：

- **`:text`**：装成 `<文件名> [autosave]` 缓冲区；路径仍指向原文件，正文是快照内容，
  算「已修改」；检查后 `C-x C-s` 写回，保存成功后 `AFTER-SAVE-HOOK` 删快照。
- **`:document`**：先原子写到 `autosave/recovered/<名字>-<哈希>-<时间>.<原后缀>`，再用
  正常 tree 打开路径打开 sidecar（`.md`/`.eikon` 各走自己的 codec）。**原文件不动**；
  确认后 `C-x C-w` 写回原路径。sidecar 写成功后删快照；打不开就保留快照并报错。
- 不想恢复就关掉恢复出来的缓冲区/窗口；text 快照会留着，下次启动还会提示；目前没有
  自动清理。

## 开关与调参

| 变量 | 作用 |
| :--- | :--- |
| `EIKONAL_AUTOSAVE=0` | 无条件关掉（即使 `EIKONAL_RUN=1`） |
| `EIKONAL_AUTOSAVE_DIR` | 换快照目录（审计指到临时目录） |
| `+AUTOSAVE-INTERVAL-SECONDS+` | 间隔，默认 30；可在 `~/.eikonal.d/config.lisp` 改 |
| `+AUTOSAVE-MAX-CHARACTERS+` | 超过就不拍，默认 24,000,000 字符 |

## 边界（明确不做）

只留最近一份、不做历史、不做多实例合并（两个编辑器开同一文件会各写各的，后写覆盖
先写）；不按原文件写盘时间自动丢弃快照（外部刚改过文件而缓冲区有更新内容时，快照是
唯一一份）；无文件草稿不拍；不做自动清理。

## 安全

text 快照只是原文，不读也不执行；document 快照是页面源码，恢复时用正常 tree 打开
路径解析，`.eikon` 页面本身是可执行 Lisp，信任模型与直接打开该文件相同——只该恢复
自己编辑过的文件。缓存目录 `0700`、快照 `0600`，不跟着 `~/.eikonal.d/` 进同步盘；
恢复写 sidecar 同样 `0700`/`0600`。

## 验证

headless 往返探针 `dev/checks/check-autosave-roundtrip.lisp`（不在 `make test` 里）覆盖
text/tree 快照写出/读回/恢复/保存后删除、sidecar 与 format 头、未修改/无文件不拍、
`EIKONAL_AUTOSAVE=0`、定时事件为 `TIMER-EVENT`。关闭确认（Cancel/Discard/Save、只读
不问、程序化关闭不弹确认；用户关标签 `C-M-W` 走确认，帮助/清单等收尾不弹）按手工验。
标签（含 tree 页面）的 Save / Discard / Cancel 另由
`dev/probes/check-tabs-frame.lisp` 覆盖。
