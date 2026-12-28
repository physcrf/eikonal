# IO1 行内对象内部端点的裁剪协议

> 状态：`completed`（待效果确认）（2026-12-28 立案并实现；作者 2026-12-28 已确认统一
> 方向：对象侧只做 `INLINE-OBJECT-SLICE`，`INLINE-OBJECT-COPY-OBJECT` 保留外部契约并
> 沦为适配器。实现与验证见 §11；真实窗口手试待作者确认）。
>
> 来源：[2026-12-28 光标跳转、跨块/边界编辑删除失败](bugs/2026-12-28-caret-edit-range.md)
> 的剩余项：selection 端点带 `DOCUMENT-POSITION-INTERNAL` 时，范围计划仍明确报错。
> 范围：显式 internal 坐标的 inline-object 裁剪、跨容器删除/替换的范围计划接入、
> 现有 copy 协议的兼容适配；覆盖字符选区与复合子式选区。审查发现同一容器、同一
> 顶层块跨子容器也有同样入口，已纳入（§9.6 / §11）。
> 不做：同一 inline object 内部起止的闭合范围替换（另议 `INLINE-OBJECT-SPLICE` 或公式
> 编辑器路径）；不改页面方言/排版/公式整体键盘模型；不重写 `INLINE-OBJECT-COPY-OBJECT`
> 的公共签名与 kill-ring 回退语义；不顺手修本案无关的旧测试失败。
> 相关：[document-model](../document-model.md)、[caret](../caret.md)、
> [document-session-range.lisp](../../code/base/document-session-range.lisp)、
> [document-session-tree.lisp](../../code/base/document-session-tree.lisp)、
> [document-inline-slice.lisp](../../code/document/document-inline-slice.lisp)、
> [document-session-inline-slice.lisp](../../code/base/document-session-inline-slice.lisp)、
> [protocol-inline-object-slice.lisp](../../code/document/protocol-inline-object-slice.lisp)、
> [formula-slice.lisp](../../code/math/formula-slice.lisp)、
> [inline-object-copy.lisp](../../code/gui/clim-esa/base/inline-object-copy.lisp)、
> [formula-nodes.lisp](../../code/math/formula-nodes.lisp)、
> [structure.lisp](../../code/math/structure.lisp)、
> [check-cross-block-delete.lisp](../../dev/probes/check-cross-block-delete.lisp)、
> [check-cross-block-replace.lisp](../../dev/probes/check-cross-block-replace.lisp)、
> [check-inline-object-internal-range.lisp](../../dev/probes/check-inline-object-internal-range.lisp)、
> [check-formula-nodes.lisp](../../code/math/tests/check-formula-nodes.lisp)。
>
> 审查（2026-12-28）：发现的缺口（§1.4、§4.1、§6、§9.6–9.8）已在 §11 实现修复；
> 同对象闭合范围仍 fail-closed。

## 0. 一句话

把“对象在某个 internal 坐标处被切开后还剩什么”变成 document 层唯一的对象协议：
`INLINE-OBJECT-SLICE` 返回结构化 inline-object 片段（可选纯文本表示）并显式 signal
不支持的坐标；范围计划先预检，再在事务内收口端点存活片段，中间范围交给现有
跨块/块内计划（原“拼替换列表”方案与现有单点插入不兼容，见 §4.1）。copy 只做兼容
适配，不再单独实现一套裁剪算法。

## 1. 现状与证据

### 1.1 范围计划仍拒绝 internal 端点

- `%TREE-DOCUMENT-DELETE-ACROSS-CONTAINERS` 开头直接检查两端
  `DOCUMENT-POSITION-INTERNAL`，命中就 signal“跨块删除不支持端点落在行内对象内部”。
- 跨块 `:REPLACE-TEXT` 已经复用删除范围计划，因此继承同一个限制；`%TREE-BLOCK-EDIT`
  是同一顶层块内跨子容器的旧回落，不能拿来兜跨块范围。
- 这不是“再放宽一个位置检查”能解决的：对象的内部坐标只有对象自己能解释，删除后保留
  的前缀/后缀必须由对象重新构造；文档层不能猜公式树或直接把整对象删掉。

