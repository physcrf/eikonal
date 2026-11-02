# DM1：document 模型边界 bug

> 状态：fixed / 已修；2026-11-02。范围：`code/document/`、`code/base/document-adapter.lisp`、
> `code/base/tree-document.lisp`。和当前 GUI WIP 无关，可以独立修。
>
> 下面 5 条都已处理；回归用例扩在 `check-document-model` 第 9 节。结果见 §9。

## 0. 结论

核心协议、事务、undo 主路径是稳的；问题集中在**空操作、空 text-run、零长度
annotation** 三个边界。按优先级修 1 → 3，再决定 4，最后清理 5。

| # | 问题 | 严重度 | 类型 |
| --- | --- | --- | --- |
| 1 | 空编辑污染 undo / 清掉 redo | 中 | 行为 bug |
| 2 | tree document 保留空 text-run | 中 | 不变量 bug |
| 3 | 零长度 annotation 插入后 start > end | 低–中 | 边界 bug |
| 4 | annotation add/clear 在事务外不通知、不可撤销 | 低 | API 一致性 |
| 5 | `buffer-document-edit` 是未接线的死路径 | 清理 | 死代码 |

## 1. 空编辑污染 undo / 清掉 redo

### 现象

**simple-document**：空 insert、空 delete、空 replace 都会记一条无效果的撤销条目。

```lisp
;; 文档 "ab"
(document-delete doc (range (pos 0 0) (pos 0 0)))
(document-undoable-p doc)   ; => T
(document-undo doc)         ; 文本没变，但历史被消耗
```

**buffer**：空 insert / 空 delete 会把 redo 栈清掉。

```lisp
;; 先做一次编辑，再 undo，此时 redoable = T
(document-insert buffer (pos 0 0) '())
(document-redoable-p buffer) ; => NIL，redo 被无故清掉
```

空 delete 同样。

### 位置

