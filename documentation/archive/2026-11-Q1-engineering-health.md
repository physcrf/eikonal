# Q1 — 工程健康度：让门禁能证伪、让项目能续上

> 状态：**工作项全部完成（2026-11-05 收口）**。
> 2026-11-21：A1/B6/B7 三份产出与 EV1 已并入
> [2026-11-archive-batch2.tar.gz](2026-11-archive-batch2.tar.gz)，本文的引用指向该包。
> A1–A7、B1–B7、C1（含第二切片）、C2（含派生写 API）、D1–D4 全部落地；A1 的 12 个
> 升级候选 11 落地、1 由 A3 覆盖；变异 30/30；`--full` 门禁 113 审计全绿。
> 容器实测（B1）已按 2026-11-05 的决定**移出总验收**（本机无容器运行时、无用户
> 名字空间，见 §7.3 第 5 条）；§4 只剩「效果判据」要等之后两个版本回看，定义上
> 不能当天满足。
> 来源：2026-11-04 的外部评审；本任务只接其中第 1/2/3/5 条：
> 测试信息量、规模与连续性、两条架构缝、文档漂移。
> 评审第 4 条（`.eikon` 可执行 + agent 写入的安全模型）与第 6 条（API 面收缩）
> **本轮明确不做**，理由与触发条件见 §6。
> 上位：[architecture.md §1.4](../architecture.md)（作者 = 唯一用户 = 唯一维护者）、
> [status.md](../status.md) §1/§3/§4。
> 与路线图的关系：横切 P2–P4，不新增阶段，见 [platform-roadmap.md §3 末](2026-11-platform-roadmap.md)。

## 0. 为什么做

门禁的价值不是「跑了很多断言」，而是**能发现作者事先不知道的问题**。当前 111 个审计
在防回归上很强，但最近的真实缺陷几乎都是用户肉眼先发现的：

| 观察 | 事实 | 出处 |
| :--- | :--- | :--- |
| 审计多，发现力弱 | 111 个 `check-*.lisp`，`--full` 跑 106 个；最近的 CHANGELOG 条目几乎全是「用户报」的 UI bug | `dev/audits/`、[CHANGELOG](../../CHANGELOG.md) |
| 评测饱和 | Tier B core 45/45，加难集 hard 7/7，对 deepseek-flash 无区分度 | [EV1](2026-11-archive-batch2.tar.gz) §1.5 |
| 两条架构缝 | 软换行仍是 Cluffer 行粒度；直接编辑/跨缓冲区仍绕过 document 事务 | [status.md](../status.md) §3.1 |
| 文档会漂移 | STYLE.md 写「结构类 0」，实跑 `tools/check-style.py` 是 6 个文件 16 处 | 本任务 §2-D1 |
| 规模与连续性 | 主体 96k 行、CLIM fork 87k、harness 327k；1 作者、826 提交、0 CI | `wc -l`、`git shortlog` |

这五条不是「代码写得不好」，而是**单人项目在规模上去之后，反馈回路和恢复能力跟不上**。
Q1 只解决后者；前者（安全、API）另立任务。

## 1. 目标与判据

三条硬判据，做不到就不算完成：

- **G1 新测试能红**：每个新增/升级的审计，都能在一个故意注入的 bug 下失败；种子与
  结果落盘，不允许「写了断言但从没见它红过」。
- **G2 干净机器能续上**：全流程脚本化、可重复；换机器按恢复文档走，卡点 ≤ 3 且都已
  修文。容器脚本与 `Containerfile` 作为可选路径保留；**真实容器数字不作验收项**
  （本机没有容器运行时/用户名字空间，见 §7.3 第 5 条）。
- **G3 两条缝有归属**：各有一份设计文档 + 第一个切片落地 + 回退开关；不要求本轮
  全部收口，但不能再「知道有缝、继续加功能」。

## 2. 工作项

### Q1-A 测试信息量（P0，约 5 窗口）

目标：把「验证作者已知的不变量」扩成「能撞出未知问题」，且不把门禁拖成半小时。

