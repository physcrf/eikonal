# TM1 · 界面设置收进 theme：分层设计（design，v2）

> 状态：**completed**（2026-12-07；TM1.1–TM1.5 全部落地）。
> 来源：作者 2026-12-07 三连问 —— ①theme 管得太少，界面设置理应都归它；
> ②参考 Emacs/Doom；③组件本身留够余地了吗；④config 里能不能直接给函数。
> 设置清单见本文 §7 附录 A；设计与窗口都在本文件，不再另设 plan 文档。

## 0. 结论

1. 今天 theme 只到「颜色 + 聊天转录形态」；163 个 GUI 常量、字号、族、行距、留白
   在 load 时冻结，主题晚一步就无效。
2. 组件结构**留了一半余地**：pane 收 text style、颜色走 face、间距走
   `design-px`+token、三层版面缓存共用一个 `*style-epoch*`（`cjk-font.lisp:131`）；
   缺的是**取值时机**与**应用入口**。
3. v2 的核心主张：eikonal 是 Lisp，别抄 Emacs 的「变量表」，抄它的**样子**、
   用我们的**机制** ——
   - 设置是**协议**（泛型函数 + 多重分派），不是哈希表；
   - 作用域优先级用 **`define-method-combination`**，不是手写优先级链；
   - 值的形态（数/字符串/函数/表单）由**解析协议**统一，`config` 里给 lambda 和给 18 等价；
   - 缓存正确性用**内容摘要（stamp）**，不是「记得 bump 计数器」；
   - 非法值用**条件 + restart** 降级，不让一个坏主题炸掉编辑器；
   - 临时外观用**动态绑定**（`*appearance-overrides*`），自动 save/restore；
   - 每一档都能 `describe-appearance` 查**来源**（哪个主题/哪个方法/哪次 setf）。
4. 代价只在一个地方：**face 仍是纯数据**（配色必须可判定亮暗、可做对比度检查）。

## 1. 从 Emacs / Doom 借什么、不借什么

| 做法 | Emacs / Doom | eikonal v2 取法 |
| :--- | :--- | :--- |
| face 命名样式集、`:inherit`、按亮暗条件取值 | `defface` / `custom-theme-set-faces` | 已有（`code/theme/*`），补 `:inherit` 的**族/字号**传播 |
| 主题是纯数据，可叠 | `deftheme`、`enable-theme` | 已有；v2 让主题成为**对象**（可 `:extends`、可校验、可查询） |
| 变量放函数 | `mode-line-format` 的 `(:eval …)`、`tab-bar-format` 函数列表、`defcustom :set` | v2 用**解析协议**统一（§2.2） |
| 组件可编排 | modeline 段列表、`+modeline-*` | v2 段 = 函数，返回**多值**（§2.5） |
| 按对象/缓冲特化 | buffer-local、display 条件列表 | v2 用 **CLOS 方法特化 + 动态绑定**（更强，见 §2.1、§2.4） |
| 用户面上不做 customize UI | `config.el` 直接 `setq` | 同；用户改主题文件或 `defmethod` |
| 主题分配色/组件两类叠加 | `doom-themes` vs `doom-modeline` | 保留 `:kind`，v2 增 `:extends` |

## 2. 架构（Lisp 原生）

```
tokens   等比数值（design-tokens.lisp）                    已有
   ↓
setting  协议：泛型 APP-VALUE + 方法组合 + 解析 + 快照      code/appearance/（新）
   ↓
face     颜色（纯数据，条件规格）                            code/theme/（已有）
   ↓
spec     组件描述：段 = 函数，多值返回                       code/gui/clim-esa/specs/（新）
```

### 2.1 设置是协议，不是表

```lisp
(defgeneric app-value (name context &key phase))
;; 名字是 KEYWORD，靠 EQL 特化；context 是 frame / pane / buffer / NIL
(defmethod app-value ((name (eql :bottom-bar-height)) context &key phase) …)
```

