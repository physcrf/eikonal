# 兼容版本与按需探针

> 2026-12-09 复核：三份 checkout 的 commit 是
> [dev/deps.sexp](dev/deps.sexp) 里的 pin；`python3 dev/probes/check-compatibility.py`
> 读同一份文件并打印 `PIN-OK` / `PIN-AHEAD` / `PIN-BEHIND` / `PIN-MISMATCH`
> （RF1.4：短哈希与 tag 都先解析成完整 commit 再比祖先，短 pin 不再误报）。
> 本仓不设门禁，探针只报告。
> 历史上的人工核对组合（0.8.0 及更早）见
> [documentation/archive/README.md](documentation/archive/README.md)。

## 实现与平台

**只支持 SBCL 2.6 + Linux**（F7，2026-12-03）。这是写死的范围，不是暂未测试：
生产代码直接使用 `SB-*`（线程、posix、计时器、`SB-INTROSPECT`、`SB-UNICODE`），
**没有** `#-sbcl` 兜底分支（旧的门面已删除）；少数实现相关位置仍保留 `#+sbcl`
标注，但没有「别的实现」替代分支。新代码不要再写兼容兜底；实现相关的接口直接
调用 SBCL API，并在注释里写明为什么（见 `STYLE.md` §7）。

## 三份 checkout

| 目录 | 系统前缀 | 角色 | 发布 pin（dev/deps.sexp） |
| --- | --- | --- | --- |
| `eikonal/` | `eikonal.*` | 编辑器、包、文档 | `cbcd06cb` |
| `eikonal.clim/` | `eikonal.clim*`、`eikonal.sdl2` | CLIM fork、SDL2 后端与绑定 | `f6a578d` |
| `eikonal.harness/` | `eikonal.harness.*` | 模型 / 工具 / 回合运行时 | `52a0fcc` |

工具链也记在同一份文件：SBCL `2.6.0.debian`、SDL2 `2.32.10`、quicklisp dist
`2026-01-01`。换 checkout 后先跑
`python3 dev/probes/check-compatibility.py`；它只报告，不判定。

上表是**发布 pin**：`eikonal.clim` 1.0.0 的发布 pin 是 `3d078ee`，本表与 deps
在 CG4.6（2026-12-10）随 CG4 收口一起前进：eikonal `cbcd06cb`、clim `f6a578d`、
harness `52a0fcc`。eikonal 的 pin 指向 CG4 收尾提交，`check-compatibility.py`
会把之后的一两个文档提交报成 `PIN-AHEAD`（只报告，不判定）；
`dev/fresh-checkout.sh` 按上表 pin clone，下一版发布时再统一核对。
发布记录见 [releases/1.0.0.md](documentation/releases/1.0.0.md)。

`eikonal.clim` 是必需品；`eikonal.harness` 在默认 `EIKONAL_CHAT=1` 时是必需品，
`EIKONAL_CHAT=0` 时可以缺席。SDL2 绑定在 `eikonal.clim/sdl2/`，没有独立的 `sdl2/`
checkout。`dev/fresh-checkout.sh` 默认按 `dev/deps.sexp` 的 pin clone 两个同级仓，
冷构建成功退出 0。

四个可安装包与核心并列 checkout：`../eikonal.markdown/`、`../eikonal.pdf/`、
`../eikonal.ebib/`、`../eikonal.latex/`（UD3 起 `eikonal.eikon`、`eikonal.math`、
`eikonal.image` 与 `eikonal.sketch` 已在 core 仓内；`eikonal.link`、`eikonal.smex`
也在 core）。
核心探针不加载它们；包探针用 `make packages` 逐个跑四个包的 `make test`，再接
跨仓审计。核心与包的 `.asd` 统一 `:version "1.0.0"`；`eikonal.project` 保留
`0.1.0`。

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