### 1.2 现有 copy 协议不能直接充当编辑协议

- `INLINE-OBJECT-COPY-OBJECT` 在 `eikonal.editor.base` 定义，经 editor API 暴露；它的
  契约是“放到 kill ring 的值”，`NIL` 表示回退到整节点复制。
- 公式的 copy 方法在 [structure.lisp](../../code/math/structure.lisp)，显式 internal
  坐标时调用 [formula-nodes.lisp](../../code/math/formula-nodes.lisp) 的
  `FORMULA-COPY-VALUE-FOR-INTERNAL`；后者目前只支持**单个 text leaf 的字符范围**，
  返回字符串，复合路径返回 `NIL`。
- 没给 internal 坐标时，公式 copy 会读当前 formula edit state/当前选区。删除范围计划
  必须只依赖对象和坐标，不能读当前焦点。
- 因而不是不能统一，而是不能把删除需要的“结构化存活片段 + 显式不支持”塞进 copy
  现有的“字符串/对象/NIL 回退”返回契约里；copy 应成为新协议的客户端适配器。

### 1.3 已有可复用构件

- 范围的跨块、块内 LCA、表格边界、首尾残余逐层收口、标题升级、注解重映射、撤销合并
  已经由前序工作收口，见 bug ledger。
- `FORMULA-INTERNAL-COORDINATE` / `FORMULA-INTERNAL-DECODE` 已定义公式内部坐标编码；
  公式编辑器已有删格、空槽、删子树规则；这些规则应作为公式 slice 的语义来源，不能在
  文档层再写一套。
- document 节点是 `inline-object` 节点包着对象值，节点带 attributes；范围计划已经有
  节点替换、注解映射和事务路径。

### 1.4 审查发现（2026-12-28；§11 已修复）：跨块之外没有 fail-closed

用一次性离屏 tree session 复现（临时探针，未入树）；公式为
`(EIKONAL.MATH:MAKE-MATH-FORMULA (EIKONAL.MATH:TEXT "abcd"))`。复跑
`check-cross-block-delete` 25/0、`check-cross-block-replace` 5/0，§1.1 的跨块入口本身
正常。

| 场景 | 复现 | 当前结果 |
| :--- | :--- | :--- |
| 同容器，起点 internal | 段落 `("alpha " formula("abcd") " omega")`；`#(0 1):0 / internal #(0 2)` → `#(0 2):2`，`:DELETE-TEXT` | 成功；段落孩子变成 `(:TEXT :TEXT)`，公式整对象消失；应保留 `formula("ab")`。 |
| 同容器，两端都在公式内部 | 同上段落；`#(0 1) / internal #(0 2)` → `#(0 1) / internal #(0 3)`，`:DELETE-TEXT` | 成功且无报错；公式对象 `EQ` 原对象，整个操作静默无效果。 |
| 同容器，两端在不同公式内部 | 段落 `x formula("abcd") "mid" formula("efgh") y`；两公式内部 `#(0 2)` 之间删除 | 成功；起点公式和 `"mid"` 整个消失，终点公式完整保留（两端都没有按 offset 裁剪）。 |
| 同块跨子容器，起点 internal | list-item `("one " formula("abcd") paragraph("tail"))`；公式内部 `#(0 2)` → 内嵌段 `:2` | 成功；公式整对象消失，内嵌段仍为完整的 `"tail"`。 |
| 跨块 / 跨块 replace | 公式内部到下一块 | 明确报“跨块删除不支持端点落在行内对象内部”，即 §1.1 现有行为。 |

这些路径没有经过 `%TREE-DOCUMENT-DELETE-ACROSS-CONTAINERS` 的 guard：
`%TREE-DELETE-CROSS-CONTAINER-IN-BLOCK`、文档同容器删除和 `%TREE-BLOCK-EDIT` 会把
internal 坐标当成节点边界或无变化。只修 §1.1 会留下静默改错；同一个用户选区路径在
同容器内也会删掉整对象，必须由文档层/树入口统一预检，未支持的路径至少 fail-closed。

## 2. 目标、非目标与约束

### 2.1 目标

