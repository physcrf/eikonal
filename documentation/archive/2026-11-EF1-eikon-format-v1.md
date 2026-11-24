# EF1 · .eikon 格式 v1：真 reader、头部声明、白名单与运行时占位

> 状态：completed（2026-11-24；已归档为
> [../archive/2026-11-EF1-eikon-format-v1.md](../archive/2026-11-EF1-eikon-format-v1.md)）。
> 基线：HEAD `4041a989`；工作树另有未提交改动（CHANGELOG、`gui-commands.lisp` 等），
> 开窗前先确认没有并发窗口改 §4 的文件。
> 来源：2026-11-24 的 Lisp 评价与后续讨论——删掉手写扫描器、v1 不保留 legacy、
> 文件头声明版本与所用库、页面只允许注册过的构造器、跑不了的代码变占位对象。

## 0. 目标

1. `.eikon` 的读取只保留一个语法实现：真 CL reader；删掉手写扫描器。
2. 文件开头声明 `eikonal-version: 1` 与 `eikonal-requires:`；没有头部的东西不是页面。
3. 页面只能调用“声明过的库注册过的构造器” + `quote`/`list` + 字面量；任意计算退出页面。
4. 读进来但跑不了的代码（`(foo bar)`）不抛错，变成 `placeholder-object`：行内显示 `?`，
   纯文本给 `(foo bar)`，`describe` 给 kind + condition；页面仍然打开。
5. 缺 provider 与运行时失败共用一个 `placeholder-object`；写入端把它写回源码。
6. 写入端从内容推导头部；未注册操作符在写盘时就报错。

## 1. 不做

- 不做 v1/v2/v3 兼容，不做迁移命令（目前没有写过任何 `.eikon` 文件）。
- 不做门禁；验收用 §5 的 REPL 探针。
- 不做沙箱：白名单是词汇边界，不是进程隔离；注册表本身要当信任边界审。
- 不自动加载 `requires` 里的包；缺 provider 走占位 + `load-provider` restart。
- 不改 document 节点/position 协议；只在 inline object 上新增 placeholder 的类与绘制
  方法；不改 chat。
- 默认不做严格模式：占位优先，`*page-strict*` 才把占位改成错误。

## 2. 现状与证据

- 读取链：`%scan-form` 切原文 → `%source-symbol-tokens` 找缺包 → 改写成
  `eikonal.foreign::|ph-N|` → 绑 `foreign-object` → `read-from-string` + `eval`。
- `file-io-scan.lisp` 253 行、`file-io-foreign.lisp` 295 行；`*legacy-constructors*`
  只为 `eikonal.document:make-link` 的两个兼容名存在。
- 实测 SBCL 2.6：缺包 reader 发 `package-error`，`package-error-package` 给名字；
  `zzz::foo` 会自动 intern，`zzz:foo` 不会（必须 `intern` + `export`）；
  `defpackage` 会接管同名空壳包，随后 `delete-package` 会把页面刚建的真包删掉。
- 2026-11-24 探针：`handler-case` 包住 `read`，遇到 `package-error` 就按需建空壳 /
  补符号，`file-position` 回 form 起点重读；SBCL 2.6 能完整读出
  `(list eikonal.math:make-formula eikonal.link:make-link 42)`，两个包都在读的过程中
  按需建好。**不需要预扫描**。
- `(foo bar)` 这类“能读、不能跑”的代码：当前 `eval` 抛
  `undefined-function` / `unbound-variable`，整页失败。v1 要把它变成一个
  `placeholder-object`，页面继续打开，显示为 `?` 或 `(foo bar)`。
- 现有 `make-load-form` 产出：`make-math-formula`、`eikonal.document:make-link`
  （v1 改成 `eikonal.link:make-link`）、`make-image`、`make-embedded-document`、
  `make-rich-text`；都是命名构造器，没有 `make-instance`。

## 3. 设计

### 3.1 头部

```lisp
;;; eikonal-version: 1
;;; eikonal-requires: eikonal.math eikonal.link
;;; eikonal-read-only: nil
```

- 开头连续的 `;;;` 行；第一个非注释行结束头部；允许 UTF-8 BOM。
- `eikonal-version` 与 `eikonal-requires` 强制；`eikonal-read-only` 可选（缺省 `nil`）。
- `requires` 写系统名/包名（当前相同），空格分隔，允许为空；核心 `:core` 不写。
- 版本 ≠ 1 拒绝；没有头部拒绝；未知键 warning 并忽略。

