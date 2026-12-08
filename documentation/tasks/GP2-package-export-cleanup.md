# GP2 · BASE 包导出壳清理：先审计，再按新家重导（design）

> 状态：**design**（2026-12-08 开；未开工）。
> 来源：2026-12-08 光标/移动统一复查（CM1 后续）时，顺手扫了包绑定：
> `EIKONAL.EDITOR.BASE` 仍导出 **129 个未绑定符号**（函数/变量/类型都没有），
> 基本都是 GP1.1 之后搬到 `EIKONAL.EDITOR.SURFACE` / `PLATFORM` / `CHAT` 的定义；
> BASE 只剩同名导出。`EIKONAL.EDITOR.API` 曾因此把 `EVAL-FORM` / `EVAL-RESULT-*`
> 等当成“已绑定”导入，运行时报未绑定函数（本轮已修 eval 组）。
> 相关：[README.md](README.md)、[../gui-packages.md](../gui-packages.md)、
> [../api-stability.md](../api-stability.md)、[../package-system.md](../package-system.md)、
> [GP1 归档](../archive/2026-12-archive-batch4.tar.gz)（包内 `2026-12-GP1-*.md`）。

**一句话**：BASE 的包导出表还是包拆分前的“兼容壳”，导出名与定义处/绑定状态
不一致；先加一个可重复的绑定审计，再按“设计符/类型名/真函数”分类把导出搬到
定义处或删掉，稳定面 `eikonal.editor.api` 只从定义处导入。

---

## 0. 现状与证据

2026-12-08 的临时探针（加载 `eikonal.editor` + `eikonal.editor.api` 后
`do-external-symbols`，检查 `fboundp` / `boundp` / `find-class`）：

```
EIKONAL.EDITOR.BASE    missing=129
EIKONAL.EDITOR.SURFACE missing=0
EIKONAL.EDITOR.CHAT    missing=0
```

BASE 缺绑定的大致分组（完整列表以探针输出为准）：

| 分组 | 例子 | 实际定义处 |
| :--- | :--- | :--- |
| 光标/移动 | `DOCUMENT-SURFACE-CARET-MOVED`、`DOCUMENT-SURFACE-FLAT-POSITION`、`DOCUMENT-SURFACE-MOVE-BY-WORD`、`DOCUMENT-SURFACE-SCROLL-TO` | `eikonal.editor.surface` |
| 命令表设计符 | `GLOBAL-TABLE`、`COMMAND-TABLE`、`DOCUMENT-SURFACE-TABLE`、`COMPLETION-TABLE` | CLIM command-table 注册（符号本身不需要值） |
| chat | `CHAT-INPUT-PANE`、`CHAT-INPUT-TABLE`、`CHAT-SURFACE-TABLE`、`CHAT-STATUS-PANE` | `eikonal.editor.chat` |
| eval/镜像 | `EVAL-FORM`、`EVAL-RESULT-*`、`EVAL-REQUEST`、`IMAGE-STATUS` | `eikonal.editor.platform` |
| 焦点/布局 | `FOCUS-FRAME-ON`、`FOCUS-TARGET-KIND`、`LAYOUT-*` | `surface` / `base` 自身旧定义 |

本轮已经修的 **API eval 组**：`eikonal.editor.api` 改为从
`eikonal.editor.platform` 导入，PLATFORM 导出 `EVAL-RESULT` / `EVAL-REQUEST`
及全部访问器；`make test` 的 API surface 基线仍通过。扫 API 的 external symbols
后只剩 `FUNDAMENTAL-TABLE` / `GLOBAL-TABLE` 两个**命令表设计符**没有值，属预期。

问题不在“129 这个数字”，而在它让**导入方**分不清“这个符号有定义”还是
“BASE 只是留了个名字”：

- `eikonal.editor.api` 曾从 BASE 导入 eval 组，拿到未绑定符号；
- 其他包（surface/chat/platform/math/eikon）里的 `(:import-from #:eikonal.editor.base …)`
  仍可能导入同类空壳；
- 编译期不报错，运行到才 `undefined function`（页面里被当成 unknown-operator）。

---

## 1. 目标与非目标

### 1.1 目标

1. 加一个可重复的**绑定审计探针**（`dev/probes/check-package-bindings.lisp`，
   手动，不进 `make test`）：对 `eikonal.editor.base` / `surface` / `chat` /
   `platform` / `eikonal.editor.api` 的 external symbols 报
   `fboundp` / `boundp` / `find-class` 三态；输出机器可读一行
   `@@@ PACKAGE-BINDINGS base-missing=… api-missing=…`。
2. 把 BASE 的 129 个缺绑定导出按三类处理：
   - **真函数/宏/变量/类型**：从定义处重新导出（或删掉 BASE 导出，调用方改指新家）；
   - **命令表设计符**（`GLOBAL-TABLE` 等）：保留导出，但写进 allowlist 并注明
     “符号即设计符，不需要值”；
   - **已彻底退役的名字**：从 BASE 导出表删除，更新 archive 引用。
3. 让 `eikonal.editor.api` 的每个 external symbol 都能解析到定义处；
   除命令表设计符外，API 的 `missing` 为 0。
