# W1 — Cut 3a 第一片：gate-report + manifest + --changed

> 状态：completed（2026-11-06）；2026-11-08 归档。原任务没有独立文件，本文件由
> `tasks/README.md` 的 W1 条目与「W1 结果」在归档时合成。
> 上位：[refoundation-roadmap.md](../refoundation-roadmap.md) Cut 3a；
> 缺口：[status.md](../status.md) §3.1。

## 0. 一句话

把全量门禁的 15–25 分钟压成按改动选审计的秒级入口：`gate-report.sexp` 记录每次
审计的 `name/status/exit/duration/checks/failures`，`manifest.sexp` 给出文件到审计的
映射，`--changed` 只跑命中的审计。

## 1. 出口判据

- 只改文档的 diff 跑 0 个审计且 <30s；
- 改 `code/document/` 命中 3–5 条；
- `--full` 行为不变。

## 2. 文件所有权

`dev/check-all.sh`、`dev/audits/manifest.sexp`、`dev/gate-report.sexp`、
`dev/audits/check-audit-contract.lisp`。

## 3. 结果（2026-11-06）

只改文档的 `--changed` 10s / 0 审计；改 `code/document/` 命中 4 条、26s；真实工作区
（`dev/` 有未映射改动）打印未映射文件后回落 `--full`，124 个审计 10m09s 跑完，唯一
失败是已知的 `visual-baseline` 12 张 heading/emphasis（当天已重建，现 `--full` 全绿；
见 [../status.md](../status.md) §1），与 W1 无关。每次运行的
`name/status/exit/duration/checks/failures` 落在 `dev/gate-report.sexp`（gitignore）。

剩余：选择器自身没有专门审计；`manifest.sexp` 与门禁脚本的改动仍回落 `--full`。
