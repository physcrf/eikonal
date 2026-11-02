# 验证记录（历史）

> 2026-11-02 从 [status.md](../status.md) §1 移出：这里只放逐日验证记录，当前能力与
> 缺口仍以 status.md 为准。

2026-11-01 聊天外观主题：新增 `eikonal-chat-dsh`（气泡/代码卡/表格/过程行图标/右侧
时间/复制按钮），core 只提供 `*chat-presentation*` 数据与绘制/排版钩子；新增
`check-chat-presentation` 17 项，`check-theme` 39 → 43 项，完整 `make audit` 84/84。
2026-11-01 审查后修复：`make check`、`make audit`（84 个、0 失败）、`make packages`、
`make workspace`、`make archive` 全过。`check-platform-query` 100 → 104 项（tree document
与 buffer 的脏状态两态都断言），`check-chat-surface` 30 项、`check-chat-input` 12 项、
`check-chat-frame-cleanup` 8 项。
2026-10-31 发布复核（0.1.9）：`make release-check`（check → audit 82 → packages →
workspace → archive）exit 0；`PACKAGE-WORKSPACE-OK`/`AUTO-LOAD-OK`、`WORKSPACE-OK`、
`PACKAGE-ARCHIVE-OK` 全过；版本与标签 `v0.1.9` 已推送。
2026-10-29 复核：把 0.1.1 的远端提交 rebase 进来后跑 `make check`（21 项）与
`make audit`（80 个审计 / 83 个 check 脚本）全绿；聊天 surface 暂关后的
`check-chat-transcript-pane`（81 项）、`check-chat-document`（38 项）、
`check-window-switch`（45 项）通过。
2026-10-29 T1/T2：T1 三个止血修复 + 基准完成；T2 把 TeX 引擎并入
`eikonal.math`（fiveam 639 项），核心 `typesetting/` 删除；核心 `make check`、
`make audit`、`make packages` 与归档安装均通过。细节见
[tasks/T1-stopgap.md](archive/2026-10-document-migration.md)、[tasks/T2-tex-move.md](archive/2026-10-document-migration.md)。
2026-10-29 T4：`eikonal.typesetting` 55 项 fiveam、parity 9 项；`make check` 通过；
20k 行首次 layout 149ms、改一段 17ms。细节见
[tasks/T4-typesetting-core.md](archive/2026-10-document-migration.md)。
2026-10-29 T5a：`make check` 通过；全量 `make audit` 77 个审计、0 失败；
`check-typeset-surface` 10 项、0 失败（caret 与旧实现 x/y 差 0px）。细节见
[tasks/T5a-surface-core.md](archive/2026-10-document-migration.md)。
2026-10-29 T5b：默认开关切 T，可编辑 surface 走 typeset；旧 `layout-document`/
`draw-document` 删除，改 typeset 兼容层；文件 buffer line view 改只读源码；
`check-layout-incremental` 7 项、全量审计 78 个、0 失败。内存 buffer 的 line view
留给 T7。
2026-10-28 现跑（0.1.1 收尾）：`make check`（21 项）、`make audit`（74 个审计 / 77 个
check 脚本）、`make workspace`（186 核心 + 22 宿主）、`make packages`（六包测试 +
`check-package-workspace` / `check-eikon-cross` / `check-auto-load`）和
`./dev/build-package-archive.sh`（六包归档安装）全部通过，断言未改。
审计结论以脚本的 `@@@` 行为准，本文不复制逐项数字。离屏 GUI 审计的 SDL2 teardown
已修：事件循环关闭后，`DESTROY-WINDOW` 只记 debug，不再从销毁线程报错或挂起；
后台 `make audit` 已通过。只读 home 下窗口位置写入只会 warn，建议把
`EIKONAL_STATE_DIR` 指向仓内可写目录。
