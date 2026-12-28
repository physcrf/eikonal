# ME3 数学输入的光标单值与叶内编辑地址

> 状态：`in-progress`（2026-12-28 开工；ME3.3 已落地部分结构/删除修复，ME3.1/3.2 与剩余条继续）。
> 来源：作者 2026-12-28 在 `derivations.eikon` 上实测数学模式输入，一次会话里连报 13 个
> 现象（bug ticket，见 §1）；随后要求"检查一下代码设计，我感觉设计上有问题"。审查结论是
> 这些不是 13 个独立 bug，而是 3 个设计根因的投影。
> 范围：`eikonal.math` 公式编辑的**光标值**（位置/几何/存活判定）与**编辑地址**
> （叶内偏移 vs 焦点格），以及两者派生的键入、删除、undo、重绘判定。
> 不做：改 `.eikon` 页面格式；改 TeX 排版算法/字体映射（粗体数学字母那条另属 MF 口径）；
> 重做键盘操作表；改 document 层事务与 inline-object slice 协议（IO1 已收口）。
> 相关：[math-mode.md](../math-mode.md)、[ME2 原子/子环境边界](ME2-math-atom-container-boundary.md)、
> [input-engine.lisp](../../code/math/input-engine.lisp)、[typed-input.lisp](../../code/math/typed-input.lisp)、
> [formula.lisp](../../code/math/formula.lisp)、[input-mode.lisp](../../code/math/input-mode.lisp)。

## 0. 一句话

数学编辑现在有**两套互不相同的"光标"和"编辑地址"**：一套是 `path+offset` 加四个旁路标志
（gap / gap-side / at-start-p / typing*），一套是"当前焦点格 + 邻居启发式"。光标几何又从
被聚焦格的 TeX 盒派生并逐符号打补丁。方案是收口成：**光标 = 一个值 `(叶 path, offset)`，
几何 = 公式级统一行高盒，键入/删除按叶内偏移切分叶，只有结构命令才用邻居启发式。**

## 1. 工单（bug ticket）与根因分组

### 1.1 组 A：光标不是单值（5 份状态要手工同步）

| ticket | 现象 | 落点 |
| :--- | :--- | :--- |
| 20261228-205809-7953 | 按右键光标先到 S 右边，再按一次跳回，第三次才继续右移 | 边界两侧各有一处"合法光标位" |
| 20261228-210509-1712 | C-e 后光标已到行末，画面不变（未重绘/未滚到光标） | 位置变了但没有失效/跟随触发 |
| 20261228-210219-7063 | 数学模式 undo 后光标跳到很远的位置 | undo 恢复的是另一套位置 |
| 20261228-205726-8712 | 光标在 `=` 两侧时高度变矮 | 几何从被聚焦格的盒派生 |
| 20261228-205526-0896 | 数学模式下最右侧仍多显示一根光标（双光标） | document caret 与 math 结构 caret 两套绘制 |

### 1.2 组 B：编辑地址是"焦点格"而不是"叶内偏移"

| ticket | 现象 | 落点 |
| :--- | :--- | :--- |
| 20261228-205618-9060 | 数学模式内输入字符覆盖后面的字符而不是插入 | 替换整叶而非按 offset 切分 |
| 20261228-210332-9763 | 数学节点后按 BS 误删节点内 `(uprt "bath")` 的 `t` | 删除目标由邻居格推断 |
| 20261228-210540-9441 | block [119,0] 输入 `-` 被插到 `+` 后面 | `adjacency-target` 选了错误兄弟 |
| 20261228-210623-6556 | M-f 把前面的 `+` 当成分式分子 | 取前一个**原子**而不排除二元算符 |
| 20261228-205931-5827 | BS 删掉 `(accent :hat #\H)` 的 H 后 hat 残留 | 删空后只删内容不拆结构壳 |
| 20261228-210104-1354 | 数学模式按 DEL 无绑定 | 前删只在部分模式/键位表上注册 |

### 1.3 组 C：逐符号打补丁的排版/间距规则

| ticket | 现象 | 落点 |
| :--- | :--- | :--- |
| 20261228-205724-0771 | 渲染在 `=` 与 `t` 之间多一个空格 | 算符类间距按特判表而非原子类 |

### 1.4 组 D：相邻但独立（不在本案切口内）

| ticket | 现象 | 归属 |
| :--- | :--- | :--- |
| 20261228-210042-5034 | C-S-BS 删整行后光标落上一行，但下次删的是下一行 | document 层行删除，math 无关 |
| 20261228-113543-6170 | 粗体数学字母（𝐚 U+1D41A）画成 cmbx，应按 `\bm` 画 cmmib | 字体/Unicode 映射（MF 口径） |

## 2. 根因与证据

### 2.1 光标是 5 份状态（组 A）

- `formula-caret-local-box`（[formula.lisp:1934](../../code/math/formula.lisp)）签名为
  `(formula path offset &optional stream at-start-p gap-side)`：除了 `path+offset`，还有
  `at-start-p` 与 `gap-side` 两个旁路，读 `(formula-edit-state-gap state)` 另有一处。
- edit-state 上另有 `typing` / `typing-path` / `pending-text`
  （[input-engine.lisp:485-513](../../code/math/input-engine.lisp) 在每次键入后手工清空三者）。
- [formula.lisp:1150 附近](../../code/math/formula.lisp) 的注释自认 state 可以"活过"光标在
  公式里的停留（点文本、换命令、切 buffer 都不动 math state），于是"光标还在不在公式里"
  要在消费端各自再判一次——C-e 不重绘、undo 归位错，都是这条的后果。
- 双光标：document 层仍会在 inline-object 的右缘画自己的 caret/块，公式同时画结构 caret；
  公式侧的几何又只看**当前被聚焦格**的 source box，所以 `=` 右侧用等号盒、左侧用前一个
  格的盒 → 高度随位置跳。
