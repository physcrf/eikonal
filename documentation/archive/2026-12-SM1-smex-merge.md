# SM1 · eikonal.smex 并入 core

> 状态：**completed**（2026-12-01）。
> 目标：把同级 checkout `../eikonal.smex/`（可安装运行时包）并入 core，成为随
> `eikonal.editor` 默认加载的 `code/smex/` 系统。
> 非目标：不改候选排序、按键、浮层外观或状态文件格式；不做旧包安装的兼容分支。

## 0. 一句话

M-x 的增强选择器不再需要单独 checkout、清单、安装或 `package-load`：它现在是
`eikonal.editor` 的一部分，`M-x` 打开就是 fuzzy/历史排序/浮层；`uninstall-smex-provider`
仍可摘掉它，核心的迷你缓冲回落照常工作。

## 1. 决策

1. **并入 core，不再是可安装包**：删除 `eikonal-package.sexp`、`define-runtime-package`
   与 `register-package-lifecycle`；smex 不进入包索引，也不参与
   `EIKONAL_PACKAGE_AUTO_LOAD` / 推荐包集。
2. **默认加载**：`eikonal.smex` 是独立 ASDF 系统（`code/smex/`），依赖
   `eikonal.editor/commands`，由 `eikonal.editor` 伞系统默认加载；provider 在系统
   加载末尾接管 M-x。
3. **包/系统名保留**：包仍是 `EIKONAL.SMEX`，函数/variables 不改名；已有 `.eikon`、
   用户配置和 `~/.eikonal.d/smex.sexp` 无需迁移。
4. **状态归属不变**：历史/次数仍落 `~/.eikonal.d/smex.sexp`；每 frame 的查询/选中/
   滚动仍只在 `SMEX-SESSION`，不放到命令表或全局变量。
5. **仓库归档**：`eikonal.smex` 的完整工作树（含 git 历史）归档为
   `2026-12-SM1-eikonal-smex-repo.tar.gz`（HEAD `35c02a4`），原 checkout 删除。

## 2. 落地

- 源码：`eikonal.smex/smex.lisp`、`packages.lisp` → `code/smex/smex.lisp`、
  `code/smex/packages.lisp`；新增 `code/smex/eikonal.smex.asd`。
- 包导入从 `eikonal.editor.api` 收窄到实际下层的 `eikonal.editor.base` /
  `eikonal.document` / `eikonal.theme` / `eikonal.esclados.minibuffer`；不再依赖
  `eikonal.api`、`eikonal.package` 或 `eikonal.editor.api`。
- `eikonal.editor` 伞系统增加 `"eikonal.smex"` 依赖，位置在
  `eikonal.editor/commands` 之后；`eikonal.smex` 反向依赖 commands，用来保证
  M-x 的 provider 注册表、`editor-state-directory` 与浮层宿主已经就绪。
- `extended-command.lisp` / `extended-command-read.lisp` 的注释改成「core smex」；
  删除未使用的 `smex-command-name` core 别名。
- 归档测试：原 `tests/check-smex-{core,provider}.lisp` 改为
  `dev/probes/check-smex-{core,provider}.lisp`，去掉清单/生命周期断言，改为
  「源码在 `code/smex/`、没有 `eikonal-package.sexp`、不再登记为运行时包」。
  手动入口：`make smex-test`。

## 3. 出口判据与结果

1. core 里没有 `eikonal.smex` 的可安装清单、生命周期或包管理器依赖 —— **满足**。
2. 不装任何包时 `M-x` 仍是 smex 选择器；摘掉 provider 后核心回落可用 ——
   **满足**（`check-smex-provider` 21/0）。
3. 包索引从八个同级 checkout 变七个；`make packages` 不再跑 smex —— **满足**。
4. 状态文件、排序、按键行为不变 —— **满足**（`check-smex-core` 32/0）。

## 4. 验证

- `make test`：通过（核心检查 380/0；运行当时另一个会话对
  `dev/checks/check-document-model.lisp` 有未提交改动，基线为 377）。
- `make smex-test`：core 32/0、provider 21/0。
- `make smoke`：5/5。
- `make systems` / `make index`：系统图与项目索引已按新布局重生成。
- `make docs`：链接/退役术语/树页检查通过。

## 5. 回滚

需要恢复独立 checkout 时，解开
[2026-12-SM1-eikonal-smex-repo.tar.gz](2026-12-SM1-eikonal-smex-repo.tar.gz)，把
`eikonal.smex/` 放回工作区父目录；它自带的 `eikonal.smex.asd` 仍是原来的可安装包
形态，core 里的 `code/smex/` 需要另行删除，否则同名 ASDF 系统会冲突。