- **多重分派**天然给出「按对象取值」：`(defmethod app-value ((name (eql :line-leading)) ((pane chat-pane)) …)`
  就是 Emacs buffer-local 的加强版，且不用维护「哪个作用域覆盖谁」的链。
- **作用域优先级用方法组合**（`define-method-combination appearance`）：
  按限定符排序 `:default`（代码里的缺省）→ `:theme`（主题贡献）→ `:user`
  （用户 config / 覆盖）→ `:local`（运行期特化），最内层先返回值，外层只在前者
  「弃权」时接管。加新作用域 = 加一个限定符，**不动解析代码**。
- 数据档不是特殊路径：`(set-setting :font-size 18)` 只是往 `:user` 层塞一个
  **方法**（`(defmethod app-value ((name (eql :font-size)) context &key) 18)`），
  合并在同一套组合里求值 —— 于是「值是数据 / 值是函数 / 方法是特化」三者一致。

### 2.2 值的四态 + 解析协议

```lisp
(deftype app-spec ()
  '(or number string keyword symbol         ; 字面值（symbol 只有当函数名用）
       function                             ; (lambda (context &key phase) …)
       (cons (eql :eval) (cons t null))))   ; (:eval form) —— 允许，但只在 :draw 相位
```

`resolve-app-spec`：函数 → 以 `context`/`phase` 调用；`:eval` → 在
`*appearance-read-environment*` 里求值（默认是 CL-USER，可被主题收窄）；其余原样。

`config` 里于是可以写任意一档，且**不需要为「给函数」发明新语法**：

```lisp
(set-setting :bottom-bar-height 32)
(set-setting :bottom-bar-height (lambda (ctx) (if (fullscreen-p ctx) 28 32)))
(set-setting :info-bar-right-segments #'my-segments)
(defmethod app-value ((n (eql :ui-font-family)) (f eikonal) &key phase) "JetBrains Mono")
(with-appearance (:line-leading 1.6) (progn …))          ; 动态绑定，自动恢复
```

### 2.3 相位（phase）—— 防止「现算值」漏进排版

排版必须可复现：同一份版面两次绘制得同高。所以读取带相位标记，
由渲染入口用**特殊变量**声明当前相位（`*appearance-phase*` = `:layout` / `:draw` /
`:apply`）。`:draw` 相位读函数档必须**命中快照**；没有快照就说明有人把动态值塞进了
排版路径，此时按 `:layout` 重算一帧（带 `warn`），而不是画错。

一句话契约：**排版吃快照，绘制可现算**，由相位检查器强制，不靠自觉。

### 2.4 快照与内容摘要（替掉手写 epoch）

今天靠 `bump-style-epoch` + 三层缓存各自看键（`:view-style-key`，
`document-surface-layout.lisp:358`），漏一次就是「按新字长、按旧盒子画」。
v2 改成**内容寻址**：

```lisp
(appearance-stamp)          ; 由当前快照规范化后求摘要（列表 + 关键字 + 数的 SXHASH 组合）
```

- 快照表只在 `apply-appearance` 时重建：把**所有 `:layout` 敏感**设置求一次，规范化成
  `((name . value) …)`，排序，求摘要。
- 版面/type set 缓存键 = `(appearance-stamp)`，不再需要人记得 bump；幂等变成
  **结构性质**：同样的快照 → 同样的键 → 命中。
- 动态绑定的临时覆盖（§2.4 下）会改变快照 → 摘要变 → 缓存不命中，语义正确。
- 摘要不可判定时（含函数对象、闭包）退回「值 + 计数器」，并在 `describe-appearance`
  里标注「此设置不可寻址，切主题会强刷」。

### 2.5 组件：段是函数，返回多值

信息条、AI 状态行、聊天转录的统一描述：

```lisp
;; spec 只描述“有哪些段、什么条件、多大间隔”，不在 spec 里放读取逻辑
'((:name chat-dot   :face status-dot   :gap 4   :when :chat-visible)
  (:name object-name :face default     :gap 6   :when t)
  (:name model-name  :face shadow      :gap 6   :align :right :when :has-model))
```

