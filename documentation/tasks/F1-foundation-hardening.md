# F1：基础加固与浸泡

> 状态：in-progress；建立 2026-11-14；浸泡起点 2026-11-14，终点 2026-12-12（4 周）。
> 这不是一个大功能，而是把“已经做过的加固”固定成可核对的基线，并在冻结面上
> 观察回归；能力事实仍以 [../status.md](../status.md) 为准。

## 0. 一句话

F1 的出口不是“又加了功能”，而是：**7 天 nightly 全绿、4 周模型/API 不迁移、
没有丢数据事故，且 full / mutation / workspace / restore 四项仍绿。**

## 1. 本轮已落地（2026-11-14）

| 项 | 证据 |
| --- | --- |
| `.eik` 后缀退役，`.eikon` 唯一页面格式 | `96b1a07b`；API 360（现 361）；`check-file-io` / `check-document-page` |
| 关闭 modified 缓冲区前 Save/Discard/Cancel | `ae14bb0d`、`f104369f`；`check-buffer-switch` 47 项，真 frame Cancel/Discard |
| `.md` / `.eikon` 树文档自动保存 + sidecar 恢复 | `ae14bb0d`、`395a7f40`；`check-main-surface` 121 → 145 项，含 sidecar → 独立 frame |
| 关窗前再拍一次 + v1 快照兼容 | `ae14bb0d`；`autosave.md` |
| 变异自检 36/36 | `8d8b28a2` 报告；新增关闭确认/树快照/format/v1/save 返回值 5 颗 + 独立 frame 扫描/关窗 2 颗 + Close buffer 空当前缓冲区 1 颗 |
| `markdown-surface` 并行 flake 串行化 | `f104369f`；之后 `--jobs 8` 0 重跑 |
| 跨仓 workspace | 2026-11-14：162 核心 + 6 宿主，`WORKSPACE-OK` |
| 恢复演练 | 2026-11-14：184s / 复跑 192s，0 卡点（修了无 `.git` 副本上的 structure 依赖；以日志为准） |

基线（2026-11-16）：`--full --jobs 4` = **143/143，0 重试**（默认 `--jobs 8` 在本机两个
raster/window 审计上卡过）；`check-main-surface` 121 → 145 项；`nightly --status` = 1/7；
运行时 API **15**，`eikonal.api` 导出 **361**。

## 2. 冻结面

以下面的**语义**为冻结对象，不是禁止改一切：

- `code/document/` 的节点/位置/事务/注解协议；
- `code/base/text-document*.lisp`、`tree-document.lisp`、`mode-document.lisp`；
- `code/api/surface.lisp`、`api-manifest.sexp` 的导出分层与 `+api-surface-version+`；
- `documentation/document-contract.md` 的写路径/唯一真相规则；
- 命令元数据（`:safety` / `:undo-group` / `:approval` / `:agent-callable`）的语义。

允许：bug fix、测试、文档、UI（不碰上述语义）、纯增量 API（走既有 manifest 流程）。
例外：紧急修复可破冻结，但提交必须带 `Fix:` trailer 并在本文件“周记”里写原因。

## 3. 周检（每周一次，约 10 分钟）

```sh
make foundation-status               # 一条命令汇总下面几项

git log --since=2026-11-14 --oneline -- \
  code/document code/base/text-document.lisp code/base/tree-document.lisp \
  code/base/mode-document.lisp code/api/surface.lisp code/api/api-manifest.sexp

python3 dev/tools/nightly-gate.py --status
./dev/check-all.sh --full --grouped --jobs 8
./dev/mutation-check.sh            # 可每月一次；36 颗约 12 分钟
./dev/check-all.sh --workspace     # 跨仓
./dev/restore-drill.sh             # 换机器，约 3 分钟
```

记录：冻结面语义变更数、nightly 绿天数/重试、full 失败项、数据丢失事故（目标 0）。

## 4. 出口判据

- [ ] `nightly-gate.py --status` 连续 **7 天**全绿，`--record`/`--once` 的 `:retried` 全 0；
- [ ] 2026-11-14 → 2026-12-12 冻结面 **0 个语义迁移**（bug fix 有记录）；
- [ ] 没有未保存数据丢失事故；`kill -9` / 关窗演练仍可恢复；
- [ ] `--full` 143/143、mutation ≥ 90%、`--workspace` 与 `restore-drill` 至少各一次绿；
- [ ] 每周记录写在本文件 §5。

## 5. 周记

### 2026-11-14（第 1 周）

- 起点：full 143/143 / 0 重试；mutation 36/36；workspace 162+6；restore 184s（复跑 192s）/ 0 卡点。
- nightly：1/7（11-14 已归档，`:retried 0`）。
- 冻结面变更：0（本日改动集中在关闭确认/自动保存/测试/文档）。
- 数据丢失事故：0。

### 2026-11-19（第 2 周，未完成）

- `make foundation-status`：gate 报告仍是旧的 `exit=1`、`selected=136/136`、
  `retried=2`；nightly `0/7`；mutation **36/36**；冻结面 churn 4 个提交。
- 在干净 HEAD（`d91490ea`）worktree 上补了文档/报告自举修复后，structure 通过；
  但 full 在 **3/143 `runtime-recovery`** 处 300s 超时并重跑，没有生成
  `gate-report-full.sexp`，因此本周没有可写入的绿结果。
- 同时主工作区有并发未提交改动（scratch/eikon、chat 等），full 不是稳定树。
- 阻塞：`runtime-recovery` 在当前环境会挂到 300s；旧报告与实际 143 项不一致；
  nightly 仍无报告。下次先在干净 HEAD 上单独定位 `runtime-recovery`，再重跑 full。
- 2026-11-19 后续：`runtime-recovery` 冷启动两个完整 SBCL，私有 fasl 未热时
  direct poison 实测 5m；热缓存 1m23 通过。已把该审计超时单独放宽到 900s
  （`EIKONAL_RUNTIME_RECOVERY_TIMEOUT`，提交 `75ae9571`）。
- 14:43 再跑 full：structure 立即红在文件大小棘轮，
  `code/gui/clim-esa/chat/chat-surface-support.lisp` 26 defs > 25 且不在 allowlist；
  这是并发未提交改动，full 未开始。没有覆盖该文件。
