# T · GUI 质量：视觉系统、字体、错误面与截图证据（design）

> 状态：**completed（作者 2026-12-07 接受）**。T0/T1/T2/T4/T5 完成，T3a
> 审计完成；T3b 第一切片（opt-in flag + framebuffer scale 探针）落地，
> **原生 1.5x/2x 渲染因无缩放显示器未验证，作者接受为 deferred**。T4 的
> 真窗口点击、T2 的真窗口 H1–H3/缺字体截图按“代码 + 探针证据”接受，不再
> 作为阻塞项。
> 来源：2026-12-06 对 eikonal 的一次 GUI/工程评审（「GUI 大师 + 工程师」两个视角）。
> 评审是输入，不是验收；切片仍按本仓口径落地：检查是探针，不是门禁
> （[no-gates.md](../no-gates.md)）。队列与窗口规则见 [README.md](README.md)。
> 不在 A–I 收敛线内：同 Q/R/S，不改 roadmap；范围冻结已于 2026-12-06 解除，
> 但仍按 §0 建任务文件、登记队列、只改自己拥有的文件。
>
> **启动速度不在本线**（作者 2026-12-06 决定：目前不追求 2s 开窗）。本线只做
> 「看得见的质量」：视觉语法、字体与层级、错误面、可复核的截图证据。
>
> 拥有文件（开窗时按切片补，不要一次全占）：
>
> - **T0**：`dev/repro-shot`、`dev/repro-shot.lisp`、`dev/snapshots/`、
>   `dev/metrics/snap-diff.py`、`Makefile`（只加 `visuals` / `visuals-diff` /
>   `visuals-baseline` 目标）。
> - **T1**：`code/gui/clim-esa/base/ui-scale.lisp`、新建
>   `code/gui/clim-esa/base/design-tokens.lisp`、
>   `code/gui/clim-esa/chat/chat-presentation*.lisp`、
>   `code/gui/clim-esa/document-surface-layout.lisp`、
>   `code/gui/clim-esa/gui.lisp`、`code/gui/clim-esa/ai-status-bar.lisp`。
> - **T2**：`code/typesetting/clim/style.lisp`、`code/theme/faces-builtin.lisp`、
>   `code/themes/*`、`code/gui/clim-esa/chat/chat-presentation-paint.lisp`、
>   `code/gui/clim-esa/chat/chat-render.lisp`、`code/lisp-mode/font-lock.lisp`。
> - **T3**：只读审计侧 `documentation/hidpi.md`（新建）、`code/gui/clim-esa/base/ui-scale.lisp`；
>   跨仓实现侧是 `../eikonal.clim` 的 SDL2 后端，**单独开窗、需作者批准**，
>   不在本仓窗口里直接改。
> - **T4**：`code/gui/clim-esa/ai-status-bar.lisp`、`code/gui/clim-esa/gui.lisp`、
>   `code/gui/clim-esa/help-topics.lisp`、`code/chat/store.lisp`（只改错误呈现，
>   不改存储语义）、`code/gui/clim-esa/autosave.lisp`、`code/gui/clim-esa/debug-report.lisp`。
> - **T5**：`dev/visual-belt.sh`（新建）、`Makefile`、`dev/snapshots/baseline/`。
>
> **不要碰**：`eikonal.math`、page codec、`eikonal.knowledge` 的并发改动；
> `eikonal.clim` / `eikonal.harness` 只读（T3 的跨仓实现除外，且必须单独开窗）；
> `with-noted-errors` 的分类规则归 S1，T4 只消费结果，不改分类器。

## 1. 一句话

**把 GUI 从「个案常量 + 手绘像素」收成「token + 规则 + 可复核的截图证据」。**
先修好视觉回归工具（T0），再换 spacing/type ramp（T1）、字体与层级（T2）、
HiDPI（T3）、错误面（T4），最后用一条 60–90 秒的安全带把 10 个场景固定住（T5）。
不碰启动性能，不碰 document/typesetting 语义。

## 2. 现状与证据（2026-12-06，评审时 HEAD `4e9591d5`）

