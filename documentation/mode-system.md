# 模式系统（mode）

> 状态：current；最后核对：2026-12-30。只讲模式系统：对象模型、定义形式、每缓冲区
> 状态、组合、生命周期、自省；加语言流程见 [extending.md](extending.md)。mode 只决定
> capabilities/commands，视图由 document surface 承担。

## 0. 一句话

**模式名 = 类名 = 变量名。类给行为，实例给身份，state 给每缓冲区数据，registry 给
管理，priority 给确定的组合顺序。**

## 1. 对象模型与定义形式

```lisp
(define-mode my-mode (:parent text-mode) ...)
;; 展开出：类的 defclass、实例的 defparameter my-mode、register-mode
```

| 东西 | 负责 | 谁读它 |
| :--- | :--- | :--- |
| 类 | `defmethod` 特化、额外槽、类型判断 | 方法分派、`describe-mode` |
| 实例 | 注册表键、缓冲区里的指针、文件类型关联 | `find-mode`、`set-buffer-mode` |
| 类符号 | 父模式的超类 | `defclass` |

身份是**实例**，不是类：重载模式时 `reinitialize-instance` 就地更新已登记对象，缓冲区
指针不变；重定义类则注册表、文件类型关联、缓冲区指针都要换。

| 选项 | 默认 | 说明 |
| :--- | :--- | :--- |
| `:parent` | nil | 父模式；字面符号时同时是生成类的超类，表达式时只继承变量 |
| `:depends-on` | nil | **仅 minor/global-minor**：运行时依赖，同作用域；定义/注册时判环 |
| `:description` / `:lighter` | nil | 长名 / 模式行短名 |
| `:priority` | 0 | 同类模式内顺序，越大越靠前 |
| `:command-table` | nil | 命令表指称（符号/字符串/表对象） |
| `:state-class` | nil | 每缓冲区状态类（`mode-state` 子类） |
| `:comment-syntax` | nil | 行注释前缀，供 `M-;` |
| `:keys` | nil | `((命令 手势表) ...)`，写进 `:command-table` |
| `:slots` | nil | 模式级全局槽：**未实现**，传了报未知关键字 |

`define-minor-mode` **不**接收 `:comment-syntax` / `:leave-hook`（也不接收 `:slots`），
另有 `:enable-hook` / `:disable-hook` / `:global`；`:depends-on` 只属于
minor/global-minor。视图/分析器选项已从 lambda list 删除；`define-global-minor-mode`
对所有缓冲区生效。命名
约定：类名=模式名；状态类 `<mode>-state`（`:state-class` 仍要显式给）；钩子
`<mode>-hook`、`-leave-hook`、`-enable-hook`、`-disable-hook`。模式宏在登记后执行 body；
这时 NAME 已是模式对象，命令表要写符号；`:keys` 没给 `:command-table` 时宏展开期报错；
登记时同名模式来自另一文件会警告（`register-mode`）。

## 2. 每缓冲区状态与依赖

- `mode-state` 基类：`state-mode` / `state-buffer`；`make-mode-state` / `mode-enter` /
  `mode-leave` 默认「无状态、什么都不做」。`mode-mixin` 有 `%mode-states`（`(模式 .
  状态)` alist）；`buffer-mode-state` 读写，非标准缓冲区返回 NIL。
- 生命周期：`MODE-LEAVE` → 离开钩子 → 丢状态 → 换指针 → `MODE-ENTER` → 模式钩子 →
  重建显示该缓冲区的 surface session；minor 开关同顺序。生命周期错误只报告
  （`*mode-error-reporter*`，默认 `WARN`），不打断切换。
- 切模式时**缓冲区自己的编辑器变量保留**（用户设过的值压过模式默认值）；只有未显式设置
  的变量按新模式继承链取值。
- `:depends-on` 只在 minor/global-minor 生效，依赖必须同作用域；跨作用域、依赖 major、
  自依赖和环在定义/注册时拒绝。`enable-minor-mode` 先开依赖，每个开启的模式记原因
  `:manual` 或依赖它的模式对象；关闭一个模式先关仍依赖它的活跃模式，它自动带起且已无
  开启原因的依赖也一起关闭。依赖模式进入 `active-minor-modes`；`describe-mode` 显示依赖；
  `mode-dependencies` / `minor-mode-dependencies` / `mode-dependency-cycle-p` 可自省。

## 3. document 能力、session 与 surface

mode 声明 document 允许什么。能力用关键字集合（`+document-capability-keywords+`），命令层
只问关键字，不认具体 mode 类。

| 泛型 | 默认 | 说明 |
| :--- | :--- | :--- |
| `mode-document-capabilities` | `(:text.edit :selection :copy)` | 允许的能力集合 |
| `mode-document-editable-p` | `T` | 只读面板特化 `NIL` |
| `mode-parse-document` | 纯文本 → text-run + line-break | codec |
| `mode-serialize-document` | `document-plain-text` | codec |
| `mode-allows-operation-p` | 按操作查能力白名单 | 未知操作 = 拒绝 |

操作 → 能力映射在 `+document-operation-capabilities+`：`:insert-text` / `:delete-text` /
`:replace-text` → `:text.edit`，`:wrap-inline` → `:text.markup`，`:set-heading` →
`:block.heading` 等；节点按种类查 `document-node-capability`（链接 `:inline.link`、图片
`:inline.image`、其他对象 `:inline.object`、标题块 `:block.heading`、代码格/输出
`:code.execute` 等）。这是**白名单**：
没登记的操作一律拒绝。

