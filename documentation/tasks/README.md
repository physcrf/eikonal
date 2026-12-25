# 任务

> 状态：current；最后核对：2026-12-25。任务文件是工作记忆，不是发布文档；
> 历史任务查 git 提交历史。

状态：`design`（未开工）/ `in-progress`（已开窗）/ `completed`（待效果确认）/
`dropped`（取消，按规则删除）。

## 当前队列

| 任务 | 状态 | 说明 |
| :--- | :--- | :--- |
| [RD8 公式编辑刷新性能（重开 RD1.3 未达标项）](RD8-formula-edit-refresh.md) | completed（待效果确认） | 2026-12-25 完成 RD8.0–8.4 核心：公式键入/删除接回局部行带；真实 SDL、虚拟 pending、结构命令/模板/焦点与 presentation 回归探针通过；完整论文基准记录在任务页 §5，规模布局的分配/GC 优化记 roadmap RD9。 |
| [ME1 数学编辑 cell 模型统一](ME1-math-edit-cell-model.md) | completed（待效果确认） | 2026-12-25 完成 ME1.0–1.6：属现有 `formula-cell-paths/index` 的 cell/owner 口径，caret anchor/affinity、删除意图 A、document gap owner、缓存 fingerprint、source-box 与 no-box cell；数学测试/探针、typesetting 678、`make test` 核心 388、RD1/RD8 公式 21 项、RD8 完整论文 6 项均绿，不新增门禁。 |

2026-12-21：此前全部已完成任务（DE1、DE2、DD1、SE1、SE2、MF1、MF2、RD2、RD3、RD4、LQ1）已按规则清理：
任务页从本目录删除、从索引移除；历史见 git 提交历史。
`MF1-mnsymbol-usage.json` 和 `MF1-mnsymbol-cm-map.json` 仍被 `dev/tools/` 引用，保留在本目录。

当前队列：RD8（completed，待效果确认）。
2026-12-23：REL1、MC1、RD6、CL3、CL2、CL1、MD1、RD5 已确认完成，按规则从本目录
删除并从索引移除；历史见 git 提交历史。

2026-12-25：新建 RD8（design）并登记；公式键入/删除刷新从旧 RD1.3 未达标项重新立案，
详细规划见 [RD8-formula-edit-refresh.md](RD8-formula-edit-refresh.md)。

2026-12-25：审查 RD8 与当前队列；补上连续键入尾帧基准、band 指标、buffer 前端与
公式插删/Tab 入口范围。基线复跑仍红（display 键入 55/67ms、删除 61/166ms）；
`make test` 388 项、NB1 模型/frame、Loom 模型、NB3 UI、`make doc-refs` 通过；未改生产代码。

2026-12-25：NB1、NB2、NB3 已确认完成，按规则从本目录删除任务页、从索引移除；
历史见 git 提交历史。当前队列只剩 RD8。

2026-12-25：RD8 实现与验证完成，标为 completed（待效果确认）；直接/真实 SDL/结构命令
探针通过，完整论文基准见任务页 §5；论文规模布局的分配/GC 后续记 roadmap RD9。

2026-12-25：新建 ME1（design）并登记；数学编辑检查发现 cell 路径/空槽/光标侧/
document gap/缓存 key/source-box 多套口径，规划与切片见
[ME1-math-edit-cell-model.md](ME1-math-edit-cell-model.md)。

2026-12-25：审查 ME1；确认现有 cell 本体、canonical gap 已有规则且当前工作树已有
ME1.1/1.2 原型；复跑 typing-engine 53/2、cell-invariant 1904/13、input 455/3、
inline 9/1（input 新增一项来自未提交原型的 BIG 算符格红灯）；未改生产代码。开工前
需作者确认删除意图表、cell/caret 口径并固定基线。

2026-12-25：作者确认 ME1：删除语义选 A、边界按建议，技术口径全部接受，不新增数学
测试门禁；保留工作树原型、修掉 BIG 算符格回归后提交 `5564bb8b`，literal delimiter
测试按新口径更新。复跑 typing-engine 53/2、input 456/2、cell-invariant 1904/13、
inline 9/1；`make test` 388/0。

2026-12-25：ME1 实现与验证完成（待效果确认）；主实现 `cda9c134`、探针校准
`4c3b8537`、单格塌缩/gap 收口 `f0ef714f`。数学检查与相关探针全绿（cell-invariant 1926/0）；typesetting 678/0、
`make test` 388/0、RD1/RD8 公式 21/0（p95 16–18ms，band 全命中，full/fallback 0）。
RD8 完整论文探针两遍 6/0（7398 节点 / 2552 公式；no full/fallback）。
`check-cross-block-edit-repaint` 的事务嵌套红灯在 `86914d8f` 同样失败，另行保留。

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
