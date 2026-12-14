# 2026-12-13 编辑区快速移动光标卡顿

- 状态：instrumenting（L1 探针 + 数字；活窗 L3 未验收，按 bugs/README 证据门不能记 fixed）
- 用户报告：「先不说 bug，至少编辑面板光标快速移动的时候卡顿严重。」
- 目标运行态：编辑区（文档窗格），按住方向键快速移动；文档越长越明显
- 目标身份：`editor {op:"state"}` 的编辑窗格 caret + 按键延迟

## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | 光标局域重绘本身慢 | 4000 节点文档上直接 `DOCUMENT-SURFACE-MOVE-CARET`，断开状态条成本 | **排除**：局部重绘 p50 ~3–6ms | — |
| 2 | 状态条每个光标移动都做整篇深比较 | 读 `DOCUMENT-SURFACE-CARET-MOVED` → `REFRESH-EDITOR-INFO-PANE` → `EDITOR-STATUS-SEGMENTS` → `BUFFER-MODIFIED-P`；`SB-SPROF` 400 步采样 | **成立**：`DOCUMENT-FORM-EQUAL` 占总时间 59%；4006 节点文档 `BUFFER-MODIFIED-P` 13.7ms/次 | 见修法 |
| 3 | 只是 GC/字体缓存尖峰 | 看单步分布 | **部分**：有偶发 100ms 尖峰，但 p50 随文档线性增长 | 修掉每键分配后再看 |
| 4 | 下行比左右更慢，另有 O(n) 路径 | 分别测 RIGHT/DOWN；20k 节点 profile | **成立（已修）**：`BLOCK-FOLD-RANGES` 即使没有折叠也 coerce 整篇顶层节点，20k 节点 0.47ms/次、profile 占 35%；无折叠提前返回后 0 | 见修法 2 |

## 现场

- 4000 行文本 buffer（`TEXT-BUFFER`，`document-revision` 1）：
  - 旧 `BUFFER-MODIFIED-P`：**19.8ms/次**；
  - 旧光标移动：RIGHT p50 **13ms** / p95 22ms；
  - 换成 O(1) 指纹后：RIGHT p50 **6ms** / p95 11ms。
- 20006 节点（10000 段）`.eikon` buffer：
  - 修前（只修 modified）：RIGHT p50 **13–15ms**、DOWN **34ms**；profile 里
    `BLOCK-FOLD-RANGES` 占 **35.4%**；
  - `BLOCK-FOLD-RANGES` 空折叠 1000 次 **472ms**（0.47ms/次）；
  - 修后：1000 次 **0ms**，RIGHT p50 **6–8ms**、UP **10ms**、DOWN **23ms**。
- 4006 节点 `.eikon` buffer：
  - 旧 `BUFFER-MODIFIED-P`：**13.7ms/次**；修后 **0.000ms/次**；
  - RIGHT 中后段 p50 **11ms → 5ms**；UP p50 **12ms → 6ms**；
  - DOWN p50 **25ms → 19ms**（渲染/折叠扫描为主，见假设 4）。
- 旧探针：`check-buffer-modified` 在旧代码上 2 项失败，其中 200 次询问
  **1549ms**（阈值 100ms）；修后 0ms、11/0。
- 真实 `.txt` 打开（离屏全 frame）：load 后 modified NIL（撤销栈顶是 1-edit 的 load
  事务），插入后 T，撤销回 NIL——保存点/撤销语义与旧深比较一致。
- 机制：`BUFFER-MODIFIED-P` 的文档注释写「一个回合问一次」，但状态条的
  `EDITOR-STATUS-SEGMENTS` 每次重画都问；`DOCUMENT-SURFACE-CARET-MOVED` 又让
  状态条在每个方向键后强制重画一次。于是每键构造整份 `DOCUMENT-FORM` 并深比较，
  成本随文档节点数线性增长。

## 结论

- 根因：**改动标记的实现是 O(文档大小)**，却被放在每键的 UI 重画路径上。
- 改法 1：保存时在 `BUFFER-PROPERTIES` 记 O(1) 指纹（revision、change-generation、
  撤销栈顶事务/编辑数、对象编辑 epoch）；`BUFFER-MODIFIED-P` 先用指纹判断，
  撤销回保存点算未改（与 `TREE-DOCUMENT-MODIFIED-P` 同一套）。没有指纹的旧对象
  （热装载）仍退回整份 `DOCUMENT-FORM` 深比较，语义不变。
- 改法 2：`BLOCK-FOLD-RANGES` 在没有折叠 key 时直接返回空，不再
  `(%TOP-LEVEL-NODES document)` 复制整篇；有折叠时逻辑不变。
- 探针：
  [`check-buffer-modified.lisp`](../../../dev/probes/check-buffer-modified.lisp)
  （保存/编辑/撤销回保存点/重做/整块替换 + 200 次成本上限）、
  [`check-block-fold-cost.lisp`](../../../dev/probes/check-block-fold-cost.lisp)
  （20k 节点空折叠 1000 次 <100ms；有折叠仍返回区间）。
- 未做：活窗 L3 人工验收；DOWN 的剩余成本以渲染为主（20k 节点 p50 23ms）。