| 项 | 实测 / 代码事实 | 说明 |
| :--- | :--- | :--- |
| GUI 规模 | 216 个文件 / 51,603 行 | 核心纯层之外最大的一块 |
| GUI 自动覆盖 | `make smoke` 只有 5 条断言 | 开 frame / 开 buffer / 插入 / 撤销 / 存盘 |
| 手工探针 | `dev/probes/` 66 个，多数手动 | 离屏探针不少，但没有像素级基线 |
| 视觉工具 | `dev/repro-shot` 在 HEAD **exit 1** | raster stream 上调 `document-surface-line-numbers`，无方法 |
| 标题层级 | 1–6 级 = 1.18/1.08/1.04/1.02/1.01/1.0 | 为聊天调小；书页 H2 只比正文大 8% |
| 正文字体 | 默认 `:fix`（等宽） | `*default-text-style*` 与 `document-surface-base-text-style` 的回落 |
| HiDPI | 只做逻辑缩放 | `ui-scale.lisp` 注释明说真正的 framebuffer HiDPI 不在这一层 |
| 错误面 | 677 处 `with-noted-errors`（GUI 670） | 有 error inbox 与状态栏计数；但文案与动作未收口 |
| 间距常量 | 4/6/8/12/14/16/30、82%、560×scale、403 最小宽 | 每个数背后有一条「用户某日报的问题」注释 |
| 截图证据 | 无 10 场景基线；`snap-diff.py` 存在但没进日常 | `dev/snapshots/` 只有视觉用例的小图与一张旧 panel |

具体的三个缺口：

1. **没有可重复的「看」**：`repro-shot` 坏了，`snap-diff` 没有基线，改字体/间距/
   HiDPI 只能靠真窗口肉眼比对。这正好是 GUI 改动最需要自动化证据的地方。
2. **没有视觉语法**：标题、正文、代码、气泡、状态栏各自一套常量；换字体、换缩放、
   换主题时互相打架。不是「不好看」，是「不可预测」。
3. **没有错误面的产品契约**：错误能看见（inbox、计数、横幅），但用户看到的是
   半中半英的 Lisp/OS 原文，且不能 retry / dismiss / 复制 / 跳到现场。

## 3. 目标与非目标

### 目标

1. **视觉可复核**：10 个固定场景（聊天/文档 × 明/暗 × 窄/宽）能一条命令出图，
   和基线做 diff；失败时给人看的是图，不是断言。
2. **视觉有系统**：spacing、字号、measure、radius、border 走 token；文档与聊天
   各有自己的标题阶梯；正文字体、代码字体、数学字体、UI 字体分角色。
3. **字体与层级立得住**：文档 H1/H2/H3 看得出层级；聊天保持现在的克制；
   中英混排、全角标点、缺字体回退不出豆腐块。
4. **HiDPI 有结论**：至少有 1x/1.5x/2x 的清晰度对比与设计；跨仓实现单独决策。
5. **错误可操作**：每个用户可见错误有一句中文摘要、一个动作、一份可复制的细节；
   正常会话结束 error inbox 不积压（与 S1 合流）。
6. **安全带**：build + smoke + docs + 10 场景截图在 90 秒内跑完；不是门禁，
   是「作者不在时也不会烂」的最低保险。

### 非目标

- **不追求 2s 开窗**（作者 2026-12-06 决定）。启动速度、core/SDL foreign 指针、
  boot 路径都不在本线；以后要重启，另开任务，不跟视觉混。
- 不接 CI、不设门禁、不新增覆盖率/检查数目标（[no-gates.md](../no-gates.md) 不变）。
- 不换 CLIM、不重写 document/typesetting、不改 `.md` / `.eikon` 格式。
- 不做全仓 design system 重写；T1 按「聊天 → 文档 → 状态栏 → 浮层」逐面替换，
  每面一窗，旧常量保留一窗作别名。
- 不用截图 diff 替代真窗口验收；像素只是证据，不是「功能对」的证明。
- 不把聊天改成「大标题 + 大气泡」的消费级 IM；聊天仍保持当前的克制。
- 不改用户可见的快捷键语义（`Esc` / `C-.` / `C-c a` 等）。

## 4. 设计

### 4.1 T0：先修「看」的工具

**这是本线唯一建议先开的切片。** 没有它，T1/T2/T3 的改动只能靠肉眼。

- **修 `repro-shot`**：`document-surface-gutter-width` 现在直接调
  `document-surface-line-numbers`（pane 槽访问器），raster stream 没有方法。
  两种修法二选一：
  (a) `gutter-width` 先判 `(typep pane 'document-surface-pane)`，stream 返回 0；
  (b) `repro-shot` 构造一个真实 surface pane / 绑定一个带宽度与 line-numbers 的
  假 pane 再画。
  修完要求 `./dev/repro-shot` 六个现有场景全部出 PNG，exit 0。
