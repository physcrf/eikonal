# F · 构建 / 复现 / 部署（P2）

> 状态：**in-progress**（2026-12-03；F1、F6、F7 已落地，F2–F5 未开工）。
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
- [ ] F2 core 与窗口：修 foreign pointer 让 `--core` 能开窗，或明确 core 只给
      headless；不要让用户猜。
- [ ] F3 默认加载面：`:all` → `:selected`/懒加载；启动预算有数字。
- [ ] F4 内存/GC：长会话内存曲线、fd/线程泄漏；HUD 可见。
- [ ] F5 CLIM fork：锁 commit、记本地 patch、最小 smoke；决定冻结还是跟上游。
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
