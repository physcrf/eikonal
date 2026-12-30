# 包与运行时扩展指南

> 状态：current；最后核对：2026-12-30。给「加语言 / 加对象 / 打一个包」看。API 只引用
> `:stable`（见 api-stability.md）；架构见 [architecture.md](architecture.md)，节点协议见
> extension-protocol.md。

## 0. 三种扩展方式

| 想做 | 用什么 | 新系统 |
| :--- | :--- | :--- |
| 改一类文件的按键、缩进、注释、视图 | **major mode** | 否（可放包里） |
| 叠一层可选行为（只读、行号……） | **minor mode** | 否 |
| 加语言、对象或一整套功能 | **包**（模式 + 系统 + 清单） | 是 |

必载核心只带 fundamental（纯文本）、宿主 Lisp 模式（`eikonal.lisp-mode`）与通用命令表；
`.eikon`/Markdown 是随 core 分发的内容子系统（`code/eikon/`、`code/markdown/`）；其他
语言支持走包。包是分发单位（名字、版本、依赖、归档、安装目录），加载后注册模式、命令、
钩子。语言包通常是 `eikonal/` 同级 checkout（`../eikonal.<名字>/`）或
`../eikonal.knowledge/eikonal.<名字>/` 下的子包（默认不加载）；安装的放
`~/.eikonal.d/packages/<名字>-<版本>/`；`EIKONAL_PACKAGE_PATH` 可追加目录。当前运行时包
清单见 [package-index.md](package-index.md)。

## 1. 加一门语言

以现有一级包为模板（例如 `../eikonal.latex/`）；core 的 Markdown 子系统
（`code/markdown/`）仍可作为语言模式实现的参考，但它不再作为可安装包分发。

### 1.1 定义命令

`define-user-command` 省略 `:command-table` 时只登记名字与函数，不进任何表（M-x 看不见）。
挂到共享面导出的全局表：

```lisp
(eikonal.editor.api:define-user-command
    (my-format-buffer :name "Format buffer" :command-table eikonal.editor.api:global-table) ()
  (my-format-buffer-function))
```

`eikonal.editor.api:global-table` / `fundamental-table` 是**表指称**（符号，不是表对象），
`find-command-by-name` 等直接接受。`define-command-table` 不在共享面；需要独立命令表就先
挂全局表。用户命令用 `define-user-command`（名字不带 `COM-`），内部实现用普通函数；
`bind-user-key` 绑定用户键，拒绝内部命令。见 [command-layer.md](command-layer.md)。

**agent 可调用**（默认 fail-closed）：在 `define-user-command` 选项写 `:safety`、
`:approval`、`:undo-group`、`:agent-callable`、`:condition`、`:condition-predicate`；
语义、缺省与校验见 [command-layer.md](command-layer.md) §4。内部命令永远不可 agent 调用。

### 1.2 定义模式

```lisp
(eikonal.api:define-mode my-mode
    (:description "My Language" :lighter "MY"
     :command-table eikonal.editor.api:global-table
     :comment-syntax "// " :hook my-mode-hook :leave-hook 'my-mode-leave)
  nil)
```

选项（major）：`:parent`（变量继承；字面模式名时同时是生成类超类）、`:command-table`
（表指称）、`:state-class`（`mode-state` 子类）、`:comment-syntax`（供 `M-;`）、`:keys`
（声明式绑键）、`:priority` / `:lighter`。`define-minor-mode` **不**接收 `:comment-syntax`
/ `:leave-hook`，另有 `:enable-hook` / `:disable-hook` / `:global` / `:depends-on`
（仅 minor，同作用域，开启前先开）；视图/分析器选项已删除。`define-global-minor-mode`
对所有缓冲区生效。`:depends-on` 跨作用域/依赖 major/自依赖/环在定义或注册时报错；开启先
开依赖，关闭先关依赖它的活跃模式，自动带起且无开启原因的依赖也关闭。`:parent` 是定义继承、
不是运行时依赖；`describe-mode` 显示依赖。

**钩子**：`eikonal.editor.api:define-hook name :documentation ... :signature ((value
integer) ...)`；签名项可写参数名或 `(参数名 类型)`，`run-hook` / `run-hook-for-buffer` 检查
实参个数与类型，只校验显式声明的签名（未声明放行）；`:once t` 跑一次后摘掉。模式宏生成的
钩子已带签名；`M-x describe-hook` 看签名、文档与 handler。

### 1.3 自检查询（只用共享面）