- **场景清单** `dev/snapshots/scenes.sexp`，先定 10 个（可加不可减）：
  1. `chat-user`：用户气泡 + 时间 + 短消息；
  2. `chat-code`：带语言标签的代码卡；
  3. `chat-table`：表格 + 表头 + 边框；
  4. `chat-error`：错误横幅 + error inbox 计数；
  5. `doc-heading`：H1/H2/H3 + 正文 + 自动编号；
  6. `doc-math`：display 公式 + 行内公式 + 编号；
  7. `doc-media`：图片 / 表格 / 代码块混排；
  8. `doc-narrow`：720px 宽，长公式与中文混排；
  9. `dark-chat`：深色主题下的 1 + 4；
  10. `dark-doc`：深色主题下的 5 + 6。
- **目标**：`visuals` 目标把 10 个场景渲染到 `dev/snapshots/current/`；
  `visuals-diff BEFORE=... AFTER=...` 调 `snap-diff.py`，打印 changed/total
  与 ratio；`visuals-baseline` 显式更新基线（不自动更新）。
- **判据**：同一场景连续 3 次渲染，像素 diff < 0.1%；故意把某个间距改 1px，
  diff 能报出来；不依赖 Xvfb / 真窗口，纯 raster 后端。

### 4.2 T1：design token 与逐面替换

新建 `code/gui/clim-esa/base/design-tokens.lisp`，只放**数值与命名**，不画图：

```lisp
;; 间距：4 的倍数，乘 *ui-scale*
(defparameter +space-0+ 0)
(defparameter +space-1+ (round (* 4 *ui-scale*)))
;; ... 2/3/4/6/8 → 8/12/16/24/32
;; 字号：相对 body 的比例，不写死像素
(defparameter +type-caption+ 0.78)
(defparameter +type-small+ 0.88)
(defparameter +type-body+ 1.0)
(defparameter +type-h3+ 1.15)
(defparameter +type-h2+ 1.30)
(defparameter +type-h1+ 1.50)
;; 版心与边框
(defparameter +measure-doc+ 68)   ; 字符数，不是像素
(defparameter +radius-bubble+ 20)
(defparameter +hairline+ 1)
```

替换顺序（每步一窗，前一步的图作基线）：

1. **聊天气泡/代码卡**：`chat-presentation-paint.lisp` 的 padding/radius/gap/
   max-width；保留 `chat-presentation-value` 的主题数据入口，token 只做缺省。
2. **文档标题/段落**：`document-surface-layout.lisp` 的 heading ratios、
   paragraph gap、display skip；把 1.18/1.08… 从 `style.lisp` 挪到 token/ramp。
3. **状态栏/顶栏**：`gui.lisp` / `ai-status-bar.lisp` 的 margin、height、icon gap。
4. **浮层/完成/帮助**：completion overlay、help、dired 的 padding 与边框。

约束：不一次改四个面；每面完成后跑一次 `visuals`，diff 超过 0.5% 就停下来看；
旧常量保留为 `+old-...+` 别名一窗，下一窗删。

**判据**：四个优先文件里裸间距字面量（`(round (* N *ui-scale*))` 与直接像素）
下降 ≥70%；10 场景 diff 在容差内；无行为变化（smoke 5/5）。

### 4.3 T2：字体角色与两级标题 ramp

**文档 ramp**：H1 1.50 / H2 1.30 / H3 1.15 / body 1.0，段前段后仍用 LaTeX 比例
（`+document-heading-space-ratios+` 保留）。  
**聊天 ramp**：H1 1.15 / H2 1.08 / body 1.0（保持现在的克制；聊天不是书）。  
两个 ramp 共用一个 `+type-*+` 表，但各面自己选档，不再用一个 1.18 通吃。

**字体角色**（接 R 线的 font profile，不新造机制）：

| 角色 | 缺省 | 用途 |
| :--- | :--- | :--- |
| `:prose` | 比例字体（Noto Serif/Sans CJK + Latin） | 文档正文、聊天正文 |
| `:fix` | 等宽（Noto Sans Mono CJK / JetBrains Mono） | 代码、表格数字、状态栏 |
| `:math` | 数学字体（有则用，无则回落 `:prose`） | 公式 |
| `:ui` | 比例无衬线 | 顶栏/底栏/按钮 |