- document 层新增唯一的对象侧显式坐标裁剪协议 `INLINE-OBJECT-SLICE`：
  字符范围、复合子式范围、开边前缀/后缀都由对象自己解释。
- 跨块删除/替换遇到 internal 端点时，在修改任何内容前预检两端裁剪；不支持就明确
  signal，文档不变。
- 文档层把存活片段包装成新的 `inline-object` 节点（保留原节点 attributes），再用
  现有范围计划和事务；注解/撤销/光标由同一事务处理。
- `INLINE-OBJECT-COPY-OBJECT` 保持外部契约和旧行为；显式 internal 坐标的路径改走
  `INLINE-OBJECT-SLICE`，不再维护第二套裁剪算法。
- 不含 internal 端点的同一顶层块内、跨子容器和非跨块路径保持现有行为；这些路径上
  的 internal 端点是否纳入见 §9.6（当前会静默改错，不能按原样保留）。表格/代码块
  不被本协议改写。

### 2.2 非目标

- 不实现同一 inline object 内部起止的闭合范围删除/替换；那需要把前缀和后缀合回一个
  合法对象，另设 `INLINE-OBJECT-SPLICE` 或交给公式编辑器；但未支持的路径必须
  fail-closed（见 §6）。
- 不改 `INLINE-OBJECT-COPY-OBJECT` 的公共签名、返回类型和 NIL 整节点回退语义。
- 不改页面往返、TeX 排版、公式整体键盘操作、图片/链接渲染。
- 不把所有无 internal 坐标的 copy 立刻迁移到 slice；公式当前选区的 copy 仍是
  view-dependent 适配逻辑，后续可再拆。
- 不增加 `eikonal.api` 稳定面导出；新协议放在 document 层，math 直接引用
  `eikonal.document`。

### 2.3 约束

- 对象方法必须纯、确定、无副作用：只看 `object` + `start-internal` + `end-internal`，
  不读当前 view-state、当前公式编辑态、当前 pane。
- “不支持”必须是显式 condition，不能返回原对象、整节点或空列表冒充；空列表只表示
  请求范围确实没有内容。
- 范围计划在改动文档前完成两端预检；一次编辑仍是一个事务、一次撤销。
- 候选对象值必须是新值，不能是原节点里的同一个对象引用；逻辑 identity 是否保留由
  对象定义。

## 3. 统一协议：`INLINE-OBJECT-SLICE`

### 3.1 归属

- 定义在 `eikonal.document`，泛型 dispatch 在**对象值**上（不是 `inline-object` 节点）；
  document 层负责把返回值包成节点并复制原节点 attributes。
- 建议新文件 `code/document/protocol-inline-object-slice.lisp`，加载在
  `protocol-nodes` 之后；条件、泛型、默认方法从 `eikonal.document` 导出。
- 不放进 `eikonal.editor.base`：范围计划在 base 层，headless 调用不能反向依赖 GUI；
  `INLINE-OBJECT-COPY-OBJECT` 留在 editor 层做兼容适配。

### 3.2 接口草案

```lisp
(define-condition inline-object-slice-unsupported (document-error)
  ((object :initarg :object :reader inline-object-slice-unsupported-object)
   (start  :initarg :start  :reader inline-object-slice-unsupported-start)
   (end    :initarg :end    :reader inline-object-slice-unsupported-end)
   (reason :initarg :reason :reader inline-object-slice-unsupported-reason)))

(defgeneric inline-object-slice (object start-internal end-internal)
  (:documentation
   "返回 OBJECT 在内部区间 [START-INTERNAL, END-INTERNAL) 内的内容。

   返回 (values OBJECTS TEXT)：
   - OBJECTS：结构化 inline-object 值列表，供文档保留/替换使用；
   - TEXT：可选的纯文本表示，供 copy 使用；不参与文档保留。

   START-INTERNAL/END-INTERNAL 为 NIL 表示对象首/尾。
   对象的内部坐标由 object 自己解释；默认方法 signal
   INLINE-OBJECT-SLICE-UNSUPPORTED，不能在文档层猜。"))
```

