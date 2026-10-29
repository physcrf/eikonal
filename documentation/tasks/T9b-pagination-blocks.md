# T9b 分页/打印与块盒子（P7b）

> 任务号：T9b；阶段：P7b；依赖：T9a；估计：2–3 轮；波次：W5。
> 目标：在盒协议之上做分页/打印与块级盒子；可选做两端对齐/连字符/CJK 间距。

## 目标（按优先级，不要一次全做）

1. **分页/打印**：`layout` 支持固定页高分页查询；与 `../eikonal.pdf/` 对接一个
   最小 `.eikon` 页面 → PDF 示例。
2. **块盒子**：表格、引用、代码块、列表的盒模型与间距（先只读渲染）。
3. **可选**：两端对齐、连字符、CJK 间距、样式/度量缓存调优。

## 前置条件

- T9a 合入：`typesetting.md`、API v6、盒协议与 math 适配器可用。
- `../eikonal.pdf/` 可构建；`make packages` 当前全绿。

## 你拥有的文件（独占，可改）

- `code/typesetting/`（分页/块盒）
- `documentation/typesetting.md`（追加分页/块盒章节）
- `dev/bench/typeset-bench.lisp`（扩展）
- `dev/audits/check-typesetting-pages.lisp`（新建）
- `../eikonal.pdf/`（只加最小导出/测试；不改既有查看器语义）
- `../eikonal.pdf/eikonal-package.sexp`（若新增系统/API）

## 只读（不要改）

- `code/gui/`（T6 正在动；surface 需要改动写进「阻塞」）
- `documentation/` 其他文件（集成者）
- `cluffer/`

## 步骤

### 1. 分页

- `layout` 增加 `paginate` / 页边界查询：给定页高，返回每页的行/块范围。
- 不改编辑器滚动语义；分页是额外查询。
- 与 pdf 的最小示例：读 `.eikon`，排页，导出 PDF；缺字体/后端时占位并报诊断。

### 2. 块盒子

- 表格：单元格盒 + 列宽（先只读，固定/内容宽两种策略）。
- 引用：缩进/边线；代码块：背景/等宽；列表：项目符号/编号 + 悬挂缩进。
- 先不接结构编辑命令；表格语义仍由 eikonal.eikon 负责。

### 3. 可选优化

- 两端对齐、连字符、CJK 间距；每项单独提交，带快照与 bench。

### 4. 测试

- `check-typesetting-pages`：页边界、跨页行、空页、块不拆（或可拆策略）。
- 块盒快照：表格/引用/代码/列表各一份。
- pdf 示例脚本可重复运行；缺后端时明确失败/占位。

## 验收

```sh
python3 tools/check-style.py --tracked
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-t9b make check

cd dev/audits && sbcl --non-interactive --load check-typesetting-pages.lisp
cd ../.. && EIKONAL_FASL_DIR=/tmp/eikonal-fasl-t9b make packages
```

退出条件：分页查询与 pdf 示例可跑；块盒子有快照；六包测试通过；`make audit` 由
集成者跑。

## 交付物

- 分页/打印 API 与 pdf 示例；
- 块盒子与快照；
- 可选优化（若有）；
- 本文件「结果」。

## 已知坑

- 表格/引用/代码块会牵动 `eikonal.eikon` 的格式；本任务先只读渲染，不改格式。
- 不要一次补齐所有排版能力；先文档 + 分页 + 一种块盒。
- T6 同时改 GUI；需要改 surface 时写「阻塞」。

## 结果（2026-10-30 完成）

### 已完成

- `paginate` / `page` / `layout-page-at-line` / `layout-page-at-y`：
  - 按行高切页，行不拆，超高行独占一页；
  - 空文档一页空页；
  - 不改变滚动语义。
- `block-box`（include `vbox`）带 `block-kind` / `padding`；块节点默认返回
  `block-box`，现有 vbox 兼容。
- API v6 追加导出分页与 block-box 符号。
- 新审计 `check-typesetting-pages`（9 项）、`check-typesetting-blocks`（7 项），
  登记进 `--full`。
- 全量审计 80 个、0 失败（一次 full-suite 的 `check-document-surface` CLIM 字体
  unbound-slot 属环境抖动，单独/重跑通过）。
- `make packages` 六包 + 跨包审计全过。

### PDF 示例

- `../eikonal.pdf` 新增 `write-text-pdf`：document → 固定度量 typeset → 分页 →
  Helvetica 文本 PDF；返回页数。
- `tests/check-pdf-write.lisp`：3 项、0 失败；生成的 PDF 通过 `pdfinfo` 校验。
- 示例不解析 `.eikon`，格式由 `eikonal.eikon` 提供；这是刻意的最小导出边界。

### 块盒

- quote/code/list 有默认缩进/间距/背景标记与快照；
- 表格列宽按内容测量（`block-box-columns`）；单元格盒/表格绘制仍未做，记入
  post-T9 backlog。
- 两端对齐/连字符/CJK 间距未做。

### 提交

- `b7aa05c` 分页/block-box；`c1ce3ae` quote/code/list 样式；
  `7cdf5f9` 表格列宽；`5ec5331` 列宽审计；`31f8765` T9b 完成；
- PDF：`eikonal.pdf` `a84c838`；文档随本次提交。
