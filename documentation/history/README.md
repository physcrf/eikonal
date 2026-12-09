# history（历史材料）

> 2026-11-21。这里只放**日期性 / 来源性**材料，按归档只读处理；旧日志/变更已打包。
> 2026-12-04：三份冻结记录（verification-log / completed-work / agent-baseline）压缩为
> [2026-12-history-frozen.tar.gz](2026-12-history-frozen.tar.gz)，本页保留文件名与索引。
> 2026-12-09：`documentation/verification-2026-12-07.md` 的历史快照压缩为
> [2026-12-verification-snapshots.tar.gz](2026-12-verification-snapshots.tar.gz)；
> `status.md` §1 的逐日验证记录（2026-11-30～12-08）拆出并压缩为
> [2026-12-status-verification-log.tar.gz](2026-12-status-verification-log.tar.gz)。
> 2026-12-10：`CHANGELOG.md` 里 1.0.0 之后的逐条开发记录（2026-12-08～09，约 4.4k
> 行）拆出为 [2026-12-development-log.tar.gz](2026-12-development-log.tar.gz)；
> `CHANGELOG.md` 只留里程碑与当前修复。
> 当前状态见 [../status.md](../status.md)，后续阶段见
> [2026-11-platform-roadmap.md](../archive/2026-11-archive-batch5.tar.gz)，任务见
> [../tasks/README.md](../tasks/README.md)。

## 里面有什么

| 材料 | 是什么 | 怎么用 |
| :--- | :--- | :--- |
| [2026-11-verification-log.md](2026-12-history-frozen.tar.gz) | 从 `status.md` §1 拆出的 2026-11-02～11-10 逐日验证记录（已冻结） | 按日期查当时的审计数、耗时与已知红 |
| [2026-11-completed-work.md](2026-12-history-frozen.tar.gz) | 从 `status.md` §3.1 拆出的 DS1 / WB1 / UD1 收口记录（已冻结） | 查「当时怎么收口的」、基准与逐项判据 |
| [2026-11-agent-baseline.md](2026-12-history-frozen.tar.gz) | 2026-11-25 三个真实会话的四项 agent 指标基线（中位回合、墙钟、工具错误率、干预） | 判据已从路线图移除；用同一脚本复测时作前后对比 |
| [2026-11-history-docs.tar.gz](2026-11-history-docs.tar.gz) | 2026-09～0.3.1 的逐条变更，与 Q2 逐项进展 / A/B/C 实施记录（2026-11-21 打包） | 解包按文件名查旧版本细节、Q2 基线数字；当前变更见 [../../CHANGELOG.md](../../CHANGELOG.md)，当前计划见 [2026-11-engineering-roadmap.md](../archive/2026-11-archive-batch5.tar.gz) |
| [2026-11-eval.tar.gz](2026-11-eval.tar.gz) | 原 `dev/eval/` 的 Tier B 评测脚本（4 文件；2026-11-05 后无引用） | 解包查当时的评测任务与口径 |
| [2026-12-status-verification-log.md](2026-12-status-verification-log.tar.gz) | `status.md` §1 拆出的 2026-11-30～12-08 逐日验证记录（LD1、image 自证/事务/会话、U0–U6、S0–S5、IS1.0–1.6） | 查那段时间的证据；当前状态见 [../status.md](../status.md) |
| [2026-12-07-verification.md](2026-12-verification-snapshots.tar.gz) | 2026-12-07 当天实际跑过的命令与数字（历史快照；当时的部分 `make` 目标随后已删除） | 查那一天的证据，不要当现行验证口径 |
| [2026-12-development-log.md](2026-12-development-log.tar.gz) | 2026-12-07 1.0.0 之后到 12-09 的逐条开发记录（RF1/DP1/TX1/RH2/DT1/ER2/PF2/TR1/PS1/PK1/IN1/GP1/IS1/NL1/TF1/SM2/CM2/EX5/CG1/CG2 的切片、数字与回退） | 查「当时为什么这么做/试过什么」；里程碑与当前修复见 [../../CHANGELOG.md](../../CHANGELOG.md) |
| [2026-11-history-logs.tar.gz](2026-11-history-logs.tar.gz) | `progress-log.md`（2026-09～10 逐日进度，约 78 KB）与 `verification-log.md`（2026-11-01 前逐日验证） | 解包后按日期/关键词查「当时为什么这么做」；不要通读 |
| [../archive/2026-10-document-migration.md](../archive/2026-10-document-migration.md) | 聊天窗格迁移设计稿、Second-Climacs 上游手册等，已并入迁移压缩包 | 查上游设计；现行聊天见 [../chat.md](../chat.md) |
| [../reference/](../reference/README.md) | 增量解析论文等只读参考，已压缩 | 查增量重绘/解析的来源 |
| [../releases/](../releases) | 0.1.0 ～ 0.8.0 发布说明 | 发布内容与验收命令 |

## 约定

- 历史材料不改写；需要纠正事实时写进当前文档。
- `progress-log.md` / `verification-log.md` 已冻结并打包；`2026-11-verification-log.md` /
  `2026-11-completed-work.md` / `2026-11-agent-baseline.md` 一并打包进
  `2026-12-history-frozen.tar.gz`。里程碑写进 [../../CHANGELOG.md](../../CHANGELOG.md)，
  逐次实验/回退写进 development log（发布前打包），新的验证结果写回
  [../status.md](../status.md) §1 的「当前」段。
