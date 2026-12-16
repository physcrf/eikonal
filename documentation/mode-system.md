# 模式系统（mode）

> 状态：current；最后核对：2026-12-15（NY1.5：minor/global-minor 的 `:depends-on`、开启原因、级联关闭；G6 的 `.md` source/document 双模式、WB1 词边界扩展点、LR17 缩进命令后复核；mode 只决定 capabilities/commands，视图由 document surface 承担）。

> 2026-10-25。只讲模式系统：对象模型、定义形式、每缓冲区状态、组合、生命周期、自省。
> 加语言的完整流程见 [extending.md](extending.md)；状态见 [README.md](README.md)。

## 0. 一句话

**模式名 = 类名 = 变量名。类给行为，实例给身份，state 给每缓冲区数据，registry 给管理，
priority 给确定的组合顺序。**

## 1. 对象模型：一个名字，三个命名空间

```lisp
(define-mode my-mode (:parent text-mode) ...)

;; 展开出三样东西：
(defclass my-mode (text-mode) (...))                  ; 类 = 行为
(defparameter my-mode (make-instance 'my-mode ...))   ; 实例 = 身份
(register-mode my-mode)                               ; 注册 = 管理
```

| 东西 | 负责 | 谁读它 |
| :--- | :--- | :--- |
| 类 | `defmethod` 特化、额外槽、类型判断 | 方法分派、`describe-mode` |
| 实例 | 注册表键、缓冲区里的指针、文件类型关联 | `find-mode`、`set-buffer-mode` |
| 类符号 | 父模式的超类 | `defclass` |

身份仍是**实例**，不是类：重载一个模式时 `reinitialize-instance` 就地更新已登记的对象，
缓冲区里存的指针不变；如果改成重定义类，注册表、文件类型关联、缓冲区指针都要换。

## 2. 定义形式

```lisp
(define-mode name
    (:description "…" :parent parent :variables ((x 1))
     :command-table 'table
     :state-class 'state :comment-syntax "// " :keys (...) :priority 0 :lighter "…")
  body)
```

| 选项 | 默认 | 说明 |
| :--- | :--- | :--- |
| `:parent` | nil | 父模式；字面符号时同时是生成的类的超类，表达式时只继承变量 |
| `:depends-on` | nil | **仅 `define-minor-mode` / global-minor**：运行时依赖，同作用域；定义/注册时判环 |
| `:description` | nil | 给人看的长名 |
| `:priority` | 0 | 同类模式内的顺序，越大越靠前 |
| `:lighter` | nil | 模式行短名 |
| `:command-table` | nil | 命令表指称（符号/字符串/表对象） |
| `:state-class` | nil | 每缓冲区状态类（`mode-state` 子类） |
| `:comment-syntax` | nil | 行注释前缀，供 `M-;` 使用 |
| `:keys` | nil | `((命令 手势表) ...)`，写进 `:command-table` |
| `:slots` | nil | 模式级全局槽：**未实现**，`:SLOTS` 不在 lambda list，传了报未知关键字 |

`define-minor-mode` 参数相同；视图/分析器选项已从 lambda list 删除（T8d-3），传了报未知关键字；另有 `:enable-hook` / `:disable-hook` / `:depends-on`。
`define-global-minor-mode` 对所有缓冲区生效。命名约定（宏自动生成，不要手写）：

- 类名：模式名本身；
- 状态类：`<mode>-state`（只是约定，`:state-class` 仍要显式给）；
- 钩子：`<mode>-hook`、`<mode>-leave-hook`、`<mode>-enable-hook`、`<mode>-disable-hook`。

模式宏在登记后执行 body；这时 NAME 已经是模式对象，命令表要写成符号：

```lisp
(define-mode my-mode (:command-table 'my-table) nil)
```

### 2.1 目标展开

`define-mode` 先 `defclass`，再建实例、`register-mode`、安装 `:keys`，最后跑 body。
`:keys` 没给 `:command-table` 时在宏展开期报错。登记时只做一处检查：**同名模式来自
另一个文件**时警告（`register-mode`，见 `code/mode/mode.lisp`）；`:state-class` 的类型
与重名没有额外校验。

## 3. 每缓冲区状态

- `mode-state` 基类：`state-mode` / `state-buffer`；`make-mode-state` / `mode-enter` /
  `mode-leave` 三个泛型，默认实现是「无状态、什么都不做」。
- `mode-mixin` 有 `%mode-states`（`(模式 . 状态)` 的 alist）；`buffer-mode-state` 读写，
  非标准缓冲区返回 NIL。
