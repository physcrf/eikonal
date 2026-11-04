# Q1 — 工程健康度：让门禁能证伪、让项目能续上

> 状态：**规划中**（只落文档，未动代码）；2026-11-04 建立。owner：下一个接手的窗口。
> 来源：2026-11-04 的外部评审；本任务只接其中第 1/2/3/5 条：
> 测试信息量、规模与连续性、两条架构缝、文档漂移。
> 评审第 4 条（`.eikon` 可执行 + agent 写入的安全模型）与第 6 条（API 面收缩）
> **本轮明确不做**，理由与触发条件见 §6。
> 上位：[architecture.md §1.4](../architecture.md)（作者 = 唯一用户 = 唯一维护者）、
> [status.md](../status.md) §1/§3/§4。
> 与路线图的关系：横切 P2–P4，不新增阶段，见 [platform-roadmap.md §3 末](../platform-roadmap.md)。

## 0. 为什么做

门禁的价值不是「跑了很多断言」，而是**能发现作者事先不知道的问题**。当前 111 个审计
在防回归上很强，但最近的真实缺陷几乎都是用户肉眼先发现的：

| 观察 | 事实 | 出处 |
| --- | --- | --- |
| 审计多，发现力弱 | 111 个 `check-*.lisp`，`--full` 跑 106 个；最近的 CHANGELOG 条目几乎全是「用户报」的 UI bug | `dev/audits/`、[CHANGELOG](../../CHANGELOG.md) |
| 评测饱和 | Tier B core 45/45，加难集 hard 7/7，对 deepseek-flash 无区分度 | [EV1](EV1-eval-harder.md) §1.5 |
| 两条架构缝 | 软换行仍是 Cluffer 行粒度；直接编辑/跨缓冲区仍绕过 document 事务 | [status.md](../status.md) §3.1 |
| 文档会漂移 | STYLE.md 写「结构类 0」，实跑 `tools/check-style.py` 是 6 个文件 16 处 | 本任务 §2-D1 |
| 规模与连续性 | 主体 96k 行、CLIM fork 87k、harness 327k；1 作者、826 提交、0 CI | `wc -l`、`git shortlog` |

这五条不是「代码写得不好」，而是**单人项目在规模上去之后，反馈回路和恢复能力跟不上**。
Q1 只解决后者；前者（安全、API）另立任务。

## 1. 目标与判据

三条硬判据，做不到就不算完成：

- **G1 新测试能红**：每个新增/升级的审计，都能在一个故意注入的 bug 下失败；种子与
  结果落盘，不允许「写了断言但从没见它红过」。
- **G2 干净机器能续上**：从空容器到开窗 ≤ 30 分钟，全流程脚本化、可重复；换机器
  按恢复文档走，卡点 ≤ 3 且都已修文。
- **G3 两条缝有归属**：各有一份设计文档 + 第一个切片落地 + 回退开关；不要求本轮
  全部收口，但不能再「知道有缝、继续加功能」。

## 2. 工作项

### Q1-A 测试信息量（P0，约 5 窗口）

目标：把「验证作者已知的不变量」扩成「能撞出未知问题」，且不把门禁拖成半小时。

| 项 | 做什么 | 产出 | 验收 |
| --- | --- | --- | --- |
| A1 | 审计盘点：抽样 20 个代表性审计，按「不变量 / 投影 / 像素 / 行为回放」四类打标，挑出只断言「符号存在、文本存在」的 | 本任务 §7 的清单 + 升级候选 ≥ 10 个 | 每个候选给出行为级替代方案 |
| A2 | 变异自检：`dev/mutation-check.sh` 在 `git worktree` 副本里注入已知 bug，跑对应 `--only` 审计，要求变红 | `dev/mutation-check.sh`、`dev/audits/mutation-seeds.sexp` | 20 个种子 ≥ 90% 变红；不变红的回到 A1 补断言 |
| A3 | document 事务属性测试：随机 insert/delete/replace 序列 + undo/redo，固定 seed | `dev/audits/check-document-properties.lisp` | 5 条不变量；1 个故意破坏的实现能被抓住；1000 序列 < 60s |
| A4 | 编辑 fuzz：离屏 surface 上随机键盘/命令流（插入、删除、移动、undo、save/reload） | `dev/audits/check-edit-fuzz.lisp` | 10k 事件 × 3 seed 无未处理条件；保存-重载逐字节一致 |
| A5 | 真实会话回放：从 `~/.eikonal.d/chats` 取 20 条，重放成 message-node，断言消息数/折叠/摘要/光标映射 | `dev/audits/check-chat-replay.lisp` + 本地 fixtures | 20 条全过；至少 1 条是历史 bug 的回归 |
| A6 | 性能/内存预算：10MB 文本、5k 消息、30 分钟编辑 soak 的 RSS 与帧时间 | `dev/bench/budgets.sexp`、`check-perf-budget.lisp` | 4 个场景有数字与上限；回归 > 20% 报警 |
| A7 | 像素基线：3 主题 × 2 DPI 的 golden PNG + 容差 diff（现有像素审计只比重画前后，缺跨版本基线） | `dev/audits/check-visual-baseline.lisp` | 5 个关键界面有基线；同机生成，容差 ≤ 0.1% 像素 |