| 项 | 做什么 | 产出 | 验收 |
| :--- | :--- | :--- | :--- |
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
- A5 里确认的历史失败会话，按 [EV1](2026-11-archive-batch2.tar.gz) §1.5 的首选路线交给 EV1
  做评测任务，不在 Q1 内建评测集。

### Q1-B 冷启动与连续性（P0，约 4.5 窗口）

| 项 | 做什么 | 产出 | 验收 |
| :--- | :--- | :--- | :--- |
| B1 | 容器冷启动：debian-slim + SBCL + Quicklisp + SDL2 + 字体，挂三个 checkout，跑 `EIKONAL_RUN=0 ./run.sh` 与离屏冒烟 | `dev/Containerfile`、`dev/bootstrap-container.sh` | 脚本 + 镜像定义落地、语法检查通过、没有运行时时报错明确；**真实容器数字不作验收项**（环境限制，2026-11-05） |
| B2 | 计时与记录：硬件、网络、镜像大小、每步耗时 | `dev/bootstrap.md`（表格，含最近一次实测） | 有最近一次真实数字，不写「应该」 |
| B3 | 恢复演练：换机器按文档走一遍，记录卡点并修文 | `documentation/restore-drill.md` | 新窗口的 agent 照文档 1h 内能跑起来；卡点 ≤ 3 |
| B4 | 版本快照：SBCL、Quicklisp dist、SDL2、fcitx 的实际版本 | `dev/versions.sexp` + 门禁只报告的 `check-versions` | 出现「环境不对」时能一眼定位 |
| B5 | 隐性约定上纸：键位取舍、门禁习惯、命名特例等只在作者脑子里的 20 条 | `dev/README.md` 的「隐性约定」一节 | 20 条，每条一句「不做会怎样」 |
| B6 | 存量盘点：列 10 个无消费者的内部系统/路径，评估删除（不碰导出的稳定 API） | 盘点表 + 删除候选 | ≥ 10 个候选，逐个标消费者数与删除风险 |
| B7 | 第三方视角演练：新 agent 只读 `extending.md` + API 文档写一个最小包，记录卡点 | 演练记录（命令、卡点数、耗时） | 卡点 ≤ 5；所需核心源码文件数 = 0；结果回填 platform-roadmap §5 的生态度量 |

注：B 系列是 bus factor 的唯一硬保障，优先级高于 C；文档写得再全，也不如一条
「换机器能按文档跑起来」的脚本。

### Q1-C 两条架构缝（P1，先设计后动手）

| 项 | 做什么 | 产出 | 验收 |
| :--- | :--- | :--- | :--- |
| C1 | 软换行进 document 布局：现状是 Cluffer 行粒度；目标是把断行机会放进排版/布局层，view 只存宽度 | `documentation/soft-wrap.md` + 第一切片 | 设计含迁移步骤与回退开关；`check-soft-wrap` ≥ 20 项；与 line view 逐行对照；性能不回退 > 10% |
| C2 | 直接编辑/跨缓冲区收进事务：先把所有写路径枚举成表（命令内 / 命令外 / 跨缓冲区 / 公式 / 测试），逐项标「是否事务」 | 写路径表 + 例外白名单 | `check-document-write-paths` 从静态扫描升级为运行时断言 + 例外表；例外只减不增 |
| C3 | 公式多行替换直驱 `text.editing`：归入 C2 的特例，或单列 | 对照测试 | 同一操作走节点写路径与旧路径结果逐字节一致 |

C1 必须带 feature flag（`*soft-wrap-in-document*` 之类）且 line view 可回退；
C2 不做跨缓冲区原子编辑（明确维持现状），只要求单缓冲区内的命令外编辑进事务。

### Q1-D 文档漂移（P2，约 2.5 窗口）

