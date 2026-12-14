# eikonal.editor.api（包 API）

四个同级包与 core 内文档子系统面向编辑器的公共 API（E2，2026-12-04：**扶正 editor.api**）。
`eikonal.api` 是 headless 核心协议层，不是第二个编辑器 API；这里没有 tier 表，
下面只是当前导出面的盘点。

导出清单以 `packages.lisp` 的 `:export` 为准；这里不维护会漂移的计数。
`MAKE-EDITOR-FRAME` 用 `eikonal.editor.base:eikonal` 类名；这个 import 不是死符号。

## 无消费者导出的分组

| 组 | 判断 |
| :--- | :--- |
| `:eval` | 扩展面：eval 协议 / 结果字段 |
| `:platform` | 扩展面：平台工具查询 |
| `:theme` | 扩展面：主题 / face / custom |
| `:mode` | `define-*` / `mode-*` |
| `:core` | 逐个核对 |
| `:command` | 键绑定 / 命令查询 |
| `:image` | 平台图像状态 |
| `:other` | `+document-file-type+` |

“无消费者”不等于“该删”：这里只表示工作区内暂时没有 import/alias/限定引用。
扩展面和内部实现要分开判断，不做机械的零引用清理。