| 想确认 | 调用 |
| :--- | :--- |
| 模式注册了吗 | `(eikonal.api:find-mode "my-mode")` |
| 路径选中哪个模式 | `(eikonal.api:find-mode-for-pathname #p"a.my")` |
| 模式行短名 | `(eikonal.api:mode-lighter mode)` |
| 用户命令在 M-x 表里吗 | `(eikonal.editor.api:find-command-by-name "Format buffer" 'eikonal.editor.api:global-table)` |
| 符号在共享面吗 | `(eikonal.api:api-stability 'eikonal.api:find-mode)` |
| 共享面符号 | `(eikonal.api:api-symbols :stable)`（`:experimental` / `:internal` 同形） |

`find-command-by-name` 是**两个参数**（名字 + 表指称）；不传表用
`eikonal.editor.api:global-table`。模式求值协议（v15 起稳定）：特化共享面泛型
`(buffer-package buffer)` / `(setf ...)`（默认 `CL-USER`）、
`(buffer-character-offset buffer)`、`(mode-evaluate mode text package)`（返回
`(values values printed)`）、`(mode-defun-bounds mode buffer offset)`（返回
`(values start end)`）、`(mode-symbol-at-point mode buffer offset)`。命令（`M-.` /
`C-M-x` / `M-:` / `C-c C-d` 等）仍在 `eikonal.editor`。

### 1.4 关联文件类型

```lisp
(eikonal.api:define-file-type ("my" "mylang") my-mode)
(eikonal.api:define-file-association ("Myfile") my-mode)
(eikonal.api:define-interpreter-mode ("mylang") my-mode)
```

选模式顺序：显式 mode line → 目录 `.eikonal-modes` → 精确文件名 → shebang → 后缀。目录
配置支持 `:file-types` / `:file-names` / `:interpreters` / `:mode`，最近目录先赢，
`*read-eval*` 关闭。

### 1.5 打成包

```
../eikonal.my-lang/
  eikonal-package.sexp
  eikonal.my-lang.asd
  packages.lisp
  mode.lisp
```

不要写 `view.lisp`（视图层已删除）。清单是 plist（`:name` / `:version` / `:api-version` /
`:description` / `:systems` / `:entry-system` / `:requires` / `:provides (:modes …
:file-types …)`）。安装与激活是两步，加载走 ASDF：
`(eikonal.package:package-install "my-lang")` 后 `(eikonal.package:package-load
"my-lang")`；`M-x list-packages` 是可标记包菜单（`i`/`d`/`U`/`x`）；`install-package` /
`load-package` / `unload-package` 可按名操作；启动自动加载由
`M-x set-package-auto-load-mode`（`:none` / `:selected` / `:all`）控制。

## 2. 包与依赖边界

- 新包依赖 `eikonal.api`；节点协议可直接依赖 `eikonal.document`；不要依赖
  `eikonal.editor.base` / `eikonal.base` 内部符号；CLIM 公开绘图/文本样式 API 可用。
- `eikonal.api` 当前 **v15**；清单 `:api-version` 大于当前值会被拒绝，低版本照旧加载。
- `eikonal.math` / `eikonal.image` / `eikonal.markdown` 都声明 `eikonal.api`；所有运行时
  包与 core Markdown 的生产代码里 `eikonal.base::` / `eikonal.editor.base::` 为 0（测试里
  另有 `eikonal.editor.base::` 已知债，见 [package-index.md](package-index.md)），单冒号只剩
  3 处 `eikonal.base:make-empty-text-buffer`。`eikonal.document` 是协议层，不算内部边界。
- `eikonal.rich-text`、`eikonal.fold`、`eikonal.hyperlink` 是核心系统/组件，不是可安装包；
  `eikonal.fold` 只依赖 CL，提供 `fold-state` 与 `fold-group-adjacent`。

最小包：`(defpackage #:eikonal.my-lang (:use #:common-lisp #:eikonal.api) (:export
#:my-mode))`。

## 3. 加一类对象（节点）

core 只认协议、插件自注册：kind / face / resolver / 运行时工具由插件加载时登记。core 内置
kind 只有 `:plain-text` / `:rich-text` / `:foreign`（`:placeholder` 的退役兼容）/
`:placeholder`；公式、图片、链接由各自扩展注册。块 kind 共同词汇（heading/list/quote/
code/table/table-row/table-cell/raw）由 core 侧共享系统定义，插件只把语法映射到这些
kind。完整协议见 extension-protocol.md。

要加新对象：子类化 `eikonal.document:node` 或 `inline-object`（行内）/ `block`（块级）；
实现适用的 `node-kind` / `node-children` / `node-text` / `node-object` 方法；用
`document-object-kind` 给出关键字并在加载时 `register-document-object-kind`；在
`eikonal.editor.base` 上给 `node-metrics` / `render-node` 加方法（块级排版用
`eikonal.typesetting:typeset-node` 返回 `box`）；要写 `.eikon` 实现 `make-load-form`，要
进 Markdown 用 `register-inline-resolver`，要内省字段实现 `document-object-details`。