约束：

- A3/A4 进默认门禁（快）；A5/A6/A7 进 `--full` 或每周任务，不许拖慢日常 `make check`。
- **不新增**「只断言符号存在」的审计。每个新审计文件头必须写「回答什么问题、
  哪条断言曾在哪个 bug 上红过」。
- A5 的回放素材只在本地生成（`dev/fixtures/` 进 `.gitignore`），不把真实会话提交。
- A5 里确认的历史失败会话，按 [EV1](EV1-eval-harder.md) §1.5 的首选路线交给 EV1
  做评测任务，不在 Q1 内建评测集。

### Q1-B 冷启动与连续性（P0，约 4.5 窗口）

| 项 | 做什么 | 产出 | 验收 |
| --- | --- | --- | --- |
| B1 | 容器冷启动：debian-slim + SBCL + Quicklisp + SDL2 + 字体，挂三个 checkout，跑 `EIKONAL_RUN=0 ./run.sh` 与离屏冒烟 | `dev/Containerfile`、`dev/bootstrap-container.sh` | 空镜像到 `@@@` 通过 ≤ 30 分钟；脚本 exit 0 |
| B2 | 计时与记录：硬件、网络、镜像大小、每步耗时 | `dev/bootstrap.md`（表格，含最近一次实测） | 有最近一次真实数字，不写「应该」 |
| B3 | 恢复演练：换机器按文档走一遍，记录卡点并修文 | `documentation/restore-drill.md` | 新窗口的 agent 照文档 1h 内能跑起来；卡点 ≤ 3 |
| B4 | 版本快照：SBCL、Quicklisp dist、SDL2、fcitx 的实际版本 | `dev/versions.sexp` + 门禁只报告的 `check-versions` | 出现「环境不对」时能一眼定位 |
| B5 | 隐性约定上纸：键位取舍、门禁习惯、命名特例等只在作者脑子里的 20 条 | `dev/README.md` 的「隐性约定」一节 | 20 条，每条一句「不做会怎样」 |
| B6 | 存量盘点：列 10 个无消费者的内部系统/路径，评估删除（不碰导出的稳定 API） | 盘点表 + 删除候选 | ≥ 10 个候选，逐个标消费者数与删除风险 |
| B7 | 第三方视角演练：新 agent 只读 `extending.md` + API 文档写一个最小包，记录卡点 | 演练记录（命令、卡点数、耗时） | 卡点 ≤ 5；所需核心源码文件数 = 0；结果回填 platform-roadmap §5 的生态度量 |

注：B 系列是 bus factor 的唯一硬保障，优先级高于 C；文档写得再全，也不如一条
「空容器 30 分钟能开窗」的脚本。

### Q1-C 两条架构缝（P1，先设计后动手）

| 项 | 做什么 | 产出 | 验收 |
| --- | --- | --- | --- |
| C1 | 软换行进 document 布局：现状是 Cluffer 行粒度；目标是把断行机会放进排版/布局层，view 只存宽度 | `documentation/soft-wrap.md` + 第一切片 | 设计含迁移步骤与回退开关；`check-soft-wrap` ≥ 20 项；与 line view 逐行对照；性能不回退 > 10% |
| C2 | 直接编辑/跨缓冲区收进事务：先把所有写路径枚举成表（命令内 / 命令外 / 跨缓冲区 / 公式 / 测试），逐项标「是否事务」 | 写路径表 + 例外白名单 | `check-document-write-paths` 从静态扫描升级为运行时断言 + 例外表；例外只减不增 |
| C3 | 公式多行替换直驱 `text.editing`：归入 C2 的特例，或单列 | 对照测试 | 同一操作走节点写路径与旧路径结果逐字节一致 |

C1 必须带 feature flag（`*soft-wrap-in-document*` 之类）且 line view 可回退；
C2 不做跨缓冲区原子编辑（明确维持现状），只要求单缓冲区内的命令外编辑进事务。

### Q1-D 文档漂移（P2，约 2.5 窗口）