- 生命周期：`MODE-LEAVE` → 离开钩子 → 丢状态 → 换指针 → `MODE-ENTER` → 模式钩子 →
  重建显示该缓冲区的 surface session；minor 开关同顺序（关掉时状态留到钩子跑完）。
- 生命周期错误只报告（`*mode-error-reporter*`，默认 `WARN`），不打断模式切换。
- 切模式时**缓冲区自己的编辑器变量保留**（用户设过的值仍压过模式默认值）；只有未显式
  设置的变量按新模式继承链取值。

### 3.1 minor 依赖与级联（NY1.5，2026-12-15）

- `:depends-on (other-minor ...)` 只在 minor / global-minor 上生效；依赖必须同作用域：
  局部 minor 依赖局部 minor，global-minor 依赖 global-minor。跨作用域、依赖 major、自依赖
  和环在定义 / 注册时拒绝；`:parent` 仍是定义继承 / 变量继承，不是运行时依赖。
- `enable-minor-mode` 先开依赖。每个开启的模式记下原因：`:manual` 或依赖它的模式对象；
  一个依赖被多个模式共用时，关闭其中一个不会关掉仍有原因（或被手动开启）的依赖。
- 关闭一个模式时先关闭仍依赖它的活跃模式，再关它自己；它自动带起、已经没有任何开启原因的
  依赖也一起关闭。生命周期错误继续交给 `*mode-error-reporter*`，priority 和每缓冲 state 不变。
- 依赖模式进入 `active-minor-modes`，因此模式行按既有规则显示；`describe-mode` 帮助页显示
  “依赖”，`mode-dependencies` / `minor-mode-dependencies` / `mode-dependency-cycle-p` 可自省。

## 3.5 document 能力与 session

mode 同时声明它的 document 允许什么。能力用关键字集合
（`+document-capability-keywords+`），命令层只问关键字，不认具体 mode 类；文件类型、
surface 由 document 层统一提供，不再有视图工厂。

| 泛型 | 默认 | 说明 |
| :--- | :--- | :--- |
| `mode-document-capabilities` | `(:text.edit :selection :copy)` | 允许的能力集合 |
| `mode-document-editable-p` | `T` | 只读面板特化成 `NIL` |
| `mode-parse-document` | 纯文本 → text-run + line-break | codec |
| `mode-serialize-document` | `document-plain-text` | codec |
| `mode-allows-operation-p` | 按操作 → 能力查白名单 | 未知操作 = 拒绝 |

操作 → 能力的映射在 `+document-operation-capabilities+`：`:insert-text` /
`:delete-text` / `:replace-text` → `:text.edit`，`:wrap-inline` → `:text.markup`，
`:set-heading` → `:block.heading`…… 节点也按种类查 `document-node-capability`
（链接 `:inline.link`、图片 `:inline.image`、其他对象 `:inline.object`、标题块
`:block.heading`……）。这是**白名单**：没登记的操作一律拒绝，不能靠「命令表里没绑键」
充当能力边界。

```lisp
(defmethod mode-document-capabilities ((mode markdown-mode))
  '(:text.edit :text.markup :inline.link :inline.image
    :block.heading :block.list :block.quote :block.code :block.table
    :selection :copy))
```

`document-session` 把 document、mode、backend（`:buffer` / `:tree` / `:builder`）和
view state（光标 / 选区 / 滚动）绑在一起；`make-buffer-document-session` 是 buffer 的
入口，`make-document-session` 用于 tree / builder。命令层只调 `session-edit`，顺序固定：

1. `ensure-document-operation`（只读 + 能力，在打开事务之前）；
2. 规范化位置 / 节点；
3. 打开 document 事务，用 document 协议插入 / 删除 / 替换；
4. 提交；
5. 更新光标 / 选区（view state，不进 document）。

不允许的操作报 `document-operation-not-allowed`（带 mode / operation / capability /
node），此时正文不变、没有撤销条目；mode 允许但这一阶段还没实现的操作报
`document-operation-unsupported`（同样是 `eikonal.error` 子类，命令循环会显示成
一条消息）。Phase A 只实现文本操作（`:insert-text` / `:delete-text` /
`:replace-text`）；结构操作在后面的阶段接，但能力表已经可以先声明。

公共 API 因这批符号升到 v4；`markdown-mode` 通过 `eikonal.api` 声明能力并接上
`:markdown` codec。

> 2026-11-05 方向（已落地）：mode 不是文档模型。`markdown-mode` / `eikon-mode` 是同一套
> document 模型，差异只在 capabilities / commands；G6 起 Markdown 的字节
> 保真由 source 模式承担（文本即 truth），document 模式以模型为 truth、canonical
> 写回。见
> UD1。

