# 缺包占位对象（foreign-object）

> 状态：archive；归档于 2026-10-28。
> 归档原因：P2.5 的缺包占位（foreign-object）已完成。
> 本文不再随代码更新；当前状态见 [../status.md](../status.md)，现行规划见
> [../document-first-plan.md](2026-10-document-migration.md)，任务见
> [../tasks/README.md](../tasks/README.md)。
>
> 以下为归档原文。

> 状态：implemented（2026-10-27，P2.5/W5）；最后核对：2026-10-27。
> 本文是 [package-split-plan.md](package-split-plan.md) 的 P2.5 子规划。
> 适用 `.eik` / `.eikon` 页面与任何“对象类来自未加载包”的场景。
>
> 落地位置：`eikonal.document` 的 `foreign-object`；
> `eikonal.base` 的 `file-io.lisp`（顶层形式扫描、token 改写、`literal-form` 保存）；
> 审计 `check-foreign-objects`；`eikonal.link` 仓的 `tests/check-foreign-link.lisp`
> 覆盖“先缺包、后装包重开同一文件”。
> 已知边界：`#'pkg:sym` 与 quote 数据里的缺包符号按值占位，第一版不保证数据位置
> 逐字往返（见 §4）。

## 0. 一句话

`.eik` / `.eikon` 是可执行 Lisp；缺少包时，构造函数在**读阶段**就会报错。核心用
`foreign-object` 接住这些构造，页面照常打开；保存时把原始形式**逐字**写回。

## 1. 问题

- `(eikonal.image:make-image ...)` 在 image 包缺失时，`read` 就报 package-not-exist；
- 只靠 `eval` 的 handler 接不住，因为读还没完成；
- 缺的可能是 link、image、math、latex、pdf 或未来包；
- 不能给每个包写专用兜底。

## 2. 对象

`eikonal.document` 核心新增：

```lisp
(defclass foreign-object ()
  ((name :initarg :name :reader foreign-object-name)        ; "eikonal.link:make-link"
   (source :initarg :source :reader foreign-object-source)  ; 原始形式文本
   (arguments :initarg :arguments :reader foreign-object-arguments)))
```

- `document-object-kind` 返回 `:foreign`，加入核心 kind；
- `source` 是原始区间文本，保留空白、换行、注释与参数顺序；
- `name` 只用于显示/解析，不参与保存；
- 行内对象：metrics 按标签量，draw 画 `[missing: eikonal.link:make-link]`；
- `node-plain-text` 返回占位标签或空串，复制时保留可读信息；
- 不是真实类的子类；装包后需要显式解析才会变回真实对象。

## 3. 读取

按**顶层形式**处理，不整文件预扫描；这样 `.eik` 开头若先
`(asdf:load-system "eikonal.link")`，后面的形式能看到真实包。

1. 正常 `read` + `eval` 当前形式。
2. 只有 package-not-exist（或旧构造名的所属包缺失）才回退：用括号/字符串/注释/
   字符字面量/`|...|` 转义感知的扫描器截取该形式原文，并记录每个缺包符号的区间。
3. 缺包符号在调用位置时，取所在列表 `(` 到匹配 `)` 的整段原文作为 `source`；
   在值位置时，`source` 就是符号本身。每个调用/符号分配唯一 id；嵌套调用各有 id，
   外层 `source` 始终取原文，不受内层改写影响。
4. 把缺包 token 替换成 `eikonal.foreign::|ph-<id>|`，只替换 token，不重排参数、
   不动空白；为每个 id 设置构造函数（调用位置）或占位值（值位置）。
5. 读并求值改写后的形式；已有包的调用不变，缺包调用变成 `foreign-object`。
6. 下一个形式继续；非缺包错误（包存在但符号不存在、参数错、宏展开错）仍按原错误报。
7. 旧 `eikonal.document:make-link` 登记为“搬迁构造名”：link 包不在时也走同一套
   区间扫描，保证旧文件同样逐字保真。

不临时创建同名包：那会让 `find-package` 谎报包已存在，并可能与真实 `defpackage`
冲突。改写 token 不碰包注册表。

## 4. 保存

- `document-value-form` 遇到 `foreign-object` 时返回 `literal-form`；
- `literal-form` 的 `print-object` 直接把 `source` 写到流里；
- 文件里仍是原始形式（如 `(eikonal.link:make-link "label" "url")`），不是
  `make-foreign-object` 包装；
- 装包后再打开同一文件，会正常构造真实对象；
- 删除占位对象，保存时自然去掉该形式。

“保真”的范围：

- 保证**占位对象本身**逐字不变：内部换行、缩进、行尾/块注释、参数空白与顺序；
- 不承诺整个 `.eik` / `.eikon` 文件字节级 round-trip；其余区域仍走现有 document
  序列化；
- 验收：载入 → 不编辑直接保存 → 截取该对象形式，与原文比较要求字节级相等。

## 5. 解析与显示

- `M-x resolve-foreign-objects`：装包后重新读取每个 `source`，成功就替换；
- `M-x list-foreign-objects`：列出本文档的缺包对象；
- 状态行可显示“N 个缺包对象”；
- 保存不因占位对象被拒绝。

## 6. 边界

- 只处理“包不存在”的限定符号；包存在但符号/版本不对，仍是普通错误。
- 主要处理页面元素/行内对象位置；顶层非页面代码即使落成占位，也会在页面校验阶段
  报错，不保证可运行。
- `#'pkg:sym` 这类函数指示符位置第一版按值占位，后续再补规则。
- 占位机制不执行缺包函数，只把调用变成数据。

## 7. 测试

- fixture 含新旧链接形式，调用内部故意放多行、缩进、行尾/块注释；
- 不装 link 打开 → 占位、页面其余内容正常；
- 不编辑保存 → 截取该对象形式与原文比较，**字节级相等**；
- 装 link 后重开同一文件 → 构造真实 `link-object`；
- 缺 image / math / latex / pdf 也跑同一套用例；
- `.eik` / `.eikon` 页面都覆盖。

新增 `check-foreign-objects`，进 `--full`，不依赖任何具体包。

## 8. 风险

| 风险 | 缓解 |
| --- | --- |
| 区间扫描误改字符串/注释 | 只改完整 token；扫描器专项测试 |
| 嵌套调用区间串位 | 先记原始区间再改写；外层 source 用原文 |
| 吞掉真实错误 | 只处理 package-not-exist / 搬迁构造名；其余照常报 |
| 保存变长/变短 | `literal-form` 原样写；字节级回归 |
