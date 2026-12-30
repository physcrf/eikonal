# PD1 泛型协议与多参数方法发现

> 状态：`completed`（待效果确认）（2026-12-28 立案，同日实现；2026-12-30 核对 §7）。
> 来源：2026-12-28 对 eikonal 的 Lisp 特性利用审查。审查建议把现有泛型协议做成
> agent 可查询的运行时知识；立案时进一步发现 `lisp-methods` 的 `class` 参数语义
> 有误：它把类对象当成实例传给 `compute-applicable-methods`。
> 范围：修正按类查询的方法语义；支持多参数特化器；在 `lisp-inspect` 中提供泛型的
> 契约摘要；给 core 扩展泛型一个有意的轻量目录；同步工具说明和 agent 提示。
> 不做：为所有泛型建注册表；给每个泛型套一层 DSL；实现 EX6 的导出记录协议；
> 改变 CLOS 方法分派；精确模拟 `compute-applicable-methods` 对 eql 特化器的结果。
> 相关：[debugging.md](../debugging.md)、
> [platform-runtime.lisp](../../code/gui/clim-esa/platform-runtime.lisp)、
> [harness-tool-registration-edit.lisp](../../code/chat/harness/harness-tool-registration-edit.lisp)、
> [harness-devtools.lisp](../../code/chat/harness/harness-devtools.lisp)、
> [selfmod/self-model.lisp](../../code/selfmod/self-model.lisp)、
> [extending.md](../extending.md)、[roadmap.md](../roadmap.md) 的 EX6。

## 0. 一句话

agent 不应该靠读源码猜“这个泛型该实现哪个方法”；它应该能问运行时“参数是这些类
时，哪些方法可能适用、契约是什么、源码在哪”。

## 1. 现状

### 1.1 `lisp-methods` 只有一个类参数

[platform-runtime.lisp](../../code/gui/clim-esa/platform-runtime.lisp) 的
`platform-lisp-methods` 只接受 `:class`，并且：

1. 解析出 class 对象；
2. 把 class 对象作为参数传给 `compute-applicable-methods`。

这不是“参数为 CLASS 的实例时会选中哪些方法”。CLOS 的适用性看实际参数对象的类型；
类对象本身的类型是元类，不是它描述的类。用独立 SBCL 探针验证：

```lisp
(defclass foo () ())
(defgeneric g (x))
(defmethod g ((x foo)) :foo)
(defmethod g ((x t)) :t)
```

传入 `(find-class 'foo)` 只得到 `T` 方法，传入 `(make-instance 'foo)` 才得到两个方法。
因此当前 `class` 查询的 `:applicable` 标记对普通类特化方法会漏报，工具说明
“mark the methods applicable to that one argument”并不成立。

### 1.2 多参数泛型只能回 REPL

[debugging.md](../debugging.md) 明确记录：`lisp-inspect {op:"methods"}` 按一个参数
查询，多参数泛型要回 REPL 自己问。

### 1.3 工具输出没有泛型契约

当前方法行只有 qualifiers、specializers、source 和 applicable 标记；
调用者仍要另查 `lisp-inspect {op:"describe"}` 或源码才能知道：

- 泛型的 lambda list；
- 文档里的扩展约定；
- 方法组合方式；
- 哪些方法是默认方法；
- eql 特化器是否让结果取决于具体值。

### 1.4 extension-points 只有计数

`selfmod-extension-points` 返回 mode/hook/command/object-kind 等的名字和计数，但不回答
“扩展一个 document node 类型需要实现哪些泛型”“哪些方法是默认实现”。它适合做目录，
还不是协议说明。

### 1.5 已有的基础

- `eikonal` 大量使用 CLOS 泛型，方法元数据可以从 MOP 直接读取；
- `lisp-inspect`/`lisp-methods` 已有方法列表、源码位置和 `:limit`；
- `selfmod` 已有 extension-points/self 快照和工具桥；
- 现有 agent prompt 已把 `lisp-inspect` 作为运行时发现入口。

## 2. 目标与非目标

### 2.1 目标