`+document-format-version+` 改 1；`check-document-version` 换成 `read-page-header`，
返回 `page-header` struct（version / requires / read-only-p）。

### 3.2 读取流程

1. `read-page-header`。
2. 真 reader 逐 form 读：`*read-eval* nil`、`*package*` 绑 `CL-USER`、
   `*readtable*` 用标准表副本并禁掉 `#.` / `#S`。
3. 读的过程中由 reader 自己的 `package-error` **按需**建占位包，不预扫描：
   - 缺包：`make-package` 空壳（`:use '()`），记进本次 form 的 `*stub-packages*`；
   - 缺外部符号：只有包是本次建的空壳时才 `intern` + `export`；已存在的真包
     直接重新 signal，不把“用了内部符号”掩盖成占位；
   - 每次处理后 `file-position` 回 form 起点重读；重试次数设上限（如 100）。
4. 把**声明过的**空壳符号/调用换成 `placeholder-object`（`:kind :provider-missing`）；
   未声明的空壳留给解释器按 `:operator-not-allowed` 处理；source 在删包前 `prin1`
   成字符串。
5. 用 `eval-page-form` 解释（不是 `eval`）：分派时检查白名单，未注册/未声明不执行；
   运行失败的子表达式就地变 `placeholder-object`（§3.3 / §3.4）。
6. `unwind-protect` 清理空壳。
7. 最后一个值必须是 `document`；如果整个值是 placeholder，包成只含它的只读 document。

这一步不需要预扫描，也不需要事先知道哪些包缺：reader 的条件就是输入。实测 SBCL 2.6
的 `package-error` 同时覆盖“缺包”和“缺外部符号”：
`package-error-package` 在缺包时是包名字符串、在缺符号时是包对象；
`simple-condition-format-arguments` 给出 `("MAKE-FORMULA" "EIKONAL.MATH")` 这样的
符号名与包名。`pkg::name` 在空壳建好后由 reader 自己 intern，`pkg:name` 需要 handler
`intern` + `export`。

未声明但已加载的包（如 `sb-ext`）正常读出来，然后在 `eval-page-form` 里按未注册
操作符处理：默认变 `:operator-not-allowed` 占位，严格模式报错。未声明的缺包会先建
空壳，第 4 步不替换；解释器同样按 `:operator-not-allowed` 处理，错误里带包名和符号。

### 3.3 白名单

白名单不再只是“读前检查”，它就是 `eval-page-form` 的分派表。

- `define-page-operator`：登记 symbol / provider / documentation；拒绝宏、拒绝未定义函数。
- 核心语法额外允许 `quote`（原样返回 datum）与 `list`（求值参数成表）。
- 操作符位置：
  - 已注册 + provider 已加载 → 调用；
  - 其余（未注册 / 未声明 / 未加载的真包）→ 默认 `placeholder-object`
    （`:unknown-operator` / `:operator-not-allowed`）+ 诊断；`*page-strict*` 时改报错。
    **永远不执行未注册的操作符。**
- 声明过的空壳已在 §3.2 第 4 步替换成 `:provider-missing` 占位，不会走到分派表。
- 值位置只放行字符串、数字、字符、关键字、`t`/`nil`、路径名、向量；非引用符号
  默认变 `placeholder-object`（`:unbound-variable`），严格模式报错。
- 遍历用 `eq` visited 表，处理 `#1=` 共享结构与环；writer 的 provider 收集也用它。

### 3.4 运行时占位与显示

`placeholder-object`（由 `foreign-object` 泛化）槽：`form`、`source`、`condition`、
`kind`（`:provider-missing` / `:unknown-operator` / `:operator-not-allowed` /
`:unbound-variable` / `:runtime-error` / `:unsupported`）、`display`
（`:glyph` / `:source` / `:block`）。

`eval-page-form` 的规则：

1. 字面量（字符串/数字/字符/路径名/向量/关键字/`t`/`nil`）→ 自身。
2. `quote` → datum；`list` → 求值参数成表。
3. 操作符未注册/未声明 → **不求值参数**，整个 call 变占位。
4. 已注册 → 求值参数；参数是占位时容器（`document` / `list` / `make-block-page`）
   接受，页面继续；非容器构造器若因此报错，自己变占位。
5. 构造器报错 → `handler-case` 捕获 `error`，该 call 变占位，带 condition。
6. 顶层值是占位 → 包成只含它的只读 document。

