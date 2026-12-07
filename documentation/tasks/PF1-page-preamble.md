# PF1 · `.eikon` 页格式重写：导言 + definitions + pagedata，命名空间 = 操作符白名单（completed）

> 状态：**completed**（2026-12-07；PF1.0–PF1.6 全部落地）。
> 下一步 PF1.2（pagedata）→ PF1.3（definitions/引用）。
> 来源：作者 2026-12-07 连问——「目前 eikon 文档可以内置图片吗？就像 pdf 那样可以直接把
> 图片包含进来，而不是图片放外面然后链接进来」「能否像 pdf 那样，把图片内容放 document
> 后面，然后在 document 里面用 image 引用」「eikon 文档为什么不是一个 lisp 程序?」
> 「新增一个导言区，里面给出版本和依赖信息…可以定义（defparameter）图片对象…
> document 可以引用…document 之后再给出具体数据，而且允许直接给二进制数据」
> 「defs 先全称 definitions，另外不用考虑历史兼容性，依然保持 v1 版本」
> 「eikon 文档里面最好不用写包，比如 eikonal.preamble 直接写成 preamble，这样可行吗」。
> 相关：[../eikon-mode.md](../eikon-mode.md)（§1 是现行格式，落地时整节重写）·
> [DO1-document-cards.md](DO1-document-cards.md)（卡片对象将来要被 `definition` 引用）·
> [TM1-theme-settings.md](TM1-theme-settings.md)（导言的 `:style` 键将来接 theme）·
> [../status.md](../status.md)。

## 0. 一句话与五条已定决定

今天：三行 `;;;` 注释头 + **恰好一个**顶层形式，依赖与命名空间靠 `;;; eikonal-use:`
手工 import。改成**四段纯文本**：读者先看导言，机器生成的数据压在文件底部。

```lisp
(preamble :version 1
          :requires ("eikonal.image" "eikonal.math")
          :style generic
          :title "First-Order Parquet Calculation")

(definitions
  (quartic (image "figs/quartic.png" :width 640))
  (model   (figure (image "figs/model.png") :caption "微扰展开" :label "fig:model")))

(document
  "第 3 章：四次色散的数值结果见图 1。"
  (figure (image (definition quartic)) :caption "四次色散" :label "fig:q")
  (definition model)
  (math-formula (seq #\a #\= #\b)))

(pagedata
  (spectrum-png :png "iVBORw0KGgoAAAANSUhEUgAA…"))
```

| 决定 | 值 | 备注 |
| :--- | :--- | :--- |
| 段名 | `preamble` / `definitions` / `document` / `pagedata`（全称） | 作者定的拼写，不要缩写 |
| 版本 | `:version 1`，`+page-format-version+` 不变 | 含义改成「页头是一个形式」，不是新版本号 |
| 历史兼容 | **没有**：旧 `;;;` 头文件打不开 | 报 `page-preamble-missing`，消息里给出新的第一行 |
| 包前缀 | 正文不写 | 命名空间 = `:requires` 里 provider 的操作符集合（§6） |
| payload 编码 | 写端 base64，读端 base64 与 `#(…)` 都认 | 已定（2026-12-07，按推荐）：1.33× vs 3.59×，`cl-base64` 本机已有 |

## 1. 现状证据（2026-12-07 读码 + 两处实测）

| 事实 | 位置 | 后果 |
| :--- | :--- | :--- |
| 整文件先读成一个字符串 | `code/file-io/read.lisp:8-14` `%stream-to-string` | 真二进制尾段要同时改读/写/缓冲区三层，所以先做文本编码 |
| 只认**最后一个**顶层形式 | `read.lisp:28-52`（循环里 `(setf value …)`）、`:54-93` | 数据段不能写在 document 后面 |
| 页头是一个 `;;;` 行扫描器 | `code/page/page-header.lisp:56-158`，写端 `:164-180` | 页头不可校验、不可重写；手写注释一存就没 |
| 命名空间 = 整个包的导出符号 | `code/page/page-package.lisp:80-99`（`do-external-symbols`） | 导言里用不上（先有鸡）；`eikonal.base` 与 `eikonal.page` 都导出 `DOCUMENT`，撞名（`../eikon-mode.md:79-81` 自己写着「不要同时 use」） |
| 没声明 `use` 时写端全写限定名 | `code/file-io/file-io-write.lisp:22`（`*package*` 绑 CL-USER） | 文件里到处 `eikonal.math:make-math-formula` |
| 操作符表每项已记 provider | `code/page/page-whitelist.lisp:80-84`（条目）、`:94-112`（`define-page-operator` 记 provider） | 「精确名字集合」是现成的，不必 import 整包 |
| 字面量不收表 | `page-whitelist.lisp:189-195`、解释器 `:247-323` | `(:level 1)`、`("eikonal.image")` 都当「未登记操作符」→ 发 `undefined-function` |
| 引用必须按站点拷贝 | `code/document/identity.lisp:15-36`（弱 EQ 表按对象分配 id）、`:83-99`（`document-object-path` 只给第一个命中）、`eikonal.eikon/figure.lisp:12`（`%display-caption`：排版期写进对象的题注缓存） | 共享实例会让路径查询串、两张图共用一份题注 |
| 拷贝便宜、payload 有内容哈希 | `eikonal.eikon/image/image.lisp:12-49`（`source` 可为 `(unsigned-byte 8)` 向量）、`:1176` `image-object-export-hash` | 定义一次用十处，像素只有一份；同一张图写两份可以按哈希去重 |

