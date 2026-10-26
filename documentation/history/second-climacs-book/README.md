# Second-Climacs LaTeX 手册（历史归档）

这是 Second-Climacs 时代的 LaTeX 书稿，作者 Robert Strandh，2013。它描述的是
Second-Climacs 的缓冲区、控制结构与扩展模型，**不是当前 eikonal 的文档**，也不对应
现在的 document 模型、插件系统、聊天和四类对象实现。

保留它只作历史/协议参考：
- `chap-buffer-representation.tex`：Cluffer 的 edit/update 协议概述；
- `chap-internals-control-structure.tex`：编辑操作与视图分离的控制结构。

当前文档以 `documentation/` 下的 Markdown 为准：

- [../../architecture.md](../../architecture.md)：当前架构与决策
- [../../document-model.md](../../document-model.md)：目标 document 模型
- [../../status.md](../../status.md)：能力与已知缺口
- [../../rich-text.md](../../rich-text.md)、[../../mode-system.md](../../mode-system.md)、
  [../../chat.md](../../chat.md)、[../../help-system.md](../../help-system.md)
- [../../history/progress-log.md](../../history/progress-log.md)：历史进度日志

## 构建

构建说明见 [BUILD.md](BUILD.md)。需要 `texlive`、`fig2dev`、`xpdf`；不再纳入主线
构建或 CI。`eikonal.tex` 的标题/版本是上游原文，未按当前项目改写。
