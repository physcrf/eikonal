# LQ1 Lisp 惯用法、错误恢复与长期可维护性

> 状态：`design`（未开工）（2026-12-20）。
> 来源：作者 2026-12-20 要求「以 Lisp 大师和 Lisp 工程师的视角评价 eikonal」；评价中可落地的
> 改进收口为本任务，尚未开工。
> 范围：跨切面的代码质量工作——错误恢复/restart 策略、任务编号注释、回归探针、全局 special
> 与 CLOS 建模、超大文件与平台依赖。不改 document 协议语义、渲染/排版算法与包系统对外行为；
> 除各切片明确声明外，行为保持等价。
> 相关：[architecture.md](../architecture.md)、[no-gates.md](../no-gates.md)、
> [extending.md](../extending.md)、[条件层](../../code/conditions/)、[focus](../../code/focus/)、
> [file-io](../../code/file-io/)、[命令层](../command-layer.md)。

> 本页只登记规划，不是已开窗的实现记录。开工前先由作者确认切片与顺序；结果写回 §5。

## 0. 一句话

在不改变现有行为与 no-gates 口径的前提下，把 eikonal 从「作者一个人能把住、但接手成本
高、错误路径以吞掉为主」的代码基，逐步改成「恢复点可见、设计理由不依赖短命任务页、关键
回归不依赖记忆」的代码基；每片小而可逆，不做全仓重构。

## 1. 现状与基线

以下数字是 2026-12-20 在 `d53bbc41` 工作树上的粗计（`code/`、Lisp 源码；不含量化排版数据
文件之外的资产），只用于开窗时对比，不作为门禁指标：

| 指标 | 数值 |
| :--- | ---: |
| `code/` Lisp 行数 / 文件数 | 218,365 / 757 |
| `code/` 内 `.asd` / `defpackage` | 49 / 75 |
| `defun` / `defmethod` / `defgeneric` | 7,903 / 992 / 317 |
| `defclass` / `define-condition` / `defmacro` | 218 / 102 / 74 |
| `defparameter` / `defvar` | 1,232 / 578 |
| `handler-case` / `handler-bind` | 637 / 99 |
| `restart-case` / `invoke-restart` | 21（含 lisp-mode 关键字表 2 处）/ 8 |
| `ignore-errors` | 883（其中同行标 `; swallow-ok` 的 18 处） |
| 超过 1,000 行的文件 | 26（最大 3,044 行，`math/typesetting/glyph-paths.lisp`） |
| 使用 `sb-mop`/`sb-int`/`sb-introspect`/`sb-thread` 等 SBCL 扩展的文件 | 26 |
| FiveAM 套件 / check 形式（粗计） | 24 / 约 1,560 |
| `make test-fast`（2026-12-20 实跑） | 539 checks 全过；加载 + 套件 4,251 ms，墙钟 4,467 ms |
| 注释中含任务编号风格引用（粗计） | 约 890 行，涉及 218 个文件 |

**已有基础（不是从零开始）**：

- 条件根与分类已经在 [conditions](../../code/conditions/) 里（`eikonal.error` →
  bug / user / environment）；`noted-error` 去重与 error inbox 是有意设计的可见性通道。
- restart 并非没有：自动保存读取（`code/gui/clim-esa/autosave.lisp`）、包加载（`registry-load.lisp`）、
  tree document 加载（`tree-document.lisp`）、页面白名单（`page-whitelist.lisp`）、命令结果
  （`command-outcome.lisp`）等处已有 `restart-case`；问题是这套惯例没有推广到大多数
  `ignore-errors`/`handler-case` 路径。
- `swallow-ok` 注释惯例已存在，但只覆盖 18 / 883；多数吞错点没有说明「为什么可以吞」。
- 验证文化扎实：`make test` / `test-fast` / `smoke` / offscreen frame / 快照 diff / 探针
  库 / `doc-refs` 都在，只是全部依赖作者记得手动跑——这是 no-gates 的自觉取舍。

**评价指出的主要缺口**：

1. **恢复点缺失**：大量错误被 `handler-case` 返回或 `ignore-errors` 吞掉，调用方与用户失去
   `retry`/`abort`/`use-value` 的选择权；`noted-error` 只解决「是否可见」，不解决「能否恢复」。
