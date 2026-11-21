# AGENTS.md

给在这个仓库里干活的 agent 的约定。人类向的排查手册在 `dev/README.md`，
这里只写「会浪费时间的坑」和对应的正确姿势。

## 0. 设计口径（改模型/文档前先对齐）

- 删部件、改存储或换 API 时，把旧术语加进 `tools/check-retired-terms.py` 的
  `RETIRED` 表：正文和 `code/` 注释里，旧名字必须带「已删/不再/旧/历史」这类
  退役标记，否则门禁红。归档、`CHANGELOG.md`、`MIGRATION.md` 不查（历史记录）。

- `.md` / `.eikon` 是**同一套 document 模型**的两种 mode/codec，不是两套模型；
  块是一等节点、格式只是序列化、块内位置是路径。
- 不要把 buffer 文本、`markdown-document` 的 `blocks`、聊天摊平属性写成第二份内容
  真相；Markdown 的源码保真是 codec 的 raw span（UD1 已落地）。
- 详见 `documentation/document-model.md` §1.1、`documentation/architecture.md` §2.2、
  `documentation/archive/2026-11-UD1-unified-document.md`。

## 提交与验收（2026-11-06 起）

- 门禁绿了就直接 `git commit`，**不等人看 diff**；人用真实窗口验收。门禁只在
  「最终检查」时跑（见下面「门禁」§0），开发迭代期间不跑。
- 提交信息写复核证据：跑了哪些 scope、数字、已知红（如果有；例如跨机器像素基线
  只报数）。
- 改门禁（`dev/audits`、`dev/check-all.sh`、`Makefile`）的提交与功能改动分开，
  并写明理由；不要为了让当前改动变绿而放宽断言。
- 提交后工作树要能起：至少 `EIKONAL_RUN=0 ./run.sh` 能构建；门禁只在「最终检查」
  时跑（见下面「门禁」§0），不再作为每次提交的默认动作。
- 不接受就继续改或 `git revert`，不靠「先留着等评审」。

## 开发环路（DL1，2026-11-19 起）

**改完先 repl，不重启。** 只有结构改动才值得重启：

```sh
./run.sh                           # 默认：自开发回路（2026-11-21 起 = --dev + runtime-dev）
./run.sh --dev                     # 显式要求（默认已开，幂等）
./run.sh --no-dev                  # 关掉：socket / live 提升 / 运行时写；档回 editor-act
./dev/repl.sh '(+ 1 2)'            # 在正在跑的 frame 线程里 eval
./dev/repl.sh --snap /tmp/a.png    # 活窗口截图
./dev/repl.sh --trace 20           # 最近输入事件 + 焦点迁移
./dev/repl.sh --load path/to/file.lisp  # 在活 frame 里 load 多定义文件
./dev/repl.sh --compile path/to/file.lisp  # 编译诊断：warning/定义/可选 --compile-load
./dev/repl.sh --describe 'frame-chat-anchor'  # 问镜像要文档/类型
./dev/repl.sh --macroexpand '(when t 1)'      # 看宏展开
./dev/repl.sh --history                       # 本 session 的 eval 记录
```

- 只改函数体 / 命令实现：`./dev/repl.sh` 之后接着改，不用重开窗口；
- 改宏、包、`eikonal.editor.asd`、类/槽/加载顺序：重启（活镜像里旧定义不会自动换）；
- `:eval-frame` 跑在 frame 线程，只做**秒级**探针；超过 1 秒的活走
  `./dev/repl.sh --child '...'` 或 `:eval-live`；改整个文件用 `--load`（默认 60 秒）；
- 改完一个文件先 `--compile` 看 warning/定义，再 `--load`；别把 warning 当噪音。
- 不确定符号/宏/定义位置时先问镜像：`--describe` / `--apropos` / `--macroexpand` /
  `--find-definition` / `--disassemble`；
- `--session`（默认 `default`）会记住上次的 package 与 eval 历史；`--json` 给脚本
  消费，`--restart NAME` 在 form 报错时调用指定 restart；
- **主环路在镜像内**：agent 的 `lisp-eval` / `lisp-compile-file` / `lisp-apropos` /
  `lisp-find-definition` / `lisp-disassemble` 直接走 `platform-query`，不经过 socket；
  `dev/repl.sh` 只服务外部 shell、审计和镜像半坏时的抢救。
- 2026-11-21 起 `run.sh` **默认开自开发回路**（`--dev` + `runtime-dev` 档，用户要求）；
  关掉用 `--no-dev` / `EIKONAL_DEV=0`。**代码里的** `eval-socket-enabled-p` 与运行时写闸
  仍然默认关：开关只属于 `run.sh`，别把默认值改到代码里。

## 门禁（dev/check-all.sh）

### 0. 什么时候跑门禁（2026-11-20 起）

**一个连贯改动做完跑 `make check`（约 65s）；`--full` 是周检，不随手动。**

- `make check` = `dev/check-all.sh --quick`：结构 + 构建 + `dev/audits/quick-core.txt`
  的 21 个审计。它就是为了让「确认没弄坏」这件事便宜到可以顺手跑，才从 146 项里
  裁出来的——所以**该跑就跑**，不用等用户开口。
- 记账类（style / 棘轮 / trailer / doc-facts）在 `--quick` 里只警告：红了不挡你，
  但别当成绿；周检会把它们当红。
- `--full`（`make audit-weekly`）/ `--workspace` / `--only` 仍然只在周检、发版前
  或用户明确说「跑门禁」时才跑。`--full` 三四分钟起步，一轮迭代改十几次就是白等。
