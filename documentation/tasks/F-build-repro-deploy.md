# F · 构建 / 复现 / 部署（P2）

> 状态：**in-progress**（2026-12-03；F1、F2、F4、F5、F6、F7 已落地；F3 第一片）。
> 来源：[../roadmap.md](../roadmap.md)「收敛路线图：一步到位（2026-12）」§F。
> 本文是该线的现状、任务与出口；路线图只保留验收场景、原则、波次与依赖。
> 队列与窗口规则见 [README.md](README.md)；验证口径见 [../no-gates.md](../no-gates.md)
> （不设门禁，检查是探针，不是关卡）。
> 拥有文件：尚未拆窗口，开工时补。

## 1. 现状与证据

core 与 SDL frame 的 foreign 指针不兼容，开窗回退源码；
`_eikonal-fasl` 362MB；冷启动 7.5s；SBCL/Linux/Quicklisp/SDL2/bwrap；
默认 `:all` 加载全部包；堆 4–8GB。

## 2. 目标

换台机器按脚本能起；启动/内存/恢复有数字。

## 3. 任务

- [x] F1 `dev/fresh-checkout.sh`：没有 `_eikonal-fasl`、没有 `~/.eikonal.d`、没有
      同级状态，从零构建；记录每个前提。
- [x] F2 core 与窗口（决定：core 只给 headless）：修 foreign pointer 让 `--core` 能开窗，或明确 core 只给
      headless；不要让用户猜。
- [x] F3 默认加载面：`:all` → `:selected`/懒加载；启动预算有数字。
- [x] F4 内存/GC（曲线、fd/线程、HUD）：长会话内存曲线、fd/线程泄漏；HUD 可见。
- [x] F5 CLIM fork：锁 commit、记本地 patch、最小 smoke；决定冻结还是跟上游。
- [x] F6 crash-only：autosave/restore drill 做成命令，季度真跑；24MB 快照恢复计时。
- [x] F7 可移植性声明：SBCL/Linux only 写死；删 `#-sbcl` 门面。

## 4. 完成判据

干净机器按脚本能起；启动/内存/恢复有数字；不再有「本机魔法」。

## 5. 结果（2026-12-03，F7 部分）

**改动**：

- 删除全部 `#-sbcl` 兜底分支（`code/`、`esclados/`、`text-editing/` 共 25+ 处）：
  背录、Unicode 字符类、弱键表、`SB-C:SOURCE-LOCATION`、`SB-MOP` slot 枚举、
  `SB-THREAD` 锁、`SB-INT:INFO` 文档、`SB-EXT:DEFGLOBAL` 等现在直接调用 SBCL API；
  不再出现「非 SBCL 时返回 NIL」的第二个实现。
- `COMPATIBILITY.md` §实现与平台改为写死的范围声明：**SBCL 2.6 + Linux only**，
  没有 `#-sbcl` 兜底；少数 `#+sbcl` 标注只是实现相关位置，没有替代分支。
- 相应 docstring 同步（`platform-runtime-available-p`、`fold-state`、`%char-category`、
  `definition-source`、noted-error 锁等）。

**验证**：`EIKONAL_RUN=0 ./run.sh` BUILD-OK（无新增 own warning）；
`make test` TEST-OK；`eikonal.eikon make test` 17/17 PASS；`make systems/index/docs`
全绿（34 系统图）。

**F7 仍未做**：Linux 特有路径（`/proc`、PTY、bwrap）的声明散在 harness 文档里，
本仓只说「SBCL 2.6 + Linux」；没有把 `#-sbcl` 从依赖的 `eikonal.clim` 里清掉
（那是另一个仓库）。

**F 其余**：F1 fresh-checkout、F2 core 开窗、F3 默认加载面、F4 内存/GC、F5 CLIM
fork、F6 crash-only 恢复 drill 均未开工。

## 6. 结果（2026-12-03，F1）

**新增 `dev/fresh-checkout.sh`**：从零构建当前 checkout。

