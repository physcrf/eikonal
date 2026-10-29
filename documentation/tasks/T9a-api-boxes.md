# T9a typesetting 文档、API v6 与盒协议（P7a）

> 任务号：T9a；阶段：P7a；依赖：T5a；估计：1–2 轮；波次：W4。
> 目标：把 typeset 的公共面定稿并升 API 版本；先做文档 + 盒协议 + 兼容适配，
> 分页/块盒子留在 T9b。

## 目标

1. `documentation/typesetting.md` 定稿：盒/线/流、度量、增量、查询、不变量、扩展点。
2. `eikonal.api` 暴露 `typeset-node` / 盒构造/访问器（只导出包需要的部分）。
3. `eikonal.api` 升 v6：`+runtime-api-version+`、`eikonal.api.asd` 依赖、
   包清单 `:api-version`、审计断言、文档同步。
4. `../eikonal.math` 至少一个真实盒适配器；`inline-object-metrics` 保留兼容。
5. `make packages` 回归六包。

## 前置条件

- T5a 合入：typeset 已用于只读 surface。
- 读过规划 §3.8（math 互操作）与 §6（API 兼容）。

## 你拥有的文件（独占，可改）

- `code/typesetting/`（只加盒协议适配所需）
- `documentation/typesetting.md`（新建）
- `documentation/extending.md`、`documentation/package-system.md`（API 文档）
- `code/api/packages.lisp`、`code/api/eikonal.api.asd`
- `code/package/manifest.lisp`（`+runtime-api-version+` 及说明）
- `dev/audits/check-package-runtime.lisp`（版本断言）
- `dev/audits/check-typesetting-parity.lisp`（盒协议用例）
- `../eikonal.math/`（盒适配器与 `eikonal-package.sexp` 的 `:api-version`）
- `../eikonal.image/`、`../eikonal.link/`（可选盒适配器/清单）

## 只读（不要改）

- `code/gui/`（T5a/T5b/T6 正在动；需要 surface 改动写进「阻塞」）
- `cluffer/`
- `documentation/status.md`、`tasks/`（集成者）

## 步骤

### 1. 文档

`typesetting.md`：数据结构图、metrics 契约、advances/样式键/缓存、增量脏区间、
查询复杂度与“不得度量”、`typeset-node` 契约（不得递归回 `layout-document`）、
math 的两种接入与取舍。

### 2. 盒协议

- 在 `eikonal.api` 导出 `typeset-node` 客户端入口与盒构造/访问器。
- `eikonal.api.asd` 加 `eikonal.typesetting` 依赖；确保不产生 ASDF 环。
- math 适配：TeX 盒 → `hbox`/`vbox`/`rule`/`text-box`，至少参与行内基线；
  `inline-object-metrics` 不变。
- image/link 先“报盒 + 可画”，不要求参与断行。

### 3. API v6

- `+runtime-api-version+` 5 → 6，补一行变更说明。
- `check-package-runtime` 的 `runtime-api-version 是 5` 改为 6，并加新符号断言。
- 使用新盒协议的包清单升 `:api-version 6`；不用的包可留 4/5。
- `package-system.md`/`extending.md` 的 API 版本与示例同步。
- 跑 `make packages`（六包 + 跨包审计）；归档安装若受影响也跑。

### 4. 测试

- 盒协议：至少 math 一个真实消费者；盒几何/基线快照。
- 兼容：未升级的 math/image/link 仍能加载（低版本 API 允许）。
- 查询不度量、paint 不度量的不变量测试。

## 验收

```sh
python3 tools/check-style.py --tracked
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-t9a make check

cd dev/audits && sbcl --non-interactive --load check-typesetting-parity.lisp
cd ../.. && EIKONAL_FASL_DIR=/tmp/eikonal-fasl-t9a make packages
```

退出条件：`typesetting.md` 完整；API 6 全链路一致；math 盒适配可用；六包测试与
`check-eikon-cross`/`check-auto-load` 通过。

## 交付物

- `typesetting.md`；
- API 6 与盒协议；
- math 适配器；
- 本文件「结果」（含兼容矩阵与门禁数字）。

## 已知坑

- 盒协议一旦导出就是 API；命名/语义保守，别漏内部缓存。
- `eikonal.api` 依赖 typesetting 后，所有包都会加载 typeset；确认启动/内存可接受。
- 不要顺便做分页/块盒子；那是 T9b。

## 结果（2026-10-30 完成）

- `documentation/typesetting.md` 定稿：盒/线/流、metrics、查询、增量、不变量、
  math 互操作与扩展点。
- `eikonal.api` 升 **v6**：
  - 依赖 `eikonal.typesetting`；
  - 导出 `typeset-node` / `typeset-document` / `typeset-context*` 与盒构造/访问器；
  - `+runtime-api-version+` 5 → 6，`check-package-runtime` 143 项通过并加新符号断言。
- `../eikonal.math`：
  - `formula-typeset-box` 把公式 TeX 盒转成 `eikonal.typesetting:box`；
  - 清单 `:api-version 6`；
  - `inline-object-metrics` / `draw-inline-object` 保持兼容。
- `../eikonal.link` 测试改用运行时 API 6；清单仍 5（未用新盒协议，允许低版本）。
- 兼容矩阵：核心 API 6；math 6；image 4；link 5；smex/eikon 未升级；低版本清单
  继续加载。
- 验证：
  - `make check` PASS；
  - `make audit` 78 个、0 失败；
  - `make packages` 六包 + 跨包审计全过（link 测试已改 API 6）；
  - `./dev/build-package-archive.sh` 六包归档安装全过；
  - `check-package-runtime` 143、math 65、link 33。

### 提交

- 核心 `8edece1`（API v6/盒协议）
- math `cbaeec9`（公式盒适配器/清单）
- link `df9cfa5`（测试 API 6）

### 留给 T9b

- 分页/块盒子、TeX 盒的细粒度 hbox/vbox/rule 树；image/link 盒适配器可选。
