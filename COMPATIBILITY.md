# 兼容版本与按需探针

> 2026-11-30 复核（2026-12-03 术语调整：门禁 → 按需探针）。三份 checkout 通过
> ASDF 源码树互相发现，没有自动版本约束；这张表是人工核对过的组合。换任一
> checkout 后按需重跑探针；本仓不设门禁，见
> [documentation/no-gates.md](documentation/no-gates.md)。
> 2026-12-04 复核：`check-compatibility.py` 报 eikonal HEAD `b360c727`（较
> `d08e1ec4` +728 commits）、eikonal.clim `93766bc`（未变）、eikonal.harness
> `6428bd8`（较 `03aeec6` +402）。下表仍保留人工核对过的基线组合；跨仓
> `--workspace` / `make packages` 未重跑，不把 HEAD 当作已验证组合。
> 2026-12-07 S5 复核：脚本现在一条命令并排打印三份 checkout 的 head/describe/
> dirty、ASDF `:version`、quicklisp dist（2026-01-01）与下表基线；本次相对
> `d08e1ec4` +805、clim `93766bc` +4、harness `03aeec6` +409。只报告，不判定；
> 换 checkout 后先跑 `python3 dev/probes/check-compatibility.py`，再决定是否
> 重跑探针。
> 2026-12-07 T3b 后组合：eikonal `d05ec6f9`、eikonal.clim `bba62db`、harness
> `60b56e1`；`make smoke` 5/5（含 `EIKONAL_HIDPI=1`）；只核对 1x offscreen，
> 不把 HiDPI 当已验证。基线仍保留 `93766bc` 供回退对照。
> 当前发布基线是 **0.8.0**（tag `v0.8.0`，发布时核心与九个包同版本，运行时 API **15**，
> 0.8.0 时 `eikonal.api` 分层表 v17；HEAD 已是 v32，见 `code/api/surface.lisp`）。
> 2026-11-27 起 HEAD 的核心与七个同级包 ASDF/清单 `:version` 统一为 **1.0.0**（未发布；
> `eikonal.link`、`eikonal.smex` 已并入 core）。上一发布是 0.4.1（tag `v0.4.1`，运行时 API 15）。0.8.0 发布时的验证是本 checkout 的
> `--full` **151/151**（2026-11-23 09:04:59–09:10:42，343s，0 失败 1 重跑；这是
> 收缩前旧 151 项门禁的记录），
> 七个包各自 `make test`，跨仓 `make packages` 另跑。下表是
> 2026-11-23 按 `eikonal` 基线 `d08e1ec4`（0.8.0 内容）与 `eikonal.clim`
> `58e5433` 核对过的组合。CL1 之后 `eikonal.clim` 改用树内
> `eikonal.clim.line-buffer`，不再需要同级 `../cluffer` checkout。
> 2026-11-13：`eikonal.clim` 修 core 恢复后的 foreign 指针（`58e5433`，core + 开窗
> 不再 `MEMORY-FAULT`）；eikonal 侧无 API 变化，运行时 API 仍是 15。
> 运行时 API 仍是 15。跨仓 API 边界检查已于 2026-11-23 退役。
>
> 2026-11-02：按 [architecture.md §1.4](documentation/architecture.md) 的开发模型，
> `eikonal.clim` 与 SDL2 绑定按 vendored 依赖处理：**不追上游合并**；下表里的
> commit 就是锁定基线，bug 本地修。

## 实现与平台

**只支持 SBCL 2.6 + Linux**（F7，2026-12-03）。这是写死的范围，不是暂未测试：
生产代码直接使用 `SB-*`（线程、posix、计时器、`SB-INTROSPECT`、`SB-UNICODE`），
**没有** `#-sbcl` 兜底分支（旧的门面已删除）；少数实现相关位置仍保留 `#+sbcl`
标注，但没有「别的实现」替代分支。新代码不要再写兼容兜底；实现相关的接口直接
调用 SBCL API，并在注释里写明为什么（见 `STYLE.md` §7）。

## 三份 checkout

| 目录 | 系统前缀 | 角色 | 本表基线 |
| --- | --- | --- | --- |
| `eikonal/` | `eikonal.*` | 编辑器、包、文档 | `d08e1ec4`（0.8.0 内容，验证于 2026-11-23） |
| `eikonal.clim/` | `eikonal.clim*`、`eikonal.sdl2` | CLIM fork、SDL2 后端与绑定 | `93766bc`（2026-12-03 核对；冒烟 `make smoke` 5/5，见 [clim-fork.md](documentation/clim-fork.md)） |
| `eikonal.harness/` | `eikonal.harness.*` | 模型 / 工具 / 回合运行时 | `03aeec6`（2026-10-31 核对基线；当前 checkout 已是 `6428bd8`，+402 commits，换版本后需重跑 `--workspace`） |

手动核对（只报告，不判定）：`python3 dev/probes/check-compatibility.py`。

`eikonal.clim` 是必需品；`eikonal.harness` 在默认 `EIKONAL_CHAT=1` 时是必需品，
`EIKONAL_CHAT=0` 时可以缺席。SDL2 绑定在 `eikonal.clim/sdl2/`，没有独立的 `sdl2/`
checkout。

