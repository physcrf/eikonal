# T5 document surface 统一到 typeset（总览，已拆分）

> 任务号：T5（总览）；阶段：P3；依赖：T3 + T4。
> **2026-10-29 重规划：T5 拆成三个可独立验收的任务，避免一次切可编辑主路径 + 聊天
> surface + 删除旧实现。**
>
> - [T5a](T5a-surface-core.md)：typeset 只读 surface + metrics/paint（W3，2 轮）
> - [T5b](T5b-surface-consumers.md)：可编辑 surface 与消费者迁移、删旧 layout/draw
>   （W4，2–3 轮；依赖 D1）
> - [T5c](T5c-chat-surface.md)：主聊天 surface 重开（W4，1–2 轮，可与 T5b 并行）
>
> 原 T5 文件保留为总览；具体文件所有权、步骤与验收见上述三个任务。T6 依赖 T5b，
> T5c 的聊天 surface 由 T5c 自验，T8 删除旧聊天窗格。