2. **设计理由绑在短命任务页**：任务页完成后会从目录删除，注释里的 `FM1.1`/`UC2`/`DE1.4`
   等编号会变成无出处的考古层；`make doc-refs` 只查路径，不查任务号。
3. **回归依赖记忆**：三仓 pin、核心检查、GUI 离屏样张分散在多个 `make` 目标里，没有把
   「收工前/重启后要跑什么」收成一条命令。
4. **状态与建模**：`defparameter`/`defvar` 数量大，配置、注册表与调用期上下文都住在
   special 变量里；CLOS 主要作为协议层使用。
5. **规模与依赖**：26 个千行级文件，SBCL 扩展散在 26 个文件里；单人维护的 bus factor 是
   结构性风险（不靠任务切片解决，但可以降低局部成本）。

## 2. 切片

### LQ1.1 restart 化与错误策略收敛（高，优先）

**目标**：把「预期可恢复的错误」从吞掉改为给出 restart，并让命令层/GUI 决定恢复策略；
把确实可吞的点显式标注理由。

**做法**：

1. 先写一份错误策略表（放稳定文档，不依赖任务号）：哪些条件属于 user / environment 错误，
   哪些位置允许吞、哪些必须冒泡、由哪一层选择 restart。与 `noted-error` 的现有口径对齐。
2. 选三个面做第一批：文件保存（`code/file-io/file-io-write.lisp`）、页面读取
   （`code/file-io/tree-document.lisp`、`code/page/page-whitelist.lisp`）、命令执行边界
   （`code/gui/clim-esa/command-outcome.lisp`）。在现有 `restart-case` 惯例上补
   `:retry` / `:use-value` / `:abort` 一类的恢复点，由命令层与错误表面选择。
3. 逐点 triage `ignore-errors`：能换 restart 或带 report 的 `handler-case` 就换；确实可吞的
   沿用 `; swallow-ok: <理由>` 标注；目标不是把数字清零，而是让每个吞错点有理由。
4. 不改变条件层级根、`noted-error` 去重策略与 error inbox；新增 restart 必须确保恢复后不
   放大错误记录。

**验收**：

- 三个面各有可复现的失败场景（如保存失败后重试/放弃、页面解析失败后占位或退出、命令出错
  后可继续），且都有探针或离屏 frame 证据；
- `ignore-errors` 中未标注理由的数量较 §1 基线明显下降，剩余点理由可查；
- `make test`、`make test-fast`、`make smoke` 不回归；GUI 可见变化附离屏 frame 或真实窗口证据；
- 策略表写入稳定文档并被 [command-layer.md](../command-layer.md) 或 [error-surface.md](../error-surface.md)
  引用（二选一，不复制事实）。

**范围外**：引入第三方错误处理库；把全部 `handler-case` 改成 restart；改动 `eikonal.conditions`
的根条件与既有条件类名。

### LQ1.2 任务编号注释 → 稳定设计理由（低风险）

**目标**：把注释中仍指导当前设计的「为什么」从任务编号脱钩，迁到稳定文档或就地写成一句
why；历史细节留给 git 提交历史。

**做法**：

1. 粗扫 `code/` 注释中的任务号引用（按 `FM`/`DE`/`RD`/`SE`/`CG`/`UC` 等前缀），按模块分组；
2. 取舍原则：仍在约束当前行为的理由 → 写进对应主题文档的「为什么」或就地一句 why；
   只属于过程史的内容 → 删除，交给 git；
3. 先试点 `focus`、`document`、`file-io` 三个纯层模块，再决定是否扩大；
4. 遵守文档政策：只写当前架构与取舍，不新增历史叙述。

**验收**：

- 试点模块的注释不再依赖任务号定位设计理由（或同时给稳定文档链接）；
- `make doc-refs` 0 失败；被删的任务页不留下悬空引用；
- 文档不重复表达同一事实（architecture / 主题文档 / 代码注释之间只保一所）。

**范围外**：不改任务页本身的历史记录方式；不做全仓一次清完。

### LQ1.3 常态回归探针（中）

**目标**：让「收工前/重启后要跑什么」是一条可重复命令，减少对作者记忆的依赖；仍按
[no-gates.md](../no-gates.md)：不接 CI、不装 hook、不作为提交门禁。

**做法**：