- [simple-document.lisp:198](../../code/document/simple-document.lisp#L198)
  `document-insert`：先 `with-document-edit`，再 normalize；空表也 `document-note-edit`。
- [simple-document.lisp:219](../../code/document/simple-document.lisp#L219)
  `document-delete`：`start-index == end-index` 也记 `:delete`。
- [simple-document.lisp:237](../../code/document/simple-document.lisp#L237)
  `document-replace`：空区间 + 空 nodes 也记 `:replace`。
- [document-adapter.lisp:277](../../code/base/document-adapter.lisp#L277)
  `insert-nodes-at-cursor`：`%note-new-document-edit` 在 `items` 空判断之前调用。
- [document-adapter.lisp:336](../../code/base/document-adapter.lisp#L336)
  `%delete-buffer-locations`：`%note-new-document-edit` 在空区间判断之前调用。

### 修法

1. simple-document：先做边界检查、normalize，再判断是否真的有空化/空区间；
   空操作直接返回位置，不进入 `with-document-edit`、不 `document-note-edit`。
2. buffer：把 `%note-new-document-edit` 移到“确认 items 非空 / 区间非空”之后，
   再清 redo。
3. `document-replace` 只有“删除非空或插入非空”才算编辑。
4. 回归测试：空 insert/delete/replace 后 undo/redo 栈深度、revision、listener 调用次数
   都不变。

## 2. tree document 保留空 text-run

### 现象

`make-simple-document` 会 normalize 掉空 run，`make-tree-document` 不会：

```lisp
(make-tree-document :nodes (list (make-text-run "")))
;; => node-count = 1, plain-text = ""
```

空 run 没有内部缝隙，违反“每个 position 都是 gap”的节点不变量；后续
`document-position` / slice / 布局都可能在这个空节点上出现不该有的 index。

### 位置

- [tree-document.lisp:148](../../code/base/tree-document.lisp#L148)
  `make-tree-document` 直接 `(coerce nodes 'vector)`。

### 修法

- 让 `make-tree-document` 复用 `make-simple-document` 的 normalize 逻辑；
- 或抽一个公共 `normalize-document-nodes`，两处都调用；
- 回归测试：空 run、空 run + 正常 run、空 run + line-break 三种输入，节点数都等于
  normalize 后的数量。

## 3. 零长度 annotation 插入后 start > end

### 现象

buffer 的 `document-add-annotation` 拒绝空 span，但 simple-document 接受；
`map-annotation-after-insertion` 又不对结果做 `start < end` 检查：

```lisp
;; 文档 "ab"，annotation 在 (1,0)..(1,0)，在 (1,0) 插入 "X"
;; 结果：start = 2:0, end = 1:0   ← 反了
```

这条 annotation 后续会被 `annotation-empty-p` 当成空，但 start/end 已经反了；
`trim-annotation` / 布局如果直接读坐标会拿到非法区间。

### 位置

- [annotation.lisp:68](../../code/document/annotation.lisp#L68)
  `map-annotation-after-insertion` 无条件 `make-annotation`。
- [simple-document.lisp:106](../../code/document/simple-document.lisp#L106)
  `document-add-annotation` 不校验 span 非空。

### 修法

二选一，但必须统一：

1. **推荐**：`document-add-annotation` 统一拒绝零长度 span（buffer 已经这样做）；
2. 或允许零长度 marker，但 `map-annotation-after-insertion` 在结果不满足
   `position< start end` 时返回 NIL，不要存反向区间。

回归测试：零长度 annotation 在 start/end/内部三个插入点各测一次；结果要么被拒绝，
要么不产生 start ≥ end 的 annotation。

## 4. annotation add/clear 在事务外不通知、不可撤销

### 现象

`simple-document` 的 `document-add-annotation` / `document-clear-annotations` 只改
annotation 列表，不 bump revision、不通知 listener、不自动开事务。直接调用后：

```lisp
(document-add-annotation doc annotation)
(document-undoable-p doc) ; => NIL
```

buffer 版本写 decoration，会触发 decoration serial，但不会通知 document listener；
和 `document-insert/delete/replace` 的“自动事务”不一致。

### 位置

- [simple-document.lisp:106](../../code/document/simple-document.lisp#L106)
- [simple-document.lisp:110](../../code/document/simple-document.lisp#L110)
- [document-adapter.lisp:141](../../code/base/document-adapter.lisp#L141)

### 修法

二选一：

1. 和节点写一致：两条方法都加 `with-document-edit`，事务提交时做变更检测/通知；
2. 明确写成“annotation 写必须由调用方包事务”，在协议文档和两个方法 docstring 里
   写清楚，并补一条审计保证所有命令层调用都在事务里。

目前命令层没有直接调用这两条（只有测试直接调用），所以影响低；但 goal A 的“单一
编辑契约”最好统一成第 1 种。

## 5. `buffer-document-edit` 是未接线的死路径

### 现象

`document-adapter.lisp` 定义了 `buffer-document-edit` 结构、`apply-document-edit-
backward/forward`，但全仓库没有 `make-buffer-document-edit` 的调用。buffer 现在的
undo 只靠 `primitive-edit` + annotation 快照；这段节点级编辑路径是死的。

### 位置

- [document-adapter.lisp:242](../../code/base/document-adapter.lisp#L242) 结构定义
- [document-adapter.lisp:480](../../code/base/document-adapter.lisp#L480) backward
- [document-adapter.lisp:519](../../code/base/document-adapter.lisp#L519) forward

### 处理

二选一：

1. 删掉这段（约 100 行），减少“有两套记录”的误读；
2. 如果它是给未来显式事务 API 留的，补一个构造点和测试，否则不要留半条路径。

## 6. 现有测试为什么没抓到

已跑过、全绿：

- `check-document-model`
- `check-document-transaction`
- `check-annotation-authority`
- `check-tree-annotations`
- `check-document-projection`
- `check-session-undo`
- `check-undo`

但：

- `check-document-model` 有“空 insert 是合法空操作”，只断言节点数，不检查 undo/redo；
- 空 delete / 空 replace / buffer 空操作都没有断言；
- tree 的空 run、零长度 annotation、事务外 annotation 都没有覆盖；
- `buffer-document-edit` 没有构造点，自然没有测试。

## 7. 建议顺序与验收

| 顺序 | 工作 | 验收 |
| --- | --- | --- |
| 1 | 修空编辑的 undo/redo 污染 | 空操作后 undo/redo 栈深度、revision、listener 次数不变 |
| 2 | tree normalize | 空 run 不再进入节点表 |
| 3 | 统一零长度 annotation | 不再出现 start ≥ end 的 annotation |
| 4 | 决定 annotation 自动事务 | 直接 add/clear 后 revision/listener/undo 行为有明确断言 |
| 5 | 删或接线 `buffer-document-edit` | 无死代码，或有一条真正走到的测试 |

全部完成后跑：

```sh
make check
./dev/check-all.sh --full
```

并补一个 `check-document-boundary`（或扩展现有 `check-document-model`），把 1–3 的
回归用例固定下来。

## 8. 备注

- 这些探针是临时脚本（`/tmp/probe-doc.lisp`、`/tmp/probe-buffer.lisp`），没有入库；
- 上面是修复前的记录；修复与验证见 §9；
- 第 1–3 条和当前 GUI WIP 无关，可以优先做。

## 9. 结果（2026-11-02）

### 改了什么

| # | 文件 | 处理 |
| --- | --- | --- |
| 1 | `code/document/simple-document.lisp` | 空 insert / delete / replace 先做边界检查与 normalize，确认是空操作就直接返回位置，不进入 `with-document-edit`；buffer 的 `%note-new-document-edit` 移到确认 items / 区间非空之后；别的 document 事务开着时的派生路径先比较 revision，空操作不通知、不动 undo-open |
| 2 | `code/document/simple-document.lisp`、`code/base/tree-document.lisp`、`code/base/document-adapter.lisp` | 抽出公共 `normalize-document-nodes`；`make-simple-document` / `make-tree-document` / buffer 三处共用；`SIMPLE-DOCUMENT` 的构造器（`initialize-instance :after`）强制同一不变量，子类直接 `MAKE-INSTANCE` 也生效 |
| 3 | `code/document/annotation.lisp`、`code/document/simple-document.lisp` | `document-add-annotation` 统一拒绝零长度 span；`map-annotation-after-insertion` 在结果不满足 `start < end` 时返回 NIL，不再产生反向区间 |
| 4 | `code/document/simple-document.lisp`、`code/base/document-adapter.lisp` | `document-add-annotation` / `document-clear-annotations` 自己开事务：通知一次、进 undo/redo；simple 的 revision 前进，buffer 的 annotation 不改内容 revision；清空空 annotation 是空操作 |
| 5 | `code/base/document-adapter.lisp` | 删掉 `buffer-document-edit` 结构、`make-buffer-document-edit` 与 `apply-document-edit-*`（约 100 行）；`apply-buffer-edit-backward/forward` 只认 `primitive-edit` 与 `document-object-edit`，未知编辑直接报错 |

另有文档更新：`documentation/document-model.md` §2.6/§2.7 记录零长度拒绝、annotation 自动事务和空编辑语义。`documentation/status.md` 与 `dev/audits/README.md` 的审计计数也补到当前实际；并行窗口还在新增 `check-image-animation-*`，这些数字会再变。

### 回归测试

`dev/audits/check-document-model.lisp` 新增第 9 节，把 1–3 的边界和 4 的 annotation 事务固定下来：
空 insert/delete/replace 后 undo/redo 栈深度、revision、listener 次数不变；tree 空 run（含直接
`MAKE-INSTANCE`）；零长度 annotation 在 start/内部/end 三点被拒绝；直接 add/clear 的通知、
revision、undo/redo。检查数从 179 增到 222。

`check-document-transaction` 的“出错回滚”用例改为从干净历史与 setup 后的 revision 基线开始，
因为直接 add annotation 现在本身就是一个事务。

### 跑过的命令

- `sbcl --non-interactive --load check-document-model.lisp` → 222 项，失败 0，`DOCUMENT-OK`
- `sbcl --non-interactive --load check-document-transaction.lisp` → 52 项，失败 0，`DOCUMENT-TRANSACTION-OK`
- `check-annotation-authority` → 13/0；`check-tree-annotations` → 22/0；
  `check-document-projection` → 18/0；`check-session-undo` → 14/0；`check-undo` → 47/0；
  `check-document-write-paths` → 12/0；`check-document-format-retire` → 2/0
- `asdf:test-system "eikonal.typesetting"` → 92/92
- `./dev/check-all.sh` → `CHECK-ALL-OK`（结构 + 文档事实 + editor build）
- `./dev/check-all.sh --full` → 跑到结尾；`AUDIT-FAILURES: self-hosting(exit)
  chat-icons(exit) runtime-registry(exit) package-runtime(exit)`。这些都与 DM1 无关：
  `self-hosting` 的嵌套 `make check` 这次给 2：并行窗口在 full 运行途中新增了
  `check-image-animation-*` 审计，审计计数暂时过期，`make check` 在文档事实检查处失败；`chat-icons` 是鲸鱼动画帧的像素断言；`runtime-registry` 在加载 `eikonal.package`
  时被并行包 WIP 打断；`package-runtime` 失败于并行窗口的 `eikonal.image` 正在被重复声明
  （日志里有“运行时包 image 已经…声明过，现在又被 image.lisp 覆盖”）。所有 document /
  annotation / undo / tree / typesetting / 窗口审计都通过。
  第一次 full gate 复跑曾被并行窗口的 `document-surface.lisp` 括号错误挡住，那是临时状态，
  之后已恢复。

### 遗留

- `full` 里 `self-hosting` / `chat-icons` / `runtime-registry` / `package-runtime` 的失败
  属于并行的 image / chat 外观 / 门禁 WIP，需要各自窗口收口；不是 DM1 的代码路径。
- annotation 级历史仍按 `undo.lisp` 的既有约定走事务快照，没有做逐条 annotation 的撤销
  （原计划 Phase 4 后续，不在 DM1 范围）。