- 现有修法是在这里加特判：`+formula-caret-min-ascent+`/`+formula-caret-min-depth+`（空槽）
  与 `formula-operator-symbol-cell-p` 的 em 撑高（`=`/`+`/关系符）。两个补丁都在同一个
  函数的后段，且都以"当前 value 是哪种节点"分支。

### 2.2 编辑地址不是叶内偏移（组 B）

- `formula-editor-insert-literal-character` 的结构是
  selection → `formula-empty-value-p` → 否则 `formula-editor-adjacency-target` +
  `formula-editor-append-value`，然后把焦点设到 `(append base-path (list new-index)) 1`。
  键入不是"在 offset 处切分叶"，而是"挑一个邻格、追加、重新定焦"。
- 于是：在 `(uprt "bath")` 的格内 offset 上敲字符得到整叶替换（覆盖下一字符）；
  在格边界敲 `-` 由 `adjacency-target` 决定落在哪个兄弟后面；节点后的 BS 由
  `formula-editor-backspace-body` 按路径回退，会落进节点内部删掉别的叶的尾字符。
- `formula-editor-postfix` / `formula-editor-insert-template` 把"前一个原子"作为分子，
  未排除二元/关系算符（`+`），M-f 就把它吞进 frac。
- DEL：`formula-editor-forward-delete` 存在（[typed-input.lisp:443](../../code/math/typed-input.lisp)），
  但数学自己的模式键位表没有绑定 `delete` 键。
- ME2 已经建立了 cell/包装叶/gap 的角色表，但删空一格之后的**结构壳**（`accent` 包着空核）
  没有"壳随内容一起塌"的规则。

### 2.3 间距与几何按特判而非不变量（组 C）

- `=` 与 `t` 之间多空格属于同一模式：原子间距应当在排版层由原子类统一决定，
  现在算符间距另有分支（[formula.lisp](../../code/math/formula.lisp) 的 `formula-operator-*` 族）。

## 3. 方案（等作者确认后开工）

一条主线、三个切片，都在 `eikonal.math` 内部；不碰 document 协议。

- **ME3.1 光标收成一个值**：把 `path+offset+旁路标志` 收成单个 `formula-caret` 值
  （叶 path + offset + 可选 gap 边，存一处）；`at-start-p`/`gap-side` 由 offset 与路径
  派生而不是独立入参；state 存活判定统一由"文档光标是否仍落在本公式"一处给出，并显式
  通知失效（修 C-e 不重绘、undo 归位）。undo 恢复光标用同一套值。
- **ME3.2 光标几何只由公式给**：一个位置一个行高盒（按当前 script level 的 em 推
  上/下沿），取消 `=` 特判与两处最小高度常量；document 侧不要再画第二种 caret
  （`inline-object-caret-p` 对 math 一律 NIL，由公式自己画）。修高度跳与双光标。
- **ME3.3 编辑地址是叶内 offset**：键入/删除先按 offset 切分叶（前缀叶 + 新内容 +
  后缀叶），结构命令（模板、frac、BS 删空后半塌、accent 壳随空核塌）保留邻居启发式
  但只对**结构**生效，且拒绝把二元/关系算符当"前一个原子"；补齐 DEL 绑定与
  `expr` 键位表对齐。

## 4. 不做

- 不改 `.eikon` 页面格式与 inline-object slice 协议。
- 不改 TeX 排版算法；粗体数学字母字体映射另按 MF 立案。
- 不重排整个数学键盘操作表，只补 DEL 与偏移切分所需的入口。
- 不把 undo 历史搬进 math：仍用 document object-edit epoch。

## 5. 记账

### 5.1 已落地（本轮）

- ME3.3 结构修复：
  - 新增 `formula-forward-delete` 用户命令并在 `+formula-key-bindings+` 绑定 `(:delete)`，
    修 DEL 未绑定；
  - `formula-editor-collapse-empty-slot` 增加 ACCENT/WIDE 壳在内容为空时的塌缩；BS
    删掉 accent 核的同一键也会调用它，不再留下裸 hat；
  - `formula-editor-wrap-at` 对 `:frac` 遇到二元/关系算符时改走
    `formula-editor-insert-adjacent-fraction`：不把 `+` 当分子，序列中把空分式插到
    算符后面并保留算符，非序列位置改作相邻因子；
  - C-e/C-a 由公式吃掉后补 `document-surface-repaint-inline-object` 与
    `document-surface-ensure-caret-visible`，修光标已到行末但画面/滚动未跟。
- 新增 `dev/probes/check-me3-math-input.lisp`：叶内 offset 键入、accent 壳塌缩、M-f
  不吞算符、DEL 键表绑定四项检查，4/4 通过。
- 回归：`check-formula-cell-delete` 12/0、`make test` 388/0。`check-formula-typing-engine`
  与 `check-formula-input` 仍保留任务页早先记录的名字期望类旧失败，未把它们当门禁。

### 5.2 尚未完成

- ME3.1：光标仍是 path/offset 加多个旁路标志；右键在嵌套结构边界的双停、undo 后
  光标归位、C-e 失效通知等还待统一成单个 `formula-caret` 值。
- ME3.2：`=` 算符特判、两处最小高度常量和 document 侧第二种 caret 仍在；高度跳与
  双光标待统一行高盒处理。
- ME3.3 剩余：offset 0 处键入会覆盖整叶（尝试放开 offset 0 后导致
  typing-engine/token-escape 的相邻因子与 TEXT 输入回归，已回退）；节点后 BS 误删
  前一节点内部字符、block [119,0] 的 `-` 插入错位、`expr` 键位表对齐仍待修。
