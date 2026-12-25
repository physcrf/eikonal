# 2026-12-25 公式里退格删掉 delta 的最后一个字母（变 delt），删到等号再退格删的是最前面的 d

- 状态：closed（ticket `20261225-193657-7008`）
- 用户报告：在 derivations.eikon 列表项 2 的第一个公式 dt=δ 里，光标处按 Backspace 没有删掉整个 δ 单元，而是把 delta 的 a 删掉变成 delt；继续删到等号后再按 Backspace，删的是最前面的 d 而不是 t。
- 种类：ui
## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | 单字符格走 CLEAR-CELL 写成 (EMPTY) 再 COLLAPSE-EMPTY-SLOT | 探针：格删空后留空槽 | 确认：按 ME1 契约改成摘格（splice），不留空槽 | 修 splice / 焦点 |
| 2 | 摘格后焦点回到父路径 offset 0（公式开头） | 探针「光标停在剪口」 | 确认：删 t 后焦点在 NIL 1，删 δ 后回到公式开头 | 按格下标重算焦点 |
| 3 | 单字形算符格（`=`）左缘 offset 0 被当成右缘 | 探针「中间格子退格」 | 确认：formula-editor-focus 只对 :symbol/:number 设 side 位，`=` 的左缘丢失，退格删的是 `=` 本身 | 显式 offset 0 也置 atom-caret-start-p |
| 4 | 序列剩一格时被折叠成单个节点 | 探针期望 (SEQ (UPRT "d")) 与路径 (0) | 确认：折叠改变结构层和光标坐标，改为保持 SEQ | 修两处 splice |
## 验收

- probe：check-inline-formula-backspace-caret.lisp
- 父提交：a45ea3f8（红：10 项中 4 项失败）
- 证据：HEAD cda9c134 探针 10 项 0 失败（BACKSPACE-CARET-OK，50.8s）；父提交红；eikonal.test image 388 项 0 失败
- commits：cda9c134