> **实测 1**（活镜像，2026-12-07）：`(eval-page-form '(:level 1))` 与
> `(eval-page-form '("eikonal.image"))` 都不是数据，而发 `undefined-function`
> （`:LEVEL` / `"eikonal.image"`）；`%literal-page-value-p` 对 `(:level 1)` 给 NIL。
> 所以导言里的 `:requires ("…")` 今天根本写不出来——**数据表自求值是前置条件**。
>
> **实测 2**（子进程 SBCL 载入 `eikonal.editor` 后）：把
> `../eikon-mode.md:33` 那条示例 `(block-page :heading (list "T") :attributes (:level 1))`
> 装进一个页面载入，**直接以 `The function :LEVEL is undefined.` 退出**。文档里的示例
> 写法今天是坏的。
>
> **更正一处设计稿**（同日核对）：`figure-object` 已不把编号存进对象（编号由引用索引
> 按 style 派生，`figure.lisp:5-6`）；会串的是 `%display-caption` 这个排版期缓存
> （`:12`）。「按站点拷贝」的结论不变，理由换这一条。

## 2. 文件规则（写进规范，checks 照着测）

| 规则 | 值 |
| :--- | :--- |
| 段位置 | `preamble` 必须第一个；其余三段各**至多一次**，顺序任意 |
| 求值顺序 | 按类别：preamble → pagedata → definitions → document（与文本位置无关；pagedata 先求值，定义表达式里可以引用 payload） |
| 必须存在 | preamble 与 document 各恰好一个；definitions / pagedata 可省 |
| 编码 | 纯 UTF-8 文本；字节只以 base64 字符串或 `#(…)` 十进制向量出现（**写端只产 base64，读端两种都认**） |
| 名字表 | definitions 与 pagedata 共用一张；重名 → `page-definition-conflict` |
| 引用位置 | `(definition NAME)` / `(data-ref NAME)` 只在值位置；出现在顶层即格式错误 |
| 失败语义 | 未知操作符 / 缺 provider / 运行时出错 → 占位 + 页面只读，**不**中断加载（EF1 §3.4 不变） |

写端的**规范顺序**是 preamble → definitions → document → pagedata：人写的在上，机器
生成的压在最底下，`diff` 只打底部。读端不强制顺序。

## 3. 导言 `preamble`

`(preamble …)` 一个形式承载今天的全部页头信息，**全是声明**：

- `:version` 必须是 1；旧注释头文件报 `page-preamble-missing`，消息带新的第一行。
- `:requires` 用**字符串**（ASDF 系统名），不用符号：读符号得先有包，而「要不要建包」
  正是这份列表要回答的问题。字符串把「读」和「加载」解耦，`placeholder-package` 那套
  「缺包造假包再删掉」在导言里完全不出场。
- `:style` / `:title` / `:read-only` / 未知键与今天的页头键一一对应，存进
  `document-fields`（`read.lisp:85-88` 现有接缝），存盘时重建。
- `:use` **删除**（见 §5）。
- 导言是**托管区**：读的时候认手写，存的时候按规范形式重写（`requires` 重算、键排序、
  注释丢失）。要手改就开侧窗命令。

## 4. definitions：文档私有的绑定表，不是 `defparameter`

作者的方向是对的（格式需要「命名 + 引用」这一层），但字面 `defparameter` 有三个硬问题：

- **写不回去。** `defparameter` 是语句不是值：读进来之后文档里只剩一个对象，写盘时没有
  任何东西能把「它原本叫 `quartic`」还原出来，而格式的第 1 条要求是读→写归一不抖动
  （`page-codec.lisp:174-192` 的 `document-form-equal` 已经在拿「同一内容 ⇒ 同一形式」
  判「改没改」）。
