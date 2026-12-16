# 包与运行时扩展指南

> 状态：current；最后核对：2026-12-15（NY1：typed hooks / once、minor 依赖、M-x 参数与 open-anything；API 15/清单 1.0.0、HX1 link 归 core 后的扩展面复核）。

> 2026-10-25。给「加一门语言 / 加一类对象 / 打一个包」的人看。
> 2026-11-07：读者是作者本人和未来的自己；个人工作室口径下，包是个人分发单位，
> 不是对外生态。API 只引用 `:stable`（见 api-stability.md）。
> 状态与验证见 README.md，完整架构见 [architecture.md](architecture.md)。

## 0. 三种扩展方式

| 想做的事 | 用什么 | 是否需要新系统 |
| :--- | :--- | :--- |
| 改一类文件的按键、缩进、注释、视图 | **major mode** | 否（可以放在包里） |
| 叠一层可选行为（只读、行号、拼写……） | **minor mode** | 否 |
| 加一门语言、一类对象或一整套功能 | **包**（模式 + 系统 + 清单） | 是 |

核心只带 fundamental（纯文本）视图、宿主 Lisp 模式（`eikonal.lisp-mode`）与通用命令表；
**其他语言支持不在核心里**。宿主 Lisp 是明确例外：它随核心构建，不走包清单。

包是分发单位（名字、版本、依赖、归档、安装目录）；加载之后注册模式、命令、钩子。
一个包是一个目录，目录里有 `eikonal-package.sexp` 和一个或多个 ASDF 系统。

语言包与 `eikonal/` 同级 checkout（`../eikonal.<名字>/`，默认不加载）；包管理器安装的放
`~/.eikonal.d/packages/<名字>-<版本>/`；`EIKONAL_PACKAGE_PATH` 可追加目录。
五个现有包的版本/API/系统/模式一览见 package-index.md（手工与
清单对账；改清单记得改表）。

---

## 1. 加一门语言（四步）

以 Markdown 包为模板（`../eikonal.markdown/`）。

### 第一步：定义命令（命令表怎么来）

最小包**先不要自建命令表**：`define-user-command` 省略 `:command-table` 时，命令只
登记名字与函数，**不进任何表**（M-x 看不见）。要让它出现在 M-x / 帮助里，挂到共享面
（`:stable`）导出的全局表：

```lisp
(eikonal.editor.api:define-user-command
    (my-format-buffer :name "Format buffer" :command-table eikonal.editor.api:global-table) ()
  (my-format-buffer-function))
```

`eikonal.editor.api:global-table` / `fundamental-table` 是**表指称**（符号，不是表对象）：
`find-command-by-name` 之类的查询接受它们，不需要把表对象取出来，也不需要引用
`eikonal.clim`。想让一个模式有自己的一整张表（继承 fundamental，基本编辑键照旧有效）
是编辑器运行时的能力，`define-command-table` 目前**不在共享面**——要用就先把命令挂到全局表。

用户能通过 M-x 或按键调用的命令用 `eikonal.editor.api:define-user-command`，名字不带
`COM-`；内部实现用普通函数，不要直接把 `com-*` 当包 API。绑定用户键用
`eikonal.editor.api:bind-user-key`，它拒绝内部命令。详见
[command-layer.md](command-layer.md)。

#### 让命令可被 agent 调用（可选）

默认 fail-closed：没有在命令定义上声明元数据的命令，agent 只能看见、不能调用。
要放开，在 `define-user-command` 的选项里写策略（唯一来源，不用改
`platform.lisp`，也不用登记第二张表）：

```lisp
(eikonal.editor.api:define-user-command
    (my-format-buffer :name "Format buffer" :command-table my-table
                      :safety :write :approval :never
                      :undo-group t :agent-callable :yes)
    ()
  (my-format-buffer-function))
```

- `:safety` = `:read` / `:write` / `:destructive`，只决定暴露分级，不等于审批；
- `:approval` = `:never` / `:ask`；`:ask` 每次执行都走 `tools/pre-execute` 审批；
- `:undo-group` = `t` 是**声明**「这条命令会改正文」：document 事务由命令边界统一包
  （`gui-commands.lisp` 的 `:around`，不看元数据），审计拿声明和实际是否留下撤销
  条目做核对；