1. 按类名查询多个 required 参数时，返回“可能适用的方法”的正确候选，而不是把类对象
   当实例的假结果。
2. 保留并明确区分三种信息：
   - **exact applicable**：只有拿到实际参数值时才可计算；
   - **class-compatible**：给定参数类名时，按类继承关系得到的候选；
   - **unknown**：eql 特化器等无法从类名判断的情况。
3. 方法查询同时给出泛型的 lambda list、文档、方法组合和源码位置。
4. 给 core 里真正供扩展用的泛型建立一个小型、显式、可读的协议目录；不把每个
   `defgeneric` 都自动登记。
5. agent 工具、help/debug 文档和 prompt 使用同一套措辞，不把候选说成精确分派结果。

### 2.2 非目标

- 不创建新的业务泛型，也不改任何现有方法的分派行为；
- 不在运行时自动扫描所有包、所有 `defgeneric` 生成目录；
- 不把协议目录变成需要注册/卸载/回滚的运行时状态；它先是代码里的显式元数据；
- 不对 eql 特化器伪造精确答案；无法判断就返回 unknown；
- 不实现 EX6 的导出记录轮廓协议。那仍然按 roadmap 的触发条件再决定；
- 不增加新的顶层工具名；优先扩展现有 `lisp-methods` 和 `extension-points`。

## 3. 目标设计

### 3.1 方法查询的正确语义

建议把类名查询的输出语义定义为 **class-compatible candidates**，不再叫 exact
applicable：

- 输入：泛型名 + `specializers` 数组（按 required 参数顺序给类名）；
- 对方法中每个 required 参数：
  - 特化器是 `T`：匹配；
  - 特化器是类 `S`，查询类为 `C`：若 C 是 S 的子类，则匹配；
  - 特化器是 eql：返回 unknown（除非以后支持传实际值）；
  - 其它特化器：按可判定程度返回 no/unknown；
- 多个 required 参数按 all/any/unknown 汇总；
- 不能确定 overall 时返回 unknown，不默认 true；
- 输入数组长度必须覆盖泛型的全部 required 参数；不满足时报明确的参数错误，而不是
  悄悄拿部分列表去调用 `compute-applicable-methods`。

如果以后要 exact dispatch，需要另开一个“传实际参数值”的查询入口；本任务不把
字符串形式的类名冒充实际值。

### 3.2 工具形状

现有 `lisp-methods` 保持：

```text
name         泛型名
class        单个类名（兼容/简写，含义改为 class-compatible）
limit        方法数上限
```

新增：

```text
specializers 数组，按 required 参数顺序；可用于多参数泛型
```

规则：

- `specializers` 和 `class` 同时给出时，`specializers` 优先或直接报错，二者只取一个；
  不开模糊的合并语义；
- 输出保留方法列表，但每行给出 `class-compatible`（`:yes` / `:no` / `:unknown`）
  和判断理由的简短字段（例如 `eql-specializer`）；
- 输出顶部给出泛型的 lambda list、documentation、method combination 和方法总数；
- 如果请求不能计算 class-compatible（参数个数不符、名字不是类、泛型不存在），
  返回结构化错误，不返回空列表冒充“没有方法”；
- 现有 `:applicable` 字段如果保留，只能作为明确的兼容别名并在文档中标成
  class-compatible；本页倾向前者完成迁移后删除这个误导名字。

### 3.3 协议契约摘要

同样的泛型对象可以通过 MOP 读取：

- 泛型名/包；
- `sb-mop:generic-function-lambda-list`；
- `documentation`；
- `method-combination`；
- 方法列表（qualifiers/specializers/source）；
- 每个方法的 documentation（有则显示）；
- 泛型函数自身是否已绑定。

建议 `lisp-methods` 直接在结果里带上这些字段，避免 agent 再发第二、第三次查询。
如果需要一个独立的 `protocol` op，应等这个摘要证明不够用再加。

### 3.4 一个小型协议目录

`selfmod-extension-points` 增加 `:protocols` 段，列 core 中真正作为扩展面的泛型：

