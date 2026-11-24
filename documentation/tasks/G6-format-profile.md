# G6 · 格式 profile 与 source/document 双模式

> 状态：in-progress（2026-11-25 开窗，GB1 已归档）。
> 来源：[editing-roadmap.md](../editing-roadmap.md) §G6；`.md` 的字节保真不再由
> document 承担，改由 source 模式承担，document 模式以模型为真相、规范写回。
> 规则：一次只改本窗口拥有的文件；先有替代品（G6a/G6b/G6c）再拆 raw span（G6d）。

## 1. 出口判据

1. `.md` 的字节保真不再由 document 承担：raw span 机制删除，serialize 只做规范输出。
2. 任意 md 语料 parse→serialize→parse 的 `DOCUMENT-SHAPE` 相等；serialize 是固定点。
3. 未知构造零静默丢失（保留为 `:unknown` 或拒绝并报告）。
4. source/document 可显式切换；非规范文件默认 source，canonical 文件直接 document。
5. document 模式里命令、粘贴、agent 都造不出不可表达节点，失败有诊断。
6. 文档不再承诺 `.md` 字节保真；`.eikon` 的耐久性靠格式版本 + 迁移。

## 2. 分片

| 片 | 动作 | 出口 |
| --- | --- | --- |
| G6a | 影子规范 writer：整文档 canonical 序列化入口 + 全仓语料 diff 分类，不切换写路径 | diff 逐条归类「预期归一化 / writer bug」；语义变化为零 |
| G6b | `check-markdown-canonical`：shape 往返 + 固定点 + fuzz；替换字节断言 | 语料 + fuzz 绿；`check-markdown-rewrite` / `check-markdown-spans` 退役 |
| G6c | `:unknown` 块 + profile 表 + 三层执行 | 未知构造零静默丢失；document 模式造不出不可表达节点 |
| G6d | 切换写路径，删 raw span 机制 | 构建绿；结构编辑命令全过；tree.lisp 明显变短 |
| G6e | 双模式落地：`source-mode` / `document-mode` / `profile`，转换命令 + canonical 检测 | 非规范 `.md` 默认 source；canonical `.md` 直接 document |
| G6f | 一次性归一化 + 文档收口 + 跨仓版本 | 文档不再承诺 md 字节保真 |

## 3. 现状（2026-11-25）

- `eikonal.markdown/tree.lisp` 1401 行；`markdown.lisp` 1050 行。
- 已有 `:markdown-canonical`（buffer 侧 `markdown-serialize-blocks :prefer-source nil`），
  但 tree 侧没有整文档 canonical 入口：`markdown-tree-serialize` 永远走
  source + 最小重写。
- tree 侧 `tree-block-rebuilt-raw` 已覆盖 heading/quote/list-item（含 `:indent`）/
  table/code/raw；`tree-inline-markdown` 只覆盖 text/code/link/strike/bold/italic，
  **不覆盖** `:image` / `:math` / `:link-ref`，canonical 会丢这些行内对象。
- 语料：`documentation/` + 兄弟仓共 95 个 `.md`、19.6k 行；嵌套列表 205 行、
  引用式链接 3 处、硬换行 0、表格 1917 行。

## 4. 所有权

`../eikonal.markdown/tree.lisp`、`markdown.lisp`、`tests/`；eikonal 侧的
`documentation/`（editing-roadmap、document-model、architecture、status）与
`AGENTS.md` 在 G6f 再改。不改 `code/gui/`、`code/chat/`。

## 5. 结果

（按片回填：改了哪些文件、跑过哪些命令、diff 分类数字、遗留。）