| 项 | 做什么 | 产出 | 验收 |
| :--- | :--- | :--- | :--- |
| D1 | 结构类进门禁：当前 16 处（`dev/eval` 长行 11、注释混用 4：`code/base/decorations.lisp`、`code/document/simple-document.lisp`、`code/gui/clim-esa/editor-edit.lisp`、`dev/check-structure.lisp`；`no-in-package` 1） | 清理 + `check-style.py` 结构类计入退出码 | `--tracked` exit 0，且接进 `check-all.sh` |
| D2 | 数字自动生成：status/style/audits README 的「111、106、493/197/85/211」由脚本产出，文档里用标记块 | `dev/gen-facts.sh` + 门禁校验 | 改一个审计文件后，门禁报「文档数字过期」或自动更新 |
| D3 | 链接与命令校验：所有相对 md 链接存在、`sh` 代码块里的 `./dev/...` / `make ...` 存在（archive 除外） | 扩 `check-structure` | 0 broken link；故意删一个文件能报错 |
| D4 | 季度核对：status 顶部「最后核对」日期 + 抽查 10 条声明对源码/命令 | 流程写进 `make release-check` | 每次发布有一条核对记录 |

## 3. 排期（按窗口，不并行 C 系列）

| 阶段 | 内容 | 窗口 | 出口 |
| :--- | :--- | :--- | :--- |
| P0（本周） | A1、A2、D1、D2、B1 骨架 | 2 | 变异脚本能红；style 进门禁；容器能跑 |
| P1 | A3、A4、B2、B3、B7 | 2 | 属性测试与 fuzz 进默认门禁；恢复文档过一遍；文档演练有卡点数 |
| P2 | C1 设计 + 第一切片、A5、A6、B6 | 3 | 软换行有设计与开关；回放/预算有数字；删除候选有清单 |
| P3 | C2、C3、A7、D3、D4 | 3 | 写路径表与例外白名单；基线截图；链接门禁 |

每个阶段结束在 `status.md` §1 记一行「Q1-Pn 完成，数字如下」，不新开状态文档。

## 4. 总验收

- `./dev/mutation-check.sh`：20 个种子 ≥ 90% 变红，报告落 `dev/audits/`。
- 默认门禁新增 A3/A4/D1/D2/D3 后仍 ≤ 15 分钟；`--full` 不超过 30 分钟。
- C1/C2 各有设计文档 + 第一切片 + 回退开关；例外表有数字且只减不增。
- `python3 tools/check-style.py --tracked` exit 0；文档计数由脚本生成。
- **效果判据**：之后连续两个版本，CHANGELOG 里至少有 1 条是门禁/测试先于用户发现的
  缺陷（条目里标「门禁先发现」），用来验证 Q1 真的改变了反馈回路。

## 5. 风险与回退

| 风险 | 处理 |
| :--- | :--- |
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
- **EV1 的 agent 评测加难**：归 [EV1](2026-11-archive-batch2.tar.gz)，Q1 不重复造任务。
- **不为了「更保险」把 `--full` 接进日常提交**：日常仍是 `make check`，Q1 的新增
  慢测试进 `--full` 或每周任务。

## 7. 结果（2026-11-04，本窗口）

### 7.1 落地的文件

**新审计**（都进 `check-all.sh` 的审计段）：

- `dev/audits/check-document-properties.lisp`（A3）：1000 条固定 seed 的随机
  insert/delete/replace + undo/redo，五条不变量；另有 `broken-document`（把
  `DOCUMENT-UNDO` 覆写成永远 NIL）证明 P4 不是空断言。实测 0 违规、0.6s。
- `dev/audits/check-edit-fuzz.lisp`（A4）：离屏 surface 真命令流 10 000 事件 × 3 seed，
  每步查光标合法/结构不坏，每 1000 事件存盘重载比字节。实测 0 违规、11.8s。
- `dev/audits/check-soft-wrap.lisp`（C1）：30 项，锁住「一行 = 一个节点」、断在空格/
  CJK、`:none`/`*soft-wrap-p*` 回退、光标跨软断点两侧。
- `dev/audits/check-versions.sh`（B4）：工具链快照 vs 当前环境，**只报告**。
- `dev/audits/check-chat-replay.lisp`（A5）：20 段真实会话回放（fixtures 本地生成、
  `.gitignore`），断言 message-node 投影/折叠切项/光标反查。
- `dev/audits/check-perf-budget.lisp` + `dev/bench/budgets.sexp` + `dev/bench/soak.sh`
  （A6）：四个场景有基线与上限；30 分钟 soak 单独跑。
