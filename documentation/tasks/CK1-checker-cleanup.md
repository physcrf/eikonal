# CK1 · 检查器清理：不留“只报告”的假绿（completed，2026-12-07）

> 状态：**completed**（2026-12-07 当天执行）。来源：日终评审的结论——
> 本仓不设门禁，检查器没有强制力，却持续产出假绿、死引用和没人跑的脚本；
> 清理比维护便宜。
> 相关：[../no-gates.md](../no-gates.md) §7、[../../AGENTS.md](../../AGENTS.md) §0.1、
> [../../STYLE.md](../../STYLE.md)。

## 0. 一句话

**删除全部文本扫描器与它们的 make 目标、提交钩子；只留 `make test` /
`make test-fast` / `make smoke` 与 `dev/probes/` 的一次性探针。**
规则回到文档（AGENTS / STYLE / no-gates），验收回到活窗口。

## 1. 删了什么

| 类别 | 删除项 | 备注 |
| :--- | :--- | :--- |
| 文本扫描器 | `tools/check-style.py`、`check-doc-links.py`、`check-retired-terms.py`、`check-page-dialect.py`、`check-name-collisions.py`、`check-internal-references.py`、`check-error-policy.py`、`check-release-facts.py` | 全部退出码式“只报告”检查 |
| 提交元数据 | `tools/check-commit-msg.py`、`check-commit-trailers.py`、`commit_rules.py`、`dev/hooks/commit-msg`、`dev/install-hooks.sh`、`.git/hooks/commit-msg` | 与 no-gates 的“不装钩子”对齐 |
| 扫描器后端 | `dev/tools/compiler-warnings.lisp`、`dev/compiler-warnings.sexp`、`dev/tools/classify-error-sites.py`、`dev/error-sites.sexp` | 只服务已删的 warnings / error-policy |
| make 目标 | `docs`、`style`、`error-policy`、`manifest-check`、`project-index-check`、`release-facts`、`release-check`、`warnings`、`warnings-update`、`collisions`、`internals`、`hooks` | `manifest` / `systems` / `index` 保留为**只写**生成器 |
| 同级包 | 六个包与 `eikonal.knowledge` 的 `docs:` 目标（调用 `../eikonal/tools/check-doc-links.py`） | 包侧 `make test` 不变 |
| 文档联动 | AGENTS / STYLE / no-gates / status / README / dev/README / architecture / systems / help-system / runbook / extending / MIGRATION / documentation/README / 任务文件 | 删命令、改叙述，不留“跑 make docs”的死路 |

## 2. 保留了什么

- `make test`：4 条核心数据不变量（document model / transaction / paths /
  api-surface）+ `eikonal.document/tests` + `eikonal.typesetting/tests`；
- `make test-fast`、`make smoke`；
- `make systems` / `make index` / `make manifest` / `make api-counts`：**只写**生成器；
- `dev/probes/` 的一次性探针与 `dev/repro/` 场景；
- `dev/checks/` 的 4 条核心检查与按需审计脚本（手动跑，无汇总入口）。

## 3. 边界

- **不是“取消质量要求”**：STYLE 的机械/结构规则仍然有效，只是从“脚本判定”
  变成“写时遵守 + 改动顺手清”。
- **不再产生“绿”**：没有扫描器，就没有 `@@@ OK` 可以被当成证据；验证记录只能是
  实际跑过的命令与活窗口试用（RF1.0.3 的表格）。
- **历史文档不改**：`CHANGELOG.md`、`archive/`、`releases/0.8.0.md`、任务文件的
  既成结果保留当时的命令名，作为历史记录。

## 4. 复核

- 全仓 `grep -rn 'check-doc-links\|check-style\|check-error-policy\|make docs\|make style'`
  后只应命中历史记录与“已删除”说明；
- `make -n test` / `make -n smoke` 仍可解析；`make -n docs` 应报“没有这个目标”。

## 5. 结果（2026-12-07）

- 删除：12 个 tools 脚本、3 个 dev 工具/账本、2 个钩子文件、12 个 make 目标、
  7 个同级包的 `docs:` 目标；
- 修改：Makefile、AGENTS、STYLE、no-gates、status、README、dev/README、
  architecture、systems、help-system、runbook、extending、MIGRATION、
  documentation/README、verification 说明、ER2/RF1 任务；
- 未跑：`make test`（本变更不碰 Lisp 运行路径，且工作区有并行会话；静态检查
  Makefile 与残留引用）。
