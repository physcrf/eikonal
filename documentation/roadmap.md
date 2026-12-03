# 收敛路线图：一步到位（2026-12）

> 状态：**design**；2026-12-03。未开工。
> 本文是当前唯一的收敛路线图；完成后移入 [archive/](archive/README.md)。
> 定位：不是新功能计划，是把已有能力收成一个「每天敢用」的 release。
> 验证口径见 [no-gates.md](no-gates.md)：**不设门禁；检查是探针，不是关卡。**
> 范围冻结：本文完成前，不加新功能、新包、新系统、新语言。

## 0. 一句话与唯一验收场景

**先让真实页面不坏、让 agent 停得住/退得回、让错误看得见；再把 harness 数据层
Lisp 化、把 API/版本/系统说真话；最后用干净机器、真实语料和一次红队证明。**

唯一验收场景（必须一次跑通）：

1. 干净 checkout，`./run.sh` 开窗，无手工修补。
2. 打开 `eikonal.knowledge` 的随机 `.eikon` 页面，**没有 placeholder**。
3. 分窗编辑同一 document，A/B 窗各自 `C-_`，撤销归属正确。
4. 让 agent 改一个顶层 form；看到 diff 与 checkpoint。
5. 起一个挂起 HTTP 或 `(loop)`，按 Stop 数秒内停住。
6. 错误进 error inbox；HUD 显示延迟/内存/fd。
7. `revert-last-turn` 恢复源码。
8. 重启，autosave 恢复。
9. 全程不跑门禁；`make test` 可选，只当证据。

这个场景跑通，比 25,000 条断言更能说明「一步到位」。

## 1. 原则

- **先修破的，再修慢的，再修丑的**：A/B 先于 D8/F，D8/F 先于 C/E/G。
- **完成判据是场景，不是检查数**：每条线末尾写「怎么知道它好了」。
- **消费者扫描**：格式/API 变更后，先 `grep` 所有同级仓的旧名字，再谈测试。
- **共享文件不并行**：page codec、service mixin、eval、layout、API manifest
  各自单窗口；构建共用一个 fasl 目录。
- **不新增门禁**；不把探针升级成门禁；不设覆盖率/检查数目标。
- **删除优先**：能删的模块/系统/文档，不保留。

## 2. 工作线

### A. 页面格式与真实语料（P0）

**现状/证据：** 2026-12-03 13:26–13:35，六个仓把 `.eikon` 页面改成只认短名；
`eikonal.knowledge` 仍有 **888 个页面、2,245 处 `make-block-page`**，生成器
[`pages.lisp`](../../eikonal.knowledge/eikonal.wiki/pages.lisp:19)、`convert.lisp`、
`rag-bridge.lisp` 仍写旧名；10 个别名 docstring 说「两个名字都登记」，与代码矛盾。
wiki 自己的 reader 还能读旧名，编辑器 page reader 不认，问题会被掩盖。

**目标：** 页面方言只剩一种；旧页面不再静默变 placeholder。

- [ ] A1 决策：迁移 vs 临时别名。建议**迁移** corpus + generator，同时保留一个
      release 的 `make-…` 兼容别名，读入时发一次「已退役，请迁移」warning。
- [ ] A2 写 dry-run 迁移脚本，先备份；替换
      `make-block-page` / `make-hyperlink` / `make-math-formula` / `make-image` /
      `make-drawing` / `make-embedded-document` / `make-citation` / `make-tex-block` /
      `make-latex-document` / `make-pdf-image`。
- [ ] A3 更新生成器、wiki 测试、`dev/bench`、`dev/probes`，否则下次生成又回旧方言。
- [ ] A4 修 10 个别名 docstring：`make-…` 仍是 Lisp 构造器，但不再是页面操作符。
- [ ] A5 加 `tools/check-page-dialect.py`（探针，不阻断）：扫所有同级仓的
      `.eikon`、生成器、测试，报告旧构造器。
- [ ] A6 真实使用验证：编辑器随机打开 20 个 knowledge 页面，确认无 placeholder；
      同时用 wiki reader 读一遍。
- [ ] A7 CHANGELOG / MIGRATION 记录：页面只认短名、迁移命令、回滚方式。
- [ ] A8 如保留兼容别名：一个 release 后删除，并在文档标「退役中」。

**完成判据：** 编辑器打开 knowledge 页面无 placeholder；`grep` 旧名只剩退役标记与
迁移脚本；10 个 docstring 与代码一致。

### B. 运行时安全与控制（P0）

**现状/证据：** HTTP 没有取消模型（[`http.lisp`](../../eikonal.harness/native/llm-deepseek/src/http.lisp:32)
自认）；`agent-cancel` 只在推进点检查；`:worker` eval 可裸 `eval`；`run.sh` 默认
dev + `runtime-dev` + 免审批 `lisp-eval`；GUI 约 657 处 `with-noted-errors` 把失败
变成 stderr 一行字；当前页整份无上限注入。