- `dev/audits/check-visual-baseline.lisp` + `dev/snapshots/visual/`（A7）：
  5 场景 × 3 主题 × 2 字号 = 30 张 golden PNG（同机生成），逐像素比、容差 0.1%；
  改动会被抓（实测换掉一张基线 → 2.76% 像素不同 → 红）。

**新工具与脚本**：

- `dev/mutation-check.sh` + `dev/audits/mutation-check.lisp` +
  `dev/audits/mutation-seeds.sexp`（A2）：20 颗种子，报告
  `dev/audits/mutation-report.md`。
- `tools/check-doc-links.py`（D3）：Markdown 相对链接、`./dev/...` 脚本、`make` 目标；
  `--self-test` 证明坏链会被抓住。
- `tools/check-release-facts.py` + `make release-facts`（D4）：十条发布事实
  （状态日期/tag/CHANGELOG/发布说明/版本一致/API 计数/包清单/链接/验证记录）。
- `dev/Containerfile` + `dev/bootstrap-container.sh`（B1/B2）。
- `dev/restore-drill.sh` + `documentation/restore-drill.md`（B3）+ `dev/bootstrap.md`
  （B2：实测表与未验证的容器项）。
- `dev/versions.sexp`（B4）。

**改动的既有文件**：

- `tools/check-style.py`：结构类计入退出码；`dev/check-all.sh` 第 1 步接风格门禁。
- `tools/check-doc-facts.py`：加 `--fix`，改完源码能自动改写三处计数行。
- `dev/check-all.sh`：接风格、文档链接、四个新审计。
- `dev/audits/check-document-write-paths.lisp`（C2）：加五条**运行时**断言（命令内 /
  命令外 / 注解 / 删除 / 撤销各一次 revision + 一个撤销条目 + 一次通知）+ 例外表上限
  断言。
- `dev/audits/check-kill-ring.lisp`：补「空片段不进环」两条（变异自检第一次跑出来的
  唯一漏网）。
- `code/typesetting/engine-document.lisp` / `packages.lisp`（C1）：`*soft-wrap-p*` 开关
  （NIL = 每个源码行一行，等价于关掉软换行）。
- `dev/bootstrap.lisp`：源码树先扫本 checkout（变异副本要真的被编译）、支持
  `EIKONAL_WORKSPACE`。
- 文档：`documentation/soft-wrap.md`（新）、`documentation/restore-drill.md`（新）、
  `document-contract.md` §2.6.1（写路径表 + 例外白名单）、`dev/README.md` §9（20 条隐性
  约定）、`dev/audits/README.md` 索引、`STYLE.md`、`CHANGELOG.md`、`status.md`。

**盘点类产出**（只读分析，子窗口完成）：

- `documentation/archive/2026-11-archive-batch2.tar.gz`：20 个审计按四类打标 +
  **12 个升级候选**（每个含行为级替代方案）。关键发现：`layout-authority` 7/7 全是
  `file-contains-p`；`keybindings` 有 4 处只 `format` 不 `check`（失败不影响退出码）；
  `help` 约 24/65 是子串搜索。
- `documentation/archive/2026-11-archive-batch2.tar.gz`：16 个候选（6 个建议删、2 个标废弃、8 个保留），
  以及 3 个「看似没人用其实不能删」的陷阱（`eikonal.chat.harness`、`eikonal.test`、
  `eikonal.typesetting` 的 `::` 协议）。

### 7.2 跑过的命令与数字