- `:agent-callable` = `:yes` / `:no` / `:conditional`；`:conditional` 还要写
  `:condition`（给人看的前置条件说明），可选 `:condition-predicate`
  （`(lambda (frame) ...)`，返回真才允许执行；缺省是「缓冲区必须已有文件」）。

用普通 `eikonal.clim:define-command` 定义的命令，可以单独调用
`eikonal.editor.base:register-command-metadata` 登记同样的字段（它不在 `eikonal.api`）；
非法值在加载期就报错。
内部命令（`define-internal-command` / `define-command`）无论怎么声明都不会变成
agent 可调用。改完跑 `make test`；原 `check-command-contract` 已退役，当前没有独立检查。

### 第二步：定义模式

```lisp
(eikonal.api:define-mode my-mode
    (:description "My Language"
     :lighter "MY"
     :command-table eikonal.editor.api:global-table
     :comment-syntax "// "
     :hook my-mode-hook
     :leave-hook 'my-mode-leave)
  ;; 这里可以绑键；NAME 已经是模式对象。
  nil)
```

常用选项：

| 选项 | 作用 |
| :--- | :--- |
| `:parent` | 变量继承；写字面模式名时同时是生成的类的超类 |
| `:command-table` | 命令表指称（符号或表对象） |
| `:state-class` | 每缓冲区状态类（`mode-state` 子类） |
| `:comment-syntax` | 行注释前缀，供 `M-;` 使用 |
| `:keys` | `((命令 手势表) ...)` 声明式绑键 |
| `:priority` / `:lighter` | 组合顺序 / 模式行短名 |
| `:depends-on` | 仅 minor：开启前先开的同作用域 minor 模式列表 |

`define-minor-mode` 参数相同（**共享面**）；视图/分析器选项已删除（传了报未知
关键字）；另有 `:enable-hook` / `:disable-hook` / `:depends-on`。
`define-global-minor-mode` 对所有缓冲区生效（**共享面**）。

`:depends-on (other-minor ...)` 的依赖必须同作用域：局部 minor 依赖局部 minor，
global-minor 依赖 global-minor；跨作用域、依赖 major、自依赖和环在定义或注册时报错。
开启先开依赖，关闭时先关依赖它的活跃模式；自动带起且没有任何开启原因的依赖也会关闭。
`:parent` 是定义继承 / 变量继承，不是运行时依赖。`describe-mode` 帮助页显示依赖。

#### 钩子：签名与 once

```lisp
(eikonal.editor.api:define-hook my-hook
  :documentation "值变化时跑。"
  :signature ((value integer)))

(eikonal.editor.api:add-hook 'my-hook #'my-handler)
(eikonal.editor.api:add-hook 'my-hook #'my-once-handler :once t)
```

签名的每一项可以写参数名，或 `(参数名 类型)`；`run-hook` / `run-hook-for-buffer` 会检查
实参个数与类型。只校验**显式声明了签名**的钩子，未声明的钩子放行，不限制现有 handler
写法；handler 的 lambda-list 拿不到时也不因此拒绝。`:once t` 的 handler 跑一次后即从对应层
摘掉。模式宏生成的钩子（默认 `<mode>-hook`，以及显式给的 leave / enable / disable
钩子）已带签名。`M-x describe-hook` 看签名、文档与 handler 列表。

### 自检查询（只用共享面）

写完注册，用这几条证明「真的注册上了」——都不需要引用 `eikonal.clim` /
`eikonal.editor.base`：

| 想确认 | 调用（共享面） |
| :--- | :--- |
| 模式注册了吗 | `(eikonal.api:find-mode "my-mode")` |
| 某个路径选中哪个模式 | `(eikonal.api:find-mode-for-pathname #p"a.my")` |
| 模式行短名 | `(eikonal.api:mode-lighter mode)` |
| 用户命令在 M-x 表里吗 | `(eikonal.editor.api:find-command-by-name "Format buffer" 'eikonal.editor.api:global-table)` |
| 这个符号在共享面吗 | `(eikonal.api:api-stability 'eikonal.api:find-mode)` |
| 共享面都有哪些符号 | `(eikonal.api:api-symbols :stable)`（`:experimental` / `:internal` 同形） |

