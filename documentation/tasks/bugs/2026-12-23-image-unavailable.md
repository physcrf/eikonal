# 2026-12-23 缺图占位提示语显示 image unavailable，应直接显示图片文件名

- 状态：closed（ticket `20261223-111641-0185`）
- 用户报告：图片文件缺失时，页面占位框里的提示语是 "image unavailable"；用户要求直接写该图片的文件名。
- 种类：ui
## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | 占位框文字写死 `(or alt "image unavailable")`，从 .eikon 读回的图片节点未带 `:alt` 就落到后者 | grep + 读 `code/eikon/image/image.lisp`；`main_v2.eikon` 的 image 节点只有 source/format/page，无 alt | 成立 | 缺图标签改为：ALT，否则来源路径 `file-namestring`；字节/SVG 源码/DSL 没有文件名时退回 `"image"` |
| 2 | 文档显示文字 `document-object-display-text` 另有一套逻辑（返回整个路径） | 读同一函数 | 成立，一并改走 `image-object-placeholder-label`，与占位框同源 | 已改 |

## 验收

- probe：check-image-placeholder-label.lisp
- 父提交：3d8a66e7（probe 失败：无 `image-object-placeholder-label`，占位文字为 `image unavailable`）
- 证据：HEAD 063e7d69 probe 8/8 通过（缺图标签 `spacetime.pdf`、ALT 保留、字节/SVG 退回 `image`、候选路径取首个文件名）；回归 check-image-display-cache.lisp 通过；eikonal.test 通过。仅 offscreen L1，当前环境 `editor-act snapshot` 报“没有可用的编辑器窗口”，无实时窗口截图。
- commits：063e7d69