- 默认值可以争论：**建议默认 `:prose`，保留 `:fix` 作 `EIKONAL_FONT_PROFILE=fix`**；
  今天的 LM Roman 实验如果结论是「文档用比例」，就把它固化成 profile，而不是
  改全局 `*default-text-style*`。
- 中英混排：行高取 max(ascent)+max(descent)，不按拉丁字体的行高裁 CJK；
  全角标点走现有禁则；缺字体回退要显式测（`fc-match` 找不到时不能出豆腐块）。
- 代码呈现：聊天代码块至少 3 类 token 颜色（注释 / 字符串 / 关键字/数字），
  复用主题 face，不新造一套颜色；Lisp 源码 font-lock 可补数字/内建符号，
  但不在本线做完整语义高亮。

**判据**：10 场景里 H1/H2/H3 肉眼可分；代码块 ≥3 色；`中文abc中文` 与全角标点
无基线跳变/裁切；缺字体场景有明确回退，不出豆腐块。

### 4.4 T3：HiDPI（先审计，再决定跨仓）

- **T3a（本仓，只读 + 设计）**：读 `../eikonal.clim` 的 SDL2 后端，回答：
  当前是否请求 `ALLOW_HIGHDPI`？renderer 的 output size 与 window size 是否分离？
  `SDL_GetDisplayDPI` / 桌面 scale 能否在启动时拿到？哪些 API 需要改成
  「物理像素」？产出 `documentation/hidpi.md`：现状、候选方案、代价、回退。
- **T3b（跨仓，单独窗口）**：在 `eikonal.clim` 里实现 high-DPI（或至少把
  scale factor 透传给 eikonal 的 metrics），需作者批准；本仓只改消费侧
  （`ui-scale.lisp` / window 初始化 / 字体度量）。
- **判据**：1x/1.5x/2x 三档截图在**原生分辨率**下清晰；1px 发丝线仍是 1 物理像素；
  布局不漂；`EIKONAL_UI_SCALE` 语义不变；没有 high-DPI 时回退 1x 不出错。
- **非目标**：多显示器动态切换、Wayland fractional scaling 的完整支持；
  先做「启动时一个 scale」，再谈 per-monitor。

### 4.5 T4：错误面（消费 S1，不重做分类）

S1 负责「哪些 `with-noted-errors` 是 optional / bug / unknown」；T4 只负责
**用户看到什么、能做什么**。

- **错误契约**（所有用户可见错误）：
  1. 第一行：中文摘要（「聊天记录没能保存」），不出现 raw condition；
  2. 第二行：原因（可折叠），保留原始 condition 供复制；
  3. 一个主 action：`retry` / `dismiss` / `copy` / `open inbox`（按场景）；
  4. 稳定 error id（帮助页可查），不把 Lisp 符号直接当 UI 文案。
- **六个已知面**先做：聊天落盘失败（`chat/store.lisp` 的
  `会话落盘失败（聊天照常）`）、autosave 失败、包加载失败、主题加载失败、
  eval 失败、图片/资源加载失败。
- **error inbox**：按 S1 的 category 过滤；每条可复制 `debug-report`；
  可跳到源码/现场；状态栏「错误 N」可点开（现在只能 M-x）。
- **判据**：6 个 seed 失败场景各出一次可操作横幅；第一行无英文/无 Lisp 原文；
  正常 30 分钟会话结束 error inbox 不积压（与 S1 的收尾断言合流）。
- **依赖**：S1 的分类结果；T4 可以在 S1 之前先做 6 个已知面的 UI 契约，
  但不要自己再定义一套 category。

### 4.6 T5：60–90 秒视觉安全带

- `dev/visual-belt.sh`（或 `visual-belt` 目标）依次跑：
  1. `EIKONAL_RUN=0 ./run.sh`（构建/加载）；
  2. `make smoke`（5 条）；
  3. `make docs`（链接 + 退役词，不跑 style）；
  4. `visuals`（10 场景）；
  5. `snap-diff` 对 `dev/snapshots/baseline/`，打印 ratio，超容差**只报告**。
- 基线放 `dev/snapshots/baseline/`（10 张 PNG，约 0.5MB）；`visuals-baseline`
  显式更新，更新时打印 git 状态，禁止自动在 CI/提交里更新。