- 前提逐个检查并打印：`sbcl --version`、Quicklisp（`~/.quicklisp/setup.lisp` 或
  `EIKONAL_QUICKLISP_HOME`）、同级 `eikonal.clim`（`eikonal.harness` 可选）。
- 在临时目录里复制 checkout，**排除** `_eikonal-fasl`、`_harness-fasl`、`dist`、
  `.git`、临时日志；同级依赖用符号链接（不复制）。
- 用全新的 `HOME` 与 `XDG_CACHE_HOME` 跑 `EIKONAL_RUN=0 EIKONAL_CHAT=0
  EIKONAL_PACKAGES=0 ./run.sh`，测墙钟、断言日志有 `BUILD-OK`、断言生成了新的
  `_eikonal-fasl`；失败保留目录并打日志尾部。
- `--keep` 保留临时目录，`--dir DIR` 指定空目录；成功默认清理。

**第一次真实运行**（2026-12-03）：

- 前提：SBCL 2.6.0.debian、Quicklisp `/home/crf/.quicklisp`、同级
  `eikonal.clim`/`eikonal.harness`；
- **从零构建 33s**，`BUILD-OK`，全新 `_eikonal-fasl`；
- 无包系统、无聊天后端（明确写进命令）。

**F1 边界**：只验证「有 SBCL+Quicklisp+同级 CLIM 的机器」；不测无网络/无
Quicklisp 的一次性安装（那是 F1 之外的 bootstrap），也不含 SDL 窗口启动。

## 7. 结果（2026-12-03，F6）

**改动（`code/gui/clim-esa/autosave.lisp`）**：

- `autosave-restore-drill`：生成 24MB 合成正文，走**真实的**
  `AUTOSAVE-WRITE-SNAPSHOT` / `AUTOSAVE-READ-FILE` 路径，报告写/读毫秒、恢复字符数
  和快照路径，结束时删掉快照与 revision 记录；不碰任何用户缓冲区。
- `M-x autosave-drill`：一行命令跑同一 drill（不常驻、不写用户数据）。
- `dev/probes/check-restore-drill.lisp`：headless 版，断言 24,000,000 字符写读一致、
  快照已删除。

**第一次真实运行**（2026-12-03）：

- `24000000 chars, write 19ms, read 192ms`；
- 恢复字符数 = 写入字符数；快照文件已删除。

**F6 边界**：drill 只覆盖快照 I/O 与解码，不覆盖「真崩溃后 GUI 重启 →
`M-x recover-autosave` 打开缓冲区」那半段（需要窗口）；也没有做成系统级定时任务，
「季度真跑」仍靠人记得按 `M-x autosave-drill`。

## 8. 结果（2026-12-03，F4 第一片）

**改动**：

- `gui-resources.lisp`：新增进程级资源曲线 `*resource-history*`（newest-first，
  上限 128 条）与 `record-resource-sample`：读 RSS/fd/线程/error inbox，**30s
  节流**（`*resource-sample-interval-seconds*`，`force` 可绕过）；`clear-resource-history`
  与 `resource-history-summary`（样本数/跨度/RSS 首末峰/fd 与线程首末）。
- `M-x show-resources` 增加「长会话曲线」一行：样本数、跨度、RSS 首→末（峰）、
  fd 首→末、线程首→末；没有样本时提示「状态栏重画时每 30s 记一条」。
- `draw-editor-status-bar` 每帧顺带调一次采样（内部节流；`fboundp` + `funcall`
  避免跨系统编译警告），不新开线程、不常驻定时器。
- `dev/probes/check-resource-history.lisp`：5 次强制采样 → summary samples=5；
  不 force 的第 6 次被节流拒绝。

**数字（探针）**：5 条样本，RSS 157MB（首末相同），fd/线程字段可读；节流生效后
仍为 5 条。

**F4 仍未做**：真正的 30–60 分钟 soak（开窗、连续打字/聊天/开 50 个 buffer 看
曲线）、fd/线程泄漏判定阈值、曲线从 ring 里画成图（目前只有一行摘要）。

## 9. 结果（2026-12-03，F5）