- **全局命名空间污染。** 两份 `.eikon` 都定义 `spectrum` 会在同一个镜像里互相覆盖，而且
  顺序敏感（先开哪份文档决定谁赢）。
- **页面会变成程序。** 一旦允许 `(setf …)`、`let`、循环，requires 可推导、错误即占位、
  缺依赖也能打开这几条性质全部退场。

所以写成 `(definitions (NAME EXPR)…)`：语法上就是「名字 + 值」，但**没有全局副作用**。

- 名字是符号，intern 在**页面包**里（每份文档一个包，`page-package.lisp:47-48`
  `*page-packages*` 保活），天然按文档隔离。
- EXPR 走同一个白名单求值 `eval-page-form`：`image` / `figure` / `math-formula` /
  `block-page` / 字面量都能写，但仍然是「构造调用」而不是「计算」。
- 值不能依赖文档位置（图号、交叉引用这类东西由引用索引派生，不进定义）。
- 未被引用的定义**保留**（人写的东西不能被静默删掉）；要清理给显式命令。

### 4.1 引用语义：模板 + 按站点拷贝

`(definition NAME)` 返回定义值的一个**拷贝**，不是同一个对象。这是硬约束：

- `document-object-identity` 是弱 EQ 表里按对象分配的会话 id（`identity.lisp:15-36`），
  `document-object-path` 只返回**第一个**命中（`:83-99`）——同一对象出现在两处，交叉
  引用与「光标在哪」都会串；
- `figure-object` 把题注写进 `%display-caption` 缓存（`figure.lisp:12`），共享实例会让
  两张图显示同一个题注。

代价可忽略：图片的拷贝只新建结构，`source` 是同一个 octet 向量或同一个路径字符串
（`image/image.lisp:12-49`）。于是「定义一次、用在十处、每处独立宽度」可行，像素只有
一份。

失败保持局部化：某定义求值失败 → **每个引用站点**各得一个 `?` 占位（共用一个
condition），页面其余部分照常打开、照常只读；缺名 `page-definition-missing`、循环引用
检测后同样落占位。

## 5. pagedata：只装 payload

机器生成区，只有一种形状：`(NAME :FORMAT PAYLOAD)`。

| 编码 | 写法 | 膨胀 | 备注 |
| :--- | :--- | :--- | :--- |
| base64 | `(spectrum-png :png "iVBOR…")` | **1.33×** | **写端唯一产出的编码**（已定）；`cl-base64` 已在本机 dist，不想加依赖就自写 30 行解码 |
| 十进制向量 | `(spectrum-png :png #(137 80 78 71 …))` | 3.59× | **只读**（手写/调试/旧页面）；实测 76,021 字节 → 272,576 字符 |

去重是白送的：payload 按内容哈希（`image-object-export-hash`，FNV-1a，`image.lisp:1176`）
排序写出，同一张图存两次字节一致、出现多次只写一份。

**不做真二进制尾段**：整文件已按字符串读（`read.lisp:8`），保存是整页重写
（`file-io-write.lisp:13-33`），缓冲区是文本行模型；三层都要改，只换来 1.33× → 1.0×。
等真有几十 MB 的图再另立格式。

## 6. 命名空间 = 操作符白名单（PF1.0 的内容）

要去掉正文里的包前缀，改的不是写端排版，而是**谁进命名空间**：

1. 打开文件时先建空页面包（`:use (:cl)`），预置**核心格式词汇**：`preamble` /
   `definitions` / `document` / `pagedata` / `definition` / `data-ref`，加上 provider 为
   `:core` 的登记操作符。这样第一个形式可以无前缀写成 `(preamble …)`——正好解掉
   「读导言的时候页面包还不存在」这个死循环。
2. 从导言取 `:requires`，把**这些 provider 登记过的操作符符号**import 进页面包
   （`*page-operators*` 每项都记 provider，枚举一遍即可；不是「整包导出」）。
3. 在页面包里读出其余顶层形式，按类别求值（§7）。
4. 读端仍接受限定名（`eikonal.math:math-formula` 照样解析）；写端把 `*package*` 绑到
   页面包，标准打印器「能短则短、不能短才带前缀」——非操作符的内部构造器自动印成全名，
   读回照样解析，不需要额外校验。

配套收益与代价：

- `:use` 整条退役：「一份列表既声明依赖、又决定命名空间」，有序 import 这个概念消失
  （导入是集合，不是序列）；
