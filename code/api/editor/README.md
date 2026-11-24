# eikonal.editor.api（PB1 过渡）

旧 `eikonal.api` 的 GUI/编辑器/聊天导出最终搬到这里。当前阶段这个包只是
`:use #:eikonal.api` 并按原清单重新导出，消费者可以先切换 import 来源；
API 收窄到 <=80 个协议/入口符号后，这里会改成显式 `:import-from`。

见 `documentation/tasks/PB1-package-boundary.md` Phase B。