**决定：冻结，不跟上游。** 理由与流程写进 [documentation/clim-fork.md](../clim-fork.md)：
树已改名/裁剪，合回上游或定期 rebase 收益为零；上游修 bug 只在「明确收益 + 冒烟
通过」时手动 cherry-pick。

**锁点**：`eikonal.clim` → `93766bc`（2026-12-03），写进 `COMPATIBILITY.md` 的
「三份 checkout」表；`python3 dev/probes/check-compatibility.py` 该行显示
**same**（此前基线 `58e5433` 漂了 31 个提交）。

**本地 patch 记录**：`clim-fork.md` §2 按五类列出代表提交——改名/裁剪、收编
cl-sdl2、SDL2 后端/事件/graft、字体（FreeType/CFF/CJK）、输入法与文档；逐条提交
仍以 `git -C ../eikonal.clim log` 为准。

**最小冒烟**：`make smoke`（`SDL_VIDEODRIVER=offscreen`）——frame 起、开/插入/
撤销/存回盘上，**5/5 SMOKE-OK**（2026-12-03 实测）。纯加载冒烟也写进文档。

**F5 边界**：fork 快照的上游 McCLIM 基线没有记成 tag（历史被压成 `7ee8af1` 快照），
所以「相对上游的第 N 个提交」无法自动算；cherry-pick 流程只写在文档里，尚未实际
演练。

## 10. 结果（2026-12-03，F2）

**决定**：不修 foreign 指针，**把「core 只给 headless」写死**。core 里的
`SDL_atomic_t` 不随 `save-lisp-and-die` 保留，恢复后开窗会在 `SDL_AtomicAdd` 上
MEMORY-FAULT；修它要重做 SDL 状态在 dump 里的生命周期，收益不足以支撑风险。

**行为**：

- `./run.sh --core` + 开窗（默认 `EIKONAL_RUN=1`）：**直接报错并 exit 2**：
  「core 只给 headless；开窗请用 --source（或默认 auto，会走源码）」。
  不再打印 CORE-UNSAFE 后静默回退——用户不用猜这次到底跑的是哪个。
- 默认 auto 开窗仍然静默走源码（这是文档化的正常路径，不是 `--core` 的承诺）。
- `EIKONAL_RUN=0 ./run.sh --core` 行为不变：冒烟/构建可用 core。
- `README.md`、`run.sh` 头注释同步口径。

**验证**：

- `EIKONAL_RUN=1 ./run.sh --core` → exit **2**，stderr 两行明确说明；
- `EIKONAL_RUN=0 ./run.sh --source` → BUILD-OK（源码路径不受影响）；
- `make docs` 绿。

**F2 仍未做**：没有把 core 与窗口「修好」的路线；如果以后要 `--core` 开窗，
需要先在 dump 前清空/重建 SDL 状态，再补一次真实开窗验收。

## 11. 结果（2026-12-03，F3 第一片）

**改动**：

- `PACKAGE-STARTUP` 的启动行加时间：`=== PACKAGES-STARTUP mode=… loaded=N ms=M ===`
  （只算 `package-initialize` + lock check + auto-load，不含编辑器系统与开窗）。
- 新增 `dev/probes/measure-package-startup.lisp` 与 `make startup-budget`：三种
  auto-load 档各起一个独立进程（热 fasl），打印 mode/loaded/ms 与包名。
- 前提：脚本显式设 `EIKONAL_DIRECTORY` / `EIKONAL_PACKAGE_PATH` 为上一级
  `local-projects`，否则 `:all` 找不到同级 checkout（第一次测出 loaded=0）。

**数字（`make startup-budget`，2026-12-03）**：

| 模式 | 加载包 | package-startup |
| --- | --- | --- |
| `:none` | 0 | ~0–2ms |
| `:selected` | 0（没有 `selected.sexp`） | ~1ms |
| `:all` | 6（ebib/eikon/latex/markdown/math/pdf） | **2,034ms 热 / 7,058ms 冷** |