- 冲突面缩到「两个 provider 登记了同名操作符」→ `page-operator-conflict`；`DOCUMENT`
  只登记一次，那个「别同时 use base 和 page」的坑自动消失；
- `eikonal-use` 解析、`page-import-conflict` 的有序 import 语义、读路径上的
  `placeholder-package` 一起退役（净删一层机制）；
- 未知名字的报错变准：报「没有叫 `sprctum` 的页面操作符（已声明 providers：
  eikonal.image）」，而不是 intern 一个符号进页面包；
- 代价 1：文件离开 eikonal 就不再能被普通 Lisp 读者解释——有意的，它是页面不是程序；
- 代价 2：页面包必须按文件唯一并保活，否则 `'a` 这类 quote 符号身份会漂。

**前置：数据表自求值。** `eval-page-form` 要加一条「CAR 不是符号的表按数据求值」的
语义（与 `quote`/`list` 并列），否则 `:requires ("eikonal.image")` 本身就是个
`undefined-function`（§1 实测 1）。这条顺带修掉 `:attributes (:level 1)` 那条活 bug
（§1 实测 2）。

## 7. 读 / 写算法

```
读
1. 建空页面包 + 预置核心格式词汇，读第一个形式
   不是 preamble → page-preamble-missing（消息里给出正确的第一行）
   是        → 校验 :version = 1，按 :requires 顺序 load-system（保留 :load-provider restart）
2. 按 :requires import 这些 provider 的操作符名
3. 在页面包里把其余顶层形式读进列表（真 reader；缺包空壳机制保留）
   校验：definitions/pagedata 各至多一个，document 恰好一个
4. 按类别求值：definitions → pagedata → document
5. 解析引用：把 (definition NAME) / (data-ref NAME) 换成定义值的拷贝
   缺名/失败/环 → 该站点占位，页面标只读
6. walk 四段收集 provider，与 :requires 交叉校验

写
1. preamble：:requires 由四段内容推导（page-form-providers，page-whitelist.lisp:338-363）
2. definitions：文档里「结构上等于某个定义模板」的对象写回 (definition NAME)
   判定用结构相等（source/format/width…）而不是 EQ——拷贝来拷贝去仍是引用
3. document：正文，其余对象照旧走 make-load-form
4. pagedata：定义表里的 payload，按内容哈希排序，base64 编码
```

第 3 步是相对现状的关键改动：`read-page-forms` 现在只返回最后一个值，改成返回全部顶层
值再分类——这同时解掉「数据段不能放 document 后面」，而且不需要循环、不需要偏移表。

**归一保证**：同一棵 document 树 ⇒ 同一份文件字节。「改没改」的判定从「比较一个
document 形式」扩成「比较四段」；`document-form-equal`（`page-codec.lisp:174-192`）本身
不动，改调用点。

## 8. 阶段与验收

**PF1.0 命名空间与数据表求值**（`page-package.lisp` → `page-namespace.lisp`；
`eval-page-form` 加数据表分支；预置核心词汇）。
验收 `check-page-namespace`：无前缀读、限定名读、操作符冲突报 `page-operator-conflict`、
`(:level 1)` 与 `("eikonal.image")` 当数据、`:attributes (:level 1)` 的页面能载入；
现有 `.eikon`（限定名写法）全部仍然打开；`make test` 绿。

**PF1.1 导言 + 四段读**（`page-preamble.lisp`；`read.lisp` 读到列表再分类）。
验收 `check-page-preamble`：段顺序任意、缺 preamble 报清楚、版本不是 1 报
`page-version-unsupported`、旧注释头报 `page-preamble-missing`。

**PF1.2 pagedata + 双编码 + 去重**（base64 与 `#(…)` 互读；同一 payload 只写一份）。
验收 `check-page-pagedata`：两种编码读回同一个 `image-object`；往返字节稳定；去重后
文件里只有一个 payload。

**PF1.3 definitions + `(definition …)` + 拷贝语义**（含交叉引用、占位）。
验收 `check-page-definitions`：同一模板用在两处时 `document-object-identity` 不同、
`document-object-path` 各指各的、两张图题注不串；缺名/求值失败/环各落占位且页面只读。

**PF1.4 写端**（绑页面包只产生短名、ref 结构识别、requires 覆盖四段、归一一字节）。
验收 `check-page-roundtrip`：读→写→读，两次保存字节相同；同一内容不同写法归一为同一
字节；旧页面首次保存后变成新格式且内容不变。