- **判据**：整条 <90 秒；5 次连续跑无 false positive；故意改 1px 能报；
  字体缺失时打印「跳过 + 原因」，不静默绿。
- **边界**：不是门禁，不进 `make test`；作者仍要在 `./run.sh` 里用一次。
  与 S0 的分工：S0 管「输入 → 状态」，T5 管「状态 → 像素」；共用场景目录，
  不互相替代。

## 5. 切片与判据

| 切片 | 内容 | 主要拥有文件 | 完成判据 |
| :--- | :--- | :--- | :--- |
| **T0** | 修 `repro-shot`；10 场景清单；`visuals` / `visuals-diff` | `dev/repro-shot*`、`dev/snapshots/`、`Makefile` | 10 张 PNG；3 次 diff <0.1%；1px 改动可报 |
| **T1** | design tokens + 四面替换（聊天/文档/状态栏/浮层） | `design-tokens.lisp`、`chat-presentation*.lisp`、`document-surface-layout.lisp`、`gui.lisp` | 裸间距字面量降 ≥70%；10 场景 diff 在容差内；smoke 5/5 |
| **T2** | 文档/聊天两级 ramp；prose/fix/math/ui 角色；代码 3 色；CJK 度量 | `typesetting/clim/style.lisp`、`theme/faces-builtin.lisp`、`chat-presentation-paint.lisp`、`lisp-mode/font-lock.lisp` | H1/H2/H3 可分；代码 ≥3 色；混排不裁切；缺字体有回退 |
| **T3** | HiDPI 审计（T3a）+ 跨仓实现（T3b） | `documentation/hidpi.md`、`ui-scale.lisp`；`../eikonal.clim`（单独窗口） | 1x/1.5x/2x 原生清晰；发丝线 1px；回退不出错 |
| **T4** | 错误契约；6 个已知面；inbox 可操作 | `ai-status-bar.lisp`、`gui.lisp`、`help-topics.lisp`、`chat/store.lisp` | 6 个 seed 场景可操作；第一行无 raw 文本；inbox 不积压 |
| **T5** | 60–90 秒安全带；基线 | `dev/visual-belt.sh`、`Makefile`、`dev/snapshots/baseline/` | <90s；5 次无 flake；1px 可报；缺失字体显式跳过 |

顺序：**T0 → T1/T2（可并行，但共用 `_eikonal-fasl` 时串行）→ T5**；
T3 独立（先 T3a 审计，再决定 T3b）；T4 在 S1 分类之后，或先做 6 个已知面。
每窗只开一个切片；T1/T2 超过一窗就按「面 / 字体角色」再拆。

## 6. 验证（探针，不是门禁）

- 构建：`EIKONAL_RUN=0 ./run.sh`；结构改动（T1/T2 的类/槽/加载顺序）后重启。
- 纯层：T2 改 `style.lisp` / `faces` 时跑 `make test-fast`；T1/T3 不改纯层也跑一次
  `make test` 防止误伤。
- 窗口：`make smoke`；T1/T2/T4 各开一次真窗口看聊天、文档、错误横幅、窄窗。
- 视觉：`visuals` / `visuals-diff`；T5 的 `visual-belt`。
- 文档：`make docs`；改 API/系统边界时 `make systems` / `make index`。
- 字体：`fc-match` / `fc-list` 记录实际命中的族；缺字体场景显式跑一次。
- 汇报：改了哪些文件、跑过哪些命令、数字、未跑/遗留；**不虚报**。

## 7. 风险与未决问题

1. **截图会 flaky**：字体版本、FreeType 渲染、offscreen 尺寸都会造成 1px 差异。
   对策：固定 scene 尺寸与字体（没有字体就显式跳过）、容差先宽后紧、
   失败时附 PNG 与 `snap-diff` 的 region 坐标。
2. **T1 容易变成全仓改名**：只做四个优先面，每面一窗；旧常量保留一窗；
   不做「顺手统一所有文件」。
3. **T2 的默认字体会引发审美争论**：默认 `:prose` 是建议，不是既定；
   作者保留 `:fix` 入口；先用 LM Roman 实验的结论决定，不猜。
4. **T3 要改 `eikonal.clim`**：跨仓、CFFI/SDL 生命周期、可能引入 foreign 指针
   问题；T3a 先只读审计，T3b 单独窗口、单独回滚；不在本仓窗口里直接改。
