# LR9 · 节点向量 splice 的分配优化（存储项第一片）

> 状态：completed（2026-11-30 开窗并完成）。
> 来源：LR2 遗留的存储复杂度项——每次插入/删除都 `subseq` 两次再
> `concatenate`，同一批字节分配两遍。

## 0. 目标

先做不改变数据结构的低风险优化：一次 `make-array` + 三段 `replace`；节点向量仍是
新对象，事务内容快照（LR2.3）继续成立。完整 chunked vector / rope 不在本窗。

## 1. 改动

- `code/document/simple-document.lisp`：新增 `%splice-node-vector`；
  `%simple-insert-at` / `%simple-delete-at` 改用它。
- `code/document/simple-document-edit.lisp`：`%simple-splice-at` 改用它。

## 2. 结果

基准（SBCL 2.6，200k 行、400k 节点，单次在 100000 行插入 `X`）：

| 指标 | 改前 | 改后 |
| --- | --- | --- |
| 构建 text-buffer | 45 ms | 39 ms |
| session-edit insert | 49 ms | 46 ms |
| undo | 4 ms | 4 ms |

`eikonal.document/tests` 25/25。

## 3. 结论与遗留

- 分配优化只拿回约 6%，说明 200k 行单次插入的 46 ms **不由 splice 分配主导**；
  在不知道热点之前做 chunked/rope 是盲改。
- 下一步应先 profile（`sb-sprof`）区分：行索引更新、注解映射、事务提交、GC。
- 完整存储重写仍是一个独立的多日窗口；本窗只交付这版低风险改动。
