# 2026-12-28 启动打开坏 .eikon（冲突标记/缺页头）时编辑面板空白：兜底走同一个 reader 失败，只剩 0 节点空缓冲区

- 状态：closed（ticket `20261228-204022-8950`）
- 用户报告：用户 2026-12-28：「现在编辑面板显示空白」。derivations.eikon 在盘上带 61 处 git 冲突标记（第一行 <<<<<<< HEAD，缺 preamble），启动路 make-startup-main-session → tree-document-load 报 PAGE-PREAMBLE-MISSING；兜底 make-file-buffer 又按 .eikon 后缀进 load-document 再失败，最后落成 scratch 改名（0 节点、eikon-mode），画的时候光标位置 0:0 不是节点边界，编辑区全白。
- 种类：ui
## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 |  |  |  |  |
## 验收

- probe：（未登记）
- 父提交：（未登记）
- 证据：（未登记）
- commits：uncommitted working tree on 70b49085

## 备注

L2 验证完成：修 files-open.lisp MAKE-FILE-BUFFER 的坏页面兜底（改按纯文本只读打开，不再按 .eikon 后缀重进 load-document）。探针 dev/probes/check-startup-broken-page.lisp：parent 70b49085 红（nodes=0 chars=0 read-only=NIL, BROKEN-PAGE-START-FAILED），修后绿（4/4, BROKEN-PAGE-START-OK）。活窗口截图 /tmp/eikonal/screenshots/screenshot-4007450487.png 显示源码、down 键 caret 0→2。run-test mode=image 388/0。finish 要 L3：已请求 pending-restart，冷启动后补 L3 截图+真实按键并 finish。
L1/L2 证据齐全（parent 红 / 修后绿 / 活窗口截图 + down 键 caret 0→2 / run-test 388/0）；已请求 pending-restart，冷启动后补 L3 并 editor finish。
L3 冷启动通过：重启后 EIKONAL_OPEN_FILE=derivations.eikon 以 text-buffer rev1 / 5405 节点 / text-mode / read-only T 打开，正文为盘上源码（首行 <<<<<<< HEAD）；真实 down down 键 caret 2:268 → 2:493；截图 /tmp/eikonal/screenshots/screenshot-4007450593.png。探针 check-startup-broken-page.lisp：parent 70b49085 红（nodes=0 chars=0 read-only=NIL，3/4 失败）/ 修后绿（4/4）。改动：code/gui/clim-esa/files-open.lisp MAKE-FILE-BUFFER 坏页面兜底改为按纯文本只读打开（:text 格式 + text-mode + read-only t），不再按 .eikon 后缀重进 load-document 落成空 scratch。未提交（工作区已有多处 WIP）。