`document-session` 把 document、mode、backend（`:buffer` / `:tree` / `:builder`）和 view
state（光标/选区/滚动）绑在一起；`make-buffer-document-session` 是 buffer 入口，
`make-document-session` 用于 tree/builder。命令层只调 `session-edit`，顺序固定：
`ensure-document-operation`（只读 + 能力，在开事务前）→ 规范化位置/节点 → 开事务用
document 协议插入/删除/替换 → 提交 → 更新光标/选区（view state，不进 document）。不允许
的操作报 `document-operation-not-allowed`（带 mode/operation/capability/node，正文不变、
无撤销条目）；mode 允许但未实现报 `document-operation-unsupported`。当前只实现文本操作。

**surface**：`document-surface-pane` 只接收 `document-session`，不直接接缓冲区；版面按
revision / 编辑序号（`document-edit-epoch`）/ 宽度 / 注解数缓存，滚动只改绘制原点；
`view-state-mark` / `view-state-selection` 给 mark/选区，选区复制走
`document-surface-copy`（只读 session 也允许 `:select`/`:copy`）；对象点击先经
`session-object-at`，mode 允许 `:object.edit` 才交 `inline-object-click`。frame 按
`document-surface-editable-p` 选命令表。

- **`text-mode`**：`.txt` / `.text` / 无后缀回落到它；能力只有 `:text.edit` /
  `:selection` / `:copy`；打开含对象的缓冲区或切到 text-mode 时设只读并给诊断，存盘前
  钩子再拒绝。
- **`eikon-mode`**：`.eikon` 与 `.md` 同一 document 模型，surface 用 `:tree` backend；
  能力见 [eikon-mode.md](eikon-mode.md)。
- **Markdown**：非 canonical `.md` 默认 source 模式（文本缓冲区，字节无损）；canonical
  `.md` 以树文档打开（document 模式）。块是节点，编辑只重写被碰的块，保存走
  `session-edit`；raw span 只作 fallback。任务框 `C-c C-t` 在树文档里走 document
  事务（owner 记为当前 session），source 缓冲区里走 `session-edit`；表格导航与结构、
  块编辑走 core 通用命令（Tab 换格、`table-*` 等），本子系统没有 Markdown 专用的
  表格或插入块键。
- **主编辑区 ↔ surface**：txt/md 默认把当前窗格换成 `document-surface-pane`（txt 用
  `:buffer`、`.md` 用 `:tree`）；`C-x C-v` 手动切换，`C-c C-r` 回 line view。surface 里
  `Esc` 开/收聊天面板，line view 里 `Esc` 回到可编辑 surface。切换时 point/mark/滚动迁进
  session 的 view state，`C-x C-s` 走 session/save-buffer-file；surface 里 `M-w` 复制选区、
  `C-y` 插回 kill ring，`PageUp`/`PageDown` 视图与光标一起翻页。surface 编辑键把回车、C-k、
  C-w、C-y、C-d、C-x u 翻成 `session-edit`；未绑定的可打印字符（汉字/IME 提交）路由到
  `com-document-editor-insert`。
- **只读面板**：`read-only-document-mode` 声明
  `(:document.read-only :selection :copy)`、不可编辑；
  `open-read-only-document-session` 以 `:tree` 打开 document surface。主题列表、帮助
  document 视图、包列表 document 视图已迁移；包列表默认入口走 `package-document-table`，
  旧行视图保留 `PACKAGE-MENU-SHOW-LINE` fallback；聊天 document 视图也是只读 session。

## 4. 组合规则

- **只有一份活动模式表**：major 一个，minor 任意多个，global minor 对所有缓冲区生效。
- 顺序由 `ORDER-MODES` 决定：priority 降序，同分按定义序，再同按名字；**不依赖用户开启
  顺序**，两个 minor 抢同一个键时谁赢可复现。
- 命令表叠加：局部 minor → major → global minor → 全局表 → 调用方默认值。
- global minor 开关让所有缓冲区的命令表缓存失效（`*command-table-generation*`）。

## 5. 视图与缩进

语法 view/analyzer 层已删除：`MAKE-MODE-VIEW` / `MAKE-MODE-ANALYZER` 不再被调用，
`LINE-CACHE` 已删；`:view-class` / `:view-maker` / `:analyzer-class` 已从 lambda list
删除。缩进只剩扩展点：`MODE-INDENT-LINE` 泛型，核心无默认方法，`TAB` 也不绑缩进命令
（`com-indent-line` 不存在）。注释由 `:comment-syntax` 决定；`M-;` / `C-M-;` 走
`COM-COMMENT-LINE` / `COM-UNCOMMENT-LINE`。

## 6. 自省与边界

- `describe-mode`（`C-h m`）走 `help-show-mode` 打开帮助 document 页：名字/种类/类/
  parent/priority/lighter/state 类/注释前缀/钩子/命令表/来源/变量。`mode-summary` /
  `mode-summary-string` 给帮助系统与 `M-x`；`find-mode` / `all-registered-modes` /
  `mode-definition-order` 供审计与 `C-h m`；模式记 `SOURCE-LOCATION`。
- 词边界已有 mode 扩展点：`mode-word-boundary-kind`（默认按 Unicode 类）、
  `mode-word-boundary-provider`（包可注册分词器）、`mode-word-boundary-subword-p`（可选
  camelCase）；分词器本身不在核心。
- `:slots` 未做；global minor 每缓冲区状态是否懒创建未定；运行时依赖只支持同作用域；
  auto-mode 规则评估后未做。
- 不采用 Lem 的「类即身份」或动态合成类；不做对任意函数的 advice；每缓冲区符号值（Emacs
  buffer-local）用显式 `mode-state` 替代。

## 7. 检查

模式层没有纳入 `make test` 的独立检查，模式依赖/级联用手动探针
`dev/probes/check-mode-dependencies.lisp`。改动后跑 `make test`（纯层 + 4 条核心检查），
document 能力/session 由 `check-document-model` 覆盖；窗口层再跑 `make smoke`。
