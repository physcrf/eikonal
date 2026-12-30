# 任务

> 状态：current；最后核对：2026-12-30。任务文件是工作记忆，不是发布文档；
> 历史任务查 git 提交历史。

状态：`design`（未开工）/ `in-progress`（已开窗）/ `completed`（待效果确认）/
`dropped`（取消，按规则删除）。

## 当前队列

RD10 输入响应：光标滚动与编辑的分配/GC 优化（completed，待效果确认，见 [RD10](RD10-input-response-allocation.md)）。

2026-12-30：全部已完成任务（KN2、ME3、CR1、RG1、PD1、HN1、HA1、IO1、CF1、APP1、ME2、TB1、RD8）已按规则归档：
任务页从本目录删除、从索引移除；历史见 git 提交历史。当前没有未完成任务。
同日 10 条 bug ledger 已按确认收口删除；历史见 git 提交历史。

`MF1-mnsymbol-usage.json` 和 `MF1-mnsymbol-cm-map.json` 仍被 `dev/tools/` 引用，保留在本目录；它们不是任务页。

## 规则

- 一个任务一个 `<任务号>-<短名>.md`；新建时在索引登记。
- 远期、暂不执行的方向记在 [roadmap.md](../roadmap.md)，不要建任务页；确定开工时
  再从路线图转为任务并登记。
- 开窗时默认一次只推进一个切片；任务页显式标注可并行的切片须先约定共享协议与
  文件边界，并在 §5 分别记账。结果写回任务页 §5（改了哪些文件、跑过哪些命令、
  数字与遗留），不要把结果散落在任务索引里。
- GUI 变化要有真实窗口或离屏 frame 证据；纯层探针通过不等价于交互完成。
- bug 工作记忆另按 [bugs/README.md](bugs/README.md) 建 ledger。
- 任务效果确认后（或 `dropped`）：从本目录删除任务页、从索引移除，
  不建 `archive/`、不打包；历史查 git 提交历史。