`OBJECTS` 是文档真相；`TEXT` 只是 copy 的可选文本表示。开边调用示例：

- 起点对象 A 要保留 `start` 之前的前缀：
  `(inline-object-slice A nil start-internal)` → `OBJECTS` 是前缀。
- 终点对象 B 要保留 `end` 之后的后缀：
  `(inline-object-slice B end-internal nil)` → `OBJECTS` 是后缀。
- copy 一个闭合内部区间：`(inline-object-slice object start end)`；字符 copy 优先用
  `TEXT`，复合选区用 `OBJECTS`。

### 3.3 失败与预检

- 非空范围、对象给不出任何结构化或文本表示时，必须 signal
  `INLINE-OBJECT-SLICE-UNSUPPORTED`；空结果只用于“范围确实无内容”。
- 文档保留路径要求 `OBJECTS` 非空或显式“空对象”由对象自己返回；只有 `TEXT` 的结果
  只能用于 copy，范围计划若需要保留取不到 `OBJECTS` 就按 unsupported 处理。
- 范围计划必须成对预检：起点/终点各自的 slice 成功后才能进入任何 trim/delete；
  失败时不能留下半删除文档。
- copy 是唯一允许“unsupported → 回退整节点”的客户端；编辑客户端不 catch、不降级。

### 3.4 copy 适配器

- `INLINE-OBJECT-COPY-OBJECT` 的显式 internal 路径改成调用 slice：
  字符范围有 `TEXT` 用字符串；复合范围用 `OBJECTS`（多于一个片段时的落点见 §9.7）；
  unsupported 保持和现在一样回退整节点。
- 没有 internal 坐标时仍保留当前选区逻辑（公式读当前 formula edit state）；这是
  view/copy 特有逻辑，不是第二套坐标裁剪，建议后续再拆到 editor 适配层。
- 这样对象实现者只维护一套“对象被切后剩下什么”的算法，copy 只负责格式化。

## 4. 范围计划接入

### 4.1 建议算法

1. 在 `%TREE-DOCUMENT-DELETE-ACROSS-CONTAINERS`（及复用它的 replace 路径）开头定位
   带 internal 的端点；找到对应 `inline-object` 节点及对象值。
2. 预检：起点调用 `(slice A nil start-internal)`；终点调用
   `(slice B end-internal nil)`。两端都成功后再动文档。
3. 把范围扩到 A/B 的节点边界：起点改为 A 的节点起点，终点改为 B 的节点终点；只有
   一端 internal 就只扩这一端。
4. 构造替换列表：`A 的存活 OBJECTS + 用户替换节点 + B 的存活 OBJECTS`。
   A 或 B 空列表就直接从替换列表里消失；用户替换节点只有原操作允许的节点通过原有
   session 验证，slice 片段由内部路径插入。
5. 交给现有范围计划处理中间的 trim/merge/LCA/表格/标题逻辑；不要在 `%TREE-BLOCK-EDIT`
   里另开 internal 分支。

> 审查注记（2026-12-28）：第 3–4 步按字面无法用现有计划实现。
> `%TREE-DOCUMENT-REPLACE` 是 `%TREE-DOCUMENT-DELETE` 后在删除点单点插入，删除计划
> 只接收 range、不接受 replacement list；把所有片段塞进一个列表，在标题/段落这类
> 不合并的两端会把本应留在后块的后缀搬进前块。
>
> 建议改为：预检成功后，在**同一事务**内先把起点的前缀片段、终点的后缀片段写回端点
> 节点（空片段则删掉该节点），再把范围收成“前缀片段之后 .. 后缀片段之前”，最后走现有
> plan；用户替换文字仍在 plan 返回的位置插入。这样后缀留在原块，合并顺序仍交给现有
> plan；需要一并明确事务、节点验证先于写入、注解映射和空片段后的位置归一化。
>
> 这一步也必须覆盖 §1.4 的同容器和同块跨子容器入口，不能只放在
> `%TREE-DOCUMENT-DELETE-ACROSS-CONTAINERS` 里。
>
> 2026-12-28 已按“先 staging 端点片段，再走现有 plan”实现，见 §11。

### 4.2 语义与边界

