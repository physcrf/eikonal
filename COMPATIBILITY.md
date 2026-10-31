# 兼容版本与门禁 scope

> 2026-10-31。三份 checkout 通过 ASDF 源码树互相发现，没有自动版本约束；
> 这张表是人工核对过的组合。换任一 checkout 后请重跑门禁。
> 发布基线是核心 `v0.2.0`（`4ba049f`，运行时 API 9）；下表是 2026-10-31 的 HEAD。

## 三份 checkout

| 目录 | 系统前缀 | 角色 | 本表基线 |
| --- | --- | --- | --- |
| `eikonal/` | `eikonal.*` | 编辑器、包、文档 | `6379b29`（`v0.2.0` 之后 3 个提交） |
| `eikonal.clim/` | `eikonal.clim*`、`eikonal.sdl2` | CLIM fork、SDL2 后端与绑定 | `b1b99a1` |
| `eikonal.harness/` | `eikonal.harness.*` | 模型 / 工具 / 回合运行时 | `03aeec6` |

`eikonal.clim` 是必需品；`eikonal.harness` 在默认 `EIKONAL_CHAT=1` 时是必需品，
`EIKONAL_CHAT=0` 时可以缺席。SDL2 绑定在 `eikonal.clim/sdl2/`，没有独立的 `sdl2/`
checkout。

九个可安装包与核心并列 checkout：`../eikonal.markdown/`、`../eikonal.math/`、
`../eikonal.image/`、`../eikonal.link/`、`../eikonal.smex/`、`../eikonal.eikon/`、
`../eikonal.pdf/`、`../eikonal.ebib/`、`../eikonal.latex/`。核心门禁不加载它们；
包门禁用 `make packages`（目前只跑前六个的 `make test`）与
`dev/package-workspace.lisp`。HEAD 的运行时 API 是 **10**（`v0.2.0` 处是 9）；
清单要求：math/pdf 6，image/markdown 4，link/smex/eikon 5，latex/ebib 3。

## 门禁 scope

| 命令 | 加载什么 | 失败意味着 |
| --- | --- | --- |
| `make check` / `./dev/check-all.sh` | `eikonal.editor` + `eikonal.chat.harness` | eikonal 或其直接依赖坏了 |
| `make audit` / `--full` | 上面的闭包 + 全部 headless 审计（`make packages` 另跑 3 个跨仓审计） | eikonal 行为回归 |
| `make workspace` / `--workspace` | 上面 + 整个 `eikonal.harness` 核心/宿主伞 | harness 或其集成坏了 |

`eikonal.chat.harness` 显式列出它用到的 harness 系统（约 30 个），不依赖
`eikonal.harness` 伞；因此默认门禁不编译整个 harness。`--workspace` 才做全量集成。

**已知漂移（2026-10-31）**：HEAD 的运行时 API 已升到 10，而 `eikonal.link` 的测试
仍断言 9，`make packages` 会失败；下一版发布前先同步跨仓断言。

## 升级检查

换 `eikonal.clim` 或 `eikonal.harness` 后：

```sh
cd eikonal
./dev/check-all.sh --workspace
./dev/check-all.sh --full
```

若 `--workspace` 失败但默认门禁通过，先修 harness；若默认门禁失败，先看 eikonal 的
依赖闭包（`dev/check-structure.lisp` 会逐项报告）。
