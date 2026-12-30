# 2026-12-21 顶栏悬停灰底

- 状态：verified（本会话用可重复离屏探针验证；等用户在自己的 X11 窗口确认后收口）
- 用户报告："eikonal 身份卡（未展开前）鼠标放上去要变灰底，目前似乎位置不准，鼠标没到就变了，放上去之后可能反而没灰。这个好像是个老问题了，不止这里，是 clim 的问题吗？"
- 目标运行态：默认 editor frame 的技能顶栏 / AI status bar（身份、模式、权限三个可点项）。无展开、无编辑器分栏。
- 目标身份：离屏 SDL frame（`SDL_VIDEODRIVER=offscreen`），默认 1120x910。

## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | presentation 命中区域或窗口/屏幕坐标映射有偏移 | `sheet-find-presentation` 局部点测；`screen-position-from-sheet-position` / `sheet-position-from-screen-position` 对照 | 命中区域正确：identity x=11..39 / y=5..27，mode x=59..115；坐标映射对称 | 排除指针偏移，转向高亮状态 |
| 2 | SDL3 全局鼠标缓存 / 合成 motion event 用旧坐标 | `.scratch` 里查端口 pointer cache，`CLIM_POINTER_LOG` 试验；XTest/XWarp 真实事件尝试 | 本地命中正确；真实 X11 指针事件在容器/桌面环境送不到测试窗口，不能作为反证 | 不把外部事件送达问题当根因 |
| 3 | `FRAME-HIGHLITED-PRESENTATION` 发布晚于 CLIM 高亮重画 | 在 `set-highlighted-presentation` 内部、返回前对镜像截图；临时回退 `eikonal.clim` 改动对照 | 修复前：高亮 slot 在返回后是 identity，但镜像 diff=0（无灰底）；修复后同一时刻 diff=758 像素（灰底出现） | 确认 CLIM 顺序问题 |
| 4 | 顶栏直接绘制只按 presentation 的 damage 重画，圆角/内边距被裁掉并在移走时残留 | 先 `set-highlighted-presentation`，再比较 `REPAINT-SHEET-REGION` 完整重画与 `unhighlight` 后镜像 | 只按 damage 重画时灰底只覆盖文字区域；完整重画有内边距；`unhighlight` 后圆角/内边距残留 180 像素（残影） | 顶栏高亮变化整条重画 |

## 现场

- 首次捕获的截图（.scratch，临时）：`ghost-before.png` / `ghost-full.png` / `ghost-cleared.png`；`order2-after-set-first.png` 对照。
- 复现步骤：默认 editor frame；调用 `set-highlighted-presentation` 把 identity 设为高亮，在同一 frame 回调内取镜像；再换到 mode、`unhighlight-highlighted-presentation`，逐步取镜像。
- 探针：`dev/probes/check-topbar-hover-repaint.lisp`（本次新增）；旧的 `dev/probes/check-topbar-hover.lisp` 继续验证命中项识别与不 replay。
- 父提交红 / HEAD 绿：临时回退 `eikonal.clim` 的 `set-highlighted-presentation` 改动并重建，同一探针的“set 期间画出灰底”检查会红（镜像 diff=0）；恢复后转绿。

## 结论

- 根因（两层）：
  1. CLIM 的 `SET-HIGHLIGHTED-PRESENTATION` 先对旧/新 presentation 调用 `HIGHLIGHT-OUTPUT-RECORD`（会立刻触发重画），最后才 `SETF FRAME-HIGHLITED-PRESENTATION`。顶栏直接画像素时，重画读到的还是旧目标甚至 NIL，所以灰底晚一拍、位置看起来在上一项，离开后也可能不消失。这是 CLIM 的问题，不是命中坐标。
  2. 顶栏灰底比 presentation 本体多一圈内边距。CLIM 高亮只报 presentation 的小 damage region，顶栏按该区域重画会裁掉圆角/内边距，移走时还留下边角残影。这层是应用直接绘制与 CLIM damage 区域的衔接问题。
- 改法：
  - `eikonal.clim/toolkits/clim/presentations/translators.lisp`：在 highlight/unhighlight 之前发布 `FRAME-HIGHLITED-PRESENTATION`，让立即重画读到新目标。`unhighlight-highlighted-presentation` 原本就是先清 slot；保持一致。
  - `code/gui/clim-esa/ai-status-bar.lisp`：为 `ai-status-pane` 增加 `HIGHLIGHT-OUTPUT-RECORD` 方法（只接管 identity / mode / permission 三类悬停项）；高亮状态一变就整条直接重画，并且不再把瞬时的 CLIM 高亮描边写进输出历史。这样圆角、内边距能完整出现/清除，直接绘制的像素仍不会进 replay。
- 验证：
  - `check-topbar-hover-repaint.lisp`：5 项检查全绿（identity 灰底 758 px、换 mode 时 identity 区清零、mode 区 1420 px、unhighlight 后全图 diff=0）。
  - `check-topbar-hover.lisp`：4 项全绿。
  - `make test`、`make test-esa`、`eikonal.clim/test`（2236 checks）通过。
- 待办/提醒：本次 `eikonal.clim` 改动还在 sibling checkout 工作区未提交；提交后需要按仓库规则更新 `dev/deps.sexp` pin。用户实际 X11 窗口的效果确认后，可从 bug ledger 删除本文件。