- 范围在跨块场景下不可能让两端都落在同一个 inline object 内：inline object 是连续的，
  两端都在它内部就不是跨块。故本切片只支持“同一对象之外的 open-side 裁剪”；同一对象
  内部两端的情况保持公式编辑器处理，或在 §6 单独做 splice。
- 只有一端 internal 时，另一端仍是原位置；只在事务内收口 internal 那一端的端点节点。
- 端点片段收口后，后续节点/块的索引变化必须重新计算范围端点；不能拿原 internal
  位置继续操作。
- 替换节点是 inline-object 片段时由 document 层包装节点；原节点 attributes 复制到
  每个 fragment。注解仍由 document 范围替换映射；带 internal 坐标的注解端点如何
  重映射尚未定义（见 §9.8）。

### 4.3 光标

- 删除：光标停在用户删除的起点，即存活前缀之后；若首尾块合并，这个位置就是前缀和
  后缀的拼接处，否则留在前块内、不能跳到后块。
- 替换：光标停在用户替换节点之后、存活后缀之前；不能因为插入了 suffix 就把光标推到
  suffix 后面。
- 该光标由范围计划显式返回，不能依赖 `%TREE-DOCUMENT-INSERT` 的“插入末尾”返回值。

## 5. Formula 层的字符/复合子式

### 5.1 字符选区

- internal 解码为公式路径 + text leaf 字符 offset。
- 前缀/后缀 slice 保留同一 formula 结构，只截断对应 leaf；保留 scale、style、ink、
  mnsymbol 等元数据。
- 如果截断后 leaf 为空、而公式编辑器语义需要 EMPTY 槽或删格，则复用编辑器的
  clear/delete 规则构造合法 formula；构造不出合法对象就 signal unsupported。
- copy 的字符文本由 `TEXT` 返回；结构化 `OBJECTS` 仍需构造，供文档保留使用。

### 5.2 复合子式选区

- internal 解码为复合 path（cell/subtree）。
- 保留前缀/后缀时按公式编辑器已有的“固定元数槽填 EMPTY、变元序列删子式”规则重建
  公式；不要从原始树上直接拼半截。
- 可能产出多个 inline-object 片段时按协议返回列表；公式通常应返回一个重构后的
  formula，除非语义上确实可分片。
- 无法构成合法 formula 的边界（例如切掉算符必要结构）signal
  `INLINE-OBJECT-SLICE-UNSUPPORTED`，不返回坏对象、不删除整公式代替。

### 5.3 标签、编号与 identity

- 空内容时由公式自己决定：返回空 formula 对象（保留 label/equation number/编辑态），
  还是返回空列表删除对象。文档层不能替它决定。
- 切片结果必须是新对象；是否保留逻辑 identity 需与公式 commit/edit-state 语义一致，
  开工前确认（见 §9）。

## 6. 同一 inline object 内部起止的范围（不在本切片）

- 该范围不跨块；应交给公式编辑器/现有路径。审查时文档范围路径曾静默无操作/删整
  对象（§1.4）；§11 已加入写入前预检，同对象闭合 internal 范围现在 signal
  `INLINE-OBJECT-SLICE-UNSUPPORTED`。后续支持仍另开 `SPLICE` 切片，不维持静默行为。
- 若后续要让文档层也支持，新增：

```lisp
(defgeneric inline-object-splice
    (object start-internal end-internal replacement-values)
  (:documentation
   "删除内部区间并插入替换值后，返回整个对象的替换值列表。"))
```

- `SPLICE` 必须返回整个对象的新值，不能把前缀和后缀拆成两个节点；公式可用自己的
  表达式构造器实现，其他对象默认 signal unsupported。

## 7. 实施切片

建议一次只做一个切片；每个切片都要单独回写结果到本页 §8/§9（具体数字与命令）。

1. **IO1.1 document 协议**：条件 + `INLINE-OBJECT-SLICE` + 默认 unsupported +
   fake-object 单测；不改范围计划，先固定返回/失败语义。
2. **IO1.2 formula 字符 slice**：text leaf 前缀/后缀 + 字符 copy 的 TEXT；用现有
   copy 测试/公式结构测试验证旧行为不变。
