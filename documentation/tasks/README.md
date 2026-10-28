# 任务拆分与并行窗口

> 状态：design；最后核对：2026-10-28。
> 本文把 [document-first-plan.md](../document-first-plan.md) 的阶段拆成可独立执行的
> 任务，供**多个窗口并行**推进。每个任务一个文件：`Tn-*.md`。
>
> 设计、阶段目标与总估计在规划文档；这里只回答"谁在哪个窗口做什么、能碰哪些文件、
> 怎么算做完"。

## 0. 怎么用

1. 挑一个**依赖已合入**的任务（见 §2），在它自己的窗口里打开。
2. 把该任务文件全文给窗口（或让它先读 `documentation/tasks/Tn-*.md`），并要求它：
   - 只改「你拥有的文件」；
   - 只 `git add` 自己改的文件，禁止 `git add -A`；
   - 完成后在本文件末尾的 **结果** 一节写清改了哪些文件、跑过哪些命令、数字与遗留。
3. 依赖合入前不要开工；拿不准就把问题写进结果的「阻塞」。
4. 任务之间的共享文件由**集成者**（主窗口/人）在波次边界统一改，见 §3。

窗口启动模板：

```text
读 documentation/tasks/Tn-*.md 全文，按其中的「步骤」执行。
只改「你拥有的文件」；完成前跑完验收命令，并把结果写进该文件末尾的「结果」一节。
遇到需要改共享文件或别的任务的文件，不要动，写进「阻塞」。
```

## 1. 依赖与波次

```text
T1 止血与基线
 ├─► T3 投影（Cluffer 文档视图） ─┐
 └─► T2 TeX 迁出 ─► T4 typesetting 内核 ─┴─► T5 surface 统一
                                              ├─► T6 主编辑区默认
                                              │     └─► T7 真相统一 ─► T8 删除旧栈
                                              └─► T9 能力上探（可与 T6 并行）
```

| 波次 | 可并行窗口 | 说明 |
| --- | --- | --- |
| W0 | T1 | 止血与基线，必须先合入；它建好基准与并行基建 |
| W1 | T2 ∥ T3 | T2 只动 typesetting/文档，T3 只动 cluffer/document 与投影；互不相交 |
| W2 | T4（T2 合入后即可开，不必等 T3） | 新系统要 `eikonal.typesetting` 这个名字，必须等 T2 删掉旧系统 |
| W3 | T5 | 需要 T3+T4 都合入 |
| W4 | T6 ∥ T9 | T6 动 GUI 主编辑区，T9 动 typesetting/api/包；文件不相交 |
| W5 | T7 | 需要 T6 |
| W6 | T8 | 需要 T7；只做删除与收尾 |

任务的依赖是**任务级**的：W1 里 T2 先合入，T4 就能开工，不必等 T3 跑完。

## 2. 任务表

| 任务 | 阶段 | 内容 | 依赖 | 估计 | 状态 |
| --- | --- | --- | --- | --- | --- |
| [T1](T1-stopgap.md) | P0 | 三个止血修复、基准脚本、并行 FASL 缓存 | — | 1 轮 | pending |
| [T2](T2-tex-move.md) | P0b | TeX 引擎并入 `../eikonal.math/`，腾出 `eikonal.typesetting` | T1 | 1 轮 | pending |
| [T3](T3-projection.md) | P1 | `eikonal.cluffer.document` 文档视图、节点/注解缓存 | T1 | 3–4 轮 | pending |
| [T4](T4-typesetting-core.md) | P2 | 盒模型、度量协议、断行、索引、增量、shadow 对照 | T2（基线来自 T1） | 3–4 轮 | pending |
| [T5](T5-surface.md) | P3 | document surface 统一到 typeset，删重复实现 | T3, T4 | 2–3 轮 | pending |
| [T6](T6-main-surface.md) | P4 | 主编辑区默认 document surface | T5 | 2–3 轮 | pending |
| [T7](T7-truth.md) | P5 | 命令只走 document 事务，undo 统一 | T6 | 3–4 轮 | pending |
| [T8](T8-remove-legacy.md) | P6 | 删除 analyzer/fundamental view/旧窗格/重复实现 | T7 | 2 轮 | pending |
| [T9](T9-capabilities.md) | P7 | 分页/表格/两端对齐/盒协议，`:typesetting.md` | T5 | 2–3 轮 | pending |