注意 `find-command-by-name` 是**两个参数**（名字 + 表指称）；只给名字会
`invalid number of arguments`。命令表不传时用 `eikonal.editor.api:global-table`。

### 模式求值协议（v15 起稳定）

想让模式支持 eval / defun / symbol-at-point，不必依赖 `eikonal.editor.base`；特化
这几个共享面泛型即可（`eikonal.lisp-mode` 就是例子）：

| 泛型 / 函数 | 约定 |
| :--- | :--- |
| `(buffer-package buffer)` / `(setf ...)` | 缓冲区源码所属包，默认 `CL-USER` |
| `(buffer-character-offset buffer)` | point 在纯文本里的 0 起字符偏移 |
| `(mode-evaluate mode text package)` | 返回 `(values values printed)` |
| `(mode-defun-bounds mode buffer offset)` | 返回 `(values start end)` |
| `(mode-symbol-at-point mode buffer offset)` | 返回符号名字符串或 NIL |

命令（`M-.` / `C-M-x` / `M-:` / `C-c C-d` 等）仍在 `eikonal.editor`；模式只提供
text/package/span 这一层。

### 第三步：关联文件类型

```lisp
(eikonal.api:define-file-type ("my" "mylang") my-mode)
(eikonal.api:define-file-association ("Myfile") my-mode)
(eikonal.api:define-interpreter-mode ("mylang") my-mode)
```

打开文件时按这个顺序选模式：显式 mode line → 目录 `.eikonal-modes` → 精确文件名 →
shebang → 后缀。目录配置支持 `:file-types` / `:file-names` / `:interpreters` / `:mode`，
最近的目录先赢，`*read-eval*` 关闭。

### 第四步：打成包

目录结构：

```
../eikonal.my-lang/
  eikonal-package.sexp
  eikonal.my-lang.asd
  packages.lisp
  mode.lisp
```

（不要在包里写 `view.lisp`：视图层 T8 已删除，编辑面由 document surface 承担。）

清单（`eikonal-package.sexp`）是一个 plist：

```lisp
(:name "my-lang"
 :version "1.0.0"
 :api-version 13
 :description "My Language major mode"
 :systems ("eikonal.my-lang")
 :entry-system "eikonal.my-lang"
 :requires ()
 :provides (:modes ("my-mode")
            :file-types ("my" "mylang")))
```

`eikonal.package` 负责归档/版本/依赖/安装，也负责运行时清单与加载；安装和激活仍是
两步，真正的加载走 ASDF：

```lisp
(asdf:load-system "eikonal.package")
(eikonal.package:package-install "my-lang")  ; 放到 ~/.eikonal.d/packages/
(eikonal.package:package-load "my-lang")     ; 激活：注册模式/命令/钩子
```

`M-x list-packages` 是可标记的包菜单（`i`/`d`/`U`/`x`）；`install-package` /
`load-package` / `unload-package` 仍可按名字操作。`eikonal.package:load-package` 也
直接可用，适合没有走包管理器的 REPL 场景。启动自动加载由
`M-x set-package-auto-load-mode`（`:none` / `:selected` / `:all`）控制。

---

## 2. 包与依赖边界

- 新包依赖 `eikonal.api`；document 节点协议可直接依赖 `eikonal.document`；
  不要直接依赖 `eikonal.editor.base` / `eikonal.base` 的内部符号。CLIM 自己的公开
  绘图/文本样式 API 可以直接用。
- `eikonal.api` 目前是 **v15**：v2 加模式/document/聊天投影，v3 加 face 与主题，
  v4 加 mode 的 document 能力/codec 与 `document-session`/`session-edit`，
  v5 把 link 移出核心并加缺包占位（HX1 2026-11-27 又把 link 并入 core 的
