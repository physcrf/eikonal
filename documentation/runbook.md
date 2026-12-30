# 从零重建 runbook

> 状态：current；最后核对：2026-12-30。换一台 Linux 机器（或三个月后的自己）照着能重建、
> 启动、验证、恢复。命令都在本 checkout 里；不是门禁，是顺序。后端为 SDL3
> （>= 3.4.2）。锁点见 `dev/deps.sexp`。

## 1. 外部前提

| 前提 | 缺了会怎样 |
| --- | --- |
| Linux x86-64 | 不支持其他平台（依赖 `/proc`、PTY；`bwrap` 可选） |
| SBCL 2.6+（64 位） | `run.sh` 起不来 |
| Quicklisp（`~/.quicklisp/setup.lisp`） | bootstrap 报「Quicklisp setup 不存在」 |
| SDL3 运行/开发库（>= 3.4.2） | 开窗失败；Debian/Ubuntu 装 `libsdl3-dev` |
| 同级 `eikonal.clim/` | 必需（CLIM fork + vendored SDL3） |
| 同级 `eikonal.harness/` | 默认聊天后端；`EIKONAL_CHAT=0` 可缺席 |
| 可选运行时包（`eikonal.pdf/`、`eikonal.latex/`、`eikonal.loom/` 与 `eikonal.knowledge/` 下的 `eikonal.ebib/`、`eikonal.wiki/`、`eikonal.rag/`） | 对应格式/功能不可用（Markdown 随 core）；清单见 [package-index.md](package-index.md) |
| 同级 `eikonal.knowledge/`（可选；同时提供 ebib/wiki/rag 运行时包） | `make real-corpus` 需要 20 个真实 `.eikon`；缺了该目标会失败，ebib/wiki/rag 不可用 |

目录形状（`quicklisp/local-projects/` 下）：`eikonal/`（本仓）、`eikonal.clim/`（必需）、
`eikonal.harness/`（聊天必需）、`eikonal.latex/ eikonal.pdf/ eikonal.loom/`（顶层可选包）、
`eikonal.knowledge/`（可选：`eikonal.ebib/`、`eikonal.wiki/`、`eikonal.rag/` 三个运行时包，
以及 `make real-corpus` 的语料）。

## 2. 首次构建

```sh
cd eikonal
EIKONAL_RUN=0 ./run.sh          # 只构建与加载校验，不开窗
```

预期末尾：`=== BUILD-OK ===`、`=== CHAT-BACKEND-LOADED ... ===`、`=== (set
EIKONAL_RUN=1 to launch the frame) ===`。干净环境复核：
`dev/fresh-checkout.sh`（末尾 BUILD-OK 即清理）或 `--keep` 保留临时目录。

## 3. 启动

```sh
./run.sh                 # X11/XWayland（Wayland 会话默认走 XWayland）；默认只加载 core + eikonal.clim + harness，其余包由 .eikonal.d 设置加载
SDL_VIDEODRIVER=wayland ./run.sh  # 原生 Wayland 窗口
./run.sh --no-dev        # 关自开发回路
EIKONAL_CHAT=0 ./run.sh  # 不加载聊天后端
EIKONAL_PACKAGES=0 ./run.sh   # 跳过包启动（不自动加载包）
./run.sh FILE            # 像 emacs FILE：打开文件，编辑面板与聊天列默认都显示
./run.sh --no-supervise  # 开窗但不套重启 supervisor（结构改动需手动重启）
EIKONAL_RUN=0 ./run.sh   # headless 构建/验证（不套 supervisor）
```

开窗模式默认在 `dev/self-supervisor.sh` 下运行：结构改动写 pending 后，等 agent 回合
结束写 ready，supervisor 才 TERM；worker 收到 TERM 会 flush autosave 并写 continuation
记录，重启后可用 `M-x resume-restart-verification` 继续验证。`EIKONAL_RUN=0` 的
headless/子进程模式不套 supervisor；supervisor 自己启动 worker 时导出
`EIKONAL_SUPERVISED=1`。细节见 [self-modification.md](self-modification.md)。

默认走 X11/XWayland，因为窗口标题栏和最小化/最大化/关闭按钮由 Mutter 提供，是系统
自带的装饰。显式走 Wayland 时，GNOME 没有 `xdg-decoration`，SDL3 靠 libdecor 画
装饰；eikonal 的 SDL 事件循环在独立线程，libdecor 的 GTK 插件用不了，需要
`libdecor-0-plugin-1-cairo` 才能显示 Cairo 回退标题栏（样式不是 GNOME 原生）。

X11 的文本输入走 XIM。fcitx5 的 XIM 服务名取自它**自己**进程的 `XMODIFIERS`；
`run.sh` 会读取正在运行的 fcitx5 的环境并让 eikonal 用同一个名字，读不到时按
`@im=fcitx` 兜底。若 fcitx5 和 GNOME 的 IBus 都按 `@im=ibus` 启动，登录时
fcitx5 的 XIM 服务可能与 IBus 争用同名 selection 而启动失败：让 fcitx5 自启动带
`XMODIFIERS=@im=fcitx`（或登录后在终端重启 fcitx5），并用
`xprop -root XIM_SERVERS` 检查。fcitx5 不在跑时，`run.sh` 不覆盖调用方已有的
`XMODIFIERS`。