5. **T4 与 S1 重叠**：S1 分类，T4 呈现；不要各自定义 category；T4 消费
   `dev/error-sites.sexp`。
6. **基线图片会让仓库变大**：10 张 PNG 约 0.5MB，可接受；超过 20 张或 >2MB
   时改成「只存 hash + diff 报告」，不存全图。
7. **不追 2s 开窗**：这不是遗漏，是 2026-12-06 的决定；启动性能另开任务，
   不和视觉混。当前开窗仍走源码（约 9–10s），这是已知现状。

## 8. 结果

### T0（2026-12-06，第一个窗口）

改了哪些文件：

- `code/gui/clim-esa/document-surface.lisp`：`DOCUMENT-SURFACE-GUTTER-WIDTH`
  先 `(typep pane 'document-surface-pane)`；raster stream 没有 line-numbers
  slot，旧的直接调用让 `repro-shot` 在第一个场景就 `NO-APPLICABLE-METHOD`。
- `dev/repro-shot.lisp`：修复后 6 个原场景全部出 PNG；新增 T0 的 10 个固定
  场景（chat-user/code/table/error、doc-heading/math/media/narrow、
  dark-chat/doc）。场景可返回 `(values document caret-mode themes width)`，
  支持逐场景换主题和 720px 窄窗；doc 场景用
  `eikonal.markdown:make-markdown-tree-document` 生成真实树文档。
- `dev/snapshots/scenes.sexp`（新建）：10 个固定场景的清单。
- `Makefile`：`visuals`（渲染到 `dev/snapshots/current/`）、`visuals-diff`
  （逐图 `snap-diff.py`，默认 `--max-ratio 0.001`）、`visuals-baseline`
  （显式复制到 `dev/snapshots/baseline/`，打印 git 状态）。
- `.gitignore`：忽略生成的 `dev/snapshots/current/`。

跑过：

- `./dev/repro-shot --list`：16 个场景。
- `make visuals`：**16 张 PNG，exit 0**（原 6 + T0 的 10）。
- 连续两次渲染后 `make visuals-diff BEFORE=… AFTER=…`：16 张全部
  **0 像素差异（0.0000%）**，容差 2 / max-ratio 0.001。
- 目视检查 `doc-heading` / `chat-code` / `chat-table` / `dark-chat`：标题目前
  三档视觉上还一样大（T1/T2 要修），代码卡与表头/边框已成形，深色聊天气泡
  有底色但画布仍是白底（T1/T2 的 token/背景工作）。

未跑 / 遗留：

- 没有故意改 1px 间距来验证 diff 能报（`snap-diff` 本身有 `--max-ratio`，
  逐图调用已接通；等 T1 真正改 token 时做一次 before/after）。
- `repro-shot` 仍会打印 `SETF DOCUMENT-SURFACE-ACTION-REGIONS` 的 noted error
  （raster stream 没有 action region）；它不阻断出图，留给后续和 T4/错误面
  一起处理。
- `doc-math` 目前是公式占位（chat/document 管线把 `$...$` 当文本），没有接
  `eikonal.math` 的 typeset 树；T2 再评估。
- T1–T5 未开工。

### T1（2026-12-06，同一窗口；2026-12-07 完成量化指标）

改了哪些文件：

- `code/base/design-tokens.lisp`（新建，eikonal.base）：单位化的
  `+space-*+`（4/8/12/16/24/32）、`+type-*+` 与 `+type-heading-ratios+`、
  `+measure-doc+`、`+radius-bubble/card+`、`+hairline+`、段距/display 比例。
  放在 eikonal.base 而不是 editor.base：typesetting.clim 与 GUI 都能读，
  避免反向依赖；像素换算留在 GUI。
- `code/base/eikonal.base.asd` / `packages.lisp`：加载并导出 token。
- `code/gui/clim-esa/base/ui-scale.lisp`：`DESIGN-PX`（token 单位 × *UI-SCALE*）。
- `code/gui/clim-esa/chat/chat-presentation-paint.lisp`：气泡 radius/padding
  与代码卡 radius/padding/margin 的缺省改走 token（主题数据仍优先）。
- `code/gui/clim-esa/ai-status-bar.lisp`：margin/piece-gap/icon-gap/icon-drop
  改走 token。
- `code/typesetting/clim/style.lisp`：标题倍数从硬编码 case 改为
  `base:+type-heading-ratios+`（当前值仍是 1.18/1.08/1.04…，T2 再调 ramp）。