渲染器（泛型，可按 pane 类型特化）对每段调用段函数，约定**多值返回**：

```lisp
(values text face width-hint)   ; 无 plist、无 cons，热路径不产生垃圾
```

用户加段 = 往列表里 cons 一个函数 + 一条 spec；改顺序 = 改 spec；删段 = 删 spec。
Doom modeline 的能力，但用多值而不是 alist，且 spec 与逻辑分离（可断言、可 diff）。

### 2.6 条件 + restart：坏主题不炸编辑器

- `defsetting :type` 校验失败 → `appearance-type-error`，restart：
  `use-default`（默认）/ `coerce`（尝试强制）/ `store-anyway`（记 warning）。
- `apply-appearance` 用 `handler-bind` 聚合全部问题，最后一并报告（
  `*appearance-problems*`），不中断第一个错误 —— 换主题时最可能的场景是「一半设置
  不认识」，编辑器要活着。
- `audit appearance` 探针直接消费这份问题表。

### 2.7 自省：来源可查

`describe-appearance` 打印每个设置的**有效值 + 来源链**
（`:default` / 主题名 / `set-setting` 调用位置 / 方法特化 / 动态绑定）+ 是否可寻址。
Emacs `C-h v` 的 “was set by” 与 Doom 的排查方式，这里是必须品：
「为什么我的字体是 14」在今天只能靠读代码。

### 2.8 主题是对象

`deftheme` 产出 CLOS 实例（槽：`kind` `extends` `faces` `settings` `specs` `source`），
启用顺序 = 方法组合里 `:theme` 层的顺序；`:extends` 让「本机默认主题继承
`eikonal-light` 的颜色」成为数据而不是复制粘贴。主题文件仍是纯数据（Lisp 的
「数据即代码」让 lambda 天然能放进数据里，不需要自造 DSL）。

## 3. 可主题化清单（按对象）

**A 排版** 三族（`:UI` / `:FIX` / `:CHAT`）、`*font-size*`、`*ui-font-size*`、
行距、标题比例、段前段后。
**B 几何** 底栏高、AI 状态行高、`+panel-separator-width+`、`+document-surface-inset+`、
列最小宽、滚动条宽、列表行高。
**C 装饰** 圆角（bubble 20 / card 8）、`+hairline+`、状态点直径、分隔串、
图标网格 16 / 描边 1.15、折叠图标、占位符。
**D 组件编排** 信息条段列表、AI 行段列表、聊天转录（`*chat-presentation*` 已是样板）、
行号槽、代码卡表头。
**E 不进主题** tab 宽、缩进、行号开关、键位（模式，不是外观）。

## 4. 现状体检：组件留够余地了吗

已对：`pane-text-style` 是对象；76 处走 `face-ink`；29 处走 `design-px`+34 个 token；
`*style-epoch*` 已是三层共性信号；typeset 已吃 `:view-style-key`。

不够的六条（阻塞序）：①163 个 `defparameter` 在 load 时冻结；②没有应用到已存在 pane
的入口（12-07 验字体是手工 `setf pane-text-style` + `redisplay-frame-panes`）；
③改值不进缓存键；④几何写死在绘制里（`+ui-icon-grid+`、状态点直径、分隔串）；
⑤组件**组成**不可改；⑥无幂等探针。v2 的 §2.1–2.8 逐条对应。

## 5. 阶段与验收

**TM1.1（已落地）**：默认主题 `eikonal-default`（`~/.eikonal.d/themes/`）+ `config.lisp`
启用，无覆盖、像素不变。

**TM1.2 协议地基**：`code/appearance/`：`defsetting`、`app-value`（方法组合
`appearance`）、`resolve-app-spec`、快照 + `appearance-stamp`、`apply-appearance`
（六步 + 函数档快照）、条件与三个 restart、`describe-appearance`。
接 5 个值试点：底栏高（**函数档**）、AI 行高、分隔宽、正文留白、行距。
**验收**：改主题里一个值 → 重载主题 → 不重启就变；同一快照重复 apply 幂等；
`with-appearance` 退出后摘要回到原值；`make test` 382/0。

