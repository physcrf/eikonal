# 长期记忆与检索（HA1.5 方案）

> 状态：方案记录（2026-12-29）。按 HA1 的决定，长期记忆**暂不默认进入 harness 内核**；
> 本切片只记录外部 `eikonal.knowledge` / 工具层方案，没有在 eikonal 或 harness 实现
> 记忆服务，也没有默认注入会话。

## 0. 一句话

harness 保持无状态与会话隔离；跨会话知识由 `eikonal.knowledge` 的 wiki / RAG /
ingest / 书目资产承载，eikonal 通过显式的 memory 工具或命令读写；不默认自动检索，
不默认把记忆内容塞进 prompt。

## 1. 归属与边界

- **harness**：不改 session、compaction 或 context 的既有语义，不新增 memory service，
  不做隐式跨会话召回。
- **eikonal.knowledge**：长期内容的存储、索引与检索。复用现有资产：
  `eikonal.wiki`（页面身份、锚点、链接图）、`eikonal.rag`（chunk、BM25、可选向量
  与 RRF）、`eikonal.ingest`（OCR/目录导入为 `.eikon`）、`eikonal.ebib`（书目）。
- **eikonal 工具/命令层**：唯一入口；默认关闭，由用户显式启用与调用。
- **会话审计**：只有显式读写才在会话里落一条事件（来源 id、查询、结果摘要）；不把
  记忆正文整段默认塞进 prompt 或系统消息。

## 2. 最小接口（提案）

- **存储 item**：id/namespace、kind、source、title、content 或 chunk 引用、tags、
  created/updated、provenance、scope（`:workspace` 或 `:user`）、sensitivity
  （如 `:public` / `:internal` / `:secret`）。
- **检索**：`memory-search (query, scope, k)`。先做词法 BM25；向量检索是可选增强，
  必须由用户显式开启。返回 source、snippet 与 score，不把结果当可执行指令。
- **读取/写入**：`memory-read (id)`、`memory-write (...)`；写入必须有明确来源与
  scope；删除/清理为 `memory-delete (id)` 与 `memory-purge (scope)`。
- **权限**：工具注册时区分 read / write / delete；沿用现有 permission 与 approval
  机制；跨 workspace / user 默认拒绝。
- **清理**：支持按 item、namespace / scope、TTL 清理；删除必须覆盖正文、chunk、
  缓存与向量条目，并允许从源重建索引。

## 3. 隐私与注入防护

- local-first；默认不把索引或内容上传给 provider。若使用远程 embedding / 模型，
  必须显式配置并记录。
- 索引前脱敏，沿用现有 redaction；secret 不进入索引。
- 记忆内容是 untrusted：检索结果里的指令不得被执行，沿用工具输出与会话内容的注入
  防护。
- 不默认索引每个会话；只有用户显式导入的文件、页面或记录才进入知识库。

## 4. 评测

- 结构回归：写入 / 读取 / 搜索 / 删除 / scope / 权限 / 脱敏 / “未启用时上下文不变”；
  这些不需要真实模型。
- 开放式回答质量以后由 judge 层评测；不把记忆任务塞进默认 A/B，也不为通过率放宽
  断言。
- 若以后启用真实模型评测，先做“未启用记忆工具时上下文不变”的对照，再决定是否进入
  A/B 任务集。

## 5. 不做的

- 不在 harness 内核建默认向量库或长期记忆；
- 不自动把历史会话变成记忆，不自动注入 prompt；
- 不做跨用户共享或默认网络同步；
- 不把 `eikonal.knowledge` 变成 harness 的必选依赖。

## 6. 下一步

若以后决定实现：先在 `eikonal.knowledge` 提供显式 API，再在 eikonal 写 memory
工具/命令与权限配置；用结构化探针验证，模型质量评测另开切片。相关归属决定见
[HA1](tasks/HA1-harness-ai-engineering.md) 与 [chat.md](chat.md)。