**目标：** 停得住、退得回、看得见、炸得小。

- [ ] B1 全局 Stop：abort HTTP/SSE、关 socket、杀 subprocess 进程组、中断 eval；
      用挂起请求和 `(loop)` 各测一次。
- [ ] B2 HTTP 取消模型：transport abort hook、socket shutdown、每请求 deadline、
      超时线程必须回收。
- [ ] B3 工具超时：每次 dispatch 默认预算；每工具可声明 `timeout-ms`；超时杀
      body/进程组；并行池取消真正停子任务。
- [ ] B4 eval 硬超时：`:worker` 不裸 `eval`；watchdog / `sb-thread:interrupt`；
      `:frame` 交接超时后取消 thunk，不是只让调用方放弃。
- [ ] B5 supervisor：回合在可 kill 的线程组/子进程；崩溃不拖垮 frame；有 restart。
- [ ] B6 每回合 checkpoint + 撤回：源码改前存旧 form/文件快照；包安装/配置修改
      同一套回滚；`M-x revert-last-turn`。
- [ ] B7 权限模型收口：源码写入、shell、包安装、eval 分开授权；`lisp-eval` 默认
      child；符号闸删除或换成白名单/child 隔离。
- [ ] B8 注入防护：当前页正文标「不可信数据」；token 上限；不从页面文本自动触发
      工具；聊天上下文带 taint 标记。
- [ ] B9 错误可见：GUI 的 `with-noted-errors` 从「默认吞」改成「记到 error inbox」；
      状态栏显示降级错误数；点开有 backtrace。
- [ ] B10 仪表盘：输入延迟 p95、frame 时间、内存、fd、线程数、错误数；按需看。

**完成判据：** 挂起请求和死循环都能停；停完编辑器还活着；改坏能一键撤回；
错误能在 UI 里看到。

### C. Harness 收口（P1）

**现状/证据：** 2026-12-03 的服务 mixin 已把 98 个服务重复的 teardown 收掉，
删了约 900 行；全量 **166/166 套件、25,643 项**通过；但生产代码仍 173,201 行、
186 个系统、`Port of` 65%、`getf` 6,620 处，取消/超时仍未解决。

**目标：** 从「能跑的 TS 移植」变成「有 Lisp 骨架、停得住」的系统。

- [ ] C1 wire 层对象化：四个出口（tool-result、event/JSONL、LLM、config）用类型化
      对象 + codec；`getf` 降一个量级，不清零。
- [ ] C2 取消协议：cooperative cancellation token 贯穿 LLM、工具、subagent、
      workflow；文档写清哪些点检查。
- [ ] C3 条件文化：协议层减少裸 `handler-case`，增加 `handler-bind`/restart；
      每个域一个 condition 根；错误码只做外投影。
- [ ] C4 mixin 收尾：`checkpoint-policy`、`repeat-tool-reminder` 等直接
      `setf service-disposers` 的地方统一成 `service-add-disposers`；补顺序测试；
      `deactivate` 失败收集策略统一。
- [ ] C5 系统合并：186 → ~100；合并 test/umbrella/无消费者模块；删
      `sdk-protocol`、未挂载 ssh 等；继续生成伞表。
- [ ] C6 文档对齐：README/architecture 的「没有流式」「gate」与代码一致；
      把 gate 改成 probe/evidence。
- [ ] C7 全量套件继续当证据：166/166、25,643 项保留；不叫 gate、不阻断提交。

**完成判据：** `getf` 显著下降；取消有协议；系统数下降；文档不再和代码打架。

### D. 编辑器正确性债（P1）

**现状/证据：** 跨 session 撤销合并不查 owner；CJK/宽词拆盒丢 `:path`；
嵌套路径 edit/fragment/annotation/layout 四处只做一半；布局有 `place-windows`
旁路与双重 `redisplay`；`chat-layout-intent` 被十余处绕过；文本区没有 I-beam；
排版「增量」仍遍历所有段落。

**目标：** 分窗、块文档、布局、焦点不再「按下葫芦浮起瓢」。

- [ ] D1 跨 session undo owner：合并事务时检查 owner；分窗 A/B 打字 `C-_` 归属正确；
      补分窗测试。
- [ ] D2 CJK/宽词拆盒复制 `:path`；补块文档 caret/命中测试。
- [ ] D3 嵌套路径端到端：补齐 edit/fragment/annotation/layout，或明确只支持根路径
      并删掉半实现；不要留「文档说支持、实际 boundary error」。