```
TIERB_SELFTEST=1 sbcl --load dev/eval/tier-b.lisp        → SELFTEST: hard=10 failures=0
TIERB_SET=hard TIERB_REPEATS=3 sbcl --load dev/eval/tier-b.lisp → 30/30 passed（仍饱和）
sbcl --load dev/audits/check-document-properties.lisp    → 4 项，0 失败；1000 条 0.6s
SDL_VIDEODRIVER=offscreen sbcl --load check-edit-fuzz.lisp → 3 项，0 失败；30 000 事件 11.8s
sbcl --load dev/audits/check-soft-wrap.lisp              → 30 项，0 失败
sbcl --load dev/audits/check-document-write-paths.lisp   → 18 项，0 失败（含 5 条运行时）
./dev/mutation-check.sh                                  → red=21/21（报告 mutation-report.md）
                                                           （首轮 19/20 暴露 kill-ring 漏断言，补后全红）
./dev/restore-drill.sh                                   → 222s；卡点 1（修复前：文档链接
                                                           依赖九个包，已改为全复制）
python3 tools/check-doc-links.py                         → 40 个 md，0 处问题；--self-test 抓住坏链
python3 tools/check-release-facts.py                     → 10 条通过（0.3.1）
python3 tools/check-style.py --tracked 之外的 JSONL/seed  → 变异 27→28 颗，全红
VISUAL_UPDATE=1 sbcl --load check-visual-baseline.lisp   → 30 张基线（5 场景 × 3 主题 × 2 字号）
sbcl --load check-visual-baseline.lisp                   → 30 项一致；换掉一张基线 → 2.76% 差异 → 红
dev/restore-drill.sh                                     → 231s（装 Quicklisp 20s + 编译 196s + 冒烟 14s），卡点 0
python3 tools/check-doc-facts.py                         → 通过（计数 113 lisp + 1 sh，门禁 109）
./dev/check-all.sh                                       → CHECK-ALL-OK
```

### 7.3 遗留（下一窗口接手）

1. ~~A5 真实会话回放~~：已做 —— `check-chat-replay` 20 段 fixture、101 项、0 失败
   （fixtures 本地生成、不入库；没 fixtures 时审计跳过）。
2. ~~A6 性能/内存预算~~：已做 —— `check-perf-budget` 四场景（10MB 文本 475ms/+38MB；
   5k 消息投影 43ms/+20MB；首次排版 108ms/+54MB；增量 7ms），超上限红、慢 20% 报警；
   30 分钟 soak 在 `dev/bench/soak.sh`（1 分钟冒烟：164k 事件、RSS 307MB 稳定）。
3. ~~A7 像素基线~~：已做 —— `check-visual-baseline`：5 个关键界面 × 3 主题（light/dark/
   contrast）× 2 档字号（18/21，对应 0.7/1.0 UI scale）共 30 张 golden PNG（同机生成、
   入库），逐像素比、单通道容差 8、差异上限 0.1%；`VISUAL_UPDATE=1` 重建；
   `EIKONAL_VISUAL_STRICT=0` 时跨机器只报数。实测「换掉一张基线」→ 2.76% 差异 → 审计红。
4. ~~B7 第三方视角演练~~：已做 —— 新 agent 只读 5 篇文档 + 2 份清单样例，**0 个核心
   源码文件**，写出可 `asdf:load-system` 的最小包（17 项注册自检 + `package-install`
   - `package-load` 全绿），5 个卡点，报告 `documentation/archive/2026-11-archive-batch2.tar.gz`。
   5 个卡点的回填见报告末尾：`extending.md` 的「只依赖 api」示例与
   `define-minor-mode`/`register-document-format` 的层级冲突是**文档问题**，已记进
   §7.3 第 9 条；`package-install` 返回旧描述符是**真 bug**，另立。
5. ~~B1 容器实测~~：**已从总验收移除（2026-11-05 的决定）**。本机没有 docker/podman、
   用户名字空间被内核拒绝（`unshare -r` → EPERM）、没有 root，rootless 容器也不可行；
   `bootstrap-container.sh` 只做语法检查与「没有运行时」的明确报错。脚本与
   `dev/Containerfile` 保留为**可选路径**：换到有运行时的机器上按 `dev/bootstrap.md`
   跑一次即可。B3 的 Lisp 层冷启动有真实数字（231s、卡点 0，见 `dev/.restore-drill.log`）。
