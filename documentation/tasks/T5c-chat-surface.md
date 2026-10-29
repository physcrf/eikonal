# T5c 主聊天 surface 重开（P3c）

> 任务号：T5c；阶段：P3c；依赖：T5a；估计：1–2 轮；波次：W4（可与 T5b 并行）。
> 目标：把主聊天面板从“surface 默认关”恢复到 surface 默认开；修 viewport 换孩子、
> 尺寸钉死、跟底与手动滚动。旧聊天窗格保留到 T8。

## 目标

1. `*chat-transcript-surface-enabled*` 默认 T。
2. 在旧窗格的 parent（viewport）里换孩子，不再往 scroller 上叠第二块 surface。
3. `chat-transcript-surface-pane` 实现 `compose-space` / `resize-sheet`，钉住 viewport
   尺寸；内容高度不再无限增长。
4. 首次打开与新消息跟底；用户上翻停跟，`C-c C-f` 恢复。
5. 旧自绘窗格仍可作 fallback（surface 关闭时）；T8 才删。

## 前置条件

- T5a 合入：只读 surface 已走 typeset。
- T5b 的聊天 caret 迁移可并行；`chat-transcript-caret.lisp` 归 T5b，T5c 不碰；
  若 T5b 未合入，先用旧 caret 跑通过。

## 你拥有的文件（独占，可改）

- `code/gui/clim-esa/chat/chat.lisp`（surface 接线/开关/跟底）
- `code/gui/clim-esa/chat/chat-transcript-pane.lisp`（若存在；否则在 chat.lisp 内）
- `dev/audits/check-chat-transcript-pane.lisp`、`check-chat-document.lisp`
- `dev/audits/check-main-surface.lisp`（聊天相关分支）

## 只读（不要改）

- `code/gui/clim-esa/chat/chat-transcript-view.lisp`（T8 删除）
- `code/gui/clim-esa/chat/chat-transcript-caret.lisp`（T5b）
- `code/typesetting/`、`document-surface.lisp`（T5a/T5b）
- `code/gui/clim-esa/main-surface.lisp`（T6）
- `documentation/`（集成者）

## 步骤

1. 复现 0.1.0 的叠窗/不跟底：旧窗格留在 viewport、surface 另接 scroller、内容高度
   被拉长、滚动量夹成 0。
2. viewport 换孩子：`sheet-disown-child` / `sheet-adopt-child` 或等价；只保留一个孩子。
3. 钉尺寸：`compose-space` 返回 viewport 尺寸，`resize-sheet` 同步；滚动量按内容
   高度算。
4. 跟底状态：首次/新消息 `scroll-to-bottom`；用户上翻置停跟；`C-c C-f` 恢复。
5. 开关默认 T；surface 关闭时旧窗格仍工作。
6. 审计：surface 开/关两种状态都跑 `check-chat-transcript-pane`、
   `check-chat-document`，并检查无重叠/滚动范围/跟底。

## 验收

```sh
python3 tools/check-style.py --tracked
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-t5c make check

cd dev/audits
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-chat-transcript-pane.lisp
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-chat-document.lisp
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-main-surface.lisp
```

退出条件：surface 默认开；无叠窗；滚动/跟底正确；开关关闭仍可用；旧聊天窗格未删。

## 交付物

- viewport/尺寸/跟底修复；
- 默认开关与开/关双态审计；
- 本文件「结果」（含截图/几何数字、给 T8 的删除确认）。

## 已知坑

- 不要在 T5c 删 `chat-transcript-view.lisp`；T8 才删。
- 旧 caret 与 surface caret 可能同时存在；用一个开关选路径，不要双写。
- 内容高度上限/超长会话仍按 T3/T5b 的增量布局；T5c 不重做 layout。

## 结果（进行中，2026-10-30）

### 已完成

- `*chat-transcript-surface-enabled*` 默认 **T**。
- `enable-chat-transcript-surface` 改为在旧窗格的 **parent** 上
  `sheet-disown-child` / `sheet-adopt-child`，不再往 scroller 上叠第二块。
- `chat-transcript-surface-pane` 新增 `compose-space` / `resize-sheet`：
  - 高度/宽度跟 viewport；
  - region 原点钉在 `(0,0)`。
- `check-chat-transcript-pane` 扩到 **85 项、0 失败**，新增 surface 尺寸与类型检查；
- `check-chat-document` 38、`check-main-surface` 79 全过；
- 全量 `make audit` 78 个、0 失败。

### 未完成

- **跟底/手动滚动**尚未接到 surface：当前没有 `follow-bottom` 状态，用户上翻后新消息
  不会停跟，`C-c C-f` 也没有 surface 分支。旧自绘窗格的 follow 仍在，但 surface
  默认开后用户看到的是 surface。
- 旧自绘窗格仍保留为 fallback，未删（T8）。

### 提交

- `6f81bca` 聊天 surface 默认开、viewport 换孩子、尺寸钉住