```text
name     完全限定符号或字符串
purpose  一句话说明扩展者要解决什么
owner    所属系统/包
```

规则：

- 目录是显式的代码元数据，不是自动扫描结果；只收录作者希望扩展者依赖的泛型；
- 初始集合从已有文档/扩展点中挑，例如 document node/insert/delete、inline object
  slice、mode enter/leave/serialize、document object kind/edit/details；实现前先核对
  实际导出和文档，不凭名字猜；
- 目录中的每个名字必须能在当前镜像解析；包未加载时标注 unavailable，而不是崩溃；
- `lisp-methods` 负责活的方法/契约细节，目录只负责“去哪里找”；
- 新增协议时由维护者在同一变更中更新目录，不引入 `defprotocol` 宏或运行时注册表。

### 3.5 文档与 agent 入口

- `debugging.md` 删除“多参数泛型要回 REPL”的旧限制；
- `lisp-methods` 工具说明改为 class-compatible，不再承诺精确分派；
- agent prompt 的运行时发现段加入“先查 methods/protocol，再猜方法名”；
- 若工具目录/工具表面是生成的，按项目现有生成方式更新，不手改生成物；
- `selfmod-self-snapshot` 的 extension-points 摘要可显示协议数量，不把整份目录塞进
  prompt 压缩段。

## 4. 切片

### PD1.0 先确认语义并写探针

- 复现当前 `class` 把类对象传给 `compute-applicable-methods` 的行为；
- 决定 class-compatible 的判定表（T、类、eql、不可判定）；
- 在临时泛型/临时类上写不依赖业务泛型的探针：单参数、多参数、eql、缺类、参数数量
  不符、非泛型。

### PD1.1 多参数 class-compatible 查询

- 给 `platform-lisp-methods` 增加 `specializers`，实现正确的类继承匹配；
- `lisp-methods` 工具 schema/参数解析同步；
- 输出泛型 lambda list/documentation/method combination，并标记每行的判断结果；
- 删除或明确弃用错误的“把类对象当实例”的路径。

### PD1.2 协议目录

- 在现有 self-model/extension-points 聚合处加入小型协议目录；
- 核对初始泛型集合的导出、文档和所属系统；
- 增加“包未加载/符号不存在/协议名写错”的降级输出；
- 不把目录作为运行时注册协议，不连接注册表回滚。

### PD1.3 文档、工具说明与提示

- 更新 `debugging.md`、`lisp-methods` 描述、agent prompt、可能的工具表面文档；
- 给 agent 一个从协议目录到具体方法的示例查询；
- 记录旧 `:applicable` 字段的迁移/删除决定。

### PD1.4 验证

- 探针覆盖单/多参数、class-compatible 的 yes/no/unknown、方法源码、缺失参数；
- 现有 `lisp-methods` 调用方没有回归；
- `make test` 和相关探针通过；
- 明确写入“这不是 CLOS exact dispatch 查询”，避免以后再把两者混用。

建议顺序：PD1.0 → PD1.1 → PD1.2 → PD1.3 → PD1.4。

## 5. 实现与验证记录

### 5.1 语义与迁移

- `platform-lisp-methods` 不再把类对象当实例传给 `compute-applicable-methods`；改为
  `class-compatible` 候选查询：`T` 匹配、类按继承链匹配、eql/未知特化器为
  `:unknown`；任一 required 参数 `:no` 即整体 `:no`，没有 `:no` 但有 `:unknown`
  则整体 `:unknown`。
- 新增 `:specializers`（按 required 参数顺序的类名数组）与 `:class` 单参数简写；二者
  同时给出报错；类名数量与泛型 required 参数数不符报结构化错误；未知类名、符号缺失、
  非泛型都返回 `:error` 而不是空方法列表。
- 输出新增泛型契约摘要：`:semantics`、`:package`、`:lambda-list`、
  `:required-arguments`、`:documentation`、`:method-combination`；方法行删除误导性的
  `:applicable`，改为 `:class-compatible`（`:yes` / `:no` / `:unknown`）与
  `:compatibility-reason`，并补方法 `:documentation`。