**PF1.5 删旧路径 + 文档**
删 `page-header.lisp` 的 `;;;` 扫描器（`read-page-header-from-string` 及其字段解析）、
`write-page-header`、`eikonal-use` 解析、`page-import-conflict` 的有序 import 语义、
读路径上的 `placeholder-package`；`../eikon-mode.md` §1 整节重写；`make test`、
`make docs` 绿（登记时 `make docs` 的 `project-index-check` 因工作树里三十多个未提交的
`.lisp` 变更而报错，与本文无关：`check-doc-links.py` 与 `check-retired-terms.py` 均为绿）。

**PF1.6 旧笔记一次性迁移工具**（`tools/migrate-page-preamble.py`，形状照
`tools/migrate-page-dialect.py`：dry-run 默认、`--write` 才改、`--backup DIR` 先复制）。
只改 `.eikon` 的头部（三行 `;;;` → 一个 `(preamble …)`），其余字节不动；**不进格式、
不进读路径、不进 `make test`**。
验收：对 `~/Nutstore/Notes/sf/*.eikon` 与仓库内 `.eikon` 夹具跑 dry-run，逐文件报「头 N 行
将被替换」；`--write` 后 `diff` 只有头部变化；改写后的文件在 PF1.1 的读路径上能打开、
内容不变（所以它可在 PF1.1 之前写完，验收排在 PF1.1 之后）。

## 9. 拥有文件与改动清单（估计 400–600 行 + checks）

| 文件 | 改什么 |
| :--- | :--- |
| `code/page/page-preamble.lisp`（新） | preamble 结构 + 读 + 写 + 校验 |
| `code/page/page-package.lisp` → `page-namespace.lisp` | 从 `*page-operators*` 建命名空间；`page-operator-conflict` |
| `code/page/page-header.lisp` | **删掉 `;;;` 行扫描器**，只留「字段 plist → preamble 形式」的写端 |
| `code/page/page-whitelist.lisp` | 注册 `definition` / `data-ref`；`page-form-providers` 覆盖四段；数据表求值分支 |
| `code/file-io/read.lisp` | 四段载入流程；删注释头分支 |
| `code/file-io/file-io-write.lisp` | 四段写出；脏检查比较四段 |
| `code/page/page-codec.lisp` | `document-value-form` 对「等于某定义模板」的值写 `(definition NAME)` |
| `eikonal.eikon/image/image.lisp` | `image-object-format` 加 payload 分支（供 `data-ref` 用） |
| `documentation/eikon-mode.md` §1 | 整节重写成新格式 |
| `dev/checks/check-page-*.lisp` | 五个 check（§8） |
| `tools/migrate-page-preamble.py`（新，PF1.6） | 一次性迁移：`;;;` 头 → `(preamble …)` |

跨仓注意：`eikonal.eikon`（image/figure）与核心仓分开提交，pin 规则见
[V-review-followup.md](V-review-followup.md) §V3。

## 10. 不做 / 已知取舍

1. **preamble / definitions / pagedata 不在缓冲区里**（与今天的页头注释一样是文档元数据，
   `document-fields` 已在担这个角色）。配一条 `eikon-preamble-open` 把导言开在侧窗
   （`api:open-document-window` 有现成用法）。代价：导言里的注释第一次保存后消失。
2. **跨文档粘贴会丢定义**：`(definition …)` 粘到别的文件就没有那个名字。降级：粘贴时
   解析不到定义就内联成完整对象（有 bytes 或路径时无损）。
3. **规范化会重排手写内容**：`requires` 重算、pagedata 按哈希排序——和今天页头的行为
   一致，但要写进文档。
4. **它仍然不是程序**：defs 是绑定不是语句，没有 `setf` / `let` / 循环。
5. **不做二进制尾段**（§5）。

## 11. 已定（2026-12-07，作者按推荐拍定）

1. **pagedata 编码**：写端只产 base64，读端 base64 与 `#(…)` 都认。理由：1.33× vs 3.59×
   （实测 76,021 字节 → base64 约 101,362 字符，向量写法 272,576 字符），`cl-base64` 已在
   本机 dist，不想加依赖就自写 30 行解码；`#(…)` 留作读兼容（手写、调试、旧页面）。
2. **旧笔记迁移**：做一次性脚本 `tools/migrate-page-preamble.py`，见 PF1.6——**不进格式、
   不进读路径**，只是语料工具。
3. **任务号**：保持 `PF1`，不并进 EF 线；`PF` 是任务线名，与「格式版本仍是 1」无关。

## 12. 结果

