# eikonal.api 的共享 / 实验 / 内部三层

> 状态：current；最后核对：2026-12-30。分层与导出数字以 `dev/checks/check-api-surface.lisp`、
> `dev/probes/check-api-counts.lisp` 的运行时输出为准；权威表是
> [code/api/surface.lisp](../code/api/surface.lisp)，检查是
> [dev/checks/check-api-surface.lisp](../dev/checks/check-api-surface.lisp)。
> 包作者入口见 [extending.md](extending.md)。

## 0. 一句话

`eikonal.api` 只留不依赖 GUI 的协议与注册入口，导出分三层：`:stable`（共享面）、
`:experimental`（未来协议）、`:internal`（单包私有/历史出口）。编辑器入口是
`eikonal.editor.api`；headless 只依赖 `eikonal.api` 的协议，document 节点协议可
直接依赖 `eikonal.document`；`extending.md` 只引用 `:stable`。分层是对未来的共享
记录，不是对第三方的兼容承诺。

## 1. 三层

| 层 | 含义 | 兼容承诺 | 谁能用 |
| :--- | :--- | :--- | :--- |
| `:stable` | 被两个以上包共用、`extending.md` 写到，或是零引用的定义/自省入口 | **冻结**：不删、不改语义，只做加法（升 `+api-surface-version+`） | 所有包；文档示例 |
| `:experimental` | typeset 盒协议、主题、运行时 provider/自省等未来协议 | 可以改，改前在 CHANGELOG 说明 | 包须在清单显式声明；当前运行时包（清单见 [package-index.md](package-index.md)）与 core Markdown 无引用 |
| `:internal` | 单包私有管道（有消费者才留） | 不承诺，随时可能改/删 | 只有当前唯一使用者 |

未导出/未分类的名字不在表中，`api-stability` 返回 NIL。运行时包（当前清单见
[package-index.md](package-index.md)，以及 core Markdown 子系统）从
`eikonal.editor.api` 取 GUI/命令/窗口/eval 面，从 `eikonal.api` 取核心协议；
`eikonal.api` 不依赖 `eikonal.editor` / `eikonal.chat`。

## 2. 规则

1. `code/api/surface.lisp` 的 `*api-surface*` 必须与 `EIKONAL.API` 实际导出
   一一对应（多/少/重复归类都会报）。导出表由唯一手写来源
   `code/api/api-manifest.sexp` 生成：`tools/api-manifest.py --write` 写
   `packages.lisp` 的 `:export`；`--check` 是结构探针，`check-api-surface` 在加载
   镜像里再对一次 manifest ↔ 导出 ↔ 分层表。
2. **0 个未分类**；新增导出必须同时进表（默认 `:internal` 也要写明）。
3. **共享面每个符号必须有文档字符串**。
4. 运行时包（清单见 [package-index.md](package-index.md)）与 core Markdown 只能引用
   `:stable` 或仅自己使用的 `:internal`；**两个使用方共用同一个
   `:internal` 即失败**；引用 `:experimental` 一律失败；`extending.md` 只许引用
   `:stable`。
5. 分层变化（重新归类、增删）要升 `+API-SURFACE-VERSION+`；导出面签名基线由
   `API_SURFACE_UPDATE=1` 重写。
6. `:condition` / `:agent-callable` 等命令元数据属命令契约，见
   [command-layer.md](command-layer.md) §4；命令可用性由命令层（M-x / 键位 /
   `define-user-command`）保证，分层只记录 Lisp 符号的依赖承诺。

## 3. 当前状态与改法

- 导出数、分层数与签名以 `check-api-surface` / `dev/probes/check-api-counts.lisp`
  的运行时输出为准，本文不抄写；签名基线 `dev/checks/api-surface.sexp`；分层表版本
  与运行时 API 版本以 `code/api/surface.lisp` 的 `+api-surface-version+` 与
  `code/package/manifest.lisp` 的 `+runtime-api-version+` 为准。运行时包的
  `eikonal-package.sexp` 声明 `:api-version` 并由 `+runtime-api-version+` 校验。
- 扫描范围：`dev/checks/check-api-surface.lisp` 扫描六个运行时包（pdf/ebib/latex/loom
  与 `eikonal.knowledge` 的 wiki/rag）加 core markdown；包位置映射在
  `dev/package-locations.tsv`。
- 查分层：`(eikonal.api:api-stability 'eikonal.api:buffer-mode)`（NIL = 不在表中），
  `(eikonal.api:api-symbols :experimental)`。
- **加导出入口**：在 `code/api/packages.lisp` 的 `:import-from` 加来源 → 改
  `api-manifest.sexp` 并跑 `--write` → 在 `surface.lisp` 归类（共享进 `:stable`，
  单包进 `:internal`）→ 需要时写进 `extending.md` → 升
  `+api-surface-version+` 并更新签名基线。`DEFINE-MODE` 的可选
  `:DOCUMENTATION` 只做加法。
- **改实验协议**：直接改，符号留在 `:experimental`，CHANGELOG 写清楚。**不确定**
  时先归 `:internal`。
- 已知债：运行时包的测试里仍有 `eikonal.editor.base::`（`eikonal.ebib` 的
  `tests/check-ebib-ui.lisp`，见 [package-index.md](package-index.md)）。