**surface 基座（Phase B）**：`document-surface-pane` 只接收 `document-session`，
不再直接接缓冲区。版面按 document revision / 编辑序号（`document-edit-epoch`）/ 宽度 /
注解数缓存——revision 要到事务提交才前进，编辑序号每次记录编辑就前进，滚动只改绘制原点；
`view-state-mark` 与 `view-state-selection` 给出 mark/选区，选区复制走
`document-surface-copy`（只读 session 也允许 `:select` / `:copy`，它们不受
“可编辑”门限制）。对象点击先经 `session-object-at`，mode 允许 `:object.edit` 时交给
`inline-object-click`，否则只选中对象。可编辑与只读共用窗格类，frame 按
`document-surface-editable-p` 选命令表：只读表不绑编辑键。

**`text-mode`（Phase C）**：`.txt` / `.text` 和没有后缀的文件回落到它；能力只有
`:text.edit` / `:selection` / `:copy`，codec 是纯文本 ↔ text-run + line-break。
对象、块与结构操作都在能力表之外，`session-edit` 在事务前拒绝。打开含对象的缓冲区
（或把它切到 text-mode）时进入模式会把它设成只读并给显式诊断；存盘前钩子再拒绝一次，
不会把对象静默写成字符串。要编辑对象请切到 `eikon-mode`。

**`eikon-mode`（Phase D/E）**：`.eikon` 和 `.md` 是同一套 document 模型，
页面只是它的 codec；surface 用 `:tree` backend，`.md` 也已默认树文档（UD1 Stage 4）。
`mode-parse-document` 把页面元素变成节点
（字符串 / `:line` / 行内对象 / `:block`），`mode-serialize-document` 反过来写回页面。
只读 header 进 session 的 `:READ-ONLY` 门，不靠 mode 能力猜测。能力包含
`:text.edit`、`:inline.object` / `:object.edit`、五种块与 `:selection` / `:copy`。
详见 [eikon-mode.md](eikon-mode.md)。

**Markdown（Phase E，G6 后分两种模式）**：非 canonical `.md` 默认 source 模式
（文本缓冲区，字节无损）；canonical `.md` 直接以树文档打开（document 模式）。块是
节点，编辑只重写被碰的块，保存走 `session-edit`；raw span 只作无法重建块时的
fallback。任务框 `C-c C-t`、表格结构
`C-c C-i/k/j/m/a`、Tab 换格、复制代码块 `C-c C-b`、插入块 `C-c C-h/e/q/l` 都按 session
记事务；旧 span 结构命令（bold/italic/标题/列表/引用/围栏/链接）已删。目标是同一套
document 模型的 codec（UD1，已落地）。

**主编辑区 ↔ document surface（Phase F）**：有文件或普通命名的 txt/md 经 `SHOW-BUFFER` / 打开文件时
默认把主编辑区**当前窗格**换成 `document-surface-pane`（txt 用 `:buffer`、`.md` 用 `:tree` backend）；
`C-x C-v` 手动切换，`C-c C-r` 回 line view（回退会把 frame 的 auto 关闭，
直到用户再切回 surface）。surface 里的 `Esc` 是**聊天面板的开/收**（编辑列收起/放回），
line view 里的 `Esc` 是反方向：回到可编辑 surface（`C-x C-v` 同效）—— `Esc` 在整个
编辑区里既不换视图、也不退出 eikonal。切换时 point/mark/滚动迁进 session 的 view state，编辑与
`C-x C-s` 走 session/save-buffer-file，回 line view 时把光标写回 point；surface
命令表里 `M-w` 复制选区、`C-y` 把 kill ring 插回（surface 走节点/注解，对象与富文本
不丢；纯文本只是回退），`C-s` / `C-r` 在
document 纯文本上搜索并把命中变成选区。`PageUp` / `PageDown` 是**视图和光标一起**
翻一页（页高 = 窗格高 − 上下各一行），`Home` / `End` 同理（光标到文档头 / 尾）：翻到顶
时光标也在顶上，翻不动则送到文档头 / 尾（Emacs 的 beginning/end-of-buffer）—— 只滚视图
会把光标留在原处，下一次方向键又把视图拽回光标，看起来像「翻到顶又弹回底部」。`.eikon` 在主窗格装 tree session
（对象不经过 buffer 行），C-x C-s 原子写回；回 line view 时把最新页面序列化成只读
源码缓冲区显示，再 `C-x C-v` 复用同一棵 tree document。输入法的 preedit 与候选框
定位已接 surface（`NOTE-TEXT-INPUT-POSITION`）；txt/md/eikon surface 都可再分窗：新窗格用同一 document 的新 session（复制当前
view state、undo/redo 栈，各窗光标/滚动独立），回 line view 时一起摘掉。surface 编辑键把回车、
C-k、C-w、C-y、C-d、C-x u 翻成 `session-edit`；选区/行尾端点先折成 fragment
合法边界；C-M-0 能关掉分窗 surface。没绑定的可打印字符（汉字/IME 提交）也路由到
`com-document-editor-insert`，不落回 buffer 行编辑。回 line view 时把 surface 的滚动量也
写回 line view 的 viewport；C-M-0 关分窗，C-M-1 在额外 surface 上会把它提升为主
surface 并摘掉原来的主窗格。