PF1.5（2026-12-07，已提交）：

- 删除旧 `;;;` 读路径：`page-header.lisp`（页头扫描器/写端 + PAGE-HEADER 结构）、
  `page-package.lisp`（`eikonal-use` 有序 import、`make-page-package`、
  `page-import-conflict`）、`read.lisp` 的 `%legacy-header-p` /
  `%load-legacy-page` / `read-page-forms`。
- 读端只认 `(preamble :version 1 :requires (…))`；旧头直接报
  `page-preamble-missing`。`eval-page-form` 的超集仍是四段。
- 退役 `eikonal-use` 相关数据：`eikonal.page:document-use` 槽与访问器、
  `eikonal.eikon` 的 `%page-use`/`eikonal-document-page-use`、include 的
  `:include-use` 属性全部删除；页面名字空间只由 preamble 的 `:requires` 推导。
- 条件清理：删 `page-header-error` / `page-header-missing`；`page-version-unsupported`
  改直接继承 `page-error`；provider 未声明消息改成 `(preamble :requires (…))`。
- 测试迁移：`eikonal.eikon/tests/test-support.lisp` 新增 `modern-page-text`（把旧
  `;;;` 测试夹具转成 preamble），`write-file` 与 `page-text` 入口统一走它；
  删掉只测旧 API 的 `check-eikon-page-package.lisp`。核心
  `check-page-preamble` 的「旧头仍能读」改成「旧头报 page-preamble-missing」。
- 跑过：`check-page-preamble` 15/0、`check-page-namespace` 9/0、
  `check-page-definitions` 15/0、`check-page-pagedata` 15/0；`make test` 382/0；
  BUILD-OK；eikonal.eikon 的 format/book/include/style/cross-reference/figure/mode/
  surface/image 检查全绿（数量见各检查输出）。
- 旧笔记仍可用 PF1.6 的 `tools/migrate-page-preamble.py` 迁移。

PF1.2（2026-12-07，已提交）：

- 新增 `code/page/page-pagedata.lisp`：`*page-pagedata*`、`page-data-missing`、
  `base64-decode`、`page-data-payload`、`eval-page-pagedata`、`data-ref`（登记为
  provider `:core` 操作符）。
- 读端两种编码都认：base64 字符串（含 `=` padding、坏字符报页面错误）与十进制字节
  向量（逐项校验 0..255）。`(data-ref NAME)` 是名字引用，`eval-page-form` 有专用
  分支不求值 NAME；每次返回字节向量拷贝。与 `definitions` 共用名字表，重名报
  `page-definition-conflict`。
- `(image (data-ref a))` 与 `(image (data-ref b))` 两种编码各造出独立 image-object，
  source 字节相同（已在检查里验证）。
- 新增 `dev/checks/check-page-pagedata.lisp`（10 条）。
- 跑过：pagedata 10/0；definitions 9/0；preamble 15/0；namespace 9/0；
  `make test` 382/0；BUILD-OK。
- 写端：`base64-encode`、`*page-payload-collector*`、`page-payload-reference`、
  `write-page-pagedata`。`image-object` 的 `make-load-form` 在源是嵌入字节且写端
  绑定了收集器时返回 `(image (data-ref NAME) …)`；写端按 `(format bytes)` 去重、
  按出现顺序命名 `payload-1`…，正文之后写 `(pagedata (payload-1 :png "…"))`。
  核心 writer 与 `eikonal.eikon` writer 都接了收集器。两处相同图片只写一份 payload，
  正文两处写 `(data-ref payload-1)`；读回是两个 image-object、source 相同；
  读→写两次字节相同。不绑定收集器时仍内联 `#(...)`（兼容旧调用）。
- 未做：definitions 写回（`(definition NAME)` 引用识别）仍属 PF1.4；写端当前把
  定义值展开成完整对象。

PF1.3（2026-12-07，已提交）：

- 新增 `code/page/page-definitions.lisp`：`*page-definitions*`、`page-definition-missing`、
  `page-definition-conflict`、`eval-page-definitions`、`copy-page-definition-value`；
  `definition` 登记为 provider `:core` 的页面操作符。
- `(definitions (NAME EXPR)…)` 在 document 之前求值，名字 intern 在页面包；表达式
  走同一个 `eval-page-form` 白名单。`(definition NAME)` 是**名字引用**，不是普通
  实参：`eval-page-form` 为它加了专用分支，NAME 不求值（否则会先变成
  unbound-variable 占位）。
