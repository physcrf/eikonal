# 任务

> 状态：current；最后核对：2026-12-30。任务文件是工作记忆，不是发布文档；
> 历史任务查 git 提交历史。

状态：`design`（未开工）/ `in-progress`（已开窗）/ `completed`（待效果确认）/
`dropped`（取消，按规则删除）。

## 当前队列

| 任务 | 状态 | 说明 |
| :--- | :--- | :--- |
| [KN2 knowledge 语料页头迁移与 real-corpus](KN2-knowledge-page-preamble.md) | completed（待效果确认） | knowledge 的 894 个受版本控制 `.eikon` 已迁到 `(preamble …)`，同步 wiki 读写/生成器/测试；`make real-corpus` 通过，待作者确认。 |
| [ME3 数学输入的光标单值与叶内编辑地址](ME3-math-input-caret-edit-address.md) | completed（待效果确认） | 实现与验证见任务页 §5；真实窗口手试与效果确认待作者。 |
| [CR1 条件恢复债务与吞错审计收口](CR1-condition-restart-debt.md) | completed（待效果确认） | 审计收口与验证见任务页 §5；待作者确认效果。 |
| [RG1 自修改注册表的快照与回滚](RG1-registry-state-rollback.md) | completed（待效果确认） | 实现与验证见任务页 §5；真实自开发会话手试与效果确认待作者。 |
| [PD1 泛型协议与多参数方法发现](PD1-protocol-method-discovery.md) | completed（待效果确认） | 实现与验证见任务页 §5；真实自开发会话手试与效果确认待作者。 |
| [HN1 eikonal.harness 原生 Lisp 演进](HN1-harness-native-lisp.md) | completed（待效果确认） | 实现与验证见任务页 §5；待作者确认效果。 |
| [HA1 eikonal.harness AI 工程化与评测](HA1-harness-ai-engineering.md) | completed（待效果确认） | HA1 全部子项完成；实现与验证见任务页 §5，待作者确认效果。 |
| [IO1 行内对象内部端点的裁剪协议](IO1-inline-object-internal-trim.md) | completed（待效果确认） | 实现与验证见任务页 §5；真实窗口手试待作者确认（详见 §11）。 |
| [CF1 聊天失败面与工具反馈优化](CF1-chat-failure-feedback.md) | completed（待效果确认） | 实现与验证见任务页 §5；真实聊天快照、真窗/真模型手试与 `eikon-insert-toc` 审批策略待作者确认。 |
| [APP1 顶层 Chat / Editor App](APP1-chat-editor-apps.md) | completed（待效果确认） | 实现与验证见任务页 §5；真实窗口手试待作者确认。 |
| [ME2 数学编辑的原子/子环境边界](ME2-math-atom-container-boundary.md) | completed（待效果确认） | 实现与验证见任务页 §5；真实窗口手试待作者确认。 |
| [TB1 标签页系统](TB1-tab-system.md) | completed（待效果确认） | 标签条默认策略已改；实现与验证见任务页 §5，真实窗口待作者复验。 |
| [RD8 公式编辑刷新性能（重开 RD1.3 未达标项）](RD8-formula-edit-refresh.md) | completed（待效果确认） | 公式键入/删除刷新与探针见任务页 §5；规模布局的分配/GC 优化记 roadmap RD9，效果待作者确认。 |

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