`eikonal.hyperlink`），v6 是 typeset 盒协议，v7 把 `VIEW` 改名，
  **v8–v9 删掉旧渲染器与视图导出**，v10 加运行时查询/命令调用/运行时写面，v11 加
  kind 自注册与 inline resolver，v12 加窗口/缓冲区原语，v13 把模式/钩子/surface/
  typeset 协议收进契约面，v14 加 eval/result/image-status，v15 加
  `buffer-character-offset` / `mode-symbol-at-point`。清单里的 `:api-version`
  大于当前值会被拒绝；低版本包
  照旧加载。
- `eikonal.math` / `eikonal.image` / `eikonal.markdown` 都声明 `eikonal.api`；
  `eikonal.base` / `eikonal.editor.base` 双冒号为 0；单冒号只余 `eikonal.base:document`
  的同名例外。document 节点协议直接使用
  `eikonal.document`（协议层，不是内部边界）。
- `eikonal.rich-text` 是核心系统，随 `eikonal.editor` 加载；它直接依赖
  `eikonal.editor.base` / `eikonal.base`，不是可安装包。
- `eikonal.fold` 也是核心系统（`code/fold/`）：只依赖 CL，提供 `fold-state` 与
  `fold-group-adjacent`；`eikonal.chat` / `eikonal.editor` 依赖它，反向不成立。

最小包：

```lisp
(defpackage #:eikonal.my-lang
  (:use #:common-lisp #:eikonal.api)
  (:export #:my-mode))
```

---

## 3. 加一类对象（节点）

> 目标形态是「core 只认协议、插件自注册」：kind / face / resolver / 运行时工具都由
> 插件加载时登记。core 目前只内置 `:plain-text` / `:rich-text` / `:foreign`；
> 公式、图片、链接的 kind 已由各自包注册。完整协议见
> extension-protocol.md。

document 的节点类型是开放的。core 内置 kind 只有纯文本、富文本、缺包占位；公式、
链接、图片是插件注册的对象 kind。

> 2026-11-05 方向：块 kind 的共同词汇（heading/list/quote/code/table/table-row/
> table-cell/raw）由 core 侧共享系统定义；插件只把语法映射到这些 kind，不另起节点
> 类族。`.md` / `.eikon` 是同一套 document 模型，差异在 codec；块内位置是路径
> （见 UD1）。

要加新对象：

1. 子类化 `eikonal.document:node` 或 `inline-object`（行内） / `block`（块级）；
2. 实现 `node-kind` / `node-children` / `node-text` / `node-object` 中适用的方法；
3. 用 `document-object-kind` 给出自己的关键字，并在加载时调用
   `register-document-object-kind`；纯文本/富文本/缺包占位之外不再往 core 加 kind；
4. 在 `eikonal.editor.base` 上给 `node-metrics` / `render-node` 加方法；块级排版用
   `eikonal.typesetting:typeset-node` 返回一个 `box`；
5. 如果对象要写进 `.eikon` 页面，实现 `make-load-form`；如果要进 Markdown，
   用 `register-inline-resolver` 注册行内 resolver；如果需要运行时内省字段，实现
   `document-object-details`。

渲染器协议：

```lisp
(defmethod eikonal.editor.base:node-metrics ((node my-node) stream context)
  (values width height baseline))

(defmethod eikonal.editor.base:render-node ((node my-node) stream context x baseline)
  ...)
```

`render-context` 带当前文本样式、ink、背景、presentation 与节点属性；文本/行内对象
可以复用 `render-text` / `render-inline-object`。

---

## 4. 包的生命周期

- `register-package-lifecycle` 登记 `:initialize` / `:teardown` 函数；加载后跑初始化，
  卸载前跑清理。
- `unload-package` 摘模式、文件类型、钩子与包登记的命令/按键，状态记 `:disabled`；
  ASDF 代码仍在镜像里。禁用状态落盘到 `~/.eikonal.d/runtime-packages.sexp`，启动读回。
- 包间依赖在**安装层**由 `eikonal.package` 解析（`:requires` + 事务，依赖先装）；
  运行时加载器也按 `:requires` 递归加载（`load-package` 先递归依赖，再按 `:systems`
  顺序 ASDF 加载）。

---

## 5. 让包跟着主题换色

绘制代码里不要写死颜色。先给需要的东西起一个 face，再在装饰或对象里引用它：

