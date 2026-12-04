# 从零重建 runbook（H5）

> 状态：current；最后核对：2026-12-04。目标：换一台 Linux 机器（或三个月后的自己），照着
> 这份能重建、启动、验证、恢复。命令都在本 checkout 里；不是门禁，是顺序。
> 前提事实来自 `dev/fresh-checkout.sh`（2026-12-03 实测 **33s** 从零 BUILD-OK）
> 与 `COMPATIBILITY.md` 的锁点。

## 1. 外部前提

| 前提 | 为什么 | 缺了会怎样 |
| --- | --- | --- |
| Linux x86-64 | 代码直接依赖 `/proc`、PTY、`bwrap` 可选 | 不支持其它平台（F7） |
| SBCL 2.6+（64 位） | 唯一支持的实现 | `run.sh` 起不来；`sbcl --version` 先查 |
| Quicklisp（`~/.quicklisp/setup.lisp`） | 依赖分发 | bootstrap 直接报「Quicklisp setup 不存在」 |
| SDL2 运行/开发库 | 窗口后端 | 开窗失败；Debian：`sudo apt-get install libsdl2-dev` |
| 同级 `eikonal.clim/` | CLIM fork + vendored SDL2 | `run.sh` 找不到 `../eikonal.clim` |
| 同级 `eikonal.harness/` | 默认聊天后端 | `EIKONAL_CHAT=0` 可缺席 |
| 六个包 checkout（可选） | math/pdf/latex/markdown/eikon/ebib | 对应页面/格式不可用 |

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
make real-corpus     # 20 个 knowledge .eikon + 六个包各一页（headless）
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
| 开窗黑屏/无 SDL | 装 SDL2；`SDL_VIDEODRIVER=offscreen make smoke` 可先验证非窗口部分 |
| `document-too-large` / `too-complex` | 文件超过打开上限；用 `:source` 预览或拆分 |
| 提交被拒 `Invariant:`/`Verified:` | 本仓 commit hook 要求两条 trailer |
| `项目索引漂移` | `make index` 后重跑 `make docs` |
| 测试慢/RED | 看 `documentation/no-gates.md`：检查是证据，不是门禁；先跑 `make test-fast` |

## 7. 升级与回滚

- 每个仓独立 git；`eikonal`、`eikonal.harness`、`eikonal.clim` 分别提交。
- **锁点**：`COMPATIBILITY.md` 的「三份 checkout」表；`eikonal.clim` 锁在固定
  commit（[clim-fork.md](clim-fork.md) 记录本地 patch 与 freeze 决定）。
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
| 包安装 | `~/.eikonal.d/packages/`（`auto-load.sexp` 决定启动模式） |
| core | 由 `dev/make-core.lisp` 生成；只给 headless |

## 9. 一页检查表

- [ ] `sbcl --version` ≥ 2.6；`~/.quicklisp/setup.lisp` 存在
- [ ] 同级 `eikonal.clim` 在；聊天要 `eikonal.harness`
- [ ] `EIKONAL_RUN=0 ./run.sh` → BUILD-OK
- [ ] `make smoke` → 5/5
- [ ] 开窗：`./run.sh`，Esc 进出聊天，C-x C-f 打开一个文本文件
- [ ] 恢复演练：`M-x autosave-drill`
- [ ] 回滚点：`COMPATIBILITY.md` + 各仓 HEAD 记下来