- [ ] D4 布局单一入口：`relayout-frame` 唯一；删 `place-windows` 旁路与双重
      `redisplay`。
- [ ] D5 焦点/可见性状态机：`chat-layout-intent` 唯一写入口；清掉十余处绕过；
      Esc/帮助/临时窗口同一套。
- [ ] D6 I-beam 光标：文本区 `:i-beam`。
- [ ] D7 错误策略：模型层错误继承 `eikonal.error`；命令边界统一；GUI 的
      `with-noted-errors` 只减不增。
- [ ] D8 真增量排版：`from-node` 不能 `ignore`；段落 key 用相对 base；块内段落缓存；
      `%trimmed-slack` 的 O(n²) 改掉；补 200k 行键盘延迟基准。
- [ ] D9 autosave 启动：不要首帧逐份读 24MB；懒加载/索引。

**完成判据：** 分窗撤销不串；CJK 块文档 caret 正常；布局改动只需改一个入口；
200k 行键入 p95 不退化。

### E. API / 版本 / 系统 / 包边界（P1）

**现状/证据：** 六个包生产代码 0 处 `eikonal.api:`，实际绑 344 个
`editor.api` + 212 个 `document` + CLIM；`editor.api` 自称「不是第二个稳定 API」；
0.8.0 已发布、1.0.0 未发布、API 15、surface v32、六包要求 13；核心 34 个系统，
`eikonal.editor/*` 十个加载桶。

**目标：** 一个版本号、一个 API 面、一个系统图。

- [ ] E1 单一 manifest：版本、API 面、系统图、包清单、文档计数从一个源生成。
- [ ] E2 `eikonal.api` vs `editor.api` 二选一：要么包真用 `eikonal.api`，要么把
      `editor.api` 扶正；删掉「不是第二个稳定 API」的自我矛盾。
- [ ] E3 版本收口：0.8.0 / 1.0.0 / API 15 / surface v32 / 六包 13 选一个事实源；
      补 release notes。
- [ ] E4 核心系统合并：`eikonal.editor/*` 十个桶合成一个或少数几个；34 → ~12；
      重审 80 导出与 700 行 import 表。
- [ ] E5 包依赖：`eikonal.api` 只在 asd 挂着、生产代码不用，删依赖或强制使用；
      7 处 `::` 债清掉或明确退休。
- [ ] E6 已知红：`check-eikon-include`、ebib `test-ui` 的 `audit-support` 必挂；
      修掉或删掉，不要长期红。
- [ ] E7 死代码/仓库：image 已并入 eikon、link/smex 已入核；继续清无消费者模块。

**完成判据：** 一个版本号、一个 API 面、一个系统图；`grep` 不到「第二个稳定 API」
这种自我矛盾。

### F. 构建 / 复现 / 部署（P2）

**现状/证据：** core 与 SDL frame 的 foreign 指针不兼容，开窗回退源码；
`_eikonal-fasl` 362MB；冷启动 7.5s；SBCL/Linux/Quicklisp/SDL2/bwrap；
默认 `:all` 加载全部包；堆 4–8GB。

**目标：** 换台机器按脚本能起；启动/内存/恢复有数字。

- [ ] F1 `dev/fresh-checkout.sh`：没有 `_eikonal-fasl`、没有 `~/.eikonal.d`、没有
      同级状态，从零构建；记录每个前提。
- [ ] F2 core 与窗口：修 foreign pointer 让 `--core` 能开窗，或明确 core 只给
      headless；不要让用户猜。
- [ ] F3 默认加载面：`:all` → `:selected`/懒加载；启动预算有数字。
- [ ] F4 内存/GC：长会话内存曲线、fd/线程泄漏；HUD 可见。
- [ ] F5 CLIM fork：锁 commit、记本地 patch、最小 smoke；决定冻结还是跟上游。
- [ ] F6 crash-only：autosave/restore drill 做成命令，季度真跑；24MB 快照恢复计时。
- [ ] F7 可移植性声明：SBCL/Linux only 写死；删 `#-sbcl` 门面。

**完成判据：** 干净机器按脚本能起；启动/内存/恢复有数字；不再有「本机魔法」。

### G. 验证方式与文档（P2，贯穿）

**现状/证据：** eikonal 已写明不设门禁；harness 的 README / `ci-test.sh` 仍写
「The full run is the gate」；页面别名改动证明测试全绿也会漏真实语料。

**目标：** 两套哲学说清楚；验证靠使用、扫描、红队，而不是关卡。

- [ ] G1 no-gates 分仓：eikonal 编辑器不设门禁；harness 是库，保留全量套件但改叫
      probe/evidence；两边文档统一。
- [ ] G2 消费者扫描：API/格式变更后 `grep` 所有同级仓旧名字；写进 AGENTS 的变更
      清单，不是门禁。