显示约定：

| 场景 | 显示 |
| :--- | :--- |
| 行内子表达式 | `?`（`:glyph`） |
| 整段/顶层失败 | 源码（`:source` 或 `:block`） |
| 纯文本投影、复制、导出 | `document-object-plain-text` = `source` |
| `describe` / 点击 | 源码 + kind + condition + form |
| 保存 | `document-value-form` 写回 `source` |

默认宽松：占位 + 一条诊断 + 页面只读；`*page-strict*` 时占位变错误。只捕获 `error`，
不捕获 `storage-condition` 等 `serious-condition`。

### 3.5 写入端

- 抽一个 `write-page-header`，`base:write-document-to-stream` 与
  `eikonal.eikon:write-eikon-document-to-stream` 共用（现在两处各写一份）。
- 写前用 `collect-page-providers` 走 form，收集非 core provider，排序去重写进 `requires`。
- 遇到未注册操作符直接报错：写入端不允许产生自己读不回来的页面。
- `placeholder-object` 记录 `provider` 与 `source`，供写入端收集。

### 3.6 落点

- 新包 `eikonal.placeholder`：定义在 `code/base/placeholder.lisp`，拥有“读失败”的
  机制——`*stub-packages*`、`read-form-with-placeholders`、
  `ensure-placeholder-package`、`call-with-placeholder-packages`、`make-placeholder`。
  它不装符号；每个缺包名一个空壳，读完即删。`eikonal.foreign`（`ph-N` 占位符号）退役。
- `placeholder-object` 类放在 `eikonal.document`（`objects.lisp`）：它首先是
  document 对象，然后才是读失败/跑失败的记录。槽 `form` / `source` / `condition` /
  `kind` / `display`。
- 新包 `eikonal.page`：定义在 `code/base/packages.lisp`，组件放在 `eikonal.base`
  系统内，不新建 ASDF 系统（避免与 base 的 conditions 成环）。header / registry /
  checker / `eval-page-form` / 诊断都从这里导出，\*\*不再往 `eikonal.base` 的 415 个
  导出里加东西\*\*。
- 显示层：`code/gui/clim-esa/base/inline-object.lisp` 加 `draw-inline-object` 方法
  （`?` / 源码 / 代码块），`help`/`describe` 加一条说明；`document-object-plain-text`
  返回 `source`。
- `eikonal.api` 重新导出 `define-page-operator`、`page-operator-p`、
  `placeholder-provider`；`surface.lisp` 把 `define-page-operator` 放 `:stable`，
  `+api-surface-version+` +1，`api-manifest.sexp` 用脚本重生成。
- 注册：
  - core：`document`、`make-block-page`、`make-text-run`、`make-line-break`、
    `make-inline-object`、`make-block`；
  - `eikonal.rich-text`：`make-rich-text`（`:core`）；
  - `eikonal.math`：`make-math-formula`；
  - `eikonal.link`：`make-link`（`make-load-form` 改成 `eikonal.link:make-link`）；
  - `eikonal.image`：`make-image`；
  - `eikonal.eikon`：`make-embedded-document`。

## 4. 文件所有权

新建：

- `code/base/placeholder.lisp`
- `code/base/page-header.lisp`
- `code/base/page-whitelist.lisp`
- `documentation/tasks/EF1-eikon-format-v1.md`

修改：

- `code/base/packages.lisp`（`eikonal.placeholder` / `eikonal.page` 的 defpackage + 导出）
- `code/base/eikonal.base.asd`（删 scan / foreign，插 placeholder / page-header /
  page-whitelist）
- `code/base/file-io.lisp`（版本 1、docstring）
- `code/base/file-io-read.lisp`（header + 新读取流程）
- `code/base/file-io-write.lisp`（共用 `write-page-header`、推导 requires）
- `code/base/file-io-page.lisp`（core 注册；document 接受 placeholder 元素）
- `code/document/objects.lisp`、`code/document/objects-resolve.lisp`、
  `code/document/packages.lisp`（placeholder 槽、plain-text、导出）
- `code/gui/clim-esa/base/inline-object.lisp`（`draw-inline-object`：
  `?` / 源码 / 代码块）