- 引用返回站点拷贝：表/向量 `copy-tree`/`copy-seq`，对象走 `MAKE-LOAD-FORM` 重建
  （image/figure/formula/cross-reference/hyperlink… 都有），原子原样。同一图片定义
  用在两处得到两个 `image-object`（`not EQ`、source 相同）。
- 失败局部化：缺名 -> 引用站点占位，条件是 `page-definition-missing`；重名 ->
  `page-definition-conflict`；定义表达式失败 -> 存占位，引用站点各得占位，页面仍
  打开且只读。
- 新增 `dev/checks/check-page-definitions.lisp`（9 条）。
- 跑过：definitions 9/0；preamble 15/0；namespace 9/0；`make test` 382/0；BUILD-OK。
- 未做：写端仍把引用展开成完整对象（definitions 段不写回），「定义一次、文件里只
  写引用」留给 PF1.4 的引用识别；pagedata 仍待 PF1.2。

PF1.6（2026-12-07，已提交）：

- 新增 `tools/migrate-page-preamble.py`：旧 `;;;` 头 → `(preamble …)`，**只改头**，
  正文逐字节保留；默认 dry-run，`--write` 才写，`--backup DIR` 先按相对路径复制；
  幂等（已是新格式跳过）；`eikonal-style` → `:style`、`eikonal-title` → `:title`、
  `eikonal-read-only` → `:read-only`、未知 `eikonal-*` → `:键 "值"`，
  `eikonal-use` 丢弃（PF1.5 退役）。
- 读端补一条：正文写 `(eikonal.base:document …)` 的旧页面也算 document 段（新格式
  写 `(document …)`），所以迁移工具可以只动头部、不改正文。
- 验证：真实语料 `~/Nutstore/Notes/sf/mnd.eikon`（头 5 行）+ eikonal.ebib 两个夹具
  + 合成字段页，dry-run / `--write` / 幂等；4 份文件迁移后**正文逐字节相同**、
  `--backup` 与原文相同、经 `load-document` 读回 `document-form-equal` 全部 T、只读
  标志一致（mnd 含 image/math 也一致）。
- 工具不进格式、不进读路径、不进 `make test`。

PF1.4（2026-12-07，已提交）：

- 写端切到新格式：`write-page-preamble` + `(document …)`，不再写 `;;;` 头。
  - 核心 `write-document-to-stream`（buffer → `.eikon`）：requires 从元素推导，
    正文在页面命名空间里打印（登记过的操作符写短名，非操作符构造器仍写全名）。
  - `eikonal.eikon:write-eikon-document-to-stream`（页面 → `.eikon`）：同上；
    导言写 `:style` / `:title`，旧页头的 `eikonal-author`/未知字段映射成
    `:author`/`:…` 写回（`eikon-document-field` 两个方向都认带不带 `eikonal-`
    前缀的键）。
  - `document-form` 改用 `eikonal.page:document`，正文写 `(document …)` 短名。
- 读端仍保留旧 `;;;` 头（PF1.5 删），所以旧文件在写端切换后仍能打开；一旦保存
  就变成新格式。
- 修 `read.lisp`：求值 document 段时 `*package*` 绑回页面命名空间，占位源码
  `(foo bar)` 不再带 `EIKONAL.PAGE.NAMESPACE.*` 前缀；`document-fields` 回到旧页头
  同一接缝（小写字符串键的 alist），`:style` 存字符串。
- 新增核心 writer 检查（`check-page-preamble` 15 条）：写端产 preamble+document、
  同一正文两次字节相同、写出的新格式能读回。
- 跨仓 `eikonal.eikon`：writer 切新格式；`check-eikon-format` 47/0、
  `check-eikon-page-package` 17/0、`check-eikon-book` 67/0、
  `check-eikon-include` 49/0、`check-eikon-style` 26/0、`check-eikon-cross-reference`
  23/0、`check-eikon-figure` 20/0、`check-eikon-mode` 95/0、`check-eikon-surface`
  28/0、`check-eikon-package` 11/0。
- definitions 写回：页面把读到的 definitions/pagedata 存在
  `document-definitions` / `document-pagedata`；`eikon-document` 同步保存。写端
  先写 `(definitions (NAME FORM)…)`（值走 `document-value-form`，嵌入图片字节由
  payload 收集器写成 `(data-ref payload-1)`），正文里与定义值结构相等的元素写
  `(definition NAME)`（定义名按符号名输出，不写读取时的临时包前缀）。同一内容
  （含两处图片定义引用）读→写两次字节相同。