**不要用 `--core` 开窗**：core 里的 SDL foreign 指针不随 dump 保留，`--core` +
`EIKONAL_RUN=1` 会直接 exit 2；core 只给 headless。

## 4. 验证（按需，不是门禁）

```sh
make test            # 4 个核心检查文件 + document/typesetting/chat/focus 纯层 + 文档引用检查
make test-markdown   # Markdown 内容子系统的逐文件检查
make smoke           # 离屏 frame：开/插入/撤销/存盘
make normal-check    # 三仓 pin/工作树 + make test + markdown + tool-surface-check + smoke + 关键离屏探针；非门禁
make real-corpus     # 20 个 knowledge .eikon + 各运行时包与 core eikonal/markdown 各一页（headless）；knowledge 的 wiki 语料多为旧 `;;;` 页头，当前会在页面解析处失败
make stop-paths      # child + worker 两种 (loop) 的 Stop
make open-latency    # 5MB 文本打开路径（读入/fragment/of-buffer <2s）
make typing-latency  # 200k 行键入基准
make soak            # 50 buffer 循环编辑（默认 120s；EIKONAL_SOAK_SECONDS=1800）
make turn-threads / stale-turns / stop-supervisor / supervisor-drill / restart-turn
make restart-lifecycle  # ready 握手/TERM 落盘/续验/默认 supervisor 接线
sbcl --non-interactive --load dev/probes/check-api-counts.lisp  # API 数字生成物
```

包侧（可选）：`make packages`（六个运行时包，含 knowledge 子包）；也可用
`make -C ../eikonal.knowledge test`；harness：
`cd ../eikonal.harness && ./run-tests.sh`。

## 5. 恢复（crash-only）

- **自动保存**：`$EIKONAL_AUTOSAVE_DIR` 或 `$XDG_CACHE_HOME/eikonal/autosave/`（不是
  `~/.eikonal.d/`）；快照带原路径、格式、时间、盘上写时间与正文。
- **恢复**：`M-x recover-autosave`；损坏快照可在失败点选 `:discard`；页面先落到
  `autosave/recovered/` sidecar，不直接覆盖原文件。
- **演练**：`M-x autosave-drill`（24MB 合成快照，结束时删除）；或
  `dev/probes/check-restore-drill.lisp`。
- **结构变化/重启**：`pending-restart` 会让 `editor finish` 返回合法终态
  `FINISH: PENDING-RESTART`，不要在旧 image 继续测试。默认 `./run.sh` 已套 supervisor；
  它等 agent 回合写完 ready 后 TERM，worker 先 flush autosave 再退出，重启后
  `lisp-inspect {op:"self"}` 显示最近一次 `last-restart`。新镜像提示
  `M-x resume-restart-verification`；`EIKONAL_RESTART_AUTO_RESUME=1` 可自动发续验消息。
  `EIKONAL_SELFMOD_AUTO_RESTART=0`（或写进 `~/.eikonal.d/config.lisp`）会保留 pending
  但不写 ready，supervisor 不自动重启，等用户手动重启；`--no-supervise` 直接不套
  supervisor。细节见 [self-modification.md](self-modification.md)。
- **卡住的回合**：`M-x stop-all` → 宽限期后仍活的留下说明并 dump 栈；
  `M-x repair-stale-turns` 复位「状态 running 但线程已不在」的会话；
  `M-x restart-last-turn` 重发最后一条用户消息。
- **临时文件**：打开大文件产生的 sidecar、`_test-*` 都在临时目录，可删。

## 6. 常见故障

| 现象 | 原因/处理 |
| --- | --- |
| `Quicklisp setup 不存在` | 设 `EIKONAL_QUICKLISP_HOME` 或装 Quicklisp |
| `没有 core` / `CORE-STALE` | `--core` 需要先 `make core`（`dev/make-core.lisp`）；开窗用源码 |
| `CORE-UNSAFE ... exit 2` | 预期：core 不能开窗 |
| 开窗黑屏/无 SDL | 装 SDL3（>= 3.4.2）；`SDL_VIDEODRIVER=offscreen make smoke` 先验非窗口部分 |
| `document-too-large` / `too-complex` | 文件超过打开上限；用 `:source` 预览或拆分 |
| 项目索引/层表与 `.asd` 不一致 | 看各 `.asd` 与 `code/project/model.lisp` 层表（无自动生成图） |
| 测试慢/RED | 见 no-gates.md；先跑 `make test-fast` |

## 7. 升级、回滚与状态位置

