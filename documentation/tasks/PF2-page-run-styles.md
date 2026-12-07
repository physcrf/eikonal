# PF2 · `.eikon` 页面：run 级样式与注解的序列化（design）

> 状态：**completed**（2026-12-08：G1 run `:attributes`、G2 注解段、G3 版本
> 决定全部落地）。来源：DP1.0 的场景 3
> （[DP1-document-path-edit.md](DP1-document-path-edit.md) §7）。
> 不改 [roadmap.md](../roadmap.md)。与 DP1 的分工：DP1 改**路径边界**
> （注解/fragment 接受嵌套），PF2 改**格式**（页面写出/读回这些语义）。

## 0. 问题

`.eikon` 写端把 text-run 写成一个字符串（`document-block-child-elements` /
`text-run-elements`），**run 的 `:attributes` 没有页面表示**；注解按设计只写
「扩展以 `:presentation` 认领」的那部分（合回对象），其余注解是视图状态。实测：

```lisp
;; 块内三段 run，中段 :attributes (:text-style :strong) + 根级 :text-style 注解
(preamble :version 1 :requires ())
(document
(block-page :quote (list "a" "bc" "d") :attributes nil))
;; 读回：三段 attributes 都是 NIL，annotations = 0
```

于是：

1. 任何 `.eikon` 保存都会丢 run 级样式（markdown tree codec 的 run 内粗体、
   `:text-style`、`:ink`）；
2. 「跨 run 注解」在页面上没有表示，DP1.1 之后的内存语义无法落盘（除非把
   presentation 之外也写出来，那是本任务要决定的）；
3. 视图状态注解（语法颜色、诊断）继续不写，这个口径要写進
   `document-model.md`，避免下一步又猜「为什么没保存」。

## 1. 目标与非目标

- G1：text-run 的 `:attributes` 能写进页面并读回（至少 `:text-style` / `:ink` /
  `:presentation` 这几个已知键；未知键按 plist 原样保留）。
- G2：document 注解（`document-annotations`）能写进页面并读回，位置用嵌套 path
  表达（与 DP1.1 的注解边界一致；DP1.1 未落地前只做根级）。
- G3：格式版本仍是 1 或升到 2 有明确决定；旧文件读入行为不静默改语义。
- 非目标：不改 `.md` source 模式（文本即真相）；不改页面四段结构；不引入
  「样式表/主题」层（那是 theme 的事）。

## 2. 候选方案（DP1.1 之后定，留作开工输入）

1. **正文里写构造器**：text-run 从字符串改成 `(text-run "…" :attributes …)`
   （读端 `element-form` 反向）；注解写 `(annotations (annotation …))` 段。
2. **注解段**：新增第五段 `(annotations …)`，正文仍是字符串，靠 path/offset 指回。
   优点：正文可读性不变；缺点：五段格式、版本要升。
3. **只写 attributes、不写注解**：把注解在保存时**烘焙**进 text-run 的
   `:attributes`（要求同 span 的所有 run 一致），注解退化为运行时产物。
   优点：改动小；缺点：presentation/单 span 语义丢失，且 DP1.1 的跨 run 注解
   会被拆散。

DP1.0 倾向方案 1（与 `definitions` 的既有写法一致，正文仍可读），但最终由开工
时的最小场景定。

## 3. 验收

- 一个带 `:attributes` 的 run 写→读，`node-attributes` 逐项相等。
- 一个根级注解写→读，`annotation-start/end/attributes` 逐项相等；文本与节点数不变。
- 页面读→写两次字节相同（沿用 PF1 的幂等口径）。
- 旧页面（只有字符串正文）读入行为不变；未知 attribute 键保留。
- `make test` + eikonal.eikon 套件绿；`check-page-preamble`/`-pagedata`/
  `-definitions` 三条既有探针不回归。

## 4. 风险

- 升版本要迁移语料：先决定「版本 1 里加段」还是「版本 2 + 一次性迁移」
  （migrate 工具在 `tools/`，RF1.5 已把它做成原子写 + 相对路径备份）。
- 注解烘焙方案会让「同一内容两种表示」分叉，不要半做；选定一个就写进
  `document-model.md`。

## 5. 实施记录（2026-12-08）

### G1 run `:attributes`（完成）

- 带属性的 text-run 以**节点本身**写出；`element-form` 写成
  `(eikonal.document:make-text-run "…" :attributes …)`（`make-text-run` 已是
  core 页面操作符）。
- `%text-run-elements` 的快路径与注解切片都保留属性（切片用同属性的新 run）；
  `document-block-child-elements` 在块内同样保留。
- `collect-page-providers` 会走 text-run 的属性值，属性值需要的 provider 仍进导言。
- 读端：`document-node-from-page-element` 把 text-run/line-break 节点当自身；
  GUI 的 `insert-document-object` 增加 text-run 方法，`insert-document` 接受节点。
- 探针 `dev/checks/check-page-run-attributes.lisp`（**7/0**）：根级属性（含未知键）
  往返、邻居仍是字符串、二次写字节相同、块内属性保留、无属性旧页面行为不变。
- `make test` TEST-OK；四条页面探针 16/0、15/0、27/0、9/0；eikonal.eikon 套件全过；
  `EIKONAL_RUN=0 ./run.sh` BUILD-OK。

### G2 注解段 + G3 版本决定（完成）

- **格式**：新增可选第五段 `(annotations …)`，每条注解一个数据 plist：
  `(:start (:path #(1) :offset 0) :end (:path #(1) :offset 2) :attributes …)`。
  位置用嵌套 path（DP1.1 的形状直接可用）。
- **版本仍是 1**：只有存在注解时才写段；没有注解的页面与四段格式**字节相同**，
  旧文件读入行为不变，因此不需要迁移工具，也不静默改语义。这是 G3 的决定。
- **写端** `eikonal.page:write-page-annotations` 只写页面数据；**读端**
  `read-page-annotations` 不 eval 任何形式（注解是数据，不是代码）。
- `document-from-page` 把页面注解装回 simple-document；`eikonal.eikon` 的
  writer/reader 已接线（页面 ↔ tree document）。
- 探针：
  - core `dev/checks/check-page-annotations.lisp`（**6/0**）：根级字段/属性往返、
    二次写字节相同、空页面不写段、旧页面读回不变、块内嵌套 path 注解；
  - eikonal.eikon `tests/check-eikon-annotations.lisp`（**4/0**）：真实 `.eikon`
    存盘→`eikon-document-load` 往返（含未知属性键）。

G1 探针 7/0；`make test` TEST-OK；页面四条探针 16/0、15/0、27/0、9/0；
eikonal.eikon `make test` 全部通过。
