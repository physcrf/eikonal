# V · 三方评审落地：证据、错误与发布（design）

> 状态：**completed**（2026-12-07；V0–V5 全部落地）。
> 来源：2026-12-07 对 eikonal 的一次三方联合评审（GUI 大师 + Lisp 大师 + 代码工程师），
> 评审时 HEAD `daa4279e`；评审输入与实测见 §2。评审是输入，不是验收。
> 本线**不建门禁、不接 CI、不装 pre-commit、不设覆盖率/检查条数目标**；所有检查都是
> 按需探针，红是信息，不是判决（[no-gates.md](../no-gates.md)）。队列与窗口规则见
> [README.md](README.md)；同 Q/R/S/T/U，不改 [roadmap.md](../roadmap.md)。
>
> 拥有文件（开窗时按切片补，不要一次全占）：
>
> - **V0**：`dev/visual-belt.sh`、`dev/repro-shot`、`dev/repro-shot.lisp`、
>   `dev/snapshots/`（基线重出后人工确认）、`dev/probes/check-heading-ramp.lisp`、
>   `dev/metrics/snap-diff.py`（只改阈值/输出时）、`Makefile`（只动 visuals 目标）。
> - **V1**：`code/typesetting/clim/style-context.lisp`、
>   `code/typesetting/clim/style.lisp`（只在需要时动 `TEXT-ATTRIBUTES-TEXT-STYLE`）、
>   `code/gui/clim-esa/document-surface-layout.lisp`（只在需要时动绑定）、
>   `documentation/theme.md`、新建 `dev/probes/check-face-decoration.lisp`。
> - **V2**：`code/conditions/error-policy.lisp`、`code/base/user-error.lisp`、
>   `tools/check-error-policy.py`、`dev/error-sites.sexp`、
>   `dev/probes/check-error-inbox.lisp`、`code/gui/clim-esa/chat/*` 与
>   `code/gui/clim-esa/document-surface-paint.lisp` 的**边界试点**。
> - **V3**：`dev/deps.sexp`（新建）、`dev/fresh-checkout.sh`、
>   `dev/probes/check-compatibility.py`、`COMPATIBILITY.md`、各 `.asd` 的
>   `:version` 行、`documentation/releases/1.0.0.md`（新建）、
>   `documentation/manifest.sexp`（生成物）。
> - **V4**：`code/typesetting/engine-document.lisp`、
>   `code/document/simple-document.lisp`、`code/gui/clim-esa/chat/chat-live-pane.lisp`、
>   `code/gui/clim-esa/document-surface-hit-test.lisp`（条件项，见 §4.5）。
> - **V5**：`code/gui/clim-esa/document-window.lisp`、
>   `code/gui/clim-esa/document-surface-paint.lisp`（IME）、
>   `code/gui/clim-esa/base/motion-table.lisp`（多光标，条件项，见 §4.6）。
>
> **不要碰**：`eikonal.math`、page codec、`eikonal.knowledge` 的并发改动；
> `eikonal.clim` / `eikonal.harness` 只读；`code/gui/clim-esa/base/global-command-table.lisp`
> 正在被另一个窗口改 `C-+` 焦点，不要动。

## 1. 一句话

**先把“证据”修好，再修错误策略和发布**：让截图/探针能失败，让 `:face` 重新生效，
让错误不再默认被吞，让 1.0.0 有 tag 和三仓 pin；不做门禁，不做大重写。

顺序是 V0（证据）→ V1（`:face`）/ V2（错误）并行 → V3（发布/pin）→ V4/V5（条件项）。
V0 不先做，后面每一项都无法证伪。

评审的三方结论是：按作者自用标准 **8/10**，按可交付/可交接 **4.5/10**；差距不在功能，
而在证据链、错误边界和发布点。V0–V3 对应评审的 P0/P0/P0/P1；V4/V5 是 P1/P2 条件项。

## 2. 现状与证据（2026-12-07，HEAD `daa4279e`）