- `code/gui/clim-esa/help-topics.lisp` / `help-document.lisp`（describe 占位）
- `code/api/packages.lisp`、`code/api/surface.lisp`、`code/api/api-manifest.sexp`
- `code/rich-text/rich-text.lisp`
- `eikonal.eikon/eikonal-document.lisp`、`eikonal.eikon/node.lisp`
- `eikonal.link/objects.lisp`、`eikonal.math/math-objects.lisp`、`eikonal.image/image.lisp`
- `eikonal.link/tests/check-link-objects.lisp`、`eikonal.link/tests/check-foreign-link.lisp`
- `eikonal.eikon/tests/check-eikon-format.lisp`
- `dev/audits/check-eikon-cross.lisp`、`dev/audits/check-file-io.lisp`
- `documentation/eikon-mode.md`

删除：

- `code/base/file-io-scan.lisp`
- `code/base/file-io-foreign.lisp`（机制移到 `placeholder.lisp`）
- `eikonal.foreign` 包（`ph-N` 占位符号）

术语收口：删 `:EIKONAL-DOCUMENT`、`eikonal.document:make-link`、
`*legacy-constructors*` 时，把旧名加进 `tools/check-retired-terms.py` 的 `RETIRED`
表；正文和 `code/` 注释里再提到它们时必须带“已删/旧/退役”标记（见 `AGENTS.md` §0）。

## 5. 出口判据

1. v1 往返：文本 + 公式 + 链接 + 图片 + 嵌入文档写出再读回，`requires` 与节点数一致。
2. 少声明 provider：报 `page-provider-not-declared`，消息里有系统名与符号。
3. `(eikonal.base:eval-form ...)`：报 `page-operator-not-allowed`，即使 base 已加载。
4. 声明 `eikonal.math` 但未加载：以 placeholder 打开、只读，保存后原文与头部都在。
5. 全仓 `file-io-scan.lisp` 不存在；`*legacy-constructors*` 不存在；
   `eikonal-version: 3` 不存在。
6. 一个 form 同时引用两个未加载 provider：reader 按需建两个空壳、读出完整 form；
   读完两个空壳都不存在；全仓没有“预扫描”函数。
7. `(foo bar)` 作为整页：只读 document 里一个 placeholder；行内显示 `?`，纯文本投影是
   `(foo bar)`，`describe` 给出 `undefined-function`。
8. `(document "a" (foo bar))`：文档里有 `"a"` 和 placeholder，页面正常打开；存盘再读，
   源码仍是 `(foo bar)`。
9. 未注册操作符不执行参数：用一个带副作用的探针函数验证，`(unknown (side-effect))`
   不应触发 side effect。

## 6. 风险

- 缺符号名依赖 SBCL 的 `simple-condition-format-arguments`（\`("MAKE-FORMULA"
  "EIKONAL.MATH")`）；用 `\#+sbcl\` 包一层，非 SBCL 实现直接报错。本项目只支持 SBCL，
  可以接受，但要在注释里写明这是实现相关接口。
- 只给“本次建的空壳包”补符号：已存在的真包里缺符号必须重新 signal，否则
  `eikonal.math::internal` 这类内部符号会被洗成占位，白名单就漏了。
- 重试上限：一个 form 里几千个不同缺名会把读取变成 O(n²)；超过上限报
  `too-many-placeholders`，不要无限循环。
- 流必须支持 `file-position`：文件先整个读成字符串再读，天然满足。
- `defpackage` 接管空壳：严格模式 `defpackage` 不在白名单，正常不会 eval；将来若
  支持，删空壳前要检查它是否已被页面接管，别删掉页面自己建的真包。
- 精确原文丢失：placeholder 的 source 用 `prin1`，空白/注释不再逐字保留；v1 没有旧
  文件，可接受。
- 运行时占位的副作用不回滚：先求值的参数/先执行的构造器已经发生；构造器应尽量纯，
  文档里写明。
- source 要在空壳删除前 `prin1`，否则符号 home 没了，打印成 `#:foo`。
- `document-node-from-page-element` 必须接受 placeholder 对象；否则
  `(document ... (foo bar))` 会整页变占位，而不是局部占位。
- 显示宽度：`:glyph` 固定小盒；`:source` 要按可用宽度省略，长表达式不能把行撑破。
- `#1=` 共享/环：checker 与 provider 收集都要 visited。
- `make-load-form` 产出 `make-instance` 或辅助调用：落地前 grep 全仓，逐个改成
  命名构造器或在写入时算好。
- 注册顺序：兄弟包加载后才注册；缺注册时走占位，不是崩。