**TM1.3 排版入主题**：三族 + 两字号 + 行距 + 标题比例；`install-*-font`、
`set-initial-font-size` 改读协议。
**验收**：`make font-scopes` 19/0；两主题只差字体来回切，首行 `line-box-y` 与截图都变；
`C-+` 仍按窗格改字号（主题不回写）。

**TM1.4 组件 spec**：信息条、AI 行段列表（多值返回）；图标几何进 spec；
清空 §4 的 ④⑤。
**验收**：`make chrome-icons` 26/26；增删段只改主题文件；像素对比仅该段变化。

**TM1.5 收尾**：`theme.md` 改写为「外观主题」（face 表 + setting 表 + spec 表三合一）；
`config.lisp` 只剩 API key / 窗口位置；`describe-appearance` 进文档；仓库提供
`examples/eikonal-default-theme.lisp`（用户目录那份仍是真源）。

## 5.1 结果

TM1.2 地基（2026-12-07，已提交）：

- 新系统 `eikonal.appearance`（`code/appearance/`）：`DEFSETTING` 注册元数据并定义
  `:default` 方法；`APP-VALUE` 用 `DEFINE-METHOD-COMBINATION APPEARANCE` 按
  `:local` → 无限定符（`set-setting`/用户方法）→ `:theme` → `:default` 取第一个
  非 NIL 值。
- `RESOLVE-APP-SPEC` 统一数据/函数/`(:eval form)` 四态；`APPLY-APPEARANCE` 只求
  `:layout` 设置，坏值聚合进 `*APPEARANCE-PROBLEMS*` 并用默认值继续。
- `APPEARANCE-SNAPSHOT` / `APPEARANCE-STAMP` 内容摘要；`WITH-APPEARANCE` 动态覆盖，
  退出后重算；`DESCRIBE-APPEARANCE` 打印有效值/作用域/类型/来源。
- 新检查 `dev/checks/check-appearance.lisp` **12/0**：默认/用户/主题/动态四层，
  set-setting 数据层、函数档、幂等摘要、坏值聚合、describe 来源。
- 试点接入（同日，已提交）：`appearance-ui.lisp` 注册 5 个设置，其中
  **正文留白** (`:body-padding`)、**AI 实时行高** (`:ai-line-height`)、
  **分隔条宽** (`:panel-separator-width`)、**行距** (`:line-leading`) 已替换
  原来的 `defparameter`/全局读取点；`+chat-live-height+` 改成函数，`*line-leading-ratio*`
  在 surface 排版入口按设置绑定并进版面缓存键。底栏高已注册，pane 的
  `:default-initargs` 仍未接。
- 主题热重载：theme 结构新增 `setting-settings`；`custom-theme-set-settings`
  写主题设置；`enable-theme` / `disable-theme` / 主题内设置变化都调用
  `apply-theme-settings`，通过 `*theme-setting-hook*` 合并进 appearance 的
  `:theme` 层（`set-theme-appearance`）。`appearance-ui` 在加载时把 hook 接上。
- 新检查 `check-appearance-ui` **13/0**：四个接入值在 `with-appearance` 下即时
  变化/恢复；主题启用后四个值生效、停用后恢复默认；五个设置都已注册。
- 底栏高接入（同日，已提交）：`*bottom-bar-height*` 全部替换为
  `(ui-bottom-bar-height)`（info/minibuffer 的 `:default-initargs`、窗口布局、
  scroll height 函数），主题重载后 `apply-theme-to-frame` 重排即变。
- 新检查 `check-appearance-ui` **16/0**：五个试点值在 `with-appearance` 与主题
  启用/停用下都生效/恢复；`make test` 382/0；`make smoke` SMOKE-OK。
- **TM1.2 完成**：5 个值、主题热重载、幂等快照、with-appearance 恢复、describe
  来源均已落地。TM1.3 起接字体/字号。