- `code/gui/clim-esa/document-surface-layout.lisp`：段距/display 比例引用
  token。

跑过：

- `EIKONAL_RUN=0 ./run.sh --no-dev`：BUILD-OK。
- `make smoke`：5/5；`make test`：0 失败。
- `make visuals`：16 张；气泡/代码卡/表格仍成形，视觉变化集中在 padding。

未跑 / 遗留：

- 后续（2026-12-07 第二轮）：`gui.lisp` 的 13 处
  `(round (* N *ui-scale*))` 全部换成 `design-px` + token（`+chat-column-min+`、
  `+editor-column-min+`、`+chat-panel-base-width+`、`+narrow-window-threshold+`、
  `+status-icon-size+`、`+status-dot-size+`、`+chrome-side-pad+`、`+chrome-gap+`、
  `+space-1/2/4+`）。四个优先文件的该模式计数 **13 → 0**（≥70% 达标）；
  16 场景与 T5 基线 **0 像素差**（token 值与原值逐一相同）。
- 2026-12-07 补：dired info 浮层的 pad/gap/两栏阈值/行高/图标与图标间隙改走
  `+dired-*+` token（`design-px`），浮层也纳入 token 体系；16 场景仍
  0 像素差。completion/help 没有独立 spacing 字面量需要换。
- 旧常量没有保留 `+old-...+` 别名；主题数据入口未动。

### T2（2026-12-06，同一窗口）

- `code/base/design-tokens.lisp`：文档 ramp 改为 1.50/1.30/1.15，新增
  `+TYPE-HEADING-RATIOS-CHAT+`（1.15/1.08/1.04）。
- `code/typesetting/clim/style.lisp`：有 `:MESSAGE` 属性的节点用聊天 ramp，
  其余用文档 ramp；同一份样式代码，两套阶梯。
- `code/base/packages.lisp`：导出新 ramp。
- 跑过：BUILD-OK；`make visuals` 后 `doc-heading` 的 H1/H2/H3 肉眼可分；
  smoke 5/5、make test 0 失败。
- 2026-12-07 补：新增 `EIKONAL_FONT_PROFILE=fix|prose`（默认 `fix`，作者保留
  默认决定权）。`prose` 把文档正文设为 `:SERIF`、聊天设为 `Noto Serif CJK SC`；
  代码仍是 `*CODE-FONT-FAMILY*` = `:FIX`，界面仍是 `:UI`，数学回落到正文。
  两个 profile 的族实测：`fix -> :FIX/:FIX/:FIX/:UI`，
  `prose -> :SERIF/:CHAT/:FIX/:UI`。`set-initial-font-size` 保留 profile 族。
- 2026-12-07 补：聊天代码块 3 色——`code/chat/message-node.lisp` 在 code block
  进 typesetter 前按 lisp-comment/string/keyword 拆 text-run 并写 `:ink`；
  字符序列/offset/path 不变。`dev/probes/check-code-colors.lisp` 实测 **3 个
  token ink**（keyword/comment/string）且与 theme face 相等：4/0。
  `chat-code` 场景改成真实 chat 代码卡，T5 基线随之更新（16 张重新生成）。
- 默认仍是 `fix`（作者决定）；`prose` 是 opt-in。缺字体回退仍由
  `fc-match` + `font-fallback-sources` 负责，T5 belt 记录字体命中。
- 2026-12-07 补 2：`check-heading-ramp` 直接量 typesetter 实际 text style：
  文档 H1/H2/H3 = 30/26/23 @20（1.50/1.30/1.15），聊天 H1/H2 = 23/22
  （1.15/1.08），且 H1>H2>H3>body、聊天小于文档；**8/0**。
- T2 标 completed；真窗口 H1–H3/缺字体截图由作者按代码+探针证据接受，未实际截图。

### T5（2026-12-06，同一窗口）

- `dev/visual-belt.sh`（新建）：build → smoke → docs → visuals → 与
  `dev/snapshots/baseline/` 逐图 `snap-diff`（只报告）；打印耗时、字体
  `fc-match`、缺基线提示。
- `Makefile`：`visual-belt` 目标；`visuals`/`visuals-diff`/`visuals-baseline`
  已有。