- `lisp-inspect {op:"methods"}` 联合参数和 `lisp-methods` 工具 schema 都暴露
  `class` / `specializers`，说明明确写“class-compatible 候选，不是 CLOS exact dispatch”。

### 5.2 协议目录

- `eikonal.selfmod:*selfmod-protocol-catalog*` 是显式代码元数据（17 项），不是自动扫描：
  文档对象 kind/文本投影/details/edit、inline object slice、inline object 度量/排版盒/
  绘制/点击/字符/删除/caret/命中、mode parse/serialize/enter/leave。
- `selfmod-protocol-catalog` 在活镜像中逐项解析，输出 `:name` / `:package` / `:symbol` /
  `:owner` / `:purpose` / `:status` / `:reason` / `:exported`；包未加载、符号不存在、
  不是泛型函数都标 `:unavailable` 并给原因，不崩溃。
- `selfmod-extension-points` 新增 `:protocols`；`selfmod-self-snapshot` 的
  extension-points 摘要新增 `:protocols` 计数；`lisp-inspect extension-points` 文本列出
  协议目录，`self` 文本和 agent prompt 显示协议数量。

### 5.3 文档与提示

- `documentation/debugging.md` §8 改为 class-compatible 口径，删除“多参数泛型回 REPL”的
  旧限制，记录协议目录 → methods 的查询顺序。
- `documentation/self-modification.md` 的 `extension-points` 说明补上 `:protocols`。
- agent routing prompt 增加协议目录与 `methods` 的查询顺序，并声明 eql 为 unknown。
- `documentation/generated/tool-surface.md` 未改：op 集合与数量不变，
  `make tool-surface-check` 通过。

### 5.4 验证

```text
dev/probes/check-platform-methods.lisp            PD1 29/29 通过
make test                                         @@@ 核心检查合计 = 388，失败 = 0
make tool-surface-check                           TOOL-SURFACE-OK
```

探针覆盖单/多参数、类继承 yes/no、eql unknown、参数数量不符、class/specializers 冲突、
未知类、非泛型、无查询列全部方法、泛型摘要字段、方法源码位置、协议目录条目形状/
可用性/原因/计数、`lisp-inspect` 联合参数与 extension-points 文本。

### 5.5 遗留

- 未提供“传实际参数值求 exact applicable”的入口；eql 一律 unknown（按 §7 默认选择）。
- `specializers` 传空数组不会形成零参数查询（工具层按未查询处理）；当前没有零 required
  参数的扩展泛型需要它。
- 未做真实窗口手试：本任务只改 agent/运行时发现面，探针走离屏/独立 SBCL；效果待作者
  在实际自开发会话里确认。

## 6. 验收口径

- 对临时泛型，单参数 class-compatible 结果与“类继承 + T + eql unknown”规则一致；
- 多参数泛型得到按 required 参数顺序计算的结果；
- 不再把 class 对象作为实例传给 `compute-applicable-methods` 来声称 exact applicable；
- 泛型摘要包含 lambda list、文档和方法组合，方法行有源码位置；
- 协议目录只包含明确列出的 core 扩展泛型，每项可解析或明确 unavailable；
- 既有调用方/工具说明更新，agent 能看到正确措辞；
- `make test` 和相关离屏探针通过，未新增业务协议或泛型分派行为。

## 7. 已决与剩余待确认

实施前的四个问题已按 §5 实施记录收口，当前无新增待作者确认的设计项：

- class-compatible 只支持类名；eql 具体值/未知特化器一律 `:unknown`（§5.1、§5.5）。
- 不保留旧 `:applicable` 兼容别名；输出改用 `:class-compatible` 与
  `:compatibility-reason`，工具说明移除 exact 暗示（§5.1）。
- 初始协议目录收 17 项显式 core 泛型，放在 selfmod 的代码元数据中，不新建通用协议
  注册框架（§5.2）。
- “传实际参数值求 exact applicable”的入口本次不提供（§5.5）；后续如需要，应另立
  任务单独设计安全/求值边界，不混进本次工具参数的字符串语义。