每个仓独立 git；`eikonal`、`eikonal.harness`、`eikonal.clim` 分别提交。锁点见
`dev/deps.sexp` 的「三份 checkout」表；`eikonal.clim` 锁固定 commit
（[clim-foundation.md](clim-foundation.md) 记本地 patch 与 freeze）。换锁点：更新表 →
`python3 dev/probes/check-compatibility.py` 看到 same → `make smoke`；回滚按仓 `git
checkout <commit>`，`dev/fresh-checkout.sh` 复核干净构建。**没有发布门禁**。

| 东西 | 位置 |
| --- | --- |
| 构建产物 | `<checkout>/_eikonal-fasl/`、`../eikonal.harness/_harness-fasl/` |
| 自动保存 | `$EIKONAL_AUTOSAVE_DIR` 或 `$XDG_CACHE_HOME/eikonal/autosave/` |
| 用户状态（会话/历史/配置） | `$EIKONAL_STATE_DIR` 或 `~/.eikonal.d/` |
| 页面位置（最近 200 个页面） | 状态目录的 `page-positions.sexp` |
| 窗口位置/大小与聊天列宽 | `config.lisp` 的 `;;; eikonal-window-position:` 注释行 |
| 临时文件/诊断日志 | `/tmp/eikonal/`（`$TMPDIR` 优先）；日志在 `logs/` 下 |
| 跨重启开发状态（source-checkpoints/agent-eval-sessions） | `~/.eikonal.d/` |
| SE1 审计/pending-restart/ready/continuation/能力审批 | 状态目录的 `selfmod/` |
| 包安装 | `~/.eikonal.d/packages/`（`auto-load.sexp` 决定启动模式） |
| core | 由 `dev/make-core.lisp` 生成；只给 headless |

页面位置由 [code/gui/clim-esa/page-position.lisp](../code/gui/clim-esa/page-position.lisp)
在离开页面或退出时记录，按文件真实路径记光标与滚动；
打开或切回页面时恢复，光标不在视口内时以光标为准，文件改动导致位置不合法则退回文档
起点。位置文件损坏/读不出来只丢恢复位置，不挡打开；写不进去只警告（下次打开回到默认
位置）。窗口位置、窗口大小和聊天列宽写进
`config.lisp` 的同一行注释，只在退出时更新，写失败只警告。

## 8. 换机器恢复演练

判据：新窗口的 agent 照本文档 1 小时内能跑起来，需要人介入的卡点 ≤ 3 且都有处理办法；
最近实测由 `dev/restore-drill.sh` 自动打印到 `dev/.restore-drill.log`。`dev/bootstrap-
container.sh` 验操作系统层（apt 依赖、镜像、真·空机器；`--clone` 从远端 clone），但不再
是总验收项（本机无容器运行时）；Lisp 层演练 `dev/restore-drill.sh`（干净 HOME、无
`~/.quicklisp`/`~/.eikonal.d`、从零下载依赖与编译、离屏冒烟）是实测项。

前置：Linux + X11/Wayland、SBCL 2.6、SDL3 3.4.2+、字体 DejaVu + Noto Sans CJK、git、curl、
rsync、fontconfig、build-essential。Debian/Ubuntu：

```sh
sudo apt-get install -y sbcl build-essential git curl rsync pkg-config \
    libsdl3-dev libfreetype6-dev libfontconfig1 \
    fonts-dejavu-core fonts-noto-cjk
```

三个 checkout 与可选包并列，`code/math/`、`code/eikon/` 是
core 子系统、不是独立 checkout。`run.sh` 的 `EIKONAL_DIRECTORY` 默认是**调用者所在目录**
（仅在 `/` 或工作区根内启动时取 `<workspace>`）；`EIKONAL_PACKAGE_PATH` 默认
`<workspace>`（工作区外的默认目录再追加）。步骤：clone `eikonal.harness`、`eikonal.clim`、
`eikonal` 到同级目录 → `cd eikonal && EIKONAL_RUN=0 ./run.sh` 看到 BUILD-OK → `./run.sh`
开窗；或一次跑完 `dev/restore-drill.sh`。

检查点：编译 `BUILD-OK` + `CHAT-BACKEND-LOADED: harness (STANDARD)`；离屏冒烟
`SMOKE-OK` 末尾 `RESTORE-DRILL-OK`；开窗有编辑器窗口/状态栏、默认目录为工作区根；中文
不显示方块；真键盘能打中文。失败先看 `dev/.restore-drill.log` 第一条 error 或 `Makefile`。

已知卡点：工具沙箱下 `/tmp` 每次 bash 调用都是新的，临时文件放 checkout 并加进
`.gitignore`；`dev/deps.sexp` 的 `:quicklisp-dist` 记录 dist 日期，升级后人工更新并复核；
缺 `fonts-noto-cjk` 时中文是豆腐块但审计不会红。不做：开窗进容器（无宿主 X/Wayland）、
自动 `apt-get install`（演练要报告缺什么）、把 `~/.eikonal.d/config.lisp` 纳入演练（本机
私密设置，另行恢复）。