```lisp
(defmethod eikonal.editor.base:node-metrics ((node my-node) stream context)
  (values width height baseline))
(defmethod eikonal.editor.base:render-node ((node my-node) stream context x baseline)
  ...)
```

`render-context` 带当前文本样式、ink、背景、presentation 与节点属性；文本/行内对象可复用
`render-text` / `render-inline-object`。

## 4. 包的生命周期与主题

`register-package-lifecycle` 登记 `:initialize` / `:teardown`，加载后初始化、卸载前清理。
`unload-package` 摘模式、文件类型、钩子与包登记的命令/按键，状态记 `:disabled`（ASDF
代码仍在镜像）；禁用状态落盘 `~/.eikonal.d/runtime-packages.sexp`，启动读回。包间依赖在
**安装层**解析（`:requires` + 事务，依赖先装）；运行时加载器也按 `:requires` 递归加载，
再按 `:systems` 顺序 ASDF 加载。

绘制代码里不写死颜色：用 `eikonal.api:defface` 定义 face，装饰写 `:face`（布局时按当前
主题解析），或对象里用 `theme-face-ink` / `theme-face-text-style`。主题文件用 `deftheme` /
`custom-theme-set-faces` / `provide-theme`；`load-theme` / `disable-theme` 后现有缓冲区自动
重算（装饰里的 `:face` 不缓存颜色）。详见 theme.md。

## 5. 放进归档与同级开发

清单就是归档里读的那份；本地归档目录 `<archive>/my-lang-1.0.0/{eikonal-package.sexp,
eikonal.my-lang.asd,...}`，放 `~/.eikonal.d/archives/my-archive/` 或设
`EIKONAL_PACKAGE_ARCHIVE_PATH`，然后 `package-refresh-contents` → `package-install` →
`package-load`。`package-install` 依赖包名而非 ASDF 系统名；包管理器只装代码、登记 ASDF
与运行时清单，**不加载**；删除拒绝有依赖者；主题包把 `:systems` 换成 `:themes`。详见
package-system.md。

当前运行时包与 `eikonal/` 并列或位于 `eikonal.knowledge` 子目录
（eikonal.markdown/eikon/math/image/sketch 已在 core 仓内）：`../eikonal.pdf/`、
`../eikonal.latex/`、`../eikonal.loom/`、`../eikonal.knowledge/eikonal.ebib/`、
`../eikonal.knowledge/eikonal.wiki/`、`../eikonal.knowledge/eikonal.rag/`。清单见
[package-index.md](package-index.md)。开发时不必安装：

```sh
dev/probes/check-package-repos.sh   # 六个运行时包（含 knowledge 子包的 ebib/wiki/rag）的 make test
make -C ../eikonal.knowledge test   # knowledge 子包（wiki/rag/ebib）的测试入口
./dev/build-package-archive.sh      # 结果：dist/archive/ + archive-contents.sexp
```

`EIKONAL_PACKAGE_ARCHIVE_PATH=dist/archive` 即可 `package-install`。

## 5.1 动态上下文优先显式参数

调用期上下文如果只被一两条路径使用，优先作为参数/关键字传下去，不要为它新增一个
全局或动态 special。`file-io` 的保存试点是例子：`CALL-WITH-SAVE-RESTARTS` 的 thunk
现在收 `&key force`，`SAVE-ANYWAY` 显式传 `:force t`，`%CHECK-SAVE-CONFLICT` 再按这个
参数决定是否跳过磁盘冲突检查；旧的 `*FORCE-SAVE*` 动态变量已删除。这样读取调用点
就能看到「这次保存是否忽略冲突」，测试也不必先绑定一个全局。

代价与边界：需要把参数穿过中间的每一层，且公共函数/泛型若已经固定签名，扩展它要么
加可选关键字（保持旧调用），要么由最外层建立 restart 并让内层显式传值。**全局
注册表**（模式、文档格式、scope provider 等）仍然适合 special/全局表，不在此列；
它们需要的是卸载/重载边界，而不是逐调用透传。判断标准是「这个值属于一次调用还是
属于整个镜像」。

## 6. 测试

核心检查在 `dev/checks/`：document model / transaction / paths / api-surface 4 条。

```sh
make test          # 纯层套件 + 4 条核心检查
make test-fast     # 只跑纯层
make smoke         # offscreen 窗口开/编辑/撤销/存盘
```

清单 `:commands` 由 `dev/tools/gen-package-manifest-commands.py` 生成/核对（`--write` /
`--check`）：卸载靠它摘命令，缺一条会残留。各包测试由各仓 `make test` 承担，逐个跑用
[`dev/probes/check-package-repos.sh`](../dev/probes/check-package-repos.sh)。修 bug 先写能
红的复现放 [`dev/repro/`](../dev/repro)（`scenario.lisp` DSL）；需要长期防回归的加进
`dev/checks/` 的一条或单独跑。