### TM1.3 三族（部分，2026-12-07，已提交）

- 新文件 `appearance-fonts.lisp`（CJK-FONT 之前）注册 `:body-font-family` /
  `:chat-font-family` / `:ui-font-family`，并提供 `ui-body-font-family` /
  `ui-chat-font-family` / `ui-ui-font-family`。
- `install-body-font` / `install-chat-font` / `install-ui-font` 与
  `set-body-font-family` / `set-chat-font-family` 改读设置；主题 settings 的
  hook 里重装 face（`refresh-font-appearance`）。
- 验证：`check-appearance-ui` 21/0（字体族覆盖 + 主题启用/停用恢复）；
  `make font-scopes` 19/0（既有验收）；`make test` 382/0；`make smoke` SMOKE-OK。
- 两字号（同日，已提交）：`:body-font-size` / `:ui-font-size` 接入
  `apply-body-font-size` / `set-ui-font-size`；`apply-appearance` 新增
  `*appearance-apply-hook*`，`with-appearance` 与主题启停都会重算字号。修了
  `with-appearance` 退出时清理仍在旧覆盖里重算的 bug，以及 `defsetting` 默认
  方法每次调用才求值初始化形式、会被全局 `*font-size*` 带跑的 bug（默认值改为
  注册时捕获，默认方法读注册表）。
- `check-appearance-ui` 扩到 **27/0**：正文字号/界面字号在 `with-appearance` 与
  主题启用/停用下生效/恢复；`make font-scopes` 19/0、`make test` 382/0、
  `make smoke` SMOKE-OK。
- 标题倍率（同日，已提交）：`:heading-scale` 绑定
  `eikonal.typesetting.clim:*heading-scale*`，`text-attributes-text-style` 的
  标题字号乘这个倍率，并进版面缓存键；`make font-scopes` 19/0。
- `check-appearance-ui` **31/0**；`make test` 382/0；`make smoke` SMOKE-OK。
- **TM1.3 完成**：三族、两字号、行距、标题比例都走外观协议，主题启停即生效；
  `C-+` 仍按窗格改字号（主题不回写）。

### TM1.4 底栏段（部分，2026-12-07，已提交）

- `:info-bar-segments` 设置（默认 `(:mode :cursor :minor :errors :path)`），
  `draw-editor-status-bar` 按它决定画哪些段；主题改列表即可增删段，顺序仍按
  原有右→左布局。
- `resolve-app-spec` 修正：普通列表按数据返回（此前任何 cons 都被当 `(:eval …)`
  或报错），所以列表类设置可用。
- `check-appearance-ui` 扩到 **35/0**；`make chrome-icons` 26/0；`make test`
  382/0；`make smoke` SMOKE-OK。
- AI 顶栏段（同日，已提交）：`:ai-status-segments` 控制身份/模式/动作空间/
  live/权限/计划/目标/待办/子代理/后台；`ai-status-left-pieces` 与
  `ai-status-right-pieces` 按列表过滤。`check-appearance-ui` **38/0**；
  `make chrome-icons` 26/0；`make test` 382/0；`make smoke` SMOKE-OK。
- 图标几何进设置（同日，已提交）：`:status-bar-icon-size` / `:status-bar-side-pad`
  / `:status-bar-gap` / `:ai-status-icon-size` / `:ai-status-icon-gap` /
  `:ai-status-margin` / `:ai-status-separator` / `:ai-status-piece-gap`；
  底栏与顶栏的绘制按设置读取。`check-appearance-ui` **40/0**；
  `make chrome-icons` 26/0；`make test` 382/0；`make smoke` SMOKE-OK。
- 段函数多值（同日，已提交）：新增 `ai-status-segment-value` 泛型，按 key
  返回 `(values TEXT INK WIDTH-HINT)`；`ai-status-left/right-pieces` 由它建 piece，
  身份/权限的图标与 presentation 仍按 key 挂。信息条段仍按固定右→左布局（未做自由
  排序，不是验收项）。
