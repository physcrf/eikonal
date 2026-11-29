# LR4 · API 面单一来源（生成而不是检查）

> 状态：completed（2026-11-30 开窗并完成）。
> 来源：LR2 遗留的 API 生成化；此前 `:export`、`api-manifest.sexp`、
> `*api-surface*` 三份手写真相靠 `--check` 比对。

## 0. 目标

`code/api/api-manifest.sexp` 是导出面与 `:stable/:experimental/:internal` 分层的
唯一手写来源；`code/api/packages.lisp` 的 `:export` 与 `code/api/surface.lisp`
的 `*api-surface*` 都由 `tools/api-manifest.py --write` 生成。不再靠检查发现漂移。

## 1. 形状

- manifest 升到 `(:format 2)`，三层各一个列表；导出面是三层并集。
- `--bootstrap` 从现有 `*api-surface*` 生成 manifest（一次性迁移）。
- `--write` 同时重写 `:export` 与 `*api-surface*`，任一重复/缺层即报错。
- `--check` 变成手动核对：manifest ↔ 导出 ↔ 分层表。
- `dev/audits/check-api-surface.lisp` 的 manifest 检查同步到 v2。

## 2. 出口判据

- `python3 tools/api-manifest.py --check` 通过（80 导出：67/5/8）。
- `--write` 幂等：第二次运行不再改文件。
- 加载 `eikonal.api` 后 `api-symbols` 三层计数不变；实现 docstring 不被覆盖。
- `EIKONAL_RUN=0 ./run.sh` 仍 `BUILD-OK`。

## 3. 本窗拥有

`tools/api-manifest.py`、`code/api/`、`dev/audits/check-api-surface.lisp`。

## 4. 结果

改了：

- `tools/api-manifest.py`：重写为 v2 生成器；manifest 带三层，`--write` 同时生成
  `packages.lisp` 的 `:export` 与 `surface.lisp` 的 `*api-surface*`；`--check`
  逐层比对；`--bootstrap` 从 surface 迁移一次。
- `code/api/api-manifest.sexp`：v2（`stable=67 / experimental=5 / internal=8`）。
- `code/api/packages.lisp`、`code/api/surface.lisp`：生成块重写；surface 表改为
  每行 4 个符号的多行形状（原来是一条 1152 字符长行）。
- `dev/audits/check-api-surface.lisp`：manifest 检查改 v2，新增“manifest 三层与
  `*api-surface*` 逐层一致”。

跑过：

- `python3 tools/api-manifest.py --bootstrap` → `--write` → `--check` 通过；
  再跑一次 `--write` 无 diff（幂等）。
- 加载 `eikonal.api`：`api-symbols` = 67/5/8；`document-insert` 的实现 docstring
  仍完整。
- `EIKONAL_RUN=0 ./run.sh`：`BUILD-OK`。

遗留：`+api-surface-version+` 仍是 32（内容未变，只是生成方式变了）；下次改
稳定面时随内容一起 +1。