3. **IO1.3 formula 复合子式 slice**：cell/subtree 前缀/后缀、EMPTY/删格规则、不可
   表示条件；补复合选区测试。
4. **IO1.4 copy 适配器**：显式 internal 的 `INLINE-OBJECT-COPY-OBJECT` 路径改走
   slice，保留 NIL 回退；无 internal 的当前选区路径先不动。多片段 `OBJECTS` 如何落回
   单对象 copy 契约见 §9.7。
5. **IO1.5 范围计划**：预检 + 端点片段的收口（实现方式按 §4.1 审查建议定）；
   覆盖跨块、同块跨子容器、同容器的 internal 端点，或按 §9.6 对所有未支持入口先
   fail-closed；只有一端 internal 的情况也要覆盖。
6. **IO1.6 回归/文档**：新探针 + annotation/undo/caret/attributes 检查；更新
   document-model/caret/bug ledger 和本任务页记录。若实施中发现 `SPLICE` 必须一起
   做才能保持现有混合选区能力，再单独开切片，不偷偷扩大 IO1。

## 8. 验证矩阵

### 8.1 纯层/模型

- fake sliceable object：open-side 前缀/后缀、闭合字符/复合范围、越界/失效坐标、
  空内容、unsupported 与空结果区分。
- 公式：字符 leaf、复合子式、固定元数/变元序列、metadata/identity、unsupported
  坐标；旧 `check-formula-nodes` 的字符 copy 行为保持不变。
- 范围计划/all entryways：跨块、同块跨子容器、同容器 delete/replace 的 start-only、
  end-only、both internal（A/B 不同对象）；注解映射、一次撤销、光标在 prefix/suffix
  拼接处或 replacement 之后、原节点 attributes 保留；unsupported 预检后文档
  revision/内容都不变。
- 全路径 fail-closed：同容器、同块跨子容器、同对象闭合范围的 internal 端点不能被
  静默当成节点边界；当前 §1.4 的行为是反例。未支持时内容、光标和注解都不变。
- 既有非 internal 路径不得变化：跨块删除、同类段落合并、表格/LCA、same-container
  run 编辑。

### 8.2 GUI/探针

- 扩展现有 [check-cross-block-delete.lisp](../../dev/probes/check-cross-block-delete.lisp)
  与 [check-cross-block-replace.lisp](../../dev/probes/check-cross-block-replace.lisp)；
  或新增 `check-inline-object-internal-range.lisp`，复用离屏 frame 的 selection/caret
  几何。
- copy 的字符/复合选区仍按旧行为输出；范围计划插入的 inline fragment 在混合选区里
  命中/绘制/光标正确。
- 真实窗口手试：从公式内部开始选择，拖到公式外/下一块，Backspace/Delete/替换，确认
  没有跳光标或整公式消失。

## 9. 原开工前待确认（已由 §11 决定）

2026-12-28 实施决定：返回 `(values OBJECTS TEXT)`；范围只支持 open-side，同对象
闭合范围 fail-closed；保留路径要求 `OBJECTS`，只有 `TEXT` 视为 unsupported；
open-side 没有选中内容时返回空 `OBJECTS`，文档收口时删对象；公式保留 label/编号，
逻辑 identity 用新值；无 internal 的 copy 仍读当前 view state；同容器、同块跨子容器
已纳入；公式 slice 当前至多一个片段，多片段 copy 仍按 NIL 回退。普通文档注解的
end-boundary 映射已修复并覆盖；本轮未发现带 internal 坐标的注解调用，若未来出现，
对象坐标重映射另开切片。

以下保留原问题清单：

1. 返回形状采用 `(values OBJECTS TEXT)`，还是用一个 `INLINE-OBJECT-SLICE` result
   struct；本页按多值写，结构体也兼容。
2. 文档计划是否需要跨块只支持“open side”，同一对象闭合范围留给公式编辑器/以后
   `SPLICE`；本页建议是。
3. 字符 slice 的结构化 fragment 是否要求总能构造；不能时是 signal unsupported
   （本页建议）还是只提供 TEXT 给 copy。若只提供 TEXT，范围计划必须把它当
   unsupported，不能让文档保留悄悄退化成删整对象。