**只读面板（Phase G）**：`read-only-document-mode` 声明
`(:document.read-only :selection :copy)`、不可编辑；`open-read-only-document-session`
把 document 以 `:tree` backend 开在 document surface 里。主题列表、帮助 document 视图、包列表 document 视图已迁移；帮助有专用
`help-document-table`（Tab/Return/l/r），包列表默认入口走 `package-document-table`（行级标记仍作用于同一个 _Packages_
缓冲区），旧行视图保留为 `PACKAGE-MENU-SHOW-LINE` fallback。聊天 document 视图也改成只读 session，builder 每 0.5 秒重建（流式消息能长出来）；
主聊天面板从第一帧就是 document surface；旧的切换用户命令与旧自绘窗格都已删除。

## 4. 组合规则

- **只有一份活动模式表**：major 一个，minor 任意多个，global minor 对所有缓冲区生效。
- 顺序由 `ORDER-MODES` 决定：priority 降序，同分按定义序，再同按名字；**不依赖用户
  开启顺序**。两个 minor 抢同一个键时，谁赢是可复现的。
- 命令表叠加：局部 minor → major → global minor → 全局表 → 调用方默认值。
- global minor 的开关会让所有缓冲区的命令表缓存失效（`*command-table-generation*`），
  不需要维护「所有缓冲区」的表。

## 5. 视图与分析器（已删除）

T8 之后语法 view/analyzer 层删除：`MAKE-MODE-VIEW` / `MAKE-MODE-ANALYZER` 不再被
调用，`LINE-CACHE` 也已删除。`:view-class` / `:view-maker` / `:analyzer-class` 已从
`define-mode` 的 lambda list 删除，再传会报未知关键字；编辑面由 document surface 承担。

- 缩进只剩扩展点：`MODE-INDENT-LINE` 泛型，核心不提供默认方法，`TAB` 也不绑缩进
  命令（T7 删掉了 TAB 直写缩进；`com-indent-line` 不存在）。
- 注释由 `:comment-syntax` 决定；`M-;` / `C-M-;` 走 `COM-COMMENT-LINE` /
  `COM-UNCOMMENT-LINE`。

## 6. 自省

- `describe-mode`（`C-h m`）走 `help-show-mode` 打开帮助 document 页：名字/种类/类/
  parent/priority/lighter/state 类/注释前缀/钩子/命令表/来源/变量；一行摘要只在帮助
  层不可用时兜底。
- `mode-summary` / `mode-summary-string` 给帮助系统与 `M-x` 用。
- `find-mode` / `all-registered-modes` / `mode-definition-order` 供审计与 `C-h m`。
- `mode-dependencies` / `minor-mode-dependencies` 给出运行时依赖；`mode-dependency-cycle-p`
  检查依赖环。
- 模式记录 `SOURCE-LOCATION`（定义来源文件/行）；帮助页能跳到源码。

## 7. 边界与未做

- 词边界已有 mode 扩展点：`mode-word-boundary-kind`（默认按 Unicode 类）、
  `mode-word-boundary-provider`（包可注册分词器）、`mode-word-boundary-subword-p`
  （可选 camelCase）；分词器本身不在核心。
- `:slots`（模式级全局槽）未做。
- global minor 的每缓冲区状态是否懒创建，未定。
- 运行时依赖目前只支持同作用域（局部 ↔ 局部、global ↔ global）；跨作用域依赖、批量
  enable/disable 的 marks 方案另议；auto-mode 规则（NY1.6）评估后未做。
- 不采用 Lem 的「类即身份」或动态合成类；不做对任意函数的 advice。
- 每缓冲区符号值（Emacs buffer-local）不直接支持，用显式 `mode-state` 替代。

## 8. 检查

原 `check-modes` / `check-document-capabilities` / `check-package-runtime` 已于
2026-11-23 随门禁收缩退役；模式层当前没有独立检查。改动后跑 `make test`
（document model / transaction / paths / api-surface 4 条核心检查），document
能力/session 由 `check-document-model` 覆盖；要窗口层的再跑 `make smoke`。
