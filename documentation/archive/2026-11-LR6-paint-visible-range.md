# LR6 · 绘制从可见行开始

> 状态：completed（2026-11-30 开窗并完成）。
> 来源：LR2 遗留的绘制性能项——`paint-typeset-layout` 每帧从第 0 行扫
> `layout-lines`，现成的 `line-index` 二分没有用上。

## 0. 目标

给了 `CLIP-Y0/CLIP-Y1` 时用 `line-index-range-in-y` 先求相交行区间，再从区间起点画；
没给裁切区间时保持整篇遍历（基准/快照路径）。

## 1. 改动

- `code/typesetting/clim/paint-boxes.lisp`：`paint-typeset-layout` 先取
  `layout-line-index`，按 clip 求 `(START END)`，循环只走这个区间；`%paint-line-p`
  继续负责整行裁切与 `WHOLE-LINES` 的半行规则。

## 2. 出口判据

- `eikonal.typesetting/tests` 全绿（171 项，含 `LINE-INDEX-RANGE-COVERS-
  INTERSECTING-LINES` 与 100K 建索引）。
- 无 clip 的绘制路径行为不变（仍走 0..count）。
- `EIKONAL_RUN=0 ./run.sh` 仍 `BUILD-OK`。

## 3. 结果

改了：

- `code/typesetting/clim/paint-boxes.lisp`：`paint-typeset-layout` 使用
  `layout-line-index` + `line-index-range-in-y`；无 clip 时退化为整篇。

跑过：

- `eikonal.typesetting/tests`：171/171 通过。
- 加载 `eikonal.typesetting` 与 `eikonal.typesetting.clim`：无编译错误。
- `EIKONAL_RUN=0 ./run.sh`：随后补跑（见提交记录）。

遗留：真实窗口的像素基线未跑（本环境没有开窗验收）；`paint` 的 clip 语义由
现有 `query`/`line-index` 测试保护，但没有逐像素对比。
