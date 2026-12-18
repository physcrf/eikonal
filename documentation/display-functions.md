# 展示纯函数运行时（DE2.1）

> 状态：current（DE2.1 运行时）；最后核对：2026-12-19。设计与后续切片见
> [DE2 任务页](tasks/DE2-preamble-display-functions.md)。

`eikonal.display` 提供一个封闭、确定性的解释器，用于将来的导言 `:functions` / 展示槽。
它不执行 Common Lisp：没有 `eval`、`read`、文件/网络、流、编辑器状态或动态变量；文档
代码只能调用本系统白名单里的内建操作、注册的系统纯 helper、文档局部 helper lambda 和
用户自己的 lambda。

## 1. 入口

```lisp
(ql:quickload "eikonal.display")

(display-eval form &key environment budget)
(display-call function arguments &key environment budget)
(display-format control &rest arguments)
```

- `display-eval` 在全新执行预算下求值一个源码形式。
- `display-call` 调用一个纯函数值（或可解析的 helper 名字），参数是已求值的正规列表。
- `make-display-environment :helpers '((name (lambda ...)) ...)` 创建文档局部环境；helper
  名字按符号名/字符串名大小写不敏感比较，不能覆盖内建、特殊形式、`t`/`nil`/`otherwise`
  或已登记的系统 helper。helper 之间可以相互调用和递归，环境之外不可见。
- `register-display-helper` / `find-display-helper` / `unregister-display-helper` 管理宿主
  提供的系统纯 helper。系统 helper 是受信 Lisp 函数，必须保持纯；文档代码不能通过它们
  获得未登记的 Lisp 函数或可变状态。
- `display-budget` 与 `make-display-budget` 设置单次求值的步数、递归深度、字符串长度和
  节点预算上限（节点预算的构造器消费在 DE2.2 接入）。

## 2. 值

数字、字符串、字符、符号/关键字、布尔（`t`/`nil`）、正规且无环的列表，以及函数值
（内建、系统 helper、局部 helper lambda、用户 lambda）。`display-pure-value-p` 判断的是
纯数据值，不把函数值算进去；函数值只能作为可调用值使用，不能传给 `format`。

## 3. 语法

特殊形式：`lambda`、`let`、`let*`、`if`、`cond`、`case`、`and`、`or`、`progn`、
`quote`、`function`。`lambda` 参数表支持必选、`&optional`（可带默认式）与 `&rest`；
不支持 `&key`/`&aux` 或解构。函数位置只能是符号（变量、内建或已登记 helper）、
`lambda` 形式或 `function` 形式；用户 lambda 可以闭包捕获词法变量。

内建操作：

- 控制/类型：`null`、`stringp`、`numberp`、`integerp`、`listp`、`equal`、`eql`、
  `not`、`funcall`、`apply`；
- 算术/比较：`+`、`-`、`*`、`/`、`floor`、`mod`、`=`、`<`、`>`、`<=`、`>=`；
- 字符串：`concatenate`（仅 `'string`）、`subseq`、`string-length`、`string-upcase`、
  `string-downcase`、`string-trim`；
- 列表：`list`、`cons`（cdr 必须是正规列表）、`first`、`rest`、`nth`、`length`、
  `append`、`reverse`、`mapcar`、`remove-if`、`find-if`、`every`、`some`、`reduce`；
- 上下文与格式：`getf`（正规 plist）、`format`。

`mapcar`/`remove-if`/`find-if`/`every`/`some`/`reduce` 只通过解释器调用传入的函数值，
因此递归深度和步数仍受预算约束。`eval`、`setf`、`car`、`random` 等未登记名字都是明确的
未知函数错误，不会按 Common Lisp 名字解析。

## 4. 受限 `format` 白名单

控制串在**每次调用**（包括运行期拼出的控制串）都重新校验；参数必须是纯数据值。允许的
指令只有：

- `~A`、`~D`、`~B`、`~O`、`~X`、`~F`；
- `~@R`（罗马数字，必须带 `@`）；
- `~%`（换行）、`~~`（字面 `~`）。

允许的参数：`A/D/B/O/X/F` 最多一个非负整数宽度参数（如 `~10a`、`~4d`）。不允许逗号/
字符参数、`v`/`#` 参数、`/.../`、`?`、`{`、`:` 修饰、`@` 修饰（`~@r` 除外）或
destination/stream。宿主在通过白名单校验且所有参数为纯数据后，用受限指令输出字符串；
非法指令或参数报告 `display-format-error`。

## 5. 槽描述注册

`register-display-slot` 的槽描述包含：

- 稳定符号名与 owner；
- 契约版本；
- 上下文 schema：`display-slot-field` 列表（字段名、类型、输入修订）；
- 输出类型：`:string`、`:inline`、`:blocks`、`:boolean`、`:number`；
- 默认实现（保存源码形式，不在此求值）；
- `input-revisions` 与 `cache-dependencies` 列表。

同名槽不能覆盖；字段/输出/版本非法会在登记时报错。`find-display-slot`、
`list-display-slots`、`unregister-display-slot` 用于查找和测试清理。DE2.1 只提供注册
与描述协议；style 默认槽、页面 `:functions`/`:helpers` 读取保存、上下文快照与缓存接入
在 DE2.3/DE2.5 完成。

## 6. 当前边界

- 尚未实现文档值构造器、`:string`/`:inline`/`:blocks` 输出校验（DE2.2）。
- 尚未把 `:functions`/`:helpers` 作为页面导言字段读写，也尚未接入 style 默认槽、
  标题三槽或实际排版消费者（DE2.3 起）。
- 节点数预算字段已保留，但在 DE2.2 构造器出现前不产生构造节点。
- 检查见 `code/display/tests/check-display.lisp`；当前实现记录与验证数见
  [DE2 任务页](tasks/DE2-preamble-display-functions.md)。
