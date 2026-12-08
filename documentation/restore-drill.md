# 换机器恢复演练（Q1-B3）

> 状态：current；最后核对：2026-11-30（离屏冒烟改指 `check-caret-repaint`；退役军人 `check-versions.sh`）。

> 目的：**只有一个人维护**的项目，换机器/重装系统是唯一一次「真的会丢东西」的时点。
> 这份文档 + 两个脚本，把「从空环境到开窗」变成可重复、可计时、卡点可见的流程。
> 
> 判据（Q1-B3）：新窗口的 agent 照本文档 1 小时内能跑起来；需要人介入的卡点 ≤ 3，
> 且每个都已在下面「已知卡点」里写清楚处理办法。
> 
> 时间：最近一次实测见 §6 的表（由 `dev/restore-drill.sh` 自动打印，不写「应该」）；
> 汇总的实测表与未验证项在 [../dev/bootstrap.md](../dev/bootstrap.md)。

## 1. 两个脚本的分工

| 脚本 | 验哪一层 | 怎么跑 |
| :--- | :--- | :--- |
| `dev/bootstrap-container.sh` | 操作系统层：apt 依赖、镜像、**真·空机器** | `dev/bootstrap-container.sh`（挂工作区）/ `--clone`（从远端 clone） |
| `dev/restore-drill.sh` | Lisp 层：干净 HOME、没有 `~/.quicklisp`、没有 `~/.eikonal.d`、从零下载依赖、从零编译、离屏冒烟 | `dev/restore-drill.sh` |

两个都过，才算「换机器能续上」。只有容器脚本、没有干净 HOME，验证不了 Quicklisp 的
dist 与 `~/.sbclrc`；只有干净 HOME、没有容器，验证不了 apt 依赖与字体。
（2026-11-05 起：容器那一半**不再是总验收项**——本机没有容器运行时/用户名字空间；
`restore-drill.sh` 的 Lisp 层演练是实测项。）

## 2. 前置（宿主机）

- Linux + X11 或 Wayland（本机是 Ubuntu 26.04；容器脚本用 debian-slim）
- SBCL 2.6（`sbcl --version`；2.4 以下没验证过）
- SDL2 2.30+（`sdl2-config --version`）
- 字体：DejaVu（默认等宽）+ Noto Sans CJK（中文回退）
- git、curl、rsync、fontconfig、build-essential（cffi 偶发要编译）

一条命令装齐（Debian/Ubuntu）：

```sh
sudo apt-get install -y sbcl build-essential git curl rsync pkg-config \
    libsdl2-dev libfreetype6-dev libfontconfig1 \
    fonts-dejavu-core fonts-noto-cjk
```

## 3. 三个 checkout 的摆放

`eikonal` 假设同级目录里能找到 `eikonal.clim`（CLIM fork + SDL2 绑定）与
`eikonal.harness`（同进程 agent 后端）。**必须并列**：

```
<workspace>/
  eikonal/
  eikonal.clim/
  eikonal.harness/
  eikonal.markdown/   # 下面这些是可安装的运行时包，缺了不影响开窗，
  eikonal.math/       # 但聊天/公式/图片等能力会退化
  eikonal.eikon/      # 图片子系统（eikonal.image 系统）自 MG1 起在这里
  eikonal.pdf/    eikonal.ebib/  eikonal.latex/
```

`run.sh` 的 `EIKONAL_DIRECTORY` 默认是**调用者所在目录**（和 emacs 一样）；只有在
`$HOME`、`/` 或工作区根里面启动时才取 `<workspace>`。包搜索路径
`EIKONAL_PACKAGE_PATH` 默认是 `<workspace>`（工作区外的默认目录再追加进去），
所以从工作区外启动时开的是那个目录，但同级的 `eikonal.*` 包仍能被发现
（2026-12-08 改；见 `run.sh` 76–112 行）。

## 4. 步骤

```sh
git clone <remote>/eikonal.harness.git
git clone <remote>/eikonal.clim.git
git clone <remote>/eikonal.git
cd eikonal
EIKONAL_RUN=0 ./run.sh      # 只构建、不开窗；看到 BUILD-OK 就是过了
./run.sh                    # 开窗
```

一次跑完并计时（推荐）：`dev/restore-drill.sh`。

## 5. 检查点（看到什么才算过）

| 步骤 | 通过的样子 | 失败先看 |
| :--- | :--- | :--- |
| 编译 | `=== BUILD-OK ===` 与 `=== CHAT-BACKEND-LOADED: harness (STANDARD) ===` | `dev/.cold-build.log` / `dev/.restore-drill.log` 里第一条 error |
| 离屏冒烟 | `@@@ 光标重画数 = 6，失败数 = 0`（`check-caret-repaint`），最后 `=== RESTORE-DRILL-OK ===` | `dev/.restore-drill.log` |
| 开窗 | 出现编辑器窗口、状态栏、默认目录是工作区根 | `dev/README.md` §1（窗口生命周期） |
| 中文 | 中文不显示成方块 | 装 `fonts-noto-cjk`，`fc-match "Noto Sans CJK SC"` 有输出 |
| 输入法 | 真键盘能打中文 | `dev/README.md` §1.5（先用 XTEST 确认真实输入路径） |

## 6. 最近一次实测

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

## 7. 已知卡点（都是真踩过的）

1. **`/tmp` 每次 bash 调用都是新的**（工具沙箱 `--tmpfs /tmp`）：把临时文件放 `/tmp`
   再指望下一条命令还在，会得到「文件不存在」。临时文件放 checkout 里、并加进
   `.gitignore`。
2. **Quicklisp dist 版本要写进基线**：`dev/versions.sexp` 记着 dist 日期；升级 dist
   之后把差异手工记进 `dev/versions.sexp`；原 `check-versions.sh` 已随 2026-11-23
   门禁收缩退役，不再有自动对账。
3. **字体缺 Noto CJK 时中文全是豆腐块**，但审计不会红（像素审计用的是固定度量）——
   这类问题只有肉眼能发现，所以 §5 把它列成检查点。

## 8. 不做什么

- 不把开窗放进容器：容器里没有宿主 X/Wayland，`SDL_VIDEODRIVER=offscreen` 能证明后端
  初始化与一帧绘制，证明不了「真人能看见窗口」。
- 不自动 `apt-get install`：恢复演练要**报告**缺什么，不能悄悄改机器状态。
- 不把 `~/.eikonal.d/config.lisp` 纳入演练：那是本机私密设置（API key、权限模式），
  换机器时另行恢复，见 `dev/README.md`。