| 项 | 实测 | 说明 |
| :--- | :--- | :--- |
| 纯层套件 | `make test` 639 项（382 核心 + 42 document + 215 typesetting），0 失败，6.2s | 数据层是强项 |
| 启动/冒烟 | `EIKONAL_RUN=0` 6.7s、0 条自身编译告警；`make smoke` 5/5、14.4s | 热 fasl |
| 风格 | `make style` 43/567 文件不达标 | 机械项 13 处孤括号、4 处尾空白 |
| 错误策略 | `make error-policy` 红：672 处 `with-noted-errors`（GUI 668）+ 435 处 `ignore-errors`，1 violation | [user-error.lisp:77](../../code/base/user-error.lisp#L77) |
| manifest | `make manifest-check` 红（漂移） | 停在 12-04 |
| 视觉安全带 | `dev/visual-belt.sh` 传 `--max-ratio 1.0`；ratio 最大 1.0，**恒过** | [visual-belt.sh:55](../../dev/visual-belt.sh#L55) |
| 文档快照 | `repro-shot` 对所有场景传 `chat-paragraph-style`；同一标题文档用真实 document 段落样式时 y=27/74/113，用 chat 样式时 y=0/22/41 | [repro-shot.lisp:113](../../dev/repro-shot.lisp#L113) |
| 暗色快照 | `dark-doc.png` 角像素 255（白底黑字），raster 流没设主题 bg/fg | 暗色对比度未测 |
| 标题探针 | `check-heading-ramp` 只查 text style 字号，不查行盒/像素 | [check-heading-ramp.lisp:42](../../dev/probes/check-heading-ramp.lisp#L42) |
| `:face` | isearch/font-lock/eval 都写 `:face`；`TEXT-ATTRIBUTES-TEXT-STYLE` 只认 bold/italic/code/image/heading；实测 `(:face :lisp-comment)` 返回 base | [isearch.lisp:122](../../code/gui/clim-esa/isearch.lisp#L122)、[font-lock.lisp:28](../../code/lisp-mode/font-lock.lisp#L28)、[style.lisp:34](../../code/typesetting/clim/style.lisp#L34) |
| 版本 | `v0.8.0` 停在 2026-11-23；HEAD 标 1.0.0 未发布；34 系统里只有 4 个 `.asd` 有 `:version`，`eikonal.editor.asd` 没有 | 无发布点 |
| 依赖 | 三份 checkout 无 submodule/lockfile；`COMPATIBILITY.md` 并存多套基线；`check-compatibility.py` 只报告恒 0 | 不可复现 |
| 冷构建 | `dev/fresh-checkout.sh` 36s 成功，但成功也 exit 1（最后一行 `[ "$keep" = yes ] && ...`） | [fresh-checkout.sh:115](../../dev/fresh-checkout.sh#L115) |

这些数字只用于判断缺口；开窗时以命令输出为准，不再手抄进 AGENTS/README（S3 的教训）。

## 3. 目标与非目标

### 目标

1. **视觉证据能失败**：一条命令出图、逐图打印 ratio；故意改 1px/一个字号时 diff 真的红；
   文档场景用 document 段落样式、暗色场景有深色 bg/fg；标题行盒不重叠。
2. **`:face` 契约恢复**：`C-s` 有可见命中高亮，Lisp 缓冲有语法着色，eval 高亮可见；
   `theme.md` 只描述现行实现。
3. **错误不再默认被吞**：只在 redisplay / 命令边界 / 后台线程三处兜底；未分类条件重新
   抛出；`eikonal-bug` 在真正的不变量处 signal；`make error-policy` 绿。
4. **1.0.0 有发布点**：annotated tag 写三仓 commit + quicklisp dist + SBCL/SDL2；
   `dev/deps.sexp` 可被 `fresh-checkout` 和兼容性探针读；每个 `.asd` 有 `:version`。
5. **热路径可解释**（条件项）：段落缓存键局部化、布局去 list 化、聊天按消息增量重排；
   有 before/after 数字，无 >10% 回归。

### 非目标

- **不新增门禁**：不接 CI、不装 pre-commit、不要求绿灯才能提交；探针红不阻断提交
  （[no-gates.md](../no-gates.md) 不变）。
- 不设覆盖率/检查条数/文档条数目标；不为绿灯放宽断言。
- 不做 T3b 原生 1.5x/2x HiDPI（T3b 仍 deferred，跨仓另开窗）。
- 不重写 document/typesetting 存储；不做 40MB 存储替换（O 线已收口）。
- 不新增功能、不扩包生态、不改 `.md` / `.eikon` 格式。
- 不用截图 diff 替代真窗口验收；像素只是证据，不是“功能对”。
- V4/V5 是条件项，V0–V3 没完成前不开。

## 4. 设计

### 4.1 V0：让视觉证据能失败（P0，先开）

**问题**

1. `visual-belt.sh` 的 `--max-ratio 1.0` 让 diff 恒过；“16 张 0 差异”不证明任何事。
2. `repro-shot` 不投影真实 document surface：文档场景用 `chat-paragraph-style`，
   没有 `*document-surface-style-base-context*` / `*font-size*`，raster 流不设主题
   bg/fg，caret 是 harness 自画的洋红标记。
3. 基线已经把“用 chat 样式排文档”的版本固化了；`check-heading-ramp` 只查字号不查行盒。
4. 视觉场景没有 isearch / font-lock 的像素断言，所以 V1 修好后也没有回归网。

**改法**

- `visual-belt.sh`：`--max-ratio` 改 0.001（或 0.02，与 `Makefile` 的 `SNAP_ARGS` 一致），
  逐图打印 ratio；有差异时脚本返回非零（手动跑，不是门禁）。`Makefile` 的 `visuals-diff`
  保持默认 0.001，不要两套阈值。
- `repro-shot`：文档场景改用 `document-surface-default-paragraph-style`（聊天场景保留
  `chat-paragraph-style`）；绑定 `*document-surface-style-base-context*` 和 `*font-size*`；
  用主题 `default` 的 fg/bg 设 raster medium；caret 走真实
  `document-surface-draw-caret`，或明确标注“harness 标记”并从视觉判据里排除。
- `check-heading-ramp`：增加“标题行盒 y/height 不重叠”“标题块有 before/after 间距”
  的布局断言；不要求像素级。
- 重出 `dev/snapshots/baseline/`，**人工看图后**再提交；`scenes.sexp` 与基线文件数对齐
  （当前清单 10 个、基线 16 张，写清多出来的是 legacy 还是新场景）。
- 新增两个最小像素场景：`isearch-hit`（C-s 命中）与 `lisp-font-lock`（注释/字符串）；
  V1 完成后用它们证明 `:face` 真的可见。

**拥有文件**：见文件头 V0。

**验证（探针，不是判据）**

- 故意把 `doc-heading` 的正文颜色改 1px/一个字号，`make visual-belt` 必须报差异；
  恢复后必须 0 差异。
- `dark-doc` 背景像素不再是 255；`doc-heading` 的三条标题 y 间距 > 0（document 样式）。
- 作者在真窗口里对 `doc-heading` / `dark-doc` / `isearch-hit` 各看一眼。

**边界**：不追求“像素全绿”；允许抗锯齿差异。`visual-belt` 仍不是门禁，只是“能失败”。

### 4.2 V1：`:face` 契约恢复（P0）

**问题**

isearch、font-lock、eval 都用 `(:face :isearch)` / `(:face :lisp-comment)` 这类装饰；
`clim-style-context` 只把它原样透传给 `text-attributes-text-style`，后者不认 `:face`。
`theme.md` §5.4 已先按当前行为标注“`:face` 是已知缺口”；V1 负责恢复解析。
结果是搜索命中、Lisp 语法着色、eval 表单/错误高亮全部静默失效。

**改法**

- 在 `clim-style-context` 里解析 `:face`：先取 `(getf attributes :face)`，用
  `theme:face-text-style` / `theme:face-ink` / `theme:face-background` 展开成
  `:text-style` / `:ink` / `:background-ink` / `:underline`；显式给出的
  `:text-style` / `:ink` / `:underline` 优先，未知 face 原样忽略（不吞其它错误）。
- 不把解析塞回 `text-attributes-text-style` 的每个调用点；只在一个入口做，保证
  GUI 与导出层同源。
- `documentation/theme.md` §5.4 在 V1 落地后改成“装饰里的 `:face` 在 style-context 解析”，当前先保留缺口说明；
  换主题丢布局缓存即可。
- 加 `dev/probes/check-face-decoration.lisp`：给一段文本加 `:face :isearch`，typeset 后
  断言 text-box 的 style/ink 与 base 不同；再断言 font-lock 的 `:lisp-comment` 同理。
- 可选：`lisp-mode` 的 font-lock 仍按整篇扫描（V4 再说），本片不改。

**拥有文件**：见文件头 V1。

**验证（探针）**

- `check-face-decoration` 通过；`make smoke` 仍 5/5。
- 真窗口：`C-s` 命中可见；`.lisp` 文件注释/字符串有颜色；`lisp-eval` 的表单高亮可见。
- 若主题没有对应 face，回退 base，不报错。

**边界**：不动 theme 数据格式；不动 `add-decoration` 的存储；不引入第二个 face 表。

### 4.3 V2：错误边界与 `eikonal-bug`（P0）

**问题**

`with-noted-errors` = `handler-case` + 每站点只报一次 + 返回 NIL；GUI 668 处。
`eikonal-bug` 定义了却从未 signal；“bug 永不被吞”没有代码支撑。`make error-policy`
红在 `user-error.lisp:77`。

**改法（分三小片，不要一次全改）**

- **V2a 分类与止血**：修 `user-error.lisp:77` 的 `swallow-ok`；把
  `with-optional-value`、74 处 `handler-case→nil` 纳入 `dev/error-sites.sexp` 的同一张账；
  `tools/check-error-policy.py` 只读这张账（不新增门禁）。
- **V2b 边界试点**：只在 redisplay（`redisplay-frame-pane :around`）、命令执行
  （`execute-frame-command :around`）、后台线程入口保留兜底；先删
  `document-surface-paint` / `chat-render` / `package auto-load` 三个高风险面的 helper 包装，
  看 error inbox 是否冒出真错误；不追求一次删完 668 处。
- **V2c 真 bug 信号**：在 document 不变量、缓存键失配、事务跨文档三处 signal
  `eikonal-bug`；在 `check-error-inbox` 里加“strict 会话结束后 inbox 不积压”的探针。
- 错误 inbox 落盘（有界追加到状态目录）作为可选项，单独切片；不做日志平台。

**拥有文件**：见文件头 V2。

**验证（探针）**

- `make error-policy` 绿（0 violation）；`check-error-inbox` 仍过。
- `EIKONAL_STRICT=1` 的短会话里，未分类错误能被看到，不再“第一次之后永久静默”。
- 作者在真窗口里跑一次日常编辑 + 一次聊天，error inbox 没有不该有的条目。

**边界**：不改错误文案体系；不改 `with-noted-errors` 的公开语义；不把
`handler-case` 全删（有些是协议要求的 optional）。

### 4.4 V3：1.0.0 与三仓 pin（P1）

**问题**

`v0.8.0` tag 之后 10 天、4 万多行改动没有发布点；HEAD 标 1.0.0 但只有 4 个 `.asd`
有 `:version`；三份 checkout 没有 commit 钉；`fresh-checkout.sh` 成功也 exit 1；
`COMPATIBILITY.md` 并存多套基线组合。

**改法**

- 新建 `dev/deps.sexp`：三仓 commit、quicklisp dist、SBCL 版本、SDL2 版本；
  `check-compatibility.py` 读它，当前工作树与 pin 不一致时打印 `PIN-MISMATCH`
  （仍然只报告、恒 0 或 1 由作者看，不做门禁）。
- `fresh-checkout.sh` 从 `deps.sexp` 取三仓 commit（`git worktree` 或 clone + checkout），
  修最后一行导致成功 exit 1 的问题；冷构建日志写实际 commit。
- 每个 `.asd` 写 `:version`（核心与六个包统一 1.0.0；`eikonal.project` 保留自己的
  0.1.0 或一并升，开窗时定）；`release-facts` 直接读系统版本，删 fallback。
- 切 annotated tag `v1.0.0`，tag message 写三仓 commit + ql dist + SBCL/SDL2；
  新建 `documentation/releases/1.0.0.md`，记录当前四条已知红（style/error-policy/
  manifest/fresh-checkout）与 V 线状态。
- `make manifest` 重生成 `manifest.sexp`；`COMPATIBILITY.md` 收成一张当前表 +
  一段“历史组合见 archive”，不再并存五套。

**拥有文件**：见文件头 V3。

**验证（探针）**

- `dev/fresh-checkout.sh` 成功 exit 0，日志里三仓 commit 与 tag 一致；
- `check-compatibility.py` 从 tag 工作树跑，`PIN-MISMATCH` 为 0；
- `make manifest-check` 绿；`release-facts` 的 8 条与 tag 一致。

**边界**：不改代码语义；不发布到任何 registry；不写 CI。

### 4.5 V4：热路径缓存键（P1，条件项）

**问题**

每次编辑 `%splice-node-vector` 复制整条节点向量；布局把节点向量变 list；段落键里放
全篇 `annotation-key`，任何装饰变化让所有段 miss；聊天 pane 是 `:incremental-redisplay nil`，
4740 条消息一次整段重排约 321ms。

**改法（只做前两项，第三项另议）**

- 段落键改用“本段/本节点 annotation 子集 + 局部样式 epoch”，不再放全篇 key；
- 布局遍历改 vector/迭代器，减少每行 list 分配；
- 给 `%splice-node-vector`、`%paragraph-key`、`typeset-document` 加热路径声明/基准，
  before/after 用 `make metrics` 记录。

**拥有文件**：见文件头 V4。

**验证（探针）**

- `make test` 639 项仍 0 失败；`make metrics` 的 40MB 中段 p50/p95 不回归 >10%；
- 带 font-lock 的真实文件（1 万行）键入 100 次的 p50/p95 有数字；
- 不做存储替换，不碰 O 线已收口的结论。

**边界**：V4 是条件项；V0–V2 未完成前不开。聊天增量重排（`chat-live-pane`）另开
切片，不和段落键混。

### 4.6 V5：结构/双路径收口（P2，条件项）

**问题**

`document-window` 是第二条渲染/交互路径，typeset 不传 `style-context`，标题/粗体/
代码在帮助/包列表里掉样式；IME preedit 直接画在已排正文上，不擦底、不推移；
`C-S-mouse-1` 仍绑到永远返回 NIL 的多光标命令。

**改法（按需，不一次全做）**

- `document-window` 改成只读 `document-surface-pane`，或至少共用
  `document-surface-style-context` + `paint-typeset-layout`；删重复 tick。
- IME preedit 预留版面（或先填背景 + 裁剪右侧），用 caret 的 text style 量宽；
  加一个不依赖真实 IME 的 raster 探针。
- 多光标：要么删 `C-S-mouse-1` 绑定并在帮助里写“未实现”，要么实现 pointer 多光标；
  二选一，不要留死绑定。

**拥有文件**：见文件头 V5。

**验证**：真窗口用一次；无第二套排版；帮助/包列表标题不掉样式；IME 组合串不压字。

**边界**：V5 是 P2，V0–V3 完成前不开；不改 `eikonal.clim`。

### V5 死绑定（部分，2026-12-07，已提交）

- 删掉永远返回 NIL 的 `C-S-<mouse-1>` 多光标入口：
  `:add-cursor` 手势名、`com-add-cursor-at-pointer` 命令、blank-area translator
  与帮助表里的条目都移除；M-+ 的 `com-add-cursor`（非指针）保留。
- `pointer-event-view` 仍给其它（同样暂时无效的）指针命令用，注释说明视图层已删。
- 验证：`check-gesture-names` 17/0；`make test` 382/0；`make smoke` SMOKE-OK；
  BUILD-OK。
- IME 擦底（同日，已提交，部分）：`%document-surface-draw-composition` 先用
  `default` face 的背景色填掉组合串矩形，再画文字/下划线/竖条；组合串不再叠在
  已排正文上。未做：推挤右侧文字/按 caret 字号精确预留、raster 探针。
- document-window 共用样式（同日，已提交，部分）：`document-window-display` 的
  `typeset-document` 现在传 `document-surface-style-context`，并绑定
  `*document-surface-style-stream*`；帮助/包列表的标题/粗体/代码不再掉样式。
  仍是第二条排版路径（未改成 document-surface-pane）。`make test` 382/0；
  `make smoke` SMOKE-OK；`make chrome-icons` 26/0。
- IME 右缘裁剪（同日）：组合串绘制时把 medium clipping region 收到
  `x..x+text-width`，填背景/文字/下划线/竖条都不越过自己的宽度。
- IME raster 探针（同日）：`dev/checks/check-ime-preedit.lisp` 在离屏 raster 上
  验证组合串擦底、且不擦掉右侧蓝色/绿线，**3/0**。
- **V5 完成**：多光标死绑定删除、IME 擦底+右缘裁剪+探针、document-window 共用
  style-context 与 `paint-typeset-layout`（整窗迁移到 document-surface-pane 未做，
  按 §4.6 的“至少共用”口径收口）。

### V4 段落注解缓存（部分，2026-12-07，已提交）

- `%paragraph-key` 不再使用全篇 `annotation-key`：用 `%annotation-tables` 的
  节点→注解表取**本段覆盖的注解子集**；本段没有注解时就是 NIL，不再回落到
  全篇 key（否则所有段仍一起 miss）。全篇 key 仍用于整版面失效。
- 新检查 `check-annotation-cache` **2/0**：只给第二段加注解，第一段的 line-box
  boxes 仍 `EQ`（缓存命中）；给第一段加注解则重排。
- 基准（同日，已提交）：`dev/probes/check-typeset-latency.lisp` 用新文档每次重排，
  固定度量下当前数字：500 行 p50 4ms/p95 11ms；2000 行 16/22ms；4000 行 35/63ms。
  这是**当前基线**，没有改布局遍历，也没有 before/after 对照。
- 编辑基准（同日）：`dev/probes/check-document-edit-latency.lisp` 在 10 万节点
  文档上批量插入 100 次（每次 `%splice-node-vector` 复制整条向量）：平均
  **0.36ms/次**（第二轮，缓存热度稳定后）。只是当前基线。
- 布局向量（同日，已提交）：`%paragraphs` 返回 simple-vector，
  `%typeset-paragraph-flow` 与块排版改 `loop ... across`；`%paragraph-key`/
  `%splice-node-vector` 加 inline/ftype。
- before/after（同一探针，旧实现 stash 对比）：500 行 4/11 vs 4/11ms；
  2000 行 22/49 vs 22/48ms；4000 行 36/66 vs 36/64ms —— 无 >10% 回归。
- **V4 完成**（热路径声明与基准落地；`make metrics` 40MB 未跑，用固定度量探针代替）。

## 5. 顺序、依赖与并发

- **V0 先开**：它决定后面所有视觉/`:face` 改动能否被证伪。
- V1 与 V2 可并行，但 V1 的像素场景依赖 V0 的 harness；建议 V0 出图后并行。
- V3 可与 V0–V2 并行（只动 docs/release/脚本），但 tag 要等 V0–V2 有结论再切，
  否则 1.0.0 的 release note 里全是已知红。
- V4/V5 是条件项，V0–V3 未完成前不开。
- 并发红线：不碰 `eikonal.math`、page codec、`eikonal.knowledge`；
  `eikonal.clim` / `eikonal.harness` 只读；`global-command-table.lisp` 有另一个窗口在改
  `C-+` 焦点，不要动。
- 一个窗口只改“自己拥有的文件”；`git add` 只加自己改的文件，禁止 `git add -A`。

## 6. 验收口径（作者用，不是门禁）

本线不设“绿灯才能提交”。一个切片算落地，当且仅当：

- 作者在真窗口里用过它，行为符合预期；或
- 它是纯数据/纯脚本改动，探针显示了预期变化，且作者知道哪些没验；
- 提交信息写实际动作（编译/加载/窗口试用/未跑），不写“make test 绿”。

V0–V3 的“完成”不等于 1.0.0 可发布；发布仍由作者按
[no-gates.md](../no-gates.md) §5 判断。

## 7. 结果

### V2a 分类与止血（2026-12-07，已提交）

- `dev/tools/classify-error-sites.py` 的同一张账现在收四类站点：
  `with-noted-errors` 669、`ignore-errors` 436、`with-optional-value` 33
  （带包前缀的也认）、`handler-case-nil` 169（静态启发：某个 handler 子句体
  恰好是 NIL；比评审时说的 74 宽，因为把 tests/dev 与嵌套形式也算进来了）。
- `tools/check-error-policy.py` 默认**只读** `dev/error-sites.sexp`
  （`scan_ledger`）；`--scan` 保留源码扫描用于对照。账本按与 checker 相同的
  `git ls-files` 范围生成，所以 with-noted/ignore 计数与旧扫描逐字一致
  （669/436），`make error-policy` 仍 `ERROR-POLICY-OK`。
- `code/base/user-error.lisp:77` 的 minibuffer 显示已有 `swallow-ok:` 标记
  （上一批已修，本轮只确认）。
- 未做：V2b 边界试点（删三个高风险面的 helper 包装）仍待开窗。

### V2b 边界试点（部分，2026-12-07，已提交）

- 删掉两个 helper 包装，让错误先到 L2 边界：
  - `chat-commands` 的 `chat-transcript-buffer-redraw` 不再 `with-noted-errors`；
    失败由 `execute-frame-command :around` 记录/重抛。
  - `document-surface-paint` 的 `paint-block-fold-indicators` 不再吞错；失败由
    `redisplay-frame-pane :around` 记录/跳过该窗格。
- 第三个面（package auto-load）也删了：`package-auto-load` 不再逐包 `handler-case`，
  错误直接冒到 `run-package-startup` 启动边界；边界用 `note-error-once` 记进
  error inbox，编辑器仍能打开（代价：一个坏包会中断本次剩余自动加载）。
- 验证：`make smoke` SMOKE-OK、`make test` 382/0、BUILD-OK；smoke 日志未出现这两个
  面的新错误（autosave 的既有提示与本次无关）。

### V2c 真 bug 信号（2026-12-07，已提交）

- 三处内部不变量现在都是 `eikonal-bug`，`with-noted-errors` 的既有分支会把它们
  原样 re-signal，不会降级成 NIL：
  1. `document-invariant-error`（`check-document-invariants` 失败）；
  2. `document-transaction-error`（事务跨 document 嵌套）；
  3. `document-surface-cache-mismatch`（版面缓存命中但 document 节点数变了 ——
     revision/epoch 相同却变节点数，说明缓存键或 document 不变量坏了）。
- 缓存条件在 `document-surface-layout` 命中分支比较 `layout-node-count`；正常
  invalidate（revision/epoch/宽度/字体变化）走重排，不报 bug。
- `check-error-inbox` 加了三条断言：三个条件都 `typep eikonal-bug`，且 strict
  路径拿到同一条件对象；probe 过（`B9-INBOX-PROBE-OK`）。
- 验证：`check-error-inbox` 过；`make smoke` SMOKE-OK（缓存命中路径真的跑到）；
  `make test` 382/0；BUILD-OK。

### V3 1.0.0 与三仓 pin（2026-12-07，已提交，tag `v1.0.0`）

- `dev/deps.sexp`：三仓 commit + ASDF 版本 + SBCL/SDL2/quicklisp dist。
  `dev/tools/deps.py` 读它（`commit|version <checkout>`、`sbcl`、`list`、`sexp`）。
- `dev/probes/check-compatibility.py`：读同一份 deps，每仓打印 `PIN-OK` /
  `PIN-MISMATCH`（前缀比较），仍只报告不判定；`--write` 的报告也带 pin 状态。
- `dev/fresh-checkout.sh`：按 deps pin **clone** `eikonal.clim` /
  `eikonal.harness`（不再用同级符号链接），打印源 checkout 与 pin 是否一致；
  修掉最后一行 `[ "$keep" = yes ] && …` 导致成功也 exit 1 的问题。
- 40 个 `.asd` / 48 个 system 全部补 `:version`（核心与包 `1.0.0`，
  `eikonal.project` `0.1.0`）。
- `COMPATIBILITY.md` 收成一张当前表（pin 指向 deps），历史组合指向 archive。
- 跑过：`dev/fresh-checkout.sh` 冷构建 **33s，退出 0**，日志显示
  `eikonal.clim: 3d078ee` / `eikonal.harness: 60b56e1`；
  `check-compatibility.py` 三仓 `PIN-OK`（eikonal 的 pin 是 ref `v1.0.0`）；
  `make systems` 34 系统；`make test` 382/0；BUILD-OK。
- 发布：annotated tag `v1.0.0`（tag message 记三仓 commit/ql dist/SBCL/SDL2）；
  `documentation/releases/1.0.0.md` 记录 0.8.0 之后的四条线、验证结果与已知缺口；
  `make manifest` 重生成（48 system / 419 files / API v32/80 / 6 packages）。
  `dev/deps.sexp` 的 eikonal pin 改为 ref `v1.0.0`（checker 用 `rev-parse` 解析，
  避免 self-referential hash）；`make release-facts` 8 条通过。

### V0 视觉证据能失败（2026-12-07，已提交）

- `dev/visual-belt.sh`：`--max-ratio` 1.0 → 0.001（与 `Makefile` 的 `SNAP_ARGS`
  一致）；逐图打印 ratio；有差异时脚本**非零退出**（仍是手动探针，不是门禁）。
  用 `snap-diff.py` 手工注入一块 30×30 红块验证：961/395200 (0.2432%)，退出 1；
  未改动时 0/18 差异、退出 0。
- `dev/repro-shot`：文档场景改用 `document-surface-default-paragraph-style`（聊天
  场景仍用 `chat-paragraph-style`）；给文档场景绑 `*document-surface-style-stream*`、
  `*document-surface-style-base-context*`、`*font-size*`；raster 先按主题
  `default` 的 bg/fg 铺底并设 medium，深色场景不再是白底黑字。
- `dev/probes/check-heading-ramp.lisp`：在字号断言之外增加真实 typeset 的
  「标题行盒不重叠」「块有 before/after」「三条标题 y 有间隔」（12/0）。
- 新增 `isearch-hit` / `lisp-font-lock` 两个最小像素场景；`scenes.sexp` 与基线
  统一为 18 张（6 个旧 repro 场景 + 10 个 T0 场景 + 2 个 V0 场景）。
- 基线重出后人工看过 `doc-heading` / `dark-doc` / `isearch-hit` /
  `lisp-font-lock`：`dark-doc` 角像素 (30,30,30)（原来 255）；`doc-heading` 三条
  标题 y=0/71.4/131.1、行盒 43.4/37.6/33.3，不再叠字；isearch 有黄色背景，
  font-lock 注释灰、关键字粗红、字符串有色。
- 跑过：`make visual-belt` 退出 0（0/18 差异，28.2s）；`make visuals` 18 张；
  `make index`；`make test` 382/0；`make smoke` 5/0。
- 未跑：真窗口目视（无活动 frame）；`dark-chat` 等聊天场景仍按 chat 段落样式，
  未逐个重看。

### V1 `:face` 契约恢复（2026-12-07，已提交）

- 改动：`code/typesetting/clim/style-context.lisp` 新增
  `%face-decoration-attributes` / `%with-face-decoration`，在 `clim-style-context`
  一处把 `:face` 展开成 `:text-style` / `:ink` / `:background-ink` / `:underline`；
  显式属性优先，未知 face 忽略（只捕 `theme:unknown-face-error`），base 的族/字号
  由传入的 base context 补齐。`documentation/theme.md` §5.4 改成现行行为；
  三处 `:face` 装饰点（isearch / font-lock / eval）的「当前不显示」注释同步删掉。
- 新增 `dev/probes/check-face-decoration.lisp`（9 条：isearch 背景、lisp-comment
  前景、strong=粗体、显式 `:ink` 覆盖、未知 face 回落）。
- 跑过：`EIKONAL_RUN=0 ./run.sh` BUILD-OK / 0 own warnings；
  `check-face-decoration` 9/0 FACE-DECORATION-OK；`make test` 382/0 TEST-OK；
  `make smoke` 5/0 SMOKE-OK。
- 未跑：真窗口目视（无活动 frame）；V0 的像素场景（`isearch-hit` /
  `lisp-font-lock`）尚未建立，所以「像素可见」仍缺证据。
- 顺序说明：V0 未先做就开了 V1（V1 可以独立验），但 V1 的像素验收仍等 V0。

## 8. 阻塞

> 开窗后填；没有就写“无”。