4. 空公式保留对象还是删除；以及切片是否保留逻辑 formula identity。建议保留
   label/编号的公式对象，identity 按公式编辑器现有替换/commit 规则与本对象策略
   明确写进方法文档。
5. copy 的无 internal 当前选区路径是否在 IO1 内一起迁移；本页建议本切片只迁移显式
   internal 路径，避免把 view-dependent 行为和文档协议混在一起。
6. 是否把同容器、同块跨子容器的 internal 端点纳入 IO1。审查实证它们目前会静默改错
   （§1.4）；建议要么纳入同一预检与切片，要么在任何写入前对所有未支持入口
   fail-closed，不能只修跨块入口。
7. 多片段 `OBJECTS` 的 copy 落点。当前 `INLINE-OBJECT-COPY-OBJECT` 的契约是返回
   字符串、单个新对象或 NIL；§2.2 又要求不改返回类型，但 §3.4 说复合范围直接“用
   OBJECTS”。多于一个片段时是 copy 视为 unsupported 回退整节点，还是改契约返回
   fragment，需要作者定。
8. 若注解端点可以带 internal 坐标，保留前缀/后缀时需要对象给出坐标重映射；当前
   document 的 range/annotation mapper 原样保留 internal。否则应明确禁止并由预检
   报错，不能让注解指向已不存在的内部位置。

## 10. 与 bug ledger 的关系

[2026-12-28 光标跳转、跨块/边界编辑删除失败](bugs/2026-12-28-caret-edit-range.md)
记录了前序 range plan、LCA、表格、题注前缀、跨块替换和 math caret 入口的修复；本页只
承接其中“端点落在行内对象内部”的剩余项。§11 已回写命令、数字和探针结果；bug
ledger 的未做项已更新为链接本页/保留真实窗口手试。

## 11. 实现与验证（2026-12-28）

### 11.1 实现

- `protocol-inline-object-slice.lisp`：`INLINE-OBJECT-SLICE`、unsupported condition、
  默认方法与 `(values OBJECTS TEXT)` 契约。
- `document-inline-slice.lisp`：document 层唯一的内部端点 resolver。预检两端、同一
  事务内写入前缀/后缀 wrapper、同对象闭合范围 fail-closed；`document-delete` /
  `-replace` 对同容器范围自动走它，tree 跨容器入口复用同一 resolver。
- `formula-slice.lisp`：公式字符 leaf 与复合子式的 open-side/closed 切片、结构保持、
  固定槽/变长格规则、TEXT 计算、公式 copy 适配；未构造出合法对象或坐标无效时
  signal unsupported。保留 label/编号，新逻辑 identity。
- `document-session-inline-slice.lisp` + `document-session-tree.lisp`：tree 删除/替换
  在路由前统一预检/收口；staging 后若起点落在后续块节点，归一化到块内第一缝隙，
  再把剩余范围交给原范围计划。
- `simple-document-edit.lisp`：同容器 range 的 staging 事务、节点替换边界注解映射
  修正；`nested-edit.lisp` 加了 end-boundary 位置移动回归。
- `structure.lisp` / `formula-nodes.lisp`：copy 适配、纯节点删除计划/文本 cell 路径
  helper；旧的显式 internal 字符 copy 实现删除，统一调用 slice。

### 11.2 验证

- 新探针 `check-inline-object-internal-range`：22/0；覆盖 fake object、公式越界
  unsupported、同容器/同块跨子容器/跨块 delete+replace、两端 internal、单端
  internal、同对象 fail-closed、attributes/label/identity、annotation、一次撤销、
  copy 字符/复合选区、document 层直接删除。
- `check-cross-block-delete` 25/0；`check-cross-block-replace` 5/0。
- `check-formula-nodes` 6 段（11/17/24/36/40/46）均失败 0。
- `make test` 388/0；`make smoke` 25/0；`make test-fast` 的 document 515/0、
  typesetting 6465/0、focus 539/0；`make doc-refs` 失败 0。
- 未做真实窗口（L3）按键手试，等待作者确认。