- **TM1.4 完成**。
- 收尾：TM1.5 已完成（见上）。**TM1 线完成**。

### TM1.5 文档与示例（部分，2026-12-07，已提交）

- `documentation/theme.md` 增加「外观主题：face + setting + spec」一节：设置表、
  `custom-theme-set-settings` 示例、`describe-appearance`、config.lisp 边界。
- 新增 `examples/eikonal-default-theme.lisp`：浅色 face + 一组 setting 的参考快照；
  已实际 `load`，`find-theme` 能取到 `eikonal-default`。
- 补齐（同日）：`theme.md` 顶部改为「face + setting + spec」总表，并链接
  `examples/eikonal-default-theme.lisp`；config.lisp 的边界写进文档。用户目录
  `~/.eikonal.d/config.lisp` 本身不在仓库里，无法替用户清理。
- **TM1.5 完成**（文档/示例部分；仓库不保存用户 config）。

## 6. 约束与风险

- **face 只有数据**：不做函数化，否则亮暗条件与对比度检查不可判定。
- **排版吃快照，绘制可现算**：函数档值由 `apply-appearance` 求一次进快照；
  任何现算都不许进缓存键（今天的事故形态：按新字长、按旧盒子画）。
- **摘要优先**：能内容寻址就内容寻址；不可寻址的（闭包/句柄）显式标记并强刷，
  不要偷偷退化成「看起来对」。
- **动态绑定只用于临时外观**：`with-appearance` 结束必须回到原摘要（用
  `unwind-protect` + `progv`，别手写 save/restore）。
- **钩子不进缓存键**、不许读版面缓存、不许改别的设置（防重入泥潭）。
- **不过度设计**：不做 customize 界面、不造配置 DSL、不做异步应用（外观重算必须是
  同步且幂等的，否则调试成本指数上升）。

## 7. 附录 A：设置清单（数据）

> 每项：当前值 / 现在写在哪 / 接线后谁读它。随接线进度更新；设计在 §2，别在这里写设计。

| 设置 | 当前值 | 现在写在哪 | 接线后读取点 |
| :--- | :--- | :--- | :--- |
| `:ui-font-family` | `"Inter"` | `ui-font.lisp:*ui-font-family*` | `install-ui-font` |
| `:body-font-family` | NIL → DejaVu Sans Mono（config 换 Latin Modern Roman） | `cjk-font.lisp:*body-font-family*` | `install-font-profiles` |
| `:chat-font-family` | `"JetBrains Mono"` | `ui-scale.lisp:*chat-font-family*` | `install-chat-font` |
| `:font-size` | 18 | `ui-scale.lisp:*font-size*` | `set-initial-font-size` |
| `:ui-font-size` | 14 | `ui-scale.lisp:348` | 三处 text style |
| `:ui-scale` | 0.68 | `ui-scale.lisp:*ui-scale*` | `design-px` |
| `:line-leading-ratio` | 1.18 | typesetting 引擎 | 段落排版 |
| `:bottom-bar-height` | 32 | `gui.lisp:*bottom-bar-height*` | `info-pane` / `ai-status` |
| `:document-inset` | 15 | `document-surface.lisp:63` | 版面原点 |
| `:panel-separator` | 6 | `windows-layout.lisp` | `place-windows` |
| `:chat-column-min` / `:editor-column-min` | 320 / 320 | `design-tokens.lisp` | 分栏 |
| `:radius-bubble` / `:radius-card` / `:hairline` | 20 / 8 / 1 | `design-tokens.lisp` | 气泡、代码卡、边框 |
| `:icon-grid` / `:icon-stroke` | 16 / 1.15 | `ai-status-bar.lisp` | 图标绘制 |
| `:ai-status-separator` | `"  ·  "` | `ai-status-bar.lisp` | 状态行分段 |
| 信息条段顺序 / AI 行段顺序 | 代码里写死 | `display-chat-info` / `display-editor-info` / `ai-status-bar.lisp` | 段列表 spec |

## 8. 结果

（TM1.1 见 §5；其余未开工。）
