# LR12 · 行索引：编辑路径更新后不再被外层 :after 清掉

> 状态：completed（2026-11-30 开窗并完成）。
> 来源：LR9 的 200k 行 profile——`%COMPUTE-LINE-STARTS` 占 79%；
> `%REPLACE-LINE-RANGE` 已经增量更新了 line-starts，但外层 `DOCUMENT-INSERT`
> 的 `:AFTER` 在 `%INSERT-TEXT` 返回后又把它清空，下一次 `line-column` 只能重扫
> 全部节点。

## 0. 目标

让“编辑路径已经更新过行索引”这件事能被外层 `:AFTER` 看见：本次编辑不再失效，
直接写路径（没有更新索引的）仍然照旧失效。

## 1. 改动

- `code/buffer/storage/text-document.lisp`：`text-document` 新增
  `%line-index-fresh-p` 槽；`%invalidate-line-index` 同时清掉它。
- `code/buffer/storage/text-document-edit.lisp`：`%update-line-starts` 成功后置 T；
  `DOCUMENT-INSERT/-DELETE/-REPLACE` 加 `:BEFORE` 清 T，`:AFTER` 见到 T 就消费掉
  （不再失效），否则走原来的失效路径。UNDO/REDO/ROLLBACK 的 `:AFTER` 不变。

## 2. 基准（200k 行、400k 节点，同一位置连续插入 20 次）

| 指标 | 改前 | 改后 |
| --- | --- | --- |
| 20 次插入总耗时 | 422 ms | 78 ms |
| 平均每次 | 21.1 ms | 3.9 ms |

## 3. 出口判据

- 带换行的插入后 line count / line-column roundtrip 正确；undo/redo 回到正确行数。
- `eikonal.document/tests` 25/25。
- `EIKONAL_RUN=0 ./run.sh` 仍 `BUILD-OK`。

## 4. 结果

改了上述两个文件 + 文档。

跑过：

- 200k 行基准：20 次插入 422→78 ms（avg 21.1→3.9 ms）。
- 小文本：`"a\nb\nc"` 插入 `"X\nY"` 后 4 行、四个 (line,column) roundtrip 正确；
  undo 回 3 行、redo 回 4 行。
- `eikonal.document/tests` 25/25。
- `EIKONAL_RUN=0 ./run.sh`：见提交记录。

遗留：新增文本写路径如果绕过 `%UPDATE-LINE-STARTS`，仍必须靠 `:AFTER` 失效；
这个约定已写在 `%LINE-STARTS` 的 docstring 里。完整 chunked/rope 仍不做，因为
本次 profile 的主热点已经被拿掉。
