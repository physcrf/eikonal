# 从零重建 runbook（H5）

> 状态：current；最后核对：2026-12-16。目标：换一台 Linux 机器（或三个月后的自己），照着
> 这份能重建、启动、验证、恢复。命令都在本 checkout 里；不是门禁，是顺序。
> 2026-12-16 默认后端改到 SDL3（>= 3.4.2）；SDL2 仅作显式回退。
> 前提事实来自 `dev/fresh-checkout.sh`（2026-12-03 实测 **33s** 从零 BUILD-OK）
> 与 `dev/deps.sexp` 的锁点。

## 1. 外部前提

| 前提 | 为什么 | 缺了会怎样 |
| --- | --- | --- |
| Linux x86-64 | 代码直接依赖 `/proc`、PTY、`bwrap` 可选 | 不支持其它平台（F7） |
| SBCL 2.6+（64 位） | 唯一支持的实现 | `run.sh` 起不来；`sbcl --version` 先查 |
| Quicklisp（`~/.quicklisp/setup.lisp`） | 依赖分发 | bootstrap 直接报「Quicklisp setup 不存在」 |
| SDL3 运行/开发库（>= 3.4.2） | 窗口后端（默认） | 开窗失败；Debian/Ubuntu：`sudo apt-get install libsdl3-dev` |
| 同级 `eikonal.clim/` | CLIM fork + vendored SDL3（可显式回退 SDL2） | `run.sh` 找不到 `../eikonal.clim` |
| 同级 `eikonal.harness/` | 默认聊天后端 | `EIKONAL_CHAT=0` 可缺席 |
| 五个包 checkout（可选） | markdown/latex/pdf/ebib/loom | 对应页面/格式不可用 |

目录形状（`quicklisp/local-projects/` 下）：

```
eikonal/            ← 本仓
eikonal.clim/       ← 必需
eikonal.harness/    ← 聊天必需
eikonal.{math,pdf,latex,markdown,eikon,ebib}/  ← 可选
```

## 2. 首次构建

```sh
cd eikonal
EIKONAL_RUN=0 ./run.sh          # 只构建与加载校验，不开窗
```

预期最后几行：`=== BUILD-OK ===`、`=== CHAT-BACKEND-LOADED ... ===`（默认聊天开）、
`=== (set EIKONAL_RUN=1 to launch the frame) ===`。

**干净环境复核**（可选，脚本自己建临时 HOME、排除旧 fasl）：

```sh
dev/fresh-checkout.sh           # 33s 左右；末尾 BUILD-OK；成功即清理
dev/fresh-checkout.sh --keep    # 保留临时目录看日志
```

## 3. 启动

```sh
./run.sh                 # 默认：开窗 + harness 标准档 + 本目录包 + 自开发回路
                         # H4（2026-12-04）：可信本地；dev 回路默认开，
                         # lisp-eval 默认 worker；包安装信任本地。
./run.sh --no-dev        # 关自开发回路
EIKONAL_CHAT=0 ./run.sh  # 不加载聊天后端（harness 可缺席）
EIKONAL_PACKAGES=0 ./run.sh   # 不加载包系统
./run.sh FILE            # 像 emacs FILE：先只显示编辑面板，Esc 才挂聊天
EIKONAL_RUN=0 ./run.sh   # headless 构建/验证
```

**不要用 `--core` 开窗**：core 里的 SDL foreign 指针不随 dump 保留，`--core` +
`EIKONAL_RUN=1` 会直接 exit 2（F2 决策）。core 只给 headless。

## 4. 验证（按需要，不是门禁）

```sh
make test            # 核心数据完整性 + document/typesetting 纯层
make smoke           # 离屏 frame：开/插入/撤销/存盘
make real-corpus     # 20 个 knowledge .eikon + 五个同级包与 core math/image 各一页（headless）
make stop-paths      # child + worker 两种 (loop) 的 Stop
make open-latency    # 5MB 文本打开路径（读入/fragment/of-buffer <2s）
make typing-latency  # 200k 行键入基准
make soak            # 50 buffer 循环编辑（默认 120s；EIKONAL_SOAK_SECONDS=1800）
make turn-threads / stale-turns / stop-supervisor / supervisor-drill / restart-turn
make api-counts      # API 数字生成物
```