- 改一个函数想立刻要行为反馈，仍可以只跑**单个**审计：
  `sbcl --non-interactive --load dev/audits/check-<名字>.lisp`（不占门禁锁）。
- 为什么是 21 个而不是 146 个：`dev/.gate.log` 里抓过失败的全是 2–12 秒的审计；
  最慢的 3 个（67s / 59s / 49s）几乎从不失败。名单和选法见
  `dev/audits/quick-core.txt` 的头注释。
- 门禁是**交付证据**，不是每步的编译按钮：真跑过时才在提交信息里写它的数字；
  没跑就写「未跑门禁，只跑了 check-a / check-b」。**虚报门禁绿比不跑更糟**——
  2026-11-19/20 有四条提交写了「doc-facts 绿」，而它从同一条提交起就是红的。

### 1. 永远不要把门禁接进 `| tail`

`--full` 要跑几分钟（约 4.5 分钟，冷 fasl 更久），`./dev/check-all.sh --full 2>&1 | tail -40` 会把输出**全部
缓冲**，跑到一半一个字节都不吐。后台 job 的 `job_output` 于是只会反复返回
`(no new output) / [status: running]`——在 GUI 上和"卡死"没有区别。

2026-11-03 就是这么白等的：一个会话的 `--full` 在编译，另一个会话的
`check-all.sh` 卡在 flock 上，两边的输出都被 `| tail` 吞了，看起来像两个都挂了。

正确姿势：

```sh
# 后台起；门禁自己会把整条输出追加进 dev/.gate.log，不要接管道
./dev/check-all.sh --full

# 轮询进度（任何会话都能看）
dev/gate-status.sh              # 锁 / 进度 i/N / 日志尾巴 / 编译活跃度
tail -n 20 dev/.gate.log
```

### 2. `job_output` 的 wait 不要超过 60 秒

`job_output(wait=true, timeout_ms=600000)` 会把整个 turn 堵死 10 分钟，期间界
面上什么都不会动。用 ≤60s 轮询；等待期间先做不依赖门禁的事（读代码、写文档）。

### 3. 起门禁前先看锁

```sh
dev/gate-status.sh              # 或在脚本里：flock -n .eikonal-gate.lock true
```

锁被占就别起第二个门禁：它会阻塞等待（默认 300s，超时失败退出
`=== 等待门禁锁超时 ===`）。同一工作区里多个会话同时改 eikonal 时门禁是全局串
行的——要排队就排在人身上，不要让两个会话互相盲等。

### 4. 按改动范围选 scope

| 改动 | 命令 | 量级 |
|---|---|---|
| **日常回归（默认）** | `make check` / `./dev/check-all.sh --quick` | 结构 + 构建 + 21 个核心审计，约 60–75s |
| 按改动选审计 | `./dev/check-all.sh --changed` | 0–几条，秒级到几分钟 |
| 只跑相关审计 | `./dev/check-all.sh --only 'chat-*,layout-*'` | 每个审计 20–40 秒 |
| 周检 / 合并 / 发版前 | `make audit-weekly` / `./dev/check-all.sh --full` | 全部审计（数量以 `--list` 为准），默认分组 + 并行（min(nproc,8)），约 3.5–4 分钟（串行审计先跑、group 与审计重叠，见 check-all 注释；冷编译更久） |
| 跨仓集成 | `./dev/check-all.sh --workspace` | 更久，另加载 harness 全量伞 |

`./dev/check-all.sh --list` 列出所有审计名，`--list --only 'chat-*'` 预览筛选
结果。改了聊天气泡就去跑 `chat-*`，别拿 `--full` 当"更保险"——它只是更慢。

`--full` 默认按 `dev/audits/groups.sexp` 分组（一个组一次 bootstrap + quickload）。
组是人工策展的：同基座、不开窗、不断言「系统没加载」。怀疑组内串味时用
`--full --no-grouped` 退回一审计一进程。

`--full` 默认 `--jobs min(nproc,8)`（本机 128 核，默认仍是 8；`--jobs 16` 实测 3m20s，默认约 3m37s）：组之间并行，组外单审计也并行。
并行前会预热审计用到的包（避免 worker 抢编译同一 fasl），self-hosting / perf /
agent-eval / platform-self 等审计会先排干队列再串行。`--jobs 1` 或
`EIKONAL_AUDIT_JOBS=1` 关掉。

### 5. 门禁结果怎么读

- 全绿的最后一行：`=== CHECK-ALL-OK ===`
- 有失败：`=== AUDIT-FAILURES: <名字列表> ===`
- 单个审计的完整输出：`dev/audits/_failure-<name>.log`
- 每次运行的完整日志：`dev/.gate.log`（追加，每次开头有 `=== gate start ... args:... ===`）
- 结构化结果：`dev/gate-report.sexp`（每次运行原子重写，含每个审计的
  `duration/checks/failures`；gitignore）。成功 `--full` 另存
  `dev/gate-report-full.sexp`；`--changed` / `--only` 不会覆盖它，文档计数以它为准。

## 并发

- 多个会话同时改这个仓库时，同一时间只让一个会话跑门禁；别人的门禁在跑时，
  你只做不碰 `_eikonal-fasl` 的事。
- 长任务（门禁、批量重编译、批量抓图）一律后台跑 + 落日志文件，不要用管道喂
  `tail`，也不要用长 `job_output` 阻塞等待。