- 一条探针命令/脚本覆盖：三仓 pin 与工作树状态、核心检查入口、关键离屏 GUI 样张；
- 输出机器可读摘要与失败清单，失败非零退出；
- 可被外部定时器或 SE1 supervisor 的验证流程**按需**调用，但项目本身不要求定时运行；
- 结果记入任务页 §5 或 release 清单，不替代真实窗口验收。

**待作者确认**：是否接受外部定时调用（可能与 no-gates「不接 CI」的边界相邻）；默认只做
手动探针。若作者不接受，切片收窄为「手动一条命令 + 失败摘要」。

**验收**：干净 checkout 上一条命令能跑完并给出摘要；人为破坏一个 pin 或一条检查时报出具体
失败项；现有 `make test` / `test-fast` / `smoke` 的语义不变。

### LQ1.4 全局 special 与 CLOS 建模收敛（中，需作者决定是否值得）

**目标**：不做全仓改造，只挑 1–2 个模块试点：把注册表/配置类 special 与调用期上下文分开，
让上下文作为参数显式传递；评估是否值得推广。

**做法**：候选模块由作者选（建议从 `focus` 或 `file-io` 里特殊变量较密的文件开始）；试点前后
对比特殊变量数量、可测试性与调用点 diff；把可复用的写法写成一小节进 [extending.md](../extending.md)
或 [architecture.md](../architecture.md)。

**验收**：试点模块行为等价、纯层测试通过、特殊变量数下降或隔离更清楚；文档记录写法与
代价；不引入新的全局注册表。

**范围外**：用 CLOS 重写过程式核心；把所有 special 参数化。

### LQ1.5 超大文件与 SBCL 依赖边界（中低，后做）

**目标**：为 26 个千行级文件中的非数据文件挑 1–2 个做「纯核切片」，并收敛 SBCL 扩展的调用边界；
不追求可移植实现。

**做法**：

- 选非生成/非数据的千行文件（例如渲染或数学对象路径），把纯计算内核拆成独立文件/系统，
  带纯层测试，加载顺序不变；
- 把散落的 `sb-mop`/`sb-int`/`sb-introspect`/`sb-thread` 等调用集中到少数 shim 文件或至少
  列出边界清单，便于未来升级 SBCL 或更换实现时定位；
- `glyph-paths.lisp` 这类数据文件不做拆分。

**验收**：切片后系统加载顺序与对外行为不变；`make test` / `test-fast` 通过；边界清单可查；
作者评估收益后决定是否继续下一批。

**范围外**：支持第二个 Lisp 实现；重写 GUI/数学排版。

## 3. 顺序与并行

- 默认顺序：**LQ1.1 → LQ1.2 → LQ1.4 → LQ1.5**；**LQ1.3** 只新增 dev 脚本/Makefile 目标，
  可在任意切片间隙并行。
- 若 LQ1.1 与 LQ1.2 同时推进，必须先约定文件边界（LQ1.2 在代码文件里只改注释，且避开
  LQ1.1 正在改的函数）；默认串行。
- 每片结束把改动文件、命令、数字与遗留写回 §5；每片保持可逆（一次提交或 checkpoint 内）。

## 4. 待确认与风险

- [ ] 切片优先级与是否全部纳入本任务（可由作者删减；LQ1.1 与 LQ1.2 是评价中最高共识项）。
- [ ] LQ1.4 是否值得做、选哪个模块试点。
- [ ] LQ1.3 是否允许外部定时调用（no-gates 边界）。
- [ ] 任务编号注释清理的时间点：现在做，还是等对应任务页删除时顺手清（建议先试点后决策）。
- 风险：LQ1.1 改变错误流可能影响 GUI 状态机与 agent 工具的错误契约（`command-outcome`），
  每批必须有离屏/真实窗口证据；LQ1.4/LQ1.5 可能只带来惰性收益，试点不达标就停。
- 本任务不触及 SE1 的不可自修改边界/TCB；如由 agent 执行，按 SE1 仍属普通人工开发。

## 5. 结果

（未开工；无改动、无命令结果。）

| 切片 | 状态 | 改动文件 | 验证命令与结果 | 遗留 |
| :--- | :--- | :--- | :--- | :--- |
| LQ1.1 | 未开始 | — | — | — |
| LQ1.2 | 未开始 | — | — | — |
| LQ1.3 | 未开始 | — | — | — |
| LQ1.4 | 未开始 | — | — | — |
| LQ1.5 | 未开始 | — | — | — |
