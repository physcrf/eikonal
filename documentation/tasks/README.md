# 任务

> 状态：current；最后核对：2026-12-25。任务文件是工作记忆，不是发布文档；
> 历史任务查 git 提交历史。

状态：`design`（未开工）/ `in-progress`（已开窗）/ `completed`（待效果确认）/
`dropped`（取消，按规则删除）。

## 当前队列

| 任务 | 状态 | 说明 |
| :--- | :--- | :--- |
| [NB1 可执行代码格（Jupyter / Org Babel 风格）](NB1-code-cells.md) | completed | 2026-12-23 完成 NB1.0/NB1.1/NB1.2 与 NB1.3：代码格源码属性、`:stream` 校验、运行态消息、run-all 验收补齐；探针 39+49+23 通过，`make test` 388 项通过（待效果确认） |
| [NB2 eikonal.loom 的 Loom 代码格与文档集成](NB2-loom-code-cells.md) | completed | 2026-12-23 完成 NB2.0–NB2.2：`loom` runner/会话包、通用结构化结果协议、Loom 公式结果、状态/trace 与文本回退、页面 roundtrip、离屏 frame；Loom 检查 16、frame 8 项通过（待效果确认） |
| [NB3 可执行代码格界面现代化](NB3-code-cell-ui.md) | completed | 2026-12-24 完成：整宽圆角卡片、语言徽标、状态 chip、可点击“运行”、输出分区标签、状态刷新与 SVG/PNG 共享格壳；UI 探针 10 项、NB1/NB2 与核心检查通过（待效果确认） |
| [RD8 公式编辑刷新性能（重开 RD1.3 未达标项）](RD8-formula-edit-refresh.md) | design | 2026-12-25 立案并审查：公式键入/删除 refresh p50 55–59ms、p95 68–155ms；审查补出连续键入尾帧基准、band 指标和公式插删/Tab 入口等缺口，待从 RD8.0（基线/探针）开始。先接现有局部行带重画，再做结构命令、绘制缓存与完整论文回归。 |

2026-12-21：此前全部已完成任务（DE1、DE2、DD1、SE1、SE2、MF1、MF2、RD2、RD3、RD4、LQ1）已按规则清理：
任务页从本目录删除、从索引移除；历史见 git 提交历史。
`MF1-mnsymbol-usage.json` 和 `MF1-mnsymbol-cm-map.json` 仍被 `dev/tools/` 引用，保留在本目录。

当前队列：NB1（completed，待效果确认）；NB2（completed，待效果确认）；NB3（completed，待效果确认）；RD8（design，未开工）。
2026-12-23：REL1、MC1、RD6、CL3、CL2、CL1、MD1、RD5 已确认完成，按规则从本目录
删除并从索引移除；历史见 git 提交历史。

2026-12-25：新建 RD8（design）并登记；公式键入/删除刷新从旧 RD1.3 未达标项重新立案，
详细规划见 [RD8-formula-edit-refresh.md](RD8-formula-edit-refresh.md)。

2026-12-25：审查 RD8 与当前队列；补上连续键入尾帧基准、band 指标、buffer 前端与
公式插删/Tab 入口范围。基线复跑仍红（display 键入 55/67ms、删除 61/166ms）；
`make test` 388 项、NB1 模型/frame、Loom 模型、NB3 UI、`make doc-refs` 通过；未改生产代码。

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