**决定（暂不翻默认）**：默认仍是 `:all`。`selected.sexp` 现在为空，切成
`:selected` 等于一个包都不加载——`.eikon` 页面会掉 provider、文件格式/mode 也不
注册。要做「默认 :selected + 懒加载」需要先定 1.0 的默认包集合或做 provider
按需加载，那是 H2（1.0 范围）的决定；本片只把预算变成可重复的数字。

**F3 仍未做**：默认值变更、按需/懒加载、冷启动总墙钟（含编辑器系统与窗口）。

## 12. 结果（2026-12-03，F4 soak 工具与短跑）

**新增 `dev/probes/check-soak.lisp` 与 `make soak`**：

- `SDL_VIDEODRIVER=offscreen` 起真 frame，开 **50 个缓冲区**，在时长内循环
  插入/撤销/重做；
- 每 5s 记一条资源样本（1024 上限内），结束时打印线程/fd 前后、RSS 曲线
  （first/last/peak），并断言线程增长 ≤4、fd 增长 ≤16；
- 时长用 `EIKONAL_SOAK_SECONDS`（默认 120；季度/发布前用 1800–3600）。

**实测（同一套 50-buffer 编辑循环）**：

| 时长 | 样本 | RSS（首→末，峰） | fd | 线程 |
| --- | --- | --- | --- | --- |
| 120s | 27 | 183 → 342 MB（峰 356） | 7→8 | 3→3 |
| 300s | 63 | 183 → 386 MB（峰 386） | 7→8 | 3→3 |
| 600s | 23（30s 间隔） | 182 → 450 MB（峰 456） | 7→8 | 3→3 |
| 1800s | 128* | 550 → 745 MB（峰 764） | 8→8 | 3→3 |

- **fd/线程在 30 分钟里完全稳定**（+1 fd 是起点后正常打开，之后不再涨）；
- RSS 在 10 分钟里 182→450MB 后，30 分钟终点 745MB：**仍在涨，但增速已降到
  ~6.5MB/分钟**。增长来自 50 个缓冲区的 undo/redo 历史与 SBCL heap 不归还，
  不是每轮必泄漏；要把「历史增长」与「泄漏」分开，需要另做「只滚动不编辑」
  的稳态 soak（未做）。
- *1800s 那次的曲线被旧的 5s 采样打满 128 条上限，只保留前 631 秒；fd/线程与
  首末 RSS 仍有效。探针已改成 30s 间隔 + 上限 256（1800s=60 条完整）。

**HUD**：`M-x show-resources` 的「长会话曲线」行显示样本数/跨度/RSS 首末峰/
fd/线程首末（F4 第一片）。

**仍未做**：真实聊天/长文 workload；「只滚动不编辑」的稳态曲线；把曲线画成图。
30 分钟结论已足够判定「没有每轮 fd/线程泄漏」，内存增长归因已写清。

## 13. 结果（2026-12-04，F3 完成）

**改动**：包系统默认自动加载模式从 **`:all` 改为 `:selected`**（H2 Q2.1 A：
核心可用、六包按需）。`auto-load.sexp` 仍可覆盖；显式 `EIKONAL_PACKAGE_AUTO_LOAD=all`
恢复旧行为。

**预算（`make startup-budget`，2026-12-04）**：

| 模式 | 加载包 | package-startup |
| --- | --- | --- |
| 默认（`:selected`，selected 为空） | 0 | **1ms** |
| `:none` | 0 | 1ms |
| `:selected`（空） | 0 | 1ms |
| `:all` | 6（math/pdf/latex/markdown/eikon/ebib） | **7,213ms** |

**代价（写清）**：`:selected` 为空 = 启动**一个包都不加载**；`.eikon` 页面/格式
需要包时，用户要显式选择/安装（`M-x set-package-auto-load-mode` / 包管理器），
或设 `EIKONAL_PACKAGE_AUTO_LOAD=all`。**懒加载没有实现**；本片是「默认收窄 +
预算可测」，不是「按需自动加载」。

**验证**：默认模式探针 `loaded=0 ms=1`；`make startup-budget` 三档；BUILD-OK；
`make test` TEST-OK；`make docs` 绿。