六个可安装包与核心并列 checkout：`../eikonal.markdown/`、`../eikonal.math/`、
`../eikonal.eikon/`、`../eikonal.pdf/`、
`../eikonal.ebib/`、`../eikonal.latex/`（`eikonal.link`、`eikonal.smex` 已并入 core，
`eikonal.image` 自 MG1 起并入 `eikonal.eikon`）。
核心探针不加载它们；包探针用 `make packages` 逐个跑六个包的 `make test`（2026-12-01 起统一：pdf/ebib/latex
也有 Makefile；ebib 的 core 仍是 headless 的 ASDF test-op，page/ui 检查走 `make test-ui`），
再接跨仓审计。0.4.x 的运行时 API 15（0.2.1 处是 11，0.2.0 处是 9）；**六个包的清单统一要求 13**（v12 之前
math/image/link/markdown/pdf 是 11，smex/eikon 5，latex/ebib 3）。v12 加的是
窗口/缓冲区原语与 `make-editor-frame` / `extended-command-history`；v13 把包侧剩下的
单冒号引用收进契约面（模式/钩子/surface/typeset 协议）。跨仓
`check-package-api-boundary` 已于 2026-11-23 退役；测试里仍有 7 处
`eikonal.*.base::` 作为已知债保留，`make packages` 不再挡它们。markdown 等包
直接使用 `eikonal.document` 是 document 协议依赖，不算内部边界；asd 不再依赖
`eikonal.base`。

## 按需探针（不是门禁）

GT1（2026-11-30）拆掉批处理门禁后只剩三层按需探针，按改动面选。它们不阻断提交
或发布；红是信息，不是判决。

| 命令 | 加载什么 | 红说明什么 |
| --- | --- | --- |
| `make test` | `eikonal.document/tests` + `eikonal.typesetting/tests` + 4 条核心检查（model / transaction / paths / api-surface） | 已知的数据完整性/API 契约可能坏了 |
| `make test-fast` | 只加载纯层，不碰 CLIM | 纯层可能回归 |
| `make smoke` | `eikonal.editor` + CLIM 离屏 frame | 窗口栈或文件存取可能坏了 |

`eikonal.chat.harness` 显式列出它用到的 harness 系统（约 30 个），不依赖
`eikonal.harness` 伞；因此 `make test` 不编译整个 harness。跨仓集成改为手动探针
（`dev/probes/check-package-repos.sh`），要时再跑。

**API 升版（2026-11-02，v13）**：运行时 API 升到 **13**。把包侧剩下的单冒号引用
（`eikonal.base:foo` / `eikonal.editor.base:foo`）收进契约面：模式/钩子原语
（`find-mode`、`find-mode-for-pathname`、`find-hook`、`buffer-mode`、
`buffer-read-only-p`、`enable-minor-mode`、`read-only-mode`、`mode-lighter`、
`buffer-closed-hook`、`add-hook`、`document-file-p`、`file-format-for-path`）与
surface/typeset 协议（`set-buffer-mode`、`document-surface-pane/session/table`、
`make-clim-metrics`、`paint-typeset-layout`、`typeset-object-box`、
`typeset-object-box-children`、`present-inline-object`、`animated-inline-object-*`）。
九个包的清单与包内 `define-runtime-package` 都要求 13，包侧两种冒号都归零
（当时由 `check-package-api-boundary` 扫；该审计 2026-11-23 退役）。v12 核心配 v13 包会被清单版本闸拒绝
（要求 13 > 支持 12）。

**API 升版（2026-11-02，EC1）**：运行时 API 升到 **12**。新增窗口/缓冲区原语
（`editor-window`、`show-buffer`、`close-buffer`、`save-buffer`、
`unique-buffer-name`、`split-window-in-frame`、`frame-editor-visible-p`、
`set-editor-visible`、`frame-main-surface-pane`、
`frame-main-surface-extra-panes`、`return-main-document-surface`、
`open-main-document-surface`）与 `make-editor-frame`、`extended-command-history`、
`run-hook-for-buffer`；C 类实现细节（frame 类名、`com-*`、原始槽访问器）不导出。
九个包的清单与包内 `define-runtime-package` 都要求 12，包侧
`eikonal.base::` / `eikonal.editor.base::` 归零，`eikonal.base` 不再是任何包的
asd 直接依赖。v11 核心配 v12 包会被清单版本闸拒绝（要求 12 > 支持 11）。
**API 升版（2026-11-01）**：HEAD 的运行时 API 已升到 11；`math-formula-object` /
`image-object` 不再是 core 导出，`:math-formula` / `:image` 由对应包注册，
并新增 `document-object-details`、`register-platform-provider` 与
`register-inline-resolver`。用到这些符号的包把清单 `:api-version` 抬到 **11**
（math/image/link/markdown/pdf），测试也断言 11：加载到低于 11 的核心时会在读文件
阶段才炸，而不是被清单版本闸拦住。

## 升级检查

换 `eikonal.clim` 或 `eikonal.harness` 后：

```sh
cd eikonal
make test                           # 纯层 + 4 条核心检查
make smoke                          # 离屏窗口
dev/probes/check-package-repos.sh   # 同级包逐个 make test（手动）
dev/probes/check-structure.lisp     # eikonal 自己的依赖闭包（手动）
```

若跨仓探针失败但 `make test` 通过，先修 harness / 同级包；若 `make test` 失败，先看
eikonal 的依赖闭包（`dev/probes/check-structure.lisp` 会逐项报告）。