```lisp
(eikonal.api:defface my-mode-keyword
  '((((background light)) (:foreground "#0550ae" :face :bold))
    (((background dark))  (:foreground "#4fc1ff" :face :bold)))
  "My Language 的关键字。")

;; 方式一：装饰直接写 :face；布局时按当前主题解析
(eikonal.api:add-decoration buffer line start line end
                            (list :face :my-mode-keyword))

;; 方式二：对象自己取 ink / text style
(defmethod eikonal.api:render-node ((node my-node) stream context)
  (eikonal.api:render-text stream (eikonal.api:node-text node) x y
                           :ink (eikonal.api:theme-face-ink :my-mode-keyword)
                           :text-style (eikonal.api:theme-face-text-style
                                        :my-mode-keyword)))
```

主题文件（`~/.eikonal.d/themes/my-theme-theme.lisp`）：

```lisp
(in-package #:eikonal.theme)
(deftheme my-theme "我的主题")
(custom-theme-set-faces 'my-theme
  '(my-mode-keyword ((t (:foreground "#ffcc00" :face :bold)))))
(provide-theme 'my-theme)
```

`load-theme` / `disable-theme` 后现有缓冲区会自动重算：装饰里的 `:face` 不缓存颜色。
详见 theme.md。

---

## 6. 把包放进归档

包清单就是归档里读的那份；包管理器在此基础上补版本、依赖与安装目录。用
`eikonal-package.sexp`：

```lisp
(:name "my-lang"
 :version "1.0.0"
 :kind :runtime                 ; 可省，按 systems/themes 推断
 :summary "My Language"
 :requires (("my-common" ">=1.0"))     ; 依赖的是包名，不是 ASDF 系统名
 :systems ("eikonal.my-lang"))
```

本地归档：

```
my-archive/
  my-lang-1.0.0/
    eikonal-package.sexp
    eikonal.my-lang.asd
    ...
```

把它放到 `~/.eikonal.d/archives/my-archive/`，或设
`EIKONAL_PACKAGE_ARCHIVE_PATH=/path/to/my-archive`，然后：

```lisp
(eikonal.package:package-refresh-contents)
(eikonal.package:package-install "my-lang")
(eikonal.package:package-load "my-lang")
```

包管理器只装代码、登记 ASDF 与运行时清单，**不加载**包；加载仍走
`package-load`。删除会拒绝还有依赖者的包；升级会清掉旧版本目录。主题包把
`:systems` 换成 `:themes` 即可。详见 package-system.md。

### 6.1 同级 checkout 开发

拆分后的五个可安装包仓库与 `eikonal/` 并列（eikon/math/image/sketch 已在 core
仓内，不再是同级 checkout）：

```text
../eikonal.markdown/   ../eikonal.pdf/
../eikonal.ebib/
../eikonal.latex/
../eikonal.loom/
```

开发时不必安装：

```sh
dev/probes/check-package-repos.sh   # 逐个跑同级包的 make test（手动探针）
```

生成一个可安装的目录归档：

```sh
./dev/build-package-archive.sh
# 结果：dist/archive/ + archive-contents.sexp
```

`EIKONAL_PACKAGE_ARCHIVE_PATH=dist/archive` 即可 `package-install`。

---

## 7. 测试

核心检查在 `dev/checks/`：document model / transaction /
paths / api-surface 4 条，日常跑 `make test`。

```sh
make test                          # 纯层套件 + 4 条核心检查（约 6s）
make test-fast                     # 只跑纯层
make smoke                         # 可选：offscreen 窗口开/编辑/撤销/存盘
```

清单的 `:commands` 由 `dev/tools/gen-package-manifest-commands.py` 生成与核对（`--write` / `--check`）：卸载靠它摘命令，缺一条会残留。

每个包的测试统一由各仓的 `make test` 承担（内部仍是 `tests/*.lisp`）；逐个跑用
[`dev/probes/check-package-repos.sh`](../dev/probes/check-package-repos.sh)。

修 bug 先写一个能红的复现场景放 [`dev/repro/`](../dev/repro)（`scenario.lisp`
DSL，见 `dev/repro/`）；需要长期防回归的，加进 `dev/checks/` 的一条或单独跑。
