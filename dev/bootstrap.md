# 冷启动实测（Q1-B2）

> 目的：把「这台机器上从零到能跑」的**实际数字**记下来，而不是写「应该几分钟」。
> 参考判据（**不是验收项**，2026-11-05 起）：干净容器 ≤ 30 分钟；换机器按
> [restore-drill.md](../documentation/restore-drill.md) 走 ≤ 1 小时、卡点 ≤ 3。
> 真实容器数字本机拿不到（无运行时/无用户名字空间）；B3 的 Lisp 层数字是实测。
>
> 采样：2026-11-04，Ubuntu 26.04.1（内核 7.0.0-42），SBCL 2.6.0.debian，
> Quicklisp dist 2026-01-01，SDL2 2.32.10，fcitx 5.1.19。工具链快照见
> [versions.sexp](versions.sexp)（只记录快照，不再有自动比对脚本）。

## 1. 实测表（本机）

| 场景 | 命令 | 实测 | 说明 |
| --- | --- | --- | --- |
| 清空 fasl 的冷编译 | `EIKONAL_FASL_DIR=_eikonal-fasl-cold EIKONAL_RUN=0 ./run.sh` | **70.8s** | 依赖已在本机 Quicklisp 缓存里；编译产物 47MB |
| 干净 HOME 冷启动（Lisp 层） | `dev/restore-drill.sh` | **2026-11-14：172s 编译 + 16s 装 Quicklisp + 3s 冒烟 = 192s，卡点 0** | 干净目录 + 干净 HOME，从零下载 dist 与依赖、从零编译、跑 `make smoke` |
| 日常检查 | `make test` | 约 6s（热 fasl；冷 fasl 首次约 10s，2026-11-30 实测） | 纯层套件 + 4 条核心检查 |
| 离屏冒烟 | `make smoke` | 约 5s | offscreen 开窗/编辑/撤销/存盘 |

> 旧批处理门禁的「约 2 分钟 / 约 24 分钟（113 个审计）」是 GT1 拆除前的历史数字，
> 现在没有对应命令；需要时查 `CHANGELOG.md` 与归档的任务文档。

**结论：Lisp 层冷启动 ≈ 3 分钟，远低于 30 分钟；加上 apt 依赖（见下）也远低于 1 小时。**

## 2. 未实测：容器（OS 层）

`dev/Containerfile` + `dev/bootstrap-container.sh` 已写好，但**本机没有容器运行时**：

```
$ dev/bootstrap-container.sh
=== 没有容器运行时（docker/podman 都不在 PATH 里）===
    这台机器上无法实测；容器脚本本身仍可 review。
```

也没有 root（沙箱 `no-new-privileges`，`sudo` 拒绝执行），装不了 podman。所以：

- 容器脚本只做了 `bash -n` 语法检查与「没有运行时」的明确报错；
- **没有镜像大小、build 耗时、容器内跑通的真实数字**；
- 换到有 docker/podman 的机器上，第一条要做的就是
  `dev/bootstrap-container.sh`，把它的表格贴回本节（脚本会自己打印每步耗时，
  日志在 `dev/.bootstrap.log`）。

脚本假设的 apt 依赖（Debian/Ubuntu）：`sbcl build-essential git curl ca-certificates
pkg-config libsdl2-2.0-0 libsdl2-dev libfreetype6 libfreetype6-dev libfontconfig1
fonts-dejavu-core fonts-noto-cjk`。

## 3. 卡点（复述 restore-drill.md，都是真踩过的）

1. `/tmp` 每次 bash 调用都是新的（工具沙箱 `--tmpfs /tmp`）：临时文件要放 checkout 里并
   加进 `.gitignore`。
2. Quicklisp dist 版本要写进基线（`versions.sexp`）；升级 dist 后 `check-versions`
   会报差异。
3. 字体缺 Noto CJK 时中文是豆腐块，审计不红（像素审计用固定度量），只有肉眼能发现。

## 4. 怎么更新这张表

```sh
# 1) 冷编译
rm -rf _eikonal-fasl && /usr/bin/time -f "COLD=%e" env EIKONAL_RUN=0 ./run.sh

# 2) 干净 HOME 冷启动（自动打印每步耗时）
dev/restore-drill.sh

# 3) 容器（有运行时之后）
dev/bootstrap-container.sh
```

数字变了就改第 1 节，并在 `versions.sexp` 里更新采样日期与工具链版本。