总计约 19–25 轮（与规划文档 §4 的估计一致）。

## 3. 并行规则

### 3.1 文件所有权

- 每个任务文件列了「你拥有的文件」；**只有这些文件可以改**。
- 其余文件一律只读；需要改时写进结果的「阻塞」，由集成者排给下一个任务。
- 所有权在波次边界可以转移（例如 `chat.lisp` 先归 T1，T6 才再碰），以任务文件为准。

### 3.2 共享文件（集成者专属）

这些文件**任务窗口不要改**，由集成者在合入时统一更新：

- `CHANGELOG.md`
- `documentation/status.md`
- `documentation/README.md`
- `documentation/document-first-plan.md`
- `documentation/roadmap.md`
- `documentation/tasks/README.md`（§2 的状态列）
- `dev/check-all.sh`（新审计的登记）

任务自己的结果写在自己 `Tn-*.md` 的「结果」一节，集成者据此更新上面这些文件。

### 3.3 构建缓存与并发

同一个 checkout 里并行跑构建会抢 `_eikonal-fasl/`。T1 会给 `dev/bootstrap.lisp` 加
`EIKONAL_FASL_DIR` 支持；此后每个窗口用自己的缓存：

```sh
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-T3 ./run.sh
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-T3 make check   # make 目标会继承环境
```

在 T1 合入前不要并行构建：先串行等 T1。

### 3.4 Git 纪律

- 只 `git add` 自己改的文件；**禁止 `git add -A` / `git commit -a`**（会带上别的窗口的改动）。
- 提交信息按 `STYLE.md`：先做了什么，再为什么，最后验证方式。
- 一个任务可以多次提交；不要把别的任务的改动夹带进来。
- 工作区如有别人的未提交改动，不要 stash/checkout 它们。

### 3.5 验收命令

每个任务至少跑：

```sh
python3 tools/check-style.py --tracked
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-Tn make check
```

再跑任务文件里列出的专项审计/基准。`make audit` 只在集成者合入时跑（耗时且要全绿）。

## 4. 窗口开工/收工清单

开工：

- [ ] 依赖任务的状态是 done（看 `documentation/tasks/README.md` §2 或 git log）。
- [ ] `git status` 里没有你准备改的文件被别的窗口占用。
- [ ] 读过对应的规划小节与任务文件全文。

收工：

- [ ] 只改了「你拥有的文件」。
- [ ] 专项审计/基准有输出，数字抄进结果。
- [ ] `make check` 通过（用独立 FASL 缓存）。
- [ ] 结果一节写了：改了哪些文件、命令与数字、遗留/阻塞、下一步建议。
- [ ] 只 add 自己的文件并提交。

## 5. 集成者在波次边界的检查

1. `git status` 与 `git diff`：确认每个窗口只改了它拥有的文件。
2. 合入顺序按依赖；合入后跑 `make audit`（全量），失败就退回该任务。
3. 更新 §2 状态、`documentation/status.md`、`CHANGELOG.md`、规划文档里的阶段状态。
4. 把新审计登记进 `dev/check-all.sh`（任务不直接改它）。
5. 依据上一个任务的结果，调整下一个任务的「前置条件/已知坑」。

## 6. 任务状态

> 状态值：`pending` / `running` / `done` / `blocked`。
> 任务窗口只在自己的 `Tn-*.md` 末尾写结果；本表由集成者改。

| 任务 | 状态 | 备注 |
| --- | --- | --- |
| T1 | pending | 建议第一个开 |
| T2 | pending | 可与 T3 并行 |
| T3 | pending | 可与 T2 并行 |
| T4 | pending | 等 T2 合入 |
| T5 | pending | 等 T3+T4 |
| T6 | pending | 等 T5 |
| T7 | pending | 等 T6 |
| T8 | pending | 等 T7 |
| T9 | pending | 等 T5，可与 T6 并行 |
