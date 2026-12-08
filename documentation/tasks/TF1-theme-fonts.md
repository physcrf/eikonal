# TF1 · 字体接进主题：设置、派生样式与运行时应用（completed）

> 状态：**completed**（2026-12-08：TF1.0–TF1.3 落地 + TF1.4 文档/TF1.5 部分；
> 探针 `check-theme-fonts.lisp` 26/0，改前 6 项红且有运行时映射崩溃；A/B 选 B，
> 显式 `.ttc` face 设置留作后续，见 §8）。
> 来源：2026-12-08 用户改完聊天字体后问「为什么改字体需要这么长时间？检查一下
> theme 相关代码」；审计发现主题层目前**只能驱动 face，不能驱动字体族/metrics/
> code-family**，且 `apply-appearance` 会静默重置用户用 `define-font-profile`
> 设的正文。
> 相关：[tasks/README.md](README.md)、[theme.md](../theme.md)、
> [theme-settings-plan.md](../theme-settings-plan.md)（现指向已归档的 TM1）、
> [CHANGELOG.md](../../CHANGELOG.md)。
> 基线：2026-12-08 的聊天字体改动（`:chat-font-metrics` / `:chat-code-font-family` /
> 聊天转录 `:chat` profile）在该工作的未提交改动里，TF1 在其上继续，不重做。

**一句话**：把「改字体」变成主题文件里的一行（族 + metrics + 代码族 + 显式
`.ttc` face），并且启停主题时对**已开窗口**即时生效；不再需要改代码、改
`config.lisp`、重启，也不被 `apply-appearance` 悄悄重置。

---

## 0. 现状与证据

