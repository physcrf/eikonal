# T9 能力上探与盒子协议（P7）

> 任务号：T9；阶段：P7；依赖：T5；估计：2–3 轮；波次：W4（与 T6 并行）。
> 设计来源：[document-first-plan.md](../document-first-plan.md) §4 P7 / §3.8。
> 目标：把 typeset 从"够用的编辑器排版"推进到"可复用的排版子系统"，并给包一个
> 稳定的盒协议入口。

## 目标（按优先级挑，不要一次全做）

1. **`documentation/typesetting.md` 定稿**：盒模型、度量协议、查询、不变量、
   扩展点、性能边界。
2. **盒协议**：`eikonal.api` 暴露 `typeset-node` / 盒构造，让 math / image / link
   以盒参与行内排版（公式仍可直接用 `inline-object-metrics`，盒协议是升级路径）。
3. **分页/打印**：`layout` 支持固定页高分页，供 `eikonal.pdf` 使用。
4. **块盒子**：表格、引用、代码块、列表的盒模型与间距（先做只读渲染）。
5. **可选**：两端对齐、连字符、CJK 间距、样式/度量缓存调优。

## 前置条件

- T5 已合入；`eikonal.typesetting` 已被 surface 使用；T6 可能同时在跑（文件不重叠）。
- 读过规划 §3（子系统）与 §3.8（math 互操作）。

## 你拥有的文件（独占，可改）

- `code/typesetting/`（扩展）
- `documentation/typesetting.md`（新建）
- `code/api/packages.lisp`（新导出）
- `../eikonal.math/`（盒适配器；可选）
- `../eikonal.image/`、`../eikonal.link/`（盒适配器；可选）
- `dev/bench/typeset-bench.lisp`（扩展）

## 只读（不要改）

- `code/gui/`（T6 正在动主界面；surface 的接线问题写进结果）
- `documentation/` 其他文件（集成者）
- `cluffer/`

## 步骤

### 1. 文档

`documentation/typesetting.md`：从 `document-first-plan.md` §3 抽出定稿的 API 与
不变量，补：

- 盒/线/流的数据结构图；
- 度量后端的实现要求（advances、样式键、缓存）；
- 增量语义（脏区间、缓存键、失效）；
- 查询的复杂度与"不得度量"约束；
- 扩展点：`typeset-node` 的契约（返回盒、不得递归回 `layout-document`）；
- 与 math 的两种接入（`inline-object-metrics` 与盒协议）及取舍。

### 2. 盒协议

- 在 `eikonal.api` 导出 `typeset-node` 的客户端入口与盒构造/访问器（只导出包需要
  的部分，不要漏内部缓存）。
- `../eikonal.math` 提供适配器：TeX 盒 → `hbox`/`vbox`/`rule`/`text-box`，至少
  能作为行内对象参与基线对齐；保持 `inline-object-metrics` 不变（兼容）。
- image/link 同理：先做到"报盒 + 可画"，不要求参与断行。

### 3. 分页/打印

- `layout` 增加分页边界查询（或 `paginate` 函数）：给定页高，返回每页的行/块范围。
- 与 `eikonal.pdf` 对接一个最小示例（把 `.eikon` 页面排出页并导出）。
- 不要改编辑器的滚动语义；分页是额外查询。

### 4. 块盒子

先做只读：表格（单元格盒 + 列宽）、引用（缩进/边线）、代码块（背景/等宽）、列表
（项目符号/编号 + 悬挂缩进）。先不接结构编辑命令。

### 5. 验收与基准

```sh
python3 tools/check-style.py --tracked
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-t9 make check

cd dev/audits && sbcl --non-interactive --load check-typesetting-parity.lisp
sbcl --non-interactive --load ../../dev/bench/typeset-bench.lisp

# 包（若改了 ../eikonal.*）
cd ../../.. && EIKONAL_FASL_DIR=/tmp/eikonal-fasl-t9 make packages
```

退出条件：`typesetting.md` 完整；盒协议有至少一个真实消费者（math 或 image）；
分页/打印示例可跑；块盒子有快照；`make audit` 全绿（集成者跑）。

## 交付物

- `typesetting.md`；
- 盒协议与至少一个包适配器；
- 分页/打印示例与块盒子；
- 本文件「结果」。

## 已知坑

- 不要把 T9 做成"一次把所有排版能力补齐"；先文档 + 盒协议 + 分页，其余按需。
- 盒协议一旦导出就是 API，命名与语义要保守；`inline-object-metrics` 保留兼容。
- 表格/引用/代码块会牵动 `eikonal.eikon` 的格式；本任务先只读渲染，不改格式。
- T6 同时改 GUI；需要改 surface 时不要直接动，写进结果的「阻塞」。

## 结果

> 完成后由本窗口填写：新增 API、适配器、分页/块盒子的范围、测试与基准、遗留。