- `dev/snapshots/baseline/`：16 张 PNG（T0 场景，T2 后重生成）。
- 跑过：`./dev/visual-belt.sh` **30.5s**，5 次连续运行全部 exit 0、
  **0/16 张有差异**；`fc-match Noto Sans Mono CJK SC` 命中。
- 未做：故意改 1px 的 diff 演示（T1/T2 的改动已经用基线 diff 观察到；
  `snap-diff` 的 `--max-ratio` 路径可用）；没有做「缺字体」的真实缺字体环境。

### T3a（2026-12-06，同一窗口）

- `documentation/hidpi.md`（新建）：只读审计 `../eikonal.clim`：窗口没有
  `ALLOW_HIGHDPI`、renderer output size 绑定存在但没用、`SDL_GetDisplayDPI`
  无调用、`*ui-scale*` 只做逻辑缩放；给出 A/B/C 三方案与验收。
- **T3b 第一切片（2026-12-07，作者已批准）**：`eikonal.clim` `bba62db`
  加 `EIKONAL_HIDPI=1` opt-in `:allow-highdpi`（hw/sw 两个后端）与
  `MIRROR-FRAMEBUFFER-SCALE`。默认关闭；`EIKONAL_HIDPI=1 make smoke` 5/5。
  仍不是原生渲染（frame 按窗口坐标、present 时缩放），没有 1.5x/2x 原生截图；
  下一步要给 image-mirror 按 framebuffer 比例分配。**原生部分 deferred，
  作者 2026-12-07 接受；T 线标 completed。**

### T4（2026-12-06；2026-12-07 six-site drill + copy 收口）

- `code/base/user-error.lisp`（新建）：`USER-ERROR` 契约（id/summary/detail/
  action/time）、稳定 `user-error-text`/`user-error-plist`、有界 50 条的
  `user-error-inbox`、`present-user-error`（GUI 里 `display-message`，headless
  只记录）。
- 六个已知面接入：chat 落盘（经 frame hook，后台线程不直接碰 UI）、autosave、
  package auto-load、theme load、eval failed result、chat whale APNG 资源/
  解码失败（每个进程只报一次）。
- `documentation/error-surface.md`（新建）：契约与接入点表。
- `dev/probes/check-user-errors.lisp`（新建）。

跑过：

- `check-user-errors.lisp`：**28/0**（六个 id 的第一行都是目录摘要、detail
  保留 raw、action 非空、inbox 50 条上限）。
- `make smoke`、`make test`：0 失败；16 场景与 T5 基线 0 像素差。

未跑 / 遗留：

- 2026-12-07 补：`help-render-error-inbox` 合并 `user-error-inbox`，显示
  摘要/详情/动作/id/**S1 分类**；状态栏“错误 N”变成 `ai-status-errors`
  presentation，点击打开 inbox；新增 `M-x copy-error-inbox` 把 noted + user
  错误文本放进 kill ring。`check-user-errors` 34/0。
- 2026-12-07 补 2：新增 `M-x user-error-drill`，把六个 face 的 seed 错误填进
  inbox 并打开错误页（摘要/详情/动作/分类齐全），供作者在真窗口逐个看；
  `copy-error-inbox` 可整表复制。`check-user-errors` 34/0、`make test` 0 失败。
- 2026-12-07 补 3：新增 `dev/probes/check-user-error-sites.lisp` **真实失败站点**
  演练：theme 启动加载失败、chat store 写 `/proc` 失败、image APNG 解码失败、
  eval failed result、autosave 写 `/proc` 失败、package auto-load 失败**六个
  都是真路径**（package 用临时 runtime descriptor + 不存在的 ASDF system）。
  9/0。另做
  **1800 次错误（30 分钟×1/秒）** 模拟：inbox 保持 50 条、最新在前、耗时
  0–1ms。仍不是真窗口点击，也不是墙钟 30 分钟。
- 2026-12-07 补 4：新增 `M-x copy-user-error`（带 index 参数）把单条错误
  的 id/summary/detail/action/category/time 复制到 kill ring；`check-user-errors`
  39/0。整表 `copy-error-inbox` 仍保留。
- 仍没做：真窗口逐个横幅点击（headless 只验证 record/display 路径不炸）。
  六个 face 的真实失败路径、单条复制、整表复制都已覆盖。
- T4 标 completed（真实窗口人工点击由作者按代码+探针证据接受，未实际点击）。
- T3b 跨仓实现仍需作者批准；T2 默认字体角色未切换。