| # | 事实 | 位置 | 证据 |
| :--- | :--- | :--- | :--- |
| 1 | 外观设置优先级是 `:local > :user > :theme > :default`；`set-setting` 写 `:user` 层 | [appearance.lisp:121-127](../../code/appearance/appearance.lisp#L121-L127)、[appearance.lisp:82-90](../../code/appearance/appearance.lisp#L82-L90) | 离屏探针：用户层 `"USER"` 压住主题层 `"THEME-ONLY"`；config 调过 `set-chat-font-family` 后，主题再写 `:chat-font-family` 永不生效 |
| 2 | `apply-appearance` 无条件调 `refresh-font-appearance`；`install-body-font` 在 `:body-font-family` 为 NIL 时把 `:fix` 的 roman/bold 重注册成 **Noto Sans Mono CJK SC**，`install-font-profiles` 又把 `:fix` metrics 写回 `:monospace` | [appearance-ui.lisp:99-111](../../code/gui/clim-esa/base/appearance-ui.lisp#L99-L111)、[cjk-font.lisp:245-270](../../code/gui/clim-esa/base/cjk-font.lisp#L245-L270)、[cjk-font.lisp:409-417](../../code/gui/clim-esa/base/cjk-font.lisp#L409-L417) | **实测**：`:fix` = NotoSerifCJK index 2 / `:proportional`；`(apply-appearance)` 之后变回 NotoSansCJK index 7 / `:monospace`。所以 config 里的正文 Noto Serif 每次启动都被末尾的 `load-theme` 重置回等宽 Noto Sans |
| 3 | `refresh-font-appearance` 只重装 face/profile/字号，**不重算 `*chat-text-style*`**；聊天输入框与实时窗格在创建时绑定它 | [appearance-ui.lisp:99-111](../../code/gui/clim-esa/base/appearance-ui.lisp#L99-L111)、[chat.lisp:194](../../code/gui/clim-esa/chat/chat.lisp#L194)、[chat-live-pane.lisp:296](../../code/gui/clim-esa/chat/chat-live-pane.lisp#L296) | **实测**：主题里设 `:chat-font-family "Noto Serif CJK SC"`，`:chat` face 装上了、info/迷你缓冲函数跟着换了，但 `*chat-text-style*` 仍是 `:FIX` —— 输入框/实时窗格不会换族 |
| 4 | 主题变化钩子只改底色/前景并丢版面缓存，不碰 text style | [gui/theme.lisp:67-115](../../code/gui/clim-esa/theme.lisp#L67-L115)、[:149](../../code/gui/clim-esa/theme.lisp#L149) | 运行中启停主题不会更新已有窗格的族，也不会重建聊天转录 session |
| 5 | 聊天转录的 font profile 在 session 创建时定死 | [chat-transcript-follow.lisp:164-186](../../code/gui/clim-esa/chat/chat-transcript-follow.lisp#L164-L186) | 2026-12-08 修复时已把两条创建路径统一到 `MAKE-CHAT-TRANSCRIPT-SESSION`；运行中换主题仍不会更新已有 session 的 view profile |
| 6 | 正文字体没有 metrics 设置；`install-font-profiles` 对 `:fix` 硬编码 `:monospace` | [cjk-font.lisp:409-417](../../code/gui/clim-esa/base/cjk-font.lisp#L409-L417) | 比例正文只能靠 `define-font-profile` 给 `:metrics`，而它会被 #2 重置 |
| 7 | 文档声称主题设置「启用/停用后下一次布局/重绘即生效（无需重启）」 | [theme.md:64-66](../theme.md#L64-L66) | 对字体只到 face，未到族/metrics/code-family；TM1.3 的「三族…主题启停即生效」也只对接了 face |
| 8 | 用户主题文件把字体列为阶段 2+「待接线」 | `~/.eikonal.d/themes/eikonal-default-theme.lisp` 第 26、34-37 行 | 字体目前实际写在 `config.lisp`，主题只管配色 |
| 9 | 只读阅读面（`read-only-document-mode`）默认 `:font-profile :prose`，会盖住窗格族 | [document-editor.lisp:121-127](../../code/gui/clim-esa/document-editor.lisp#L121-L127) | 聊天转录因此长期不吃 `:chat`；2026-12-08 用显式 view profile 兜住。别再加第 10 处「族从哪来」 |

**结论**：字体不是「主题慢」，而是**字体的接线没做完**：字体有 5 层真源（设置 /
profile / 窗格 text style / mode 变量 / fc-match face 表），主题只碰到第 1 层的一
部分；而 `apply-appearance` 会把第 2 层的用户手工 profile 重置。结果是改一次字体
必须穿过多层 + 重启，且很容易被静默打回默认。

---

## 1. 目标与非目标

### 1.1 目标

1. **主题能表达全部字体角色**：正文、聊天正文、聊天代码、界面文字、比例阅读面；
   每个角色能设族名、metrics（等宽/比例）、code-family；需要时能设显式 face
   （`.ttc` 路径 + index，Noto CJK 的 SC 是 index 2）。
2. **单一应用路径**：`设置 → face 安装 → profile 派生 → text style → 窗格`。
   setter、`refresh-font-appearance`、主题启停都走同一条；不再有「谁先谁后」的
   顺序依赖。
3. **稳定**：`apply-appearance` / `with-appearance` / 主题启停不会把用户或主题
   显式设的 profile/face 重置回默认。
4. **运行中生效**：启停/切换主题后，已打开窗口的编辑区、聊天转录/输入/实时、
   底栏、迷你缓冲的字体即时更新；光标/滚动/选区不丢；不需要重启。
5. **默认不变**：没有任何设置时，行为与今天完全一样（正文 Noto Sans Mono CJK，
   聊天跟随正文，代码 `:fix`）。
6. **可验证**：探针覆盖上述；真实窗口截图；`make test` 不回归。

### 1.2 非目标

- 不改字体渲染、度量、回退算法；不新增字体；不动 face/主题配色体系。
- 不改聊天 presentation（气泡/代码卡/表格）。
- 不做逐 buffer 的字体 UI（沿用现有 `set-window-font-profile`）。
- **不改全局优先级**：`user > theme` 保持；字体迁进主题后，config 不再调字体
  setter。若将来要「主题压用户」，另开任务。
- 不处理字体缺失时的降级策略（已有回退链）；不重做 `.ttc` 解析（2026-12-08 已
  让 `fc-match` 带回 index）。
- 不把 `:prose`（帮助/文档阅读面）改成 HTML/CSS 那套；只补 metrics 设置。

---

## 2. 设计草案（待 TF1.0 冻结）

### 2.1 字体设置

| 设置 | 现状 | TF1 |
| :--- | :--- | :--- |
| `:body-font-family` | 有 | 补 `:body-font-metrics`；显式 face 可选 |
| `:body-font-faces` | 无 | 新增（可选）：`((face path index) ...)` 数据设置，给 `.ttc` 用 |
| `:chat-font-family` | 有 | 保持；与 `:chat-font-metrics` 一起读 |
| `:chat-font-metrics` | 2026-12-08 新增 | 保持 |
| `:chat-code-font-family` | 2026-12-08 新增 | 保持 |
| `:chat-code-font-metrics` | 无 | 等宽即可；若需要比例代码字再加 |
| `:ui-font-family` | 有 | 不改（`install-ui-font` 已是比例） |
| `:prose-font-family` | 有 | 补 `:prose-font-metrics`（当前写死 `:proportional`） |
| `:font-profile`（per-view） | 有 | 不改；TF1 只保证它不被覆盖 |

显式 face 的两个候选（TF1.0 选一个并写进任务结果）：

- **A（推荐）**：face 也做成设置（`:body-font-faces` / `:chat-font-faces` /
  `:prose-font-faces`）。主题是**唯一真源**，`.ttc` index 可写；`define-font-profile`
  保留为运行时/插件逃生口，但不再被 `apply-appearance` 重置。
- **B（较小）**：只让 `install-font-profiles` 记录「这个 profile 是手工定义的」，
  后续 apply 跳过它。代价：字体仍有两个真源（settings + profile），主题无法
  表达显式 face。

### 2.2 单一应用路径

```text
set-*-font-family / theme settings / with-appearance
        ↓
apply-font-state
  install-body-font / install-chat-font / install-chat-code-font / install-ui-font
  install-font-profiles（family + metrics + code-family + fallback 全在这里派生）
  重算 *default-text-style* / *chat-text-style*（正文族在 profile 里，关键字不变）
  bump *font-epoch* / *style-epoch*
  invalidate layouts + redraw
```

- `set-body-font-family` / `set-chat-font-family` / `set-chat-code-font-family`
  变成「写设置 + 调 `apply-font-state`」的薄壳；`set-chat-font-family` 里那段
  「装上了才把 `*chat-text-style*` 指到 :chat」的逻辑搬进 `apply-font-state`。
- `refresh-font-appearance` 变成 `apply-font-state` 的别名/调用者，主题 hook 与
  `with-appearance` 自动走同一条。
- 幂等：同一设置组合重复 apply 不产生新的 face/字体实例。

### 2.3 运行中更新窗格

`apply-font-state` 在 frame 存在时：

1. 聊天输入框、实时窗格：`(setf (pane-text-style pane) *chat-text-style*)`；
2. 底栏 info 窗格、迷你缓冲：`(info-pane-text-style)` / `(minibuffer-text-style)`；
   M-x 浮层读迷你缓冲族，自动跟；
3. 聊天转录：重算 view font profile（`chat-transcript-font-profile`），更新当前
   session 的 `view-font-profile`；document 身份没变时不要重建 session，只改
   profile + 失效版面；
4. 编辑区/文档 surface：`refresh-font-state-after-change` 已有的 epoch/失效路径；
5. 只重画一次；主题颜色钩子与字体钩子合并在同一次 `note-theme-change` 里，
   避免两轮整帧重画。

要点：不能直接重建 session（会丢光标/滚动/选区）；不能假设 pane 已 graft；
失败只跳过该窗格（沿用主题钩子的容错口径）。

### 2.4 与用户配置的分工

- 字体**迁进主题文件**：`~/.eikonal.d/themes/eikonal-default-theme.lisp` 增加
  `custom-theme-set-settings` 的字体项；`config.lisp` 删掉 `define-font-profile`
  与 `set-*-font-family`，只留 `load-theme`。
- 保留现状语义：config 若仍调 setter，用户层压过主题（有探针），在
  `theme.md`/`command-layer.md` 写清「两者同时设时 config 赢；字体只写在主题」。
- `define-font-profile` 继续可用（插件/运行时实验），文档补一句：它现在会被
  `apply-appearance` 保留，不再被静默重置。

---

## 3. 工作项

> 人日是理想值；TF1.1–TF1.3 有顺序依赖，TF1.4 可与 TF1.3 部分并行。
> 每个窗口只改自己「拥有文件」里的文件。

### TF1.0 审计固化 + 设计决策（0.5–1 人日 / 1 窗）

- 把本次审计用的离屏探针固化进 `dev/probes/check-theme-fonts.lisp`：
  - 用户层 vs 主题层优先级；
  - `define-font-profile` 后 `apply-appearance` 不重置（红→绿）；
  - 主题设聊天族后 `*chat-text-style*` 跟着换（红→绿）；
  - info/迷你缓冲/转录 profile；
  - 运行中启停主题后已有窗格的 text style。
- 选定 §2.1 的 A/B；把决定与理由写进本文「结果」。
- **验收**：探针在改前能红（至少 3 项）、其余项不误报；不修改运行时行为。

### TF1.1 字体设置补全与 profile 稳定（2–3 人日 / 1 窗）

- 新增 `:body-font-metrics`、`(?body-font-faces)`、`:prose-font-metrics`（按 TF1.0
  的 A/B 决定）。
- `install-font-profiles` 从设置派生 `:fix` / `:chat` / `:chat-code` / `:prose`
  的 metrics 与 code-family；不再硬编码 `:monospace`，不再覆盖手工 profile
  （若选 B）。
- `install-body-font` 在 `:body-font-faces` 有值时用显式 face；没有时才走默认
  Noto/DejaVu 规则。
- **验收**：离屏探针 `:fix` = NotoSerif index 2 + `:proportional` 在
  `apply-appearance` 后仍是它；默认（无设置）profile 与今天逐项相等；
  `check-font-scopes` 仍绿。

### TF1.2 单一应用路径（1–2 人日 / 1 窗）

- 抽 `apply-font-state`（或把 `refresh-font-appearance` 扩成它）：
  装 face → 派生 profile → 重算 `*default-text-style*` / `*chat-text-style*` →
  bump epoch → 失效/重画。
- setter 改薄壳；`set-chat-font-family` 的 `*chat-text-style*` 逻辑搬进去；
  字号变化路径保持（`apply-body-font-size` 只改 size，不重选族）。
- **验收**：主题在造 frame 前设全部字体角色，frame 后五个窗格的 text style
  全部正确（编辑区/聊天转录/输入/实时/底栏/迷你缓冲）；setter 行为不变；
  `check-font-scopes` / `make test-fast` 绿。

### TF1.3 运行时生效（2–3 人日 / 1 窗）

- `apply-font-state` 按 §2.3 更新已开窗格与当前聊天 session；与主题变化钩子
  合并为一次重画。
- 处理兜底：未 graft 的窗格、没有聊天 session、自绘/嵌入窗格（只重画）。
- **验收**：离屏 frame 开着的情况下，启用/停用/切换带不同字体的主题，
  查询窗格 text style + 截图：编辑区、聊天正文、代码、底栏、迷你缓冲都变；
  光标/滚动/选区保留；重复启停幂等；无未处理错误。

### TF1.4 用户迁移、文档与基线（1 人日 / 1 窗）

- 把本机字体选择从 `config.lisp` 搬到
  `~/.eikonal.d/themes/eikonal-default-theme.lisp`（正文/聊天/代码/界面，
  含 `.ttc` index 若走 A/B 的显式 face 路径）；config 只留 `load-theme`。
- 注意：当前已知的临时缓解是把 `define-font-profile :fix` 放到 `load-theme`
  **之后**；TF1.1 修好后不再需要，迁移时删掉这段顺序依赖。
- 更新 `documentation/theme.md`（改掉「字体启停即生效」的错误表述）、
  `documentation/command-layer.md` 示例、`examples/eikonal-default-theme.lisp`、
  `CHANGELOG.md`；`describe-appearance` 能看出字体来自 `:theme` 层。
- **验收**：重启后外观与 2026-12-08 的聊天字体结果一致；只改主题文件里的一个
  字体值、重启（TF1.3 后连重启都不需要）能看到变化；文档与实现一致。

### TF1.5 加固与度量（0.5–1 人日，可并入 TF1.3）

- 主题切换成本：不整帧重画两次、不重复装 face；`with-appearance` 退出恢复。
- 字体缺失/`.ttc` 不存在时的降级与日志。
- **验收**：切换主题的耗时探针（相对现有 `note-theme-change` 不显著回归）；
  坏主题/缺字体不挡启动。

---

## 4. 验收（总）

- [ ] 主题文件可设置：正文/聊天/代码/界面/阅读面的族、metrics、code-family、
      显式 `.ttc` face（index 正确）。
- [ ] 主题在造 frame 前启用 → 所有窗格字体正确（含聊天输入/实时、底栏、迷你缓冲）。
- [ ] 运行中启停/切换主题 → 已开窗口字体即时更新，光标/滚动/选区保留，不重启。
- [ ] `apply-appearance` / `with-appearance` 退出 / 主题启停不会重置用户或主题的
      profile / face / metrics。
- [ ] 默认（无任何字体设置）行为与今天一致；`make test` / `make test-fast` 不回归。
- [ ] 探针：`dev/probes/check-font-scopes.lisp` 仍绿；
      `dev/probes/check-theme-fonts.lisp` 全绿（含改前红的 3 项）。
- [ ] 文档与实现一致：`theme.md`、`command-layer.md`、`CHANGELOG.md`、
      主题示例；`describe-appearance` 显示来源层。

命令（按需探针，不是门禁）：

```sh
EIKONAL_RUN=0 ./run.sh
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-font-scopes.lisp
SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-theme-fonts.lisp
make test-fast
# 真窗口：./run.sh 后用 M-x describe-appearance / 看聊天与底栏，截图对比
```

---

## 5. 依赖与边界

- 与 IS1（image 自开发闭环）并行：TF1 只动 GUI 字体/主题/外观文件与探针，
  不动 `platform-write` / eval / image 事务；不与 IS1 抢文件。
- 与 NL1（原生文献库）无交集。
- 不动 document/typesetting 模型；`bump-style-epoch` / 版面失效沿用现有接口。
- 用户配置与主题文件在工作区外（`~/.eikonal.d/`），迁移由人工在窗口里做；
  仓库内只改示例与文档。
- 不编辑 `documentation/archive/`；TM1 已归档，本文不重写它的历史表述，
  只在 `CHANGELOG.md` 里补「字体族并未随主题启停生效，由 TF1 修」的说明。

---

## 6. 拥有文件

> 每个窗口只改自己那行；共享文件（`packages.lisp`、`.asd`、`CHANGELOG.md`、
> `theme.md`）由 TF1.4 收口，其他窗口需要时先在「结果」里写清，不并行改。

| 工作项 | 拥有文件 |
| :--- | :--- |
| TF1.0 | `dev/probes/check-theme-fonts.lisp`（新增）、`dev/probes/check-font-scopes.lisp`（只读） |
| TF1.1 | `code/gui/clim-esa/base/appearance-fonts.lisp`、`code/gui/clim-esa/base/cjk-font.lisp` |
| TF1.2 | `code/gui/clim-esa/base/ui-scale.lisp`、`code/gui/clim-esa/base/appearance-ui.lisp`、`code/gui/clim-esa/base/cjk-font.lisp`、`code/gui/clim-esa/base/packages.lisp` |
| TF1.3 | `code/gui/clim-esa/base/global-command-table.lisp`、`code/gui/clim-esa/theme.lisp`、`code/gui/clim-esa/chat/chat-transcript-follow.lisp`、`code/gui/clim-esa/gui.lisp`、`code/gui/clim-esa/chat/chat.lisp`（只读优先） |
| TF1.4 | `documentation/theme.md`、`documentation/command-layer.md`、`examples/eikonal-default-theme.lisp`、`CHANGELOG.md`；工作区外 `~/.eikonal.d/config.lisp` / `~/.eikonal.d/themes/eikonal-default-theme.lisp`（人工） |
| TF1.5 | `dev/probes/check-theme-fonts.lisp`、`code/gui/clim-esa/theme.lisp` |

---

## 7. 顺序、工作量与风险

### 7.1 顺序

```text
TF1.0 审计固化 + A/B 决策
  → TF1.1 设置补全 + profile 稳定
  → TF1.2 单一应用路径
  → TF1.3 运行时生效
  → TF1.4 迁移/文档
  → TF1.5 加固（可并入 TF1.3）
```

TF1.0 的探针必须先能复现现在的 3 个问题，否则后面的「修好了」没有对照。

### 7.2 工作量

| 工作项 | 人日 |
| :--- | ---: |
| TF1.0 | 1 |
| TF1.1 | 3 |
| TF1.2 | 2 |
| TF1.3 | 3 |
| TF1.4 | 1 |
| TF1.5 | 1 |
| **合计** | **11** |

最小可用切法：TF1.0–TF1.2（6 人日）先让主题在**造 frame 前**完整驱动字体；
运行时生效（TF1.3）单独开窗；TF1.4 随用户迁移；TF1.5 按需。

### 7.3 风险

| 风险 | 缓解 |
| :--- | :--- |
| 改 profile 派生把默认外观改掉 | TF1.1 用「无设置时逐项等于今天」的探针 + 视觉基线 |
| 用户层 > 主题层的语义被误解 | 不改优先级；文档写清「字体只写在主题」，`describe-appearance` 显示来源 |
| 运行时更新窗格碰坏 CLIM（grafted/未 graft、自绘窗格） | 逐窗格 `with-noted-errors`，只改 text style，不重建 session；失败只跳过 |
| 聊天转录重建丢光标/滚动 | 只改 view profile + 失效版面，不重建 session；探针查 caret/scroll |
| 主题切换重画两次/变慢 | 字体与颜色合并在一次 `note-theme-change`；重复 apply 幂等；加耗时探针 |
| `define-font-profile` 兼容性 | 保留 API；TF1.1 保证不被 apply 重置；文档写「优先用设置」 |
| 用户配置在工作区外 | 迁移由人工窗口做；仓库只留示例；结果里写清改了什么 |
| 与 IS1/其他窗口抢文件 | 只动 GUI 字体/主题文件；共享文件由 TF1.4 收口 |

---

## 8. 结果（2026-12-08）

### 8.1 设计决策（TF1.0）

**选 B（不新增显式 face 设置）**：`fc-match` 查询已经带回 `.ttc` 集合内的 index
（Noto CJK 的 SC 是 index 2），主题写 `:body-font-family "Noto Serif CJK SC"` 就能
拿到正确的 SC 脸；`define-font-profile` 保留为显式 face/运行时逃生口，TF1.1 让它
不再被 `apply-appearance` 重置。因此不新增 `:body-font-faces` / `:chat-font-faces`
数据设置；A 方案（face 也进设置）记为后续可选。

### 8.2 改了哪些文件

| 文件 | 改动 |
| :--- | :--- |
| `dev/probes/check-theme-fonts.lisp`（新） | TF1.0 审计固化 + 验收：26 项（用户层 > 主题层、手工 profile 不被 apply 重置、主题聊天族 → `*CHAT-TEXT-STYLE*`、只设代码族时 `:PROSE` 的 code-family、CJK bold-italic → bold、`EIKONAL_FONT_PROFILE=prose` 的 metrics、frame 前/后/切换/停用主题的六个窗格、只读 document 刷新保留 view profile） |
| `code/gui/clim-esa/base/cjk-font.lisp` | `font-profile` 加 `manual`；`define-font-profile` 缺省 `:manual t`；`install-body-font` / `install-chat-font` / `install-chat-code-font` 在没设族且 profile 手工时不动映射；`%install-font-family` 先卸后装、没有斜体脸时 bold-italic 回退 bold；`install-font-profiles` 不改手工 profile，`:PROSE` 的 code-family 指 `:CHAT-CODE`（只设代码族也生效） |
| `code/gui/clim-esa/base/ui-font.lisp` | `:UI` 手工 profile 保护；改用带 index 的 `%fontconfig-face`（`.ttc` 不再固定 index 0） |
| `code/gui/clim-esa/base/ui-scale.lisp` | 新增 `refresh-chat-text-style`（setter/apply 共用）；`EIKONAL_FONT_PROFILE=prose` 给 `:chat` 带 `:metrics :proportional`；三个字体 setter 末尾更新已开窗格 |
| `code/gui/clim-esa/base/appearance-ui.lisp` | `apply-font-state`：face → profile → text style → 窗格 → 一次重画；`refresh-font-appearance` 变别名；中间 install 不再各自整帧重画 |
| `code/gui/clim-esa/base/global-command-table.lisp` | `apply-font-state-to-panes`：聊天输入/实时、底栏、迷你缓冲的 text style，聊天转录的 view profile；`%font-state-frames` 在主题钩子不在命令上下文时向 frame manager 要所有 frame；`refresh-font-state-after-change` 接受显式 frame 并按 frame 重画 |
| `code/gui/clim-esa/document-surface-layout.lisp` | 主题换族过程中 `:chat/:prose/:ui` 可能瞬时未注册：回 `:fix`；code-family 查找对 NIL profile 容错 |
| `code/gui/clim-esa/document-editor.lisp` | `refresh-read-only-document-session` 复制 `view-font-profile`（TF1 #11） |
| `code/gui/clim-esa/chat/chat-commands-document.lisp` | `C-c C-d` 的 Chat Document 窗口用 `chat-transcript-font-profile`（`:CHAT`/`:PROSE`） |
| `documentation/theme.md`、`documentation/command-layer.md`、`examples/eikonal-default-theme.lisp` | 字体设置、metrics、code-family、运行时生效、user > theme 的说明；示例补三项字体设置 |
| `documentation/restore-drill.md`、`documentation/status.md` | 校正 `run.sh` 默认目录/包路径（TF1 #15） |

### 8.3 跑过的命令与数字

- `dev/probes/check-theme-fonts.lisp`：**26 / 0**。改前（未实现时）同一探针
  **6 项红**，并且运行中启主题会在 frame 线程抛
  `can't map the text style :CHAT :ROMAN 18`（映射先卸后装、窗格还指旧族）。
  改前红的六项：手工 profile 的 face、手工 profile 的 metrics、`*CHAT-TEXT-STYLE*`
  跟主题、`:PROSE` 的 code-family、CJK bold-italic、`EIKONAL_FONT_PROFILE=prose`
  的 metrics。
- `dev/probes/check-font-scopes.lisp`：**28 / 0**（字体作用域无回归）。
- `eikonal.document` 套件：**90 / 90**。
- `make smoke`：**22 / 0**。
- `make test`：核心数据检查 **383 / 0**（`@@@ TEST-OK`）；命令随后在
  typesetting 套件处 `TEST-FAILED`，失败项是 `TYPESETTING/SNAPSHOTS` 的行宽/行高
  快照（16 vs 18、34 vs 36），来自工作树里**另一条未提交的 typesetting 改动**
  （`code/typesetting/engine.lisp` 的 marker/card padding 让行内宽），与本任务无关；
  TF1 的文件不碰 typesetting。
- 截图：`.scratch/tf1-theme-serif.ppm` / `tf1-theme-default.ppm`（同尺寸 1120×910），
  像素差 **2073**；serif 主题下聊天输入/实时 `:CHAT`、底栏/迷你缓冲 `:CHAT-CODE`、
  转录 `:CHAT`，停用主题后回到默认族，无未处理错误。

### 8.4 语义

- **单一应用路径**：`设置 / setter / 主题启停 / 启动` → `apply-font-state`
  （face → profile → text style → 窗格 → 一次重画）。`refresh-font-appearance`
  保留为别名；`install-*` 不再各自整帧重画。
- **手工 profile 稳定**：`define-font-profile` 默认 `:manual t`；
  `apply-appearance`/主题启停只更新派生 profile（`:fix`/`:chat`/`:prose`/`:ui`），
  手工定义原样保留；显式 setter 仍能改它。
- **运行中生效**：已开窗口的聊天输入/实时、底栏、迷你缓冲改 `pane-text-style`，
  聊天转录只换 view profile + 失效版面（不重建 session，保光标/滚动/选区）；
  主题钩子不在命令上下文时按 frame manager 找所有 frame，逐个重画。
- **聊天代码族独立**：只设 `:chat-code-font-family` 也会进 `:PROSE` 的
  code-family；聊天转录没设正文族时代码 run 不落回 `:FIX`。
- **粗斜体**：族没有斜体脸时（Noto CJK），bold-italic 用 bold 那份，不再退回 Regular。
- **切换/停用主题**：旧 `:CHAT` 映射先卸后装，窗格不会停在“已卸载的族”上；
  探针覆盖 Serif→Sans Mono→default 的切换。

### 8.5 遗留 / 未做

- **A 方案（显式 `.ttc` face 设置）未做**：`fc-match` 已带 index，主题用族名即可；
  需要「同一族不同 index 精确指定」时再开。
- **TF1.4 用户迁移**：仓库内只改示例/文档；`~/.eikonal.d/config.lisp` 仍用
  `set-*-font-family`（`:user` 层压过主题），迁移到主题文件由人工做——现在的
  代码下两者同时设时 config 赢（既有语义），不会静默重置。
- **TF1.5**：部分安装前先卸载（#16a）、UI 带 index（#16b）已做；主题切换耗时
  没有单独基准，只保证一次重画。
- `make test-fast`/`make test` 的 typesetting 快照红是并发未提交改动，待那条
  工作落地后单独复核。

已知的**临时缓解**（不属于 TF1 实现，先记着）：把 `config.lisp` 里的
`define-font-profile :fix` 移到末尾 `load-theme` **之后**，正文 Noto Serif 在
本次启动就不会被 `apply-appearance` 重置；运行中切主题仍会重置，直到 TF1.1 修好。

---

## 9. 二次审查补充（2026-12-08 11:21，review follow-up）

> 来源：2026-12-08 11:21 对字体接线未提交改动的独立审查（快照含 11:20 的输入框
> 版心修复）。**只做审计，未改代码。** 下面只列与 §0 的 1–9 条不重复的发现；修复
> 都挂到已有的 TF1.x，不另开窗口抢同一批文件。

### 9.1 补充发现

| # | 事实 | 位置 | 证据 |
| :--- | :--- | :--- | :--- |
| 10 | `:chat-code` 只挂在 `:chat` profile 的 `code-family` 上。没设聊天正文族时转录走 `:prose`，`:prose` 的 `code-family` 是 NIL，代码 run 落回 `:fix`；单独 `(set-chat-code-font-family "JetBrains Mono")` 对聊天代码无效 | [cjk-font.lisp:409-417](../../code/gui/clim-esa/base/cjk-font.lisp#L409-L417)、[document-surface-layout.lisp:381-384](../../code/gui/clim-esa/document-surface-layout.lisp#L381-L384)、[ui-scale.lisp:288-295](../../code/gui/clim-esa/base/ui-scale.lisp#L288-L295) | 代码审计；与 `SET-CHAT-CODE-FONT-FAMILY` 的 docstring 不符 |
| 11 | `C-c C-d` 的 Chat Document 窗口走 `open-read-only-document-session`（mode `:prose`），不走 `MAKE-CHAT-TRANSCRIPT-SESSION`；它有 builder，每 0.5s 的 `REFRESH-READ-ONLY-DOCUMENT-SESSION` 只复制 caret/selection/scroll，**不复制 `view-font-profile`**，手动 `M-x set-font-profile` 也会在 0.5s 内丢 | [chat-commands-document.lisp:14-34](../../code/gui/clim-esa/chat/chat-commands-document.lisp#L14-L34)、[document-editor.lisp:152-170](../../code/gui/clim-esa/document-editor.lisp#L152-L170) | 代码审计；建议加探针：同一会话在 C-c C-d 用 :chat/:chat-code |
| 12 | 主题在 frame **前**启用时 `*chat-text-style*` 仍是 `:FIX`（输入/实时不换族），只有转录的 view profile 变 `:CHAT`；frame **后**启用时所有已有 pane 都不更新（`*chat-text-style*` :FIX、minibuffer :FIX、info :UI、input/live :FIX、transcript view profile 仍 :PROSE） | [appearance-ui.lisp:99-111](../../code/gui/clim-esa/base/appearance-ui.lisp#L99-L111)、[chat.lisp:194](../../code/gui/clim-esa/chat/chat.lisp#L194)、[chat-live-pane.lisp:296](../../code/gui/clim-esa/chat/chat-live-pane.lisp#L296) | 离屏实测矩阵（2026-12-08 11:21）；§0 #3/#4 的补充证据 |
| 13 | `%INSTALL-FONT-FAMILY` 对 bold-italic 用 `:style=Bold Italic`；`fc-match` 对 Noto Serif CJK SC 实测返回 Regular index 2，所以 `***text***` 在聊天正文里既不加粗也不倾斜。config 的 `:fix` 反而显式把 bold-italic 指到 Bold | [cjk-font.lisp:102-130](../../code/gui/clim-esa/base/cjk-font.lisp#L102-L130) | `fc-match -f "%{file}\t%{index}\t%{style}"` 实测 |
| 14 | `EIKONAL_FONT_PROFILE=prose` 调 `SET-CHAT-FONT-FAMILY "Noto Serif CJK SC"` 没传 `:metrics :proportional` → 衬线聊天配 0.32 等宽行距 | [ui-scale.lisp:368-386](../../code/gui/clim-esa/base/ui-scale.lisp#L368-L386) | 代码审计；与 `:chat-font-metrics` 新 API 不一致 |
| 15 | `run.sh` 默认目录/包路径已改，但 [restore-drill.md:58-59](../restore-drill.md#L58-L59)、[:80](../restore-drill.md#L80)、[status.md:319](../status.md#L319) 仍写旧语义（「工作区根才是默认目录」「`EIKONAL_PACKAGE_PATH=EIKONAL_DIRECTORY`」） | [run.sh:76-112](../../run.sh#L76-L112)、[restore-drill.md](../restore-drill.md)、[status.md](../status.md) | 代码/文档对照；与字体无关，随 TF1.4 文档窗口顺手收 |
| 16 | 小项：`%INSTALL-FONT-FAMILY` 部分失败时只 `count=0` 才清旧 face；`INSTALL-UI-FONT` 仍用 `find-fontconfig-font`（index 0），`:ui-font-family` 指 `.ttc` 会拿 JP 脸；`SET-CHAT-CODE-FONT-FAMILY` 的 NIL 返回值与 docstring「face 数」不符 | [cjk-font.lisp:102-130](../../code/gui/clim-esa/base/cjk-font.lisp#L102-L130)、[ui-font.lisp:45-73](../../code/gui/clim-esa/base/ui-font.lisp#L45-L73)、[ui-scale.lisp:319-334](../../code/gui/clim-esa/base/ui-scale.lisp#L319-L334) | 代码审计 |

### 9.2 挂到现有工作项

- **TF1.0**：`check-theme-fonts.lisp` 增加改前为红的检查：
  - 只设 code 族（#10）→ 聊天转录代码 run 应为 `:CHAT-CODE`；
  - Chat Document 窗口（#11）→ 连续 3 个 tick 后 view profile 仍是 `:CHAT`；
  - 主题在 frame 前/后启用（#12）→ 9.4 的五个窗格逐一断言；
  - bold-italic（#13）→ `(:chat :bold-italic)` 映射到 Bold 文件；
  - `EIKONAL_FONT_PROFILE=prose`（#14）→ `:chat` profile metrics `:PROPORTIONAL`；
  - `run.sh` 文档（#15）→ 只做文档对照，不进自动探针。
- **TF1.1**：`:chat-code` 的 code-family 解析独立于正文 profile（#10）；bold-italic 回退到 bold face（#13）。
- **TF1.2**：`apply-font-state` 里补 `EIKONAL_FONT_PROFILE=prose` 的 metrics（#14）；重算 `*chat-text-style*`（#12）。
- **TF1.3**：Chat Document 窗口用同一 profile（#11）；`REFRESH-READ-ONLY-DOCUMENT-SESSION` 复制 `view-font-profile`（#11）；已有 pane 的 text style 更新矩阵（#12）。
- **TF1.4**：`restore-drill.md` / `status.md` 随 `run.sh` 一并校正（#15）。
- **TF1.5**：部分 face 安装先 uninstall（#16）；`install-ui-font` 改用带 index 的解析（#16）。

### 9.3 拥有文件补充

| 工作项 | 追加拥有文件 |
| :--- | :--- |
| TF1.3 | `code/gui/clim-esa/document-editor.lisp`、`code/gui/clim-esa/chat/chat-commands-document.lisp` |
| TF1.4 | `documentation/restore-drill.md`、`documentation/status.md` |
| TF1.5 | `code/gui/clim-esa/base/ui-font.lisp` |

### 9.4 验收补充（加到 §4）

- [ ] 只设 `:chat-code-font-family` 时，聊天转录/输入/实时的代码 run 都用 `:CHAT-CODE`。
- [ ] `C-c C-d` 的 Chat Document 窗口与主转录同族；`M-x set-font-profile` 在 0.5s tick 后仍保留。
- [ ] 主题在 frame 前启用：编辑区/聊天转录/输入/实时/底栏/迷你缓冲六个位置逐项正确；frame 后启用：同样即时更新。
- [ ] `***text***` 在聊天正文里至少保住粗体（bold-italic → bold）。
- [ ] `EIKONAL_FONT_PROFILE=prose` 时 `:chat` profile metrics 是 `:PROPORTIONAL`。
- [ ] `run.sh` 的四个文档入口（README/package-system/restore-drill/status）口径一致。

### 9.5 顺序与工作量

`TF1.0`（先把 #10–#14 的探针写成红）→ `TF1.1` / `TF1.2`（同一批 profile 派生，建议一个窗口）→ `TF1.3`（运行中 + Chat Document）→ `TF1.4`（文档/迁移）→ `TF1.5`。
#11 的 `refresh-read-only-document-session` 复制 profile 可先单独做（低风险，不依赖 A/B 决策）。
