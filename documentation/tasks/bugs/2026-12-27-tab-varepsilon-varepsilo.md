# 2026-12-27 数学公式里 Tab 装出的 varepsilon 按删除被逐字符截成 varepsilo

- 状态：closed（ticket `20261227-142946-3262`）
- 用户报告：用户 2026-12-26：「e 接 tab 之后，按删除不是把 varepsilon 删除，而是删成了 varepsilo，并且按删除会显示删除没有被接受」。公式里 e + Tab 装的是符号表里的字形 varepsilon，Backspace/Delete 把它当文本叶逐字符截名字，得到不存在的符号名。
- 种类：data
## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | Backspace 走的是「字形名当文本叶逐字符删」的分支（`formula-editor-backspace-body` 第 2 步只按 offset 截字符串） | probe 复现：e+Tab 后 offset=10，按 Backspace 得 `VAREPSILO` | 命中 | 给符号表里的字形名（`formula-named-symbol-leaf-p`）走整格 splice |
| 2 | 只改前向 Delete 就够 | probe 第 2 项在父提交里也截名；给 `formula-editor-forward-delete` 加同一守卫后该项变绿 | 部分 | Backspace 另需独立分支 |
| 3 | 「删除没被接受」是排版/构造拒绝新符号 | 无头里排版垃圾符号 `varepsilo` 不报错；该提示来自删后回写，符号表里没有这个名字 | 未复现为独立原因 | 随整格删除一起消失 |
| 4 | Tab 后光标在名字末尾（offset 10），不是格首 | DIAG 行：`off=10`；父提交在格首（offset 0）按 Backspace 本就不截名 | 已确认 | 探针把 focus 设在 offset=length |
## 验收

- probe：check-math-symbol-delete-whole.lisp
- 父提交：HEAD^ = 08d083c0（probe FAIL：Backspace/Delete 截成 varepsilo）
- 证据：repair-verify VERIFY: PASS（HEAD 4/4 通过，父提交红，image 回归绿）
- commits：13aa8ec9