包侧（可选）：`make packages`；harness：`cd ../eikonal.harness && tools/run-tests.sh`。

## 5. 恢复（crash-only）

- **自动保存**：`$EIKONAL_AUTOSAVE_DIR` 或 `$XDG_CACHE_HOME/eikonal/autosave/`
  （不是 `~/.eikonal.d/`）。每个快照带原路径、格式、时间、盘上写时间与正文。
- **恢复**：`M-x recover-autosave`；损坏快照可在失败点选 `:discard`；页面会先落到
  `autosave/recovered/` sidecar，不直接覆盖原文件。
- **演练**：`M-x autosave-drill`（24MB 合成快照，写/读计时，结束时删除）；
  或 `dev/probes/check-restore-drill.lisp`。
- **卡住的回合**：`M-x stop-all` → 宽限期后仍活的会留下说明并 dump 栈；
  `M-x repair-stale-turns` 复位「状态 running 但线程已不在」的会话；
  `M-x restart-last-turn` 重发最后一条用户消息。
- **临时文件**：打开大文件产生的 sidecar、`_test-*` 都在临时目录，可删。

## 6. 常见故障

| 现象 | 原因/处理 |
| --- | --- |
| `Quicklisp setup 不存在` | 设 `EIKONAL_QUICKLISP_HOME` 或装 Quicklisp |
| `没有 core` / `CORE-STALE` | `--core` 需要先 `dev/make-core.lisp`；开窗用源码 |
| `CORE-UNSAFE ... exit 2` | 预期：core 不能开窗（F2） |
| 开窗黑屏/无 SDL | 装 SDL3（>= 3.4.2）；`SDL_VIDEODRIVER=offscreen make smoke` 可先验证非窗口部分 |
| `document-too-large` / `too-complex` | 文件超过打开上限；用 `:source` 预览或拆分 |
| 项目索引/层表与 `.asd` 不一致 | 看各 `.asd` 与 `code/project/model.lisp` 的层表（没有自动生成图） |
| 测试慢/RED | 看 `no-gates.md`：检查是证据，不是门禁；先跑 `make test-fast` |

## 7. 升级与回滚

- 每个仓独立 git；`eikonal`、`eikonal.harness`、`eikonal.clim` 分别提交。
- **锁点**：`dev/deps.sexp` 的「三份 checkout」表；`eikonal.clim` 锁在固定
  commit（[clim-foundation.md](clim-foundation.md) §4 记录本地 patch 与 freeze 决定）。
- 换锁点：更新表 → `python3 dev/probes/check-compatibility.py` 看到 same →
  `make smoke`。
- 回滚：按仓 `git checkout <commit>`；`dev/fresh-checkout.sh` 可复核干净构建。
- **没有发布门禁**：验收靠 §4 的探针与真实使用，不靠检查数。

## 8. 状态放在哪

| 东西 | 位置 |
| --- | --- |
| 构建产物 | `<checkout>/_eikonal-fasl/`、`../eikonal.harness/_harness-fasl/` |
| 自动保存 | `$EIKONAL_AUTOSAVE_DIR` 或 `$XDG_CACHE_HOME/eikonal/autosave/` |
| 用户状态（会话/历史/配置） | `$EIKONAL_STATE_DIR` 或 `~/.eikonal.d/` |
| 临时文件（截图/探针日志/临时 state/run-probe worktree） | `/tmp/eikonal/`（`$TMPDIR` 优先；不放 `~/.eikonal.d/`） |
| 运行诊断日志（crash/startup-frame/layout dump/eval log） | `/tmp/eikonal/logs/`（通常；`$TMPDIR` 优先） |
| 跨重启开发状态（source-checkpoints/agent-eval-sessions） | `~/.eikonal.d/` |
| 包安装 | `~/.eikonal.d/packages/`（`auto-load.sexp` 决定启动模式） |
| core | 由 `dev/make-core.lisp` 生成；只给 headless |

## 9. 一页检查表

