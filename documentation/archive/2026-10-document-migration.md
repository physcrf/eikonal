# 归档：document-first 迁移（2026-10）

> 状态：archived；归档日期 2026-10-31。
> 原始文档已打包为 [2026-10-document-migration.tar.gz](2026-10-document-migration.tar.gz)
> （67 KB，含 T1–T9b、D1、总规划、旧聊天视图设计与 Second Climacs 文档）。

## 里面有什么

- **T1–T9b / D1 任务文档**（14 个）：止血、TeX 迁移、Cluffer 投影、typeset 内核、
  surface（只读/可编辑/聊天/主区）、命令事务、能力矩阵、API v6/盒协议、分页与块盒。
- **document-first-plan.md**：迁移总规划。已完成；后续阶段见
  [2026-11-platform-roadmap.md](2026-11-archive-batch5.tar.gz)，0.2.0 计划见
  [0.2.0 计划（归档包）](2026-11-archive-docs.tar.gz)。
- **chat-transcript-design.md**：旧聊天自绘视图的设计，已被 document surface 取代。
- **second-climacs-book/**：Second Climacs 文档的 TeX 源（历史资料）。

## 怎么查看

```sh
mkdir -p /tmp/eikonal-archive
tar -xzf documentation/archive/2026-10-document-migration.tar.gz \
    -C /tmp/eikonal-archive
ls /tmp/eikonal-archive/2026-10-document-migration
```

包内 `README.md` 是逐文件索引。原始提交仍在 git 历史里（`git log -- documentation/tasks`）。

## 为什么归档

0.1.9 已发布，T1–T9b 全部完成；保留一个压缩包 + 本索引。文档树只留**当前状态**
（[status.md](../status.md)）、**平台阶段**（[2026-11-platform-roadmap.md](2026-11-archive-batch5.tar.gz)）、
**在做的设计**（formula-nodes、dired、image、typesetting 等）与**归档索引**
（[README.md](README.md)）。0.2.0 计划与 T8 任务也已移入本目录。