- 求值顺序改为 pagedata → definitions → document：定义表达式可以引用 payload。
- 未做：只剩 PF1.5（删旧 `;;;` 读路径与相关机制）。
- 跨仓消费者修复（2026-12-07）：`eikonal.pdf`、`eikonal.ebib`、
  `eikonal.eikon` / `eikonal.markdown` 的测试把已删的
  `make-empty-standard-buffer` 换成 `eikonal.base:make-empty-text-buffer`
  （提交 551f311 / b76f4e1 / 0d8008b / cec3432）。`eikonal.pdf` 恢复编译，
  `check-eikon-image-formats` 9/0 恢复。

PF1.1（2026-12-07，已提交）：

- 新增 `code/page/page-preamble.lisp`：`page-preamble` 结构、`read-page-preamble`、
  `page-preamble-missing`；`+page-format-vocabulary+`（preamble/definitions/
  document/pagedata/definition/data-ref）预置进命名空间；`+page-section-symbols+`
  与 `page-section-p`。
- `read.lisp`：首个非空白字符是 `(`（或注释后的 `(`）走新路径 —— 先建空 requires
  的命名空间读 `(preamble …)`，校验版本/requires，再把 requires 操作符 import 进
  同一个包，读其余段并按类别求值；document 段恰好一个，definitions/pagedata 至多
  一个、先读进来留给 PF1.2/1.3。导言的 `:style`/`:title`/未知键进
  `document-fields`，`:read-only` 生效。
- **过渡**：写端仍是旧 `;;;` 头（PF1.4 才切），读端暂时也认旧头（PF1.5 删），
  所以现有页面不会在这两个切片之间打不开。
- 新增 `dev/checks/check-page-preamble.lisp`（12 条）：新格式、导言字段、段顺序、
  注释在前、缺 preamble/版本/重复段/缺 document、过渡期旧头。
- 跨仓 `eikonal.eikon/tests/check-eikon-format.lisp` 按新命名空间语义调整两条：
  无前缀未知符号 intern 在页面包（`FORM` 按符号名比较；`kind` 允许
  `:unknown-operator` 或 `:operator-not-allowed`，两者都不执行）。
- 跑过：`check-page-preamble` 12/0；`check-page-namespace` 9/0；`make test` 382/0；
  `eikonal.eikon` 的 `check-eikon-format` 47/0、`check-eikon-page-package` 17/0；
  BUILD-OK。
- 未跑：真窗口打开新格式页面（无活动 frame）。
- 未做（按计划留给后续）：`("eikonal.image")`/`(:level 1)` 已能读（PF1.0），但
  definitions/pagedata 的求值与引用（PF1.2/1.3）、写端新格式（PF1.4）、删旧读
  路径（PF1.5）、迁移工具（PF1.6）。

PF1.0（2026-12-07，已提交）：

- 数据表自求值：`eval-page-form` 增加「CAR 不是非关键字符号 → 按数据求值」分支；
  `(:level 1)`、`("eikonal.image")` 不再发 `undefined-function`，未知**符号**开头的
  表仍落占位。`(:attributes (:level 1))` 的页面现在能载入（原来直接以
  `The function :LEVEL is undefined.` 退出）。
- 命名空间：新增 `code/page/page-namespace.lisp`（`page-operator-conflict`、
  `make-page-namespace`、`page-namespace-for-header`）。预置 provider `:core` 的
  登记操作符（跳过 `eikonal.base:document` 这个别名，避免与
  `eikonal.page:document` 撞名），再按 `;;; eikonal-requires:` 里 provider 登记过的
  操作符符号 import；`eikonal-use` 只作补充（PF1.5 删）。`read.lisp` 改用新入口；
  `page-edit-package` 从「import 整包」改成 `make-page-namespace '("eikonal.math")`。
- 旧 `page-package.lisp` / `make-page-package` 保留（eikonal.eikon 的 MC1d 检查仍在
  用），PF1.5 再删。
- 新增 `dev/checks/check-page-namespace.lisp`（9 条）：数据表、`:attributes` 页面、
  无前缀核心/provider 读、限定名读、`page-operator-conflict`。
- 跑过：`check-page-namespace` 9/0；`EIKONAL_RUN=0 ./run.sh` BUILD-OK；
  `make test` 382/0；`eikonal.eikon/tests/check-eikon-page-package.lisp` 17/0
  （旧 `eikonal-use` 页面与写端短名未回退）。
- 未跑：PF1.1 的四段读/导言（按计划下一片）；真窗口打开新页面。
- 顺序说明：PF1.0 没有动文件格式，旧 `;;;` 头页面照旧。
