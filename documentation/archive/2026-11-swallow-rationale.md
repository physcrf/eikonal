# 剩下 372 处 `ignore-errors` 的保留理由（B1 停点）

> 2026-11-11：B1 的季度目标（≤400）在 394 处时已达成，之后又清到 **372 处 /
> 99 个文件**。这份文档解释为什么**不继续清零**：剩下的不是「懒得改」，而是
> 三类合法语义 + 一类不该报的探测。新增代码仍必须走 `WITH-NOTED-ERRORS` 或
> 在这里写理由（`tools/check-error-swallowing.py` 只减不增）。

## 分类（按 allowlist 路径粗分，2026-11-11）

| 类别 | 处数 | 文件数 | 为什么保留 |
| --- | --- | --- | --- |
| 探测式查询 | ~220 | ~62 | **错误就是正常答案**：`(ignore-errors (parse-integer trimmed))` 在用户输入非数字时必然出错；`(ignore-errors (help-find-symbol ...))` 在名字不存在时必然出错；`(ignore-errors (frame-standard-input frame))` 在 frame 还没 standard input 时必然出错。改成上报会在**每次按键**刷一行。 |
| 旁观者 | ~58 | ~9 | 看门狗、harness 状态查询：`chat/watchdog.lisp` 文件头写明「看门狗是旁观者，它自己出问题不能影响正在跑的回合」。上报会污染回合的输出/日志。 |
| 每帧绘制/刷新 | ~50 | ~14 | 热路径（状态行、聊天绘制、滚动/选区、ai-status）：失败必须降级为「这一帧没画出来」，不能让重画崩；同时每帧上报会淹没日志。已经在**一次性**的绘制入口（`document-surface-paint` 24 处、`main-surface` 14 处）改用 `WITH-NOTED-ERRORS` 报首次。 |
| 清理/回滚 | ~39 | ~11 | autosave/安装/锁的**清理分支**：主错误已经抛出或已上报，清理失败是次生问题；再报一次只会掩盖主因（`file-io-write` 的 `delete-file` 就在 `(error condition)` 分支里，随后重新 signal）。 |
| 可选特性 | ~5 | ~3 | theme/face/font 的「特性不存在」探测；缺 face 是正常状态。 |

## 规则（新增代码）

1. 默认用 `WITH-NOTED-ERRORS`（`base/query-errors.lisp`：返回 NIL、同一位置首次
   写一行、表加锁）；
2. 只有落在上面五类里的才允许 `ignore-errors`，并在**代码旁**写一句为什么；
3. `tools/check-error-swallowing.py` 的 allowlist 只减不增；加新文件要显式
   `--allow-new` 并写理由；
4. 每清一个文件就 `--write` 下调，不要攒着改。

## 还能继续清的方向（不着急）

- `autosave`（12）：其中「保存失败要让人看见」的路径已经报过（chmod/refresh），
  剩下的是清理分支；
- `xref-data`（10）/`info`（10）：数据查询，错误=没有数据；
- `document-editor`（10）/`buffer-switch`（10）：UI 探测。

真要压到 300 以下，优先把「一次性操作里的探测」逐个判断（例如 M-x 的
`parse-integer` 可以改成先判断字面是否全数字，再解析，就不用吞错）；这属于
逐个审，不是批量替换。