6. ~~C1 后续切片（第二切片）~~：已落地 —— `%BREAKPOINT-AT`（纯谓词）是断行机会的
   唯一规则，`%BREAK-OPPORTUNITIES` 是它的批量版（最优断行用）；贪心只在断点处换行，
   溢出处退到本行最后一个断点（注解切开的词不再从中间断开），整行无断点才宽出去。
   预计算断点表会把 800 条长会话首次排版从 0.9s 拖到 2.1s，所以贪心按需问 O(1) 谓词。
   `check-soft-wrap` 30 → 37 项。第三切片（布局断点表）只在「按视觉行上下移动要精确到
   软断点」时才需要，暂不做。
7. ~~C2 的例外只减不增~~：**已收口（2026-11-05）** —— chat-commands.lisp 的 4 处 raw 写
   收进 `code/base/derived-buffer.lisp` 的显式 API（`clear-buffer-text` /
   `truncate-buffer-at`，随 `eikonal.base` 导出）。白名单总数仍是 5 处（只减不增），
   但从「散落在 chat」变成「一处、有文档、可审计」；`check-document-write-paths`
   18 → 20 项，新增「chat 里 0 处 raw 写」「派生原语只在 derived-buffer.lisp」。
8. **A1 的 12 个升级候选**落了 11 个（其余 1 个由 A3 覆盖）：
   - `keybindings` 的 4 处「C-g 只打印不 check」→ 真计数（种子
     `abort-hook-registration-removed`）；
   - `document-write-paths` 的五条写路径运行时断言（C2 时落地）；
   - `layout-authority` 的**行为级**断言：从 7 条 `file-contains-p` 扩到 17 项，验
     「盒的节点下标指向真实 TEXT-RUN、换成两个 text-run 时下标各指各的、交换节点文本
     盒顺序跟着换、改文档重建布局、行内对象盒记住下标」（种子
     `layout-authority-box-loses-node`）；
   - `typesetting-parity`：补行内对象盒几何、CJK↔拉丁间距盒、断行宽度边界 79/80/81
     （种子 `inline-object-box-loses-node-index`）；
   - `command-layer`：M-x 显示名唯一 / 只含 :user,:legacy / help 不含内部命令 /
     COM- 前缀登记被拒且不留痕（种子 `mx-lists-internal-commands`）；
   - `document-transaction`：监听者契约（报错不让编辑失败、其余监听者照常收到通知、
     重入撤销被拒绝并报告），顺带把核心行为改成这个契约（种子
     `listener-error-propagates`）；
   - `chat-fold`：6 条消息投影成 document，两种折叠状态断言 `:GROUP` /
     `:GROUP-MEMBER` / `:GROUP-OPEN` / `:GROUP-HEADER` / `:MESSAGE-FIRST` /
     `:AFTER-SUMMARY`（种子 `group-member-marker-dropped`）；
   - `package-lock`：两个线程并发写锁 20 轮，最终文件总是完整一份、不留临时文件
     （rename 失败注入审计里本来就有）；
   - `api-surface`：导出面签名冻结（`api-surface.sexp` 的 FNV-1a 摘要，
     `API_SURFACE_UPDATE=1` 重写基线）+ 只用稳定面的最小客户端（模式/文件类型/命令
     定义与查找全跑通；顺带证伪了 B7 卡点 1 的一半）；
   - `help`：帮助页里有指向别处的链接、`HELP-FOLLOW` 切换主题、运行时改 docstring
     后重新打开同一主题立刻看到新内容（种子 `help-follow-does-not-navigate`）；
   - `chat-surface`：320/480/800 三个窄宽下每行不溢出、行数单调、气泡底色都画得出来；
     换主题只改颜色不改几何（种子 `typeset-ignores-width`）。
   `document-model` 的随机编辑序列由 A3 的 `check-document-properties` 覆盖，不重复造。
9. **B7 的 5 个卡点**：3 个是文档问题（`extending.md` §1 的示例引用 `eikonal.clim`/
   `eikonal.editor.base` 与「只依赖 api」矛盾；`define-minor-mode` /
   `register-document-format` 被文档点名但实测是 `:INTERNAL`；`find-command-by-name`
   签名没写），2 个是 API/实现问题（`user-command-p` 在 `:INTERNAL`、
   `package-install` 返回的 desc 仍指向归档源且 `:INSTALLED-P NIL`）。