## 7. 结果

### 7.1 改了哪些文件

- 核心：`code/base/packages.lisp`、`eikonal.base.asd`、`file-io.lisp` 与
  `file-io-{page,page-codec,read,write}.lisp`；新增 `page-whitelist.lisp`、
  `page-header.lisp`、`placeholder.lisp`；删除 `file-io-scan.lisp`、
  `file-io-foreign.lisp`。
- document：`code/document/{objects,objects-resolve,packages}.lisp`
  （`placeholder-object` 取代 `foreign-object` 作为实际类，`foreign-object` 保留为
  兼容子类；plain-text 改成 source；注册 `:placeholder` kind）。
- API：`code/api/{packages,surface,api-manifest.sexp}`；新增
  `define-page-operator` / `page-operator-p` / `placeholder-provider`，分层表 v31，
  导出 383（manifest 与基线同步重写）。
- GUI：`code/gui/clim-esa/base/inline-object.lisp`（`?`/源码/代码块绘制与插入），
  并把 CLIM 的 `make-named-color` / `make-text-style` 登记成 `:core` 页面操作符。
- 兄弟包：`eikonal.eikon/{eikonal-document,node}.lisp`、`eikonal.link/objects.lisp`、
  `eikonal.math/math-objects.lisp`、`eikonal.image/image.lisp`、
  `eikonal.latex/{tex-writer,tex-ast,eik-bridge}.lisp`、`eikonal.pdf/pdf-image.lisp`
  的构造器登记与 v1 头部。
- 测试/审计：`eikonal.eikon/tests/check-eikon-{format,mode,surface}.lisp`、
  `eikonal.link/tests/check-{foreign-link,link-objects}.lisp`、
  `eikonal.latex/tests/check-latex.lisp`、`dev/audits/check-{file-io,eikon-cross}.lisp`。
- 文档：`documentation/eikon-mode.md`、`documentation/extension-protocol.md`、
  `documentation/README.md`、`documentation/tasks/README.md`、`CHANGELOG.md`；
  `tools/check-retired-terms.py` 增加六条 EF1 退役名。

### 7.2 跑过哪些命令/探针

- `sbcl --non-interactive --eval '(ql:quickload "eikonal.eikon")'`：整棵编辑器树构建。
- `eikonal.eikon`: `make test` → `check-eikon-format` 39、`check-eikon-mode` 85、
  `check-eikon-surface` 24，全绿。
- `eikonal.link`: `make test` → `check-foreign-link` 19 等，全部脚本绿。
- `eikonal.image`: `make test` → 44/44。
- `eikonal.math`: `check-math-objects` → 70/70（含 `:ink` 颜色往返）。
- `eikonal.latex`: `check-latex` → 235/235。
- `eikonal`: `dev/check-all.sh --quick` → 结构、构建、document-model、document-transaction、
  api-surface 全绿；`make docs` 绿；`check-eikon-cross` 11/11。
- 手写 REPL 探针：缺包两 provider 同页读取后两个空壳都不存在；`(foo bar)` 整页为只读
  document + 一个 `:UNKNOWN-OPERATOR` 占位；`(document "a" (foo bar))` 存盘再读源码
  仍是 `(foo bar)`；未登记操作符不触发副作用；`eikonal-version: 3`/缺 `requires`/缺头部
  都被拒绝。

### 7.3 数字与遗留

- 退出判据 9 条都有对应测试：见 `check-eikon-format` 的往返、页头拒绝、少声明、
  `eval-form`、缺 provider、双缺包、`(foo bar)`、行内占位存盘、副作用探针。
- 全仓不再生成 `eikonal-version: 3`；`file-io-scan.lisp` / `file-io-foreign.lisp` /
  `*legacy-constructors*` / `eikonal.foreign` 已删。
- `foreign-object` 类是唯一保留的旧名（`placeholder-object` 的子类），供旧调用方
  typep；新代码与页面读取一律用 `placeholder-object`。
- 占位保存用 `prin1` 规范化空白/注释；v1 没有旧文件，接受这一点。
- 运行时占位的副作用不回滚（EF1 §6 已注明）；构造器应保持纯。
- 未做自动加载 `requires`：缺 provider 走占位 + `:load-provider` restart。
- LR1 的 ER1/PB1/GB1/DI1/TD1 仍未开始；EF1 的 `eikonal.page` 与 restart 样板已就绪。