4. 扫兄弟仓（`eikonal.math`、`eikonal.eikon`、`eikonal.harness`、`eikonal.ebib`、
   `eikonal.clim`）里 `(:import-from #:eikonal.editor.base …)` / 按名 `find-symbol`
   的调用，改成定义处或 `eikonal.editor.api`。
5. 不改已有函数行为、不改 API 名字/参数；`make test` 的 API surface 基线只在
   必要（删/移导出确实改变稳定面）时更新，并记 CHANGELOG。

### 1.2 非目标

- 不重命名 BASE 里仍真正定义在那里的函数/宏。
- 不做“全仓一次性删 129 个导出”的大提交；按分类分片，每片可构建/可回退。
- 不把命令表设计符强行绑成变量（它们本来就是符号）。
- 不改 `eikonal.editor.api` 的稳定面语义（名字、参数、文档）。
- 不处理 GP1.1 之外的历史包（archive 里的旧 checkout 不管）。

---

## 2. 切片与做法

### GP2.0 审计探针（先做，低风险）

**拥有文件**：`dev/probes/check-package-bindings.lisp`（新增）；
`documentation/gui-packages.md`（只加一节“绑定审计”）。

- 加载 `eikonal.editor` + `eikonal.editor.api`（必要时加 math/eikon 的探针变体）；
- 对包 external symbols 做三态检查，输出 `@@@` 行与按分组打印的明细；
- 维护一份 **allowlist**：命令表设计符、CLIM 类型名、已知 `deftype` 等；
- 先跑出当前 BASE 129 / API 2 的基线，作为后续每片的 before/after。

判据：探针可重复输出基线数字；allowlist 里每条有一句理由；不改任何运行时行为。

### GP2.1 分类表（设计，半天）

**拥有文件**：本文件 §2.1 表；`documentation/gui-packages.md`。

把 129 个名字逐个标成：

- `:move`（定义在新家，BASE 删导出/改重导）
- `:alias`（BASE 保留名字，但 import 定义处的符号）
- `:designator`（命令表/类型名，allowlist）
- `:retired`（删）

每个名字给出：现定义处、消费方（`grep` 结果）、处理动作。分类表进本文件，
不另开文件。

判据：每个名字有动作；没有“待定”。

### GP2.2 实施切片（按消费方，不按字母）

建议按“谁导入它”分片，每片一批：

1. **BASE → API**：`code/api/editor/packages.lisp` 里仍从 BASE 导入的符号，
   逐个改到 `surface` / `platform` / `chat`；API external 扫描清零（设计符除外）。
2. **BASE → math/eikon**：兄弟仓的 `(:import-from #:eikonal.editor.base …)` 与
   `find-symbol "…" "EIKONAL.EDITOR.BASE"`，改指新家；同一提交里跑
   `eikonal.math/tests`、`eikonal.eikon/tests` 的相关子集。
3. **BASE → harness/ebib/clim**：同样扫描；没有消费方的名字直接进 `:retired`。
4. **BASE 自身**：删除/重导后，`EIKONAL.EDITOR.BASE` 的 external missing 只剩
   allowlist；`make test` / `make smoke` / `EIKONAL_RUN=0` 全绿。

**拥有文件**（每片只碰自己那片）：
`code/gui/clim-esa/base/packages.lisp`、`code/gui/clim-esa/{surface,platform,chat}-packages.lisp`、
`code/api/editor/packages.lisp`、`documentation/gui-packages.md`、
`documentation/project-index.sexp`（`make index` 重生成）、兄弟仓对应文件。

判据（每片）：
- `dev/probes/check-package-bindings.lisp` 的对应缺失数下降，不新增；
- `EIKONAL_RUN=0 ./run.sh`：`BUILD-OK`，own compile warnings 不增加；
- `make test` 383/0（改 API 面时 API surface 基线显式更新并记 CHANGELOG）；
- `make smoke` 22/0（碰窗口/包加载时）；
- 兄弟仓相关测试 0 失败。

### GP2.3 收尾

- 更新 `documentation/gui-packages.md` 的“包边界”与“导入方向”图；
- 在 `CHANGELOG.md` 写清删/移了哪些导出、为什么、消费方怎么改；
- 若 API surface 基线变更，按 `API_SURFACE_UPDATE=1` 重写并记录；
- 将本文件移进 `documentation/archive/`，更新 archive 索引与 README 队列。

---

## 3. 风险与回退

- **包名冲突**：把定义处的符号 import 进 BASE 需要先处理 BASE 里同名旧符号；
  不采用 `unintern` 的运行时 alias 方案（会让已编译调用方持有旧符号），
  采用“改导出表 + 改消费方导入”的静态方案。
- **编译顺序**：BASE 在 surface/platform 之前加载，别在 BASE 的 `defpackage`
  里 import 尚不存在的包/符号；重导放在各自 `*-packages.lisp` 的显式导出表。
- **稳定面**：API 名字不变；只改 import 来源。若某符号在 API 名字下确实需要
  删/改，单独切片、更新 `api-surface.sexp` 并记 CHANGELOG。
- **回退**：每片独立提交；回退只需恢复该片的包导出/导入文件，不涉及运行时数据。
- **跨仓**：math/eikon 的改动各自提交，先在 eikonal 侧完成重导，再改消费方。

## 4. 验证记录

（未开工。开工后每片在下面追加：日期、片名、before/after 缺失数、跑过的命令与数字。）

## 5. 结果

（未开工。）
