# LR11 · 投影文档不再写没人读的 annotation 槽

> 状态：completed（2026-11-30 开窗并完成）。
> 来源：LR2 遗留的“annotations 两副形状”——text-buffer 的 annotations 由
> decorations 现算，但 `map-document-annotations` 仍写 `%annotations` 槽，
> 留下一个没人读的旧列表。

## 0. 目标

新增 `document-annotations-projection-p`：默认 NIL；text-buffer 为 T。
`map-document-annotations` 只对非投影文档写槽；投影文档的 decorations 由自己的
编辑路径平移。

## 1. 改动

- `code/document/simple-document.lisp`：新增 generic + `map-document-annotations`
  守卫。
- `code/buffer/storage/text-buffer-decorations.lisp`：text-buffer 的 projection
  method 返回 T。
- `code/document/packages.lisp`：导出 generic。

## 2. 出口判据

- text-buffer 插入后 `%ANNOTATIONS` 槽仍是 NIL，decorations 不受影响。
- simple-document 的注解映射行为不变（document 测试 25/25）。
- `EIKONAL_RUN=0 ./run.sh` 仍 `BUILD-OK`。

## 3. 结果

改了：上面三个文件 + 文档。

跑过：

- REPL：text-buffer 插入 `"aYbc"` 后 `%ANNOTATIONS` = NIL、decorations = 0。
- `eikonal.document/tests`：25/25。
- `EIKONAL_RUN=0 ./run.sh`：见提交记录。

遗留：text-buffer 的 decorations → annotations 仍在读侧每次现算；如果将来 profiling
显示它是热点，再给它加缓存。
