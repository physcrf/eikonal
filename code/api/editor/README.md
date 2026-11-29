# eikonal.editor.api（PB1 过渡面）

九个同级包从 `eikonal.api` 切到这里的 GUI/命令/窗口/eval 面。它**不是**第二个稳定
API，也没有 tier 表；下面只是当前导出面的盘点。

当前（2026-11-29）：

- 343 exports，343 imports
- 257 个导出在工作区里有消费者
- 86 个导出暂时没有消费者
- `MAKE-EDITOR-FRAME` 用 `eikonal.editor.base:eikonal` 类名；这个 import 不是死符号

## 无消费者导出的分组（86 个）

| 组 | 个数 | 判断 |
| :--- | ---: | :--- |
| `:eval` | 21 | 扩展面：eval 协议 / 结果字段 |
| `:platform` | 27 | 扩展面：平台工具查询 |
| `:theme` | 17 | 扩展面：主题 / face / custom |
| `:mode` | 8 | `define-*` / `mode-*` |
| `:core` | 7 | 逐个核对 |
| `:command` | 3 | 键绑定 / 命令查询 |
| `:image` | 2 | 平台图像状态 |
| `:other` | 1 | `+document-file-type+` |

“无消费者”不等于“该删”：这里只表示工作区内暂时没有 import/alias/限定引用。
扩展面和内部实现要分开判断，不做机械的零引用清理。
