# 2026-12-26 句尾空处光标块宽度像全角（按「0」的步进宽 10px 而不是正文平均字宽 9px）

- 状态：closed（ticket `20261226-214051-9331`）
- 用户报告：用户在句尾（光标停在文字末尾、没有字符可踩）看到的光标方块比周围字母宽一截，像全角宽度；实测 :PROSE :ROMAN 18 小写字母平均 9px、句号 4px，而空处光标取的是 "0" 的步进宽 10px。
- 种类：ui
## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 |  |  |  |  |
## 验收

- probe：（未登记）
- 父提交：（未登记）
- 证据：（未登记）
- commits：a835ed5c

## 备注

document-surface-blank-caret-width 从量 "0" 的步进宽（10px）改为量小写字母平均步进（"abcdefghijklmnopqrstuvwxyz"/26 = 9px），保留行高一半封顶与 2px 兜底；探针 check-blank-caret-width.lisp HEAD^ 红（blank=10）/HEAD 绿（blank=9）；冷启动镜像里同一位置光标 14→13px（含 2px 边距），截图 /tmp/eikonal/caret-end-of-sentence-after.png。
