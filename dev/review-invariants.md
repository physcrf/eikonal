# 审不变量，不审风格（Q2-C3）

> 风格有 `tools/check-style.py`，行为有按需探针；这份清单补的是**第三个问题**：
> 这次改动碰了哪条不变量？承重提交（document/事务/缓存/绘制/API）在提交信息里
> 加两行 trailer，复核人（人或另一个模型）按这十条看 diff。
> 这是自查清单，不是门禁：不阻断提交，也不当验收证据
> （见 [`documentation/no-gates.md`](../documentation/no-gates.md)）。
>
> 用法：
> 1. 提交前对着 diff 逐条过；不适用的写「不适用」并说一句为什么。
> 2. 提交信息末尾加：
>    ```
>    Invariant: 写路径仍只有 with-document-edit；缓存键用 edit-epoch
>    Verified: check-document-transaction 63 项、check-layout-authority、--full
>    ```
>    删了文件再加一行 `Removed: 删了什么 / 为什么 / 在哪取回`（Q2-C4，
>    `tools/check-commit-trailers.py` 会统计）。
> 3. `tools/check-commit-trailers.py` 统计最近 N 个承重提交缺几条；需要时用
>    `--strict`（判据：承重提交缺 ≤2、删除类缺 `Removed:` ≤2）。缺口超标是信息，
>    不是提交关卡。
> 4. 审出问题记进 `CHANGELOG.md` 或 `documentation/archive/decisions.md`；
>    只写在聊天里不算记录。

## 十条问题

1. **写路径**：所有内容修改是否仍经 document 事务（`with-document-edit` /
   `session-edit`）？有没有新增第二条写路径（直接改 buffer/块/字符串）？
   → [document-contract.md](../documentation/document-contract.md) §2、`check-document-bypass`。

2. **事务边界**：一次用户操作是不是恰好一个事务、一个撤销步？命令事务里出错
   是回滚还是提交半截（`commit-on-error`）？有没有跨文档嵌套？
   → [document-model.md §2.7](../documentation/document-model.md)、`check-document-transaction`。

3. **位置**：新代码用 `(path, offset)` 还是行/列/节点下标？块与单元格内的位置
   是否仍可寻址、可往返？→ `check-document-paths`、`check-block-caret`。

4. **注解**：注解是否只经文档协议添加/清除？样式缓存是否含 `annotation-key`？
   有没有把注解当第二份内容真相？→ `check-annotation-authority`。

5. **缓存键**：改动缓存（版面/排版/命中）时用 `document-revision` 还是
   `document-edit-epoch`？为什么？有没有新增第三种/第四种缓存键？
   → [document-model.md §2.8](../documentation/document-model.md)、已删的历史审计 `check-revision-keys`、
   `dev/probes/revision-keys.sexp`。

6. **派生视图**：重画是否又靠 `redisplay-frame-pane :force-p t` 整屏刷？新增的
   失效是「按 path/epoch」还是「猜什么变了、什么可见」？→ `check-layout-incremental`、
   `check-layout-authority`。

7. **错误**：新增错误是被报告（消息/日志/hook/返回值）还是被 `ignore-errors` 吞？
   持久化边界（autosave/store/package install）是否 `handler-case` + 一行消息？
   → `tools/check-error-swallowing.py`（只减不增）。

8. **只读面**：帮助/包列表/聊天是否仍是只读 document session，而不是自绘或复制
   一份内容？→ `check-package-document`、`check-chat-surface`。

9. **能力边界**：新命令是否真的过了 `mode-allows-operation-p` / session 检查？
   有没有靠「命令表里没绑键」当安全边界？→ [roadmap.md §4](../documentation/archive/2026-11-archive-batch5.tar.gz)、
   `check-document-capabilities`。

10. **验证**：这次改动的断言在哪个 bug 上会红？跑了哪条审计/测试？`test-fast`
    够不够，还是必须 `--full`？allowlist（大小 / ignore-errors / API）有没有
    只降不升？→ 提交信息里写清 scope 与数字。

## 复核记录

| 日期 | 提交 | 结论 | 落到哪 |
| --- | --- | --- | --- |
| 2026-11-11 | 建清单；`check-commit-trailers.py` 先告警 | 基线统计见脚本输出 | 本文件 + roadmap C3 |

> 表格只记「抽查过哪些承重提交、结论是什么」；判据是「最近 20 个承重提交缺
> trailer 的 ≤ 2」（engineering-roadmap.md §2 的 C3；§5 是「与 Q1 的关系」）。
