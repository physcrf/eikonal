# 兼容版本与门禁 scope

> 2026-11-01。三份 checkout 通过 ASDF 源码树互相发现，没有自动版本约束；
> 这张表是人工核对过的组合。换任一 checkout 后请重跑门禁。
> 上一发布基线是核心 `v0.2.0`（`4ba049f`，运行时 API 9）；当前版本 **0.2.1**
> （运行时 API 11）。下表是 2026-11-01 按 `eikonal` 基线 `659acbb` + 0.2.1 修复
> 实跑门禁验证的组合。
>
> 2026-11-02：按 [architecture.md §1.4](documentation/architecture.md) 的开发模型，
> `eikonal.clim` 与 SDL2 绑定按 vendored 依赖处理：**不追上游合并**；下表里的
> commit 就是锁定基线，bug 本地修。

## 三份 checkout

| 目录 | 系统前缀 | 角色 | 本表基线 |
| --- | --- | --- | --- |
| `eikonal/` | `eikonal.*` | 编辑器、包、文档 | `659acbb` + 0.2.1 修复 |
| `eikonal.clim/` | `eikonal.clim*`、`eikonal.sdl2` | CLIM fork、SDL2 后端与绑定 | `59303d9` |
| `eikonal.harness/` | `eikonal.harness.*` | 模型 / 工具 / 回合运行时 | `03aeec6` |

`eikonal.clim` 是必需品；`eikonal.harness` 在默认 `EIKONAL_CHAT=1` 时是必需品，
`EIKONAL_CHAT=0` 时可以缺席。SDL2 绑定在 `eikonal.clim/sdl2/`，没有独立的 `sdl2/`
checkout。

九个可安装包与核心并列 checkout：`../eikonal.markdown/`、`../eikonal.math/`、
`../eikonal.image/`、`../eikonal.link/`、`../eikonal.smex/`、`../eikonal.eikon/`、
`../eikonal.pdf/`、`../eikonal.ebib/`、`../eikonal.latex/`。核心门禁不加载它们；
包门禁用 `make packages`：前六个跑 `make test`，pdf/ebib/latex 跑各自的
`sbcl --load tests/*.lisp`，再接跨仓审计。0.2.1 的运行时 API 是 **11**
（0.2.0 处是 9）；清单要求：math/image/link/markdown/pdf **11**
（它们用了 v11 的 `document-object-details` / `register-inline-resolver` /
`register-platform-provider`），smex/eikon 5，latex/ebib 3。

## 门禁 scope

| 命令 | 加载什么 | 失败意味着 |
| --- | --- | --- |
| `make check` / `./dev/check-all.sh` | `eikonal.editor` + `eikonal.chat.harness` | eikonal 或其直接依赖坏了 |
| `make audit` / `--full` | 上面的闭包 + 可自动化的 headless 审计（`make packages` 另跑 3 个跨仓审计；2 个纯打印诊断手动跑） | eikonal 行为回归 |
| `make workspace` / `--workspace` | 上面 + 整个 `eikonal.harness` 核心/宿主伞 | harness 或其集成坏了 |

`eikonal.chat.harness` 显式列出它用到的 harness 系统（约 30 个），不依赖
`eikonal.harness` 伞；因此默认门禁不编译整个 harness。`--workspace` 才做全量集成。

**API 升版（2026-11-01）**：HEAD 的运行时 API 已升到 11；`math-formula-object` /
`image-object` 不再是 core 导出，`:math-formula` / `:image` 由对应包注册，
并新增 `document-object-details`、`register-platform-provider` 与
`register-inline-resolver`。用到这些符号的包把清单 `:api-version` 抬到 **11**
（math/image/link/markdown/pdf），测试也断言 11：加载到低于 11 的核心时会在读文件
阶段才炸，而不是被清单门禁拦住。

## 升级检查

换 `eikonal.clim` 或 `eikonal.harness` 后：

```sh
cd eikonal
./dev/check-all.sh --workspace
./dev/check-all.sh --full
```

若 `--workspace` 失败但默认门禁通过，先修 harness；若默认门禁失败，先看 eikonal 的
依赖闭包（`dev/check-structure.lisp` 会逐项报告）。
