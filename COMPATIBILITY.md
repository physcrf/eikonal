# 兼容版本与门禁 scope

> 2026-10-25。三份 checkout 通过 ASDF 源码树互相发现，没有自动版本约束；
> 这张表是人工核对过的组合。换任一 checkout 后请重跑门禁。

## 三份 checkout

| 目录 | 系统前缀 | 角色 | 本表基线 |
| --- | --- | --- | --- |
| `eikonal/` | `eikonal.*` | 编辑器、包、文档 | `718db21` + 本次工作树 |
| `eikonal.clim/` | `eikonal.clim*`、`eikonal.sdl2` | CLIM fork、SDL2 后端与绑定 | `7c94e48` |
| `eikonal.harness/` | `eikonal.harness.*` | 模型 / 工具 / 回合运行时 | `896cf5b` |

`eikonal.clim` 是必需品；`eikonal.harness` 在默认 `EIKONAL_CHAT=1` 时是必需品，
`EIKONAL_CHAT=0` 时可以缺席。SDL2 绑定在 `eikonal.clim/sdl2/`，没有独立的 `sdl2/`
checkout。

六个可安装包与核心并列 checkout：`../eikonal.markdown/`、`../eikonal.math/`、
`../eikonal.image/`、`../eikonal.link/`、`../eikonal.smex/`、`../eikonal.eikon/`。
核心门禁不加载它们；包门禁用 `make packages` / `dev/package-workspace.lisp`。
配置 API 版本是 v5；markdown/image/math 清单要求 v4，link/smex/eikon 要求 v5。

## 门禁 scope

| 命令 | 加载什么 | 失败意味着 |
| --- | --- | --- |
| `make check` / `./dev/check-all.sh` | `eikonal.editor` + `eikonal.chat.harness` | eikonal 或其直接依赖坏了 |
| `make audit` / `--full` | 上面的闭包 + 72 个 headless 审计 | eikonal 行为回归 |
| `make workspace` / `--workspace` | 上面 + 整个 `eikonal.harness` 核心/宿主伞 | harness 或其集成坏了 |

`eikonal.chat.harness` 显式列出它用到的 harness 系统（约 30 个），不依赖
`eikonal.harness` 伞；因此默认门禁不编译整个 harness。`--workspace` 才做全量集成。

## 升级检查

换 `eikonal.clim` 或 `eikonal.harness` 后：

```sh
cd eikonal
./dev/check-all.sh --workspace
./dev/check-all.sh --full
```

若 `--workspace` 失败但默认门禁通过，先修 harness；若默认门禁失败，先看 eikonal 的
依赖闭包（`dev/check-structure.lisp` 会逐项报告）。