- [ ] `sbcl --version` ≥ 2.6；`~/.quicklisp/setup.lisp` 存在
- [ ] 同级 `eikonal.clim` 在；聊天要 `eikonal.harness`
- [ ] `EIKONAL_RUN=0 ./run.sh` → BUILD-OK
- [ ] `make smoke` → 5/5
- [ ] 开窗：`./run.sh`，Esc 进出聊天，C-x C-f 打开一个文本文件
- [ ] 恢复演练：`M-x autosave-drill`
- [ ] 回滚点：`dev/deps.sexp` + 各仓 HEAD 记下来

## 10. 换机器恢复演练（Q1-B3，原 dev/restore-drill.sh，2026-12-14 并入）

> 状态：current；最后核对：2026-11-30（离屏冒烟改指 `check-caret-repaint`；退役军人 `check-versions.sh`）。

> 目的：**只有一个人维护**的项目，换机器/重装系统是唯一一次「真的会丢东西」的时点。
> 这份文档 + 两个脚本，把「从空环境到开窗」变成可重复、可计时、卡点可见的流程。
> 
> 判据（Q1-B3）：新窗口的 agent 照本文档 1 小时内能跑起来；需要人介入的卡点 ≤ 3，
> 且每个都已在下面「已知卡点」里写清楚处理办法。
> 
> 时间：最近一次实测见 §6 的表（由 `dev/restore-drill.sh` 自动打印，不写「应该」）；
> 汇总的实测表与未验证项在 ../dev/bootstrap.lisp。

### 1. 两个脚本的分工

| 脚本 | 验哪一层 | 怎么跑 |
| :--- | :--- | :--- |
| `dev/bootstrap-container.sh` | 操作系统层：apt 依赖、镜像、**真·空机器** | `dev/bootstrap-container.sh`（挂工作区）/ `--clone`（从远端 clone） |
| `dev/restore-drill.sh` | Lisp 层：干净 HOME、没有 `~/.quicklisp`、没有 `~/.eikonal.d`、从零下载依赖、从零编译、离屏冒烟 | `dev/restore-drill.sh` |

两个都过，才算「换机器能续上」。只有容器脚本、没有干净 HOME，验证不了 Quicklisp 的
dist 与 `~/.sbclrc`；只有干净 HOME、没有容器，验证不了 apt 依赖与字体。
（2026-11-05 起：容器那一半**不再是总验收项**——本机没有容器运行时/用户名字空间；
`restore-drill.sh` 的 Lisp 层演练是实测项。）

### 2. 前置（宿主机）

- Linux + X11 或 Wayland（本机是 Ubuntu 26.04；容器脚本用 ubuntu-slim）
- SBCL 2.6（`sbcl --version`；2.4 以下没验证过）
- SDL3 3.4.2+（`pkg-config --modversion sdl3`）
- 字体：DejaVu（默认等宽）+ Noto Sans CJK（中文回退）
- git、curl、rsync、fontconfig、build-essential（cffi 偶发要编译）

一条命令装齐（Debian/Ubuntu）：

```sh
sudo apt-get install -y sbcl build-essential git curl rsync pkg-config \
    libsdl3-dev libfreetype6-dev libfontconfig1 \
    fonts-dejavu-core fonts-noto-cjk
```

显式使用 SDL2 回退时另需 `libsdl2-dev`；默认路径不需要它。

### 3. 三个 checkout 的摆放

`eikonal` 假设同级目录里能找到 `eikonal.clim`（CLIM fork + SDL3 绑定，可显式回退 SDL2）与
`eikonal.harness`（同进程 agent 后端）。**必须并列**：

```
<workspace>/
  eikonal/
    code/math/         # core 内的公式子系统
    code/eikon/        # core 内的 eikon 文档栈、image 与 sketch
  eikonal.clim/
  eikonal.harness/
  eikonal.markdown/   # 下面这些是可安装的运行时包，缺了不影响开窗
  eikonal.pdf/    eikonal.ebib/  eikonal.latex/
```

`run.sh` 的 `EIKONAL_DIRECTORY` 默认是**调用者所在目录**（和 emacs 一样）；只有在
`$HOME`、`/` 或工作区根里面启动时才取 `<workspace>`。包搜索路径
`EIKONAL_PACKAGE_PATH` 默认是 `<workspace>`（工作区外的默认目录再追加进去），
所以从工作区外启动时开的是那个目录，但同级的 `eikonal.*` 包仍能被发现
（2026-12-08 改；见 `run.sh` 76–112 行）。