| 项 | 做什么 | 产出 | 验收 |
| --- | --- | --- | --- |
| D1 | 结构类进门禁：当前 16 处（`dev/eval` 长行 11、注释混用 4：`code/base/decorations.lisp`、`code/document/simple-document.lisp`、`code/gui/clim-esa/editor-edit.lisp`、`dev/check-structure.lisp`；`no-in-package` 1） | 清理 + `check-style.py` 结构类计入退出码 | `--tracked` exit 0，且接进 `check-all.sh` |
| D2 | 数字自动生成：status/style/audits README 的「111、106、493/197/85/211」由脚本产出，文档里用标记块 | `dev/gen-facts.sh` + 门禁校验 | 改一个审计文件后，门禁报「文档数字过期」或自动更新 |
| D3 | 链接与命令校验：所有相对 md 链接存在、`sh` 代码块里的 `./dev/...` / `make ...` 存在（archive 除外） | 扩 `check-structure` | 0 broken link；故意删一个文件能报错 |
| D4 | 季度核对：status 顶部「最后核对」日期 + 抽查 10 条声明对源码/命令 | 流程写进 `make release-check` | 每次发布有一条核对记录 |

## 3. 排期（按窗口，不并行 C 系列）

| 阶段 | 内容 | 窗口 | 出口 |
| --- | --- | --- | --- |
| P0（本周） | A1、A2、D1、D2、B1 骨架 | 2 | 变异脚本能红；style 进门禁；容器能跑 |
| P1 | A3、A4、B2、B3、B7 | 2 | 属性测试与 fuzz 进默认门禁；恢复文档过一遍；文档演练有卡点数 |
| P2 | C1 设计 + 第一切片、A5、A6、B6 | 3 | 软换行有设计与开关；回放/预算有数字；删除候选有清单 |
| P3 | C2、C3、A7、D3、D4 | 3 | 写路径表与例外白名单；基线截图；链接门禁 |

每个阶段结束在 `status.md` §1 记一行「Q1-Pn 完成，数字如下」，不新开状态文档。

## 4. 总验收

- `./dev/mutation-check.sh`：20 个种子 ≥ 90% 变红，报告落 `dev/audits/`。
- `./dev/bootstrap-container.sh`：干净环境 ≤ 30 分钟开窗，日志入库。
- 默认门禁新增 A3/A4/D1/D2/D3 后仍 ≤ 15 分钟；`--full` 不超过 30 分钟。
- C1/C2 各有设计文档 + 第一切片 + 回退开关；例外表有数字且只减不增。
- `python3 tools/check-style.py --tracked` exit 0；文档计数由脚本生成。
- **效果判据**：之后连续两个版本，CHANGELOG 里至少有 1 条是门禁/测试先于用户发现的
  缺陷（条目里标「门禁先发现」），用来验证 Q1 真的改变了反馈回路。

## 5. 风险与回退

| 风险 | 处理 |
| --- | --- |
| 属性/ fuzz 测试 flake | 固定 seed；失败落最小复现序列；flake 不许 skip，只能修或降级为诊断 |
| 像素基线跨机器不稳 | 基线同机生成，跨机只报数；容差写进 `budgets.sexp` |
| C1 改动面大 | feature flag + line view 回退；第一切片只做「布局产出断点」，不动存储 |
| 冷启动镜像过大/网络慢 | 分层缓存；镜像不入库；记录首次与缓存后两个耗时 |
| 被新功能挤占 | 每阶段只开一个 Q1 窗口；C 系列不与其他窗口并行 |
| 真实会话含隐私 | fixtures 本地生成、`.gitignore`；只提交脱敏后的断言数字 |

## 6. 明确不做

- **评审第 4 条（安全模型）**：`.eikon` 是可执行 Lisp + agent 可写文件 + agent 读外部
  内容，这条链需要单独设计（信任边界、确认、安全预览），不塞进 Q1。触发条件：出现
  第二个写者、agent 默认开启运行时写、或开始分享 `.eikon` 页面。
- **评审第 6 条（API 面收缩）**：493 导出、v13 冻结的成本另立任务；Q1 只保证
  `check-api-surface` 不继续变红。
- **CI**：维持 [architecture.md §1.4](../architecture.md) 的本地门禁，不接 GitHub Actions。
- **EV1 的 agent 评测加难**：归 [EV1](EV1-eval-harder.md)，Q1 不重复造任务。
- **不为了「更保险」把 `--full` 接进日常提交**：日常仍是 `make check`，Q1 的新增
  慢测试进 `--full` 或每周任务。

## 7. 结果

（待填：改了哪些文件、跑过哪些命令、数字与遗留。）