- [ ] G3 真实语料 smoke：20 个 knowledge 页面 + 6 个包各一个真实页面；使用仪式。
- [ ] G4 红队：另一个 agent 在活窗口里专门试着弄坏它（死循环、坏页面、超长文件、
      注入文本），报告，不阻断。
- [ ] G5 soak：30–60 分钟连续打字/聊天/开 50 个 buffer；看内存/fd/线程。
- [ ] G6 restore drill：季度一次，测「从坏 image 回到可用」几分钟。
- [ ] G7 文档瘦身：`status.md` / `systems.md` / API 数字生成；历史进 git；不再用
      手写计数当证明。
- [ ] G8 提交诚实：写实际动作（编译/加载/窗口试用/未跑），不写「make test 绿」。

**完成判据：** 不知道任何检查名，也能用 20 分钟判断「这版能不能用」。

### H. 范围与产品决策（P0，贯穿）

- [ ] H1 冻结：收敛 release 完成前，不加新功能/包/系统。
- [ ] H2 1.0 范围：写清「编辑、document、chat、agent、包系统」各自到什么程度算
      1.0；不做的写「不做」。
- [ ] H3 harness 形态：in-process 还是 child/supervisor？决定 B5/B7 的做法。
- [ ] H4 安全模型：可信本地用户 + 自改；写进文档，并让默认配置与它一致。
- [ ] H5 bus factor：写一份「从零重建」runbook：依赖、启动、恢复、常见故障。
- [ ] H6 唯一验收场景：第 0 节那段；所有工作线围绕它，不围绕检查数。

**完成判据：** 一条命令能回答「这版能不能用」；三个月后能按 runbook 重建。

## 3. 波次与依赖

| 波次 | 内容 | 出口 |
| :--- | :--- | :--- |
| **Wave 0（今天，小时级）** | A1–A7 页面迁移 + docstring；B6 checkpoint；G2 扫描脚本；H1 冻结 | 真实页面不坏，能撤回 |
| **Wave 1（1–3 天）** | B1–B5、B7–B9；D1–D3；G1 | 停得住、退得回、错误可见 |
| **Wave 2（1–2 周）** | C1–C7；D4–D9；E1–E7 | 数据层 Lisp 化、系统/API 收口 |
| **Wave 3（2–3 周）** | F1–F7；G3–G8；H2–H6 | 干净机器、真实语料、红队 |

**并行分片：**

- 可并行：A（语料迁移）、A4（docstring）、G7（文档瘦身）、C5（系统合并）、
  D6/D9（小修）。
- 不可并行：page codec + 语料（同文件）；eval/kill/timeout（同子系统）；
  layout/focus（同一状态机）；API manifest/version（全局）。
- 所有构建共用一个 `_eikonal-fasl` / `_harness-fasl`；同一时间只跑一个批量构建。

**量级：** 一个人 + agent 并行，约 **2–4 周**；这不是一次提交，是一个收敛 release。

## 4. 不做

- 不加新功能、新包、新系统、新语言；不追 DSH 上游。
- 不为了兼容保留长期 shim；`.eikon` 的 `make-…` 最多保留一个 release。
- 不新增门禁；不设覆盖率/检查数目标；不把全量套件当提交关卡。
- 不重写 harness；不把 CLIM fork 换掉；不接 CI。
- 不用「先留着等评审」代替决定；不接受就改或 `git revert`。

## 5. 进度

| 线 | 状态 | 证据/入口 |
| :--- | :--- | :--- |
| A 页面/语料 | design | 本文 §A；`eikonal.knowledge` 888 页 / 2,245 处 |
| B 安全/控制 | design | 本文 §B；`http.lisp`、`eval.lisp`、`run.sh` |
| C harness 收口 | design | 本文 §C；166/166、25,643 项、6,620 `getf` |
| D 编辑器债 | design | 本文 §D；undo owner、CJK path、layout 旁路 |
| E API/版本/系统 | design | 本文 §E；0 处 `eikonal.api:`、344 `editor.api` |
| F 构建/复现 | design | 本文 §F；core unsafe、362MB fasl、7.5s |
| G 验证/文档 | design | 本文 §G；[no-gates.md](no-gates.md) |
| H 范围/产品 | design | 本文 §H；H1 冻结立即生效 |

## 6. 相关文档

- 不设门禁：[no-gates.md](no-gates.md)
- 架构与取舍：[architecture.md](architecture.md)
- 当前能力与缺口：[status.md](status.md)
- 调试/打磨协议：[debugging.md](debugging.md)
- 任务窗口规则：[tasks/README.md](tasks/README.md)
- 跨仓版本/探针：[../COMPATIBILITY.md](../COMPATIBILITY.md)