### 4. 步骤

```sh
git clone <remote>/eikonal.harness.git
git clone <remote>/eikonal.clim.git
git clone <remote>/eikonal.git
cd eikonal
EIKONAL_RUN=0 ./run.sh      # 只构建、不开窗；看到 BUILD-OK 就是过了
./run.sh                    # 开窗
```

一次跑完并计时（推荐）：`dev/restore-drill.sh`。

### 5. 检查点（看到什么才算过）

| 步骤 | 通过的样子 | 失败先看 |
| :--- | :--- | :--- |
| 编译 | `=== BUILD-OK ===` 与 `=== CHAT-BACKEND-LOADED: harness (STANDARD) ===` | `dev/.cold-build.log` / `dev/.restore-drill.log` 里第一条 error |
| 离屏冒烟 | `@@@ 光标重画数 = 6，失败数 = 0`（`check-caret-repaint`），最后 `=== RESTORE-DRILL-OK ===` | `dev/.restore-drill.log` |
| 开窗 | 出现编辑器窗口、状态栏、默认目录是工作区根 | `Makefile` §1（窗口生命周期） |
| 中文 | 中文不显示成方块 | 装 `fonts-noto-cjk`，`fc-match "Noto Sans CJK SC"` 有输出 |
| 输入法 | 真键盘能打中文 | `Makefile` §1.5（先用 XTEST 确认真实输入路径） |

### 6. 最近一次实测

`dev/restore-drill.sh` 在**干净 HOME + 干净目录**里跑出来的数字（每次运行自动更新到
`dev/.restore-drill.log`；下表是最近一次手工誊抄）：

| 步骤 | 秒 | 备注 |
| :--- | :--- | :--- |
| 依赖检查 | 见日志 | 缺依赖直接报卡点，不假装继续 |
| 复制三个 checkout | 1 | 不含 `.git` 与 `_eikonal-fasl/` |
| 干净 HOME 装 Quicklisp | 16 | 含 dist 下载；网络慢时这一步最久 |
| 从零编译 | 172 | 空 `_eikonal-fasl/`；有缓存时约 1 分钟 |
| 离屏冒烟 | 3 | `check-caret-repaint`（直接跑审计，不走结构段） |
| **合计** | **192** | 2026-11-14 最近一次，卡点 0；以 `dev/.restore-drill.log` 为准 |

参考：**有依赖、有 Quicklisp、但清空 fasl 缓存**的冷编译实测 **70.8s**
（`EIKONAL_FASL_DIR=_eikonal-fasl-cold EIKONAL_RUN=0 ./run.sh`，2026-11-04）。

### 7. 已知卡点（都是真踩过的）

1. **`/tmp` 每次 bash 调用都是新的**（工具沙箱 `--tmpfs /tmp`）：把临时文件放 `/tmp`
   再指望下一条命令还在，会得到「文件不存在」。临时文件放 checkout 里、并加进
   `.gitignore`。
2. **Quicklisp dist 版本要写进基线**：`dev/versions.sexp` 记着 dist 日期；升级 dist
   之后把差异手工记进 `dev/versions.sexp`；原 `check-versions.sh` 已随 2026-11-23
   门禁收缩退役，不再有自动对账。
3. **字体缺 Noto CJK 时中文全是豆腐块**，但审计不会红（像素审计用的是固定度量）——
   这类问题只有肉眼能发现，所以 §5 把它列成检查点。

### 8. 不做什么

- 不把开窗放进容器：容器里没有宿主 X/Wayland，`SDL_VIDEODRIVER=offscreen` 能证明后端
  初始化与一帧绘制，证明不了「真人能看见窗口」。
- 不自动 `apt-get install`：恢复演练要**报告**缺什么，不能悄悄改机器状态。
- 不把 `~/.eikonal.d/config.lisp` 纳入演练：那是本机私密设置（API key、权限模式），
  换机器时另行恢复，见 `Makefile`。
