# D · 编辑器正确性债（P1）

> 状态：**design**（2026-12-03；未开工）。
> 来源：[../roadmap.md](../roadmap.md)「收敛路线图：一步到位（2026-12）」§D。
> 本文是该线的现状、任务与出口；路线图只保留验收场景、原则、波次与依赖。
> 队列与窗口规则见 [README.md](README.md)；验证口径见 [../no-gates.md](../no-gates.md)
> （不设门禁，检查是探针，不是关卡）。
> 拥有文件：尚未拆窗口，开工时补。

## 1. 现状与证据

跨 session 撤销合并不查 owner；CJK/宽词拆盒丢 `:path`；
嵌套路径 edit/fragment/annotation/layout 四处只做一半；布局有 `place-windows`
旁路与双重 `redisplay`；`chat-layout-intent` 被十余处绕过；文本区没有 I-beam；
排版「增量」仍遍历所有段落。

## 2. 目标

分窗、块文档、布局、焦点不再「按下葫芦浮起瓢」。

## 3. 任务

- [ ] D1 跨 session undo owner：合并事务时检查 owner；分窗 A/B 打字 `C-_` 归属正确；
      补分窗测试。
- [ ] D2 CJK/宽词拆盒复制 `:path`；补块文档 caret/命中测试。
- [ ] D3 嵌套路径端到端：补齐 edit/fragment/annotation/layout，或明确只支持根路径
      并删掉半实现；不要留「文档说支持、实际 boundary error」。
- [ ] D4 布局单一入口：`relayout-frame` 唯一；删 `place-windows` 旁路与双重
      `redisplay`。
- [ ] D5 焦点/可见性状态机：`chat-layout-intent` 唯一写入口；清掉十余处绕过；
      Esc/帮助/临时窗口同一套。
- [ ] D6 I-beam 光标：文本区 `:i-beam`。
- [ ] D7 错误策略：模型层错误继承 `eikonal.error`；命令边界统一；GUI 的
      `with-noted-errors` 只减不增。
- [ ] D8 真增量排版：`from-node` 不能 `ignore`；段落 key 用相对 base；块内段落缓存；
      `%trimmed-slack` 的 O(n²) 改掉；补 200k 行键盘延迟基准。
- [ ] D9 autosave 启动：不要首帧逐份读 24MB；懒加载/索引。
- [ ] D10 数学输入保真（`eikonal.math`；2026-12-03 审查，丢字符，建议提前到
      Wave 1）：输入层只排版用户**实际写出**的符号，不把「公式是否可解析」当
      门槛。审查发现三类丢字符：
      (a) 原子格上的 `√`/`∛`/`∜`/大运算符会替换当前原子，`a√x`/`a∑x`/`2√x`/
          `x^2√y` 丢左操作数（[input-engine.lisp](../../../eikonal.math/input-engine.lisp)
          的 `:1564`/`:1586`；`formula-editor-start-factor-template` 又把
          variable/number 当可替换格）；
      (b) `, ; : ?` 进 pending 后，下一键清空 pending 并替换原子
          （[input-engine.lisp](../../../eikonal.math/input-engine.lisp) 的
          `:1401`/`:1307`/`:1624`），`a,b`→`b`、`1,000`→`0`、`f(a,b)` 丢参数；
      (c) `/`/`\` 的 TEXT 叶吞后续字符（`a/(b+c)`→`(LIST A (TEXT "/(b+c)"))`，
          后续数学变成直立文本）。
      口径：标点按字面 `math-symbol` 原子插入（`*ascii-math*` 已有 noad，
      `check-math-punctuation` 证明 `#\,` 可排版），**不**解析逗号是参数分隔或
      千位分隔；结构符号遇到非空原子一律追加成相邻因子，只有空槽才原地装模板；
      `/`/`\` 的字面 run 只含字面字符，不吞后续运算符/定界符（`/` 走单字符原子；
      `\` 保留字面 TEXT 但按边界收尾）；`\alpha` 按 README「`\` 是普通字面字符」
      保留引擎的字面行为，删分类器的 `\alpha` 符号分支与对应断言，不留不可达路径。
- [ ] D10.1 结构符号追加：修 `start-factor-template` 与 `√`/大运算符分支；
      补 `a√x`、`a∑x`、`2√x`、`x^2√y` 的中间态测试。
- [ ] D10.2 标点内容化：补 `a,b`、`f(a,b)`、`1,000`、`a,` + 空格/离开；
      数字原子仍按现有数值规则排版（`2e2`→200.0，不在 D10 改数字语义），
      但不得丢掉已写的数字、逗号和后续标识符。
- [ ] D10.3 `/`/`\` 收口：`a/(b+c)` 的 `b+c` 仍是可编辑数学，`\alpha+1` 的
      `+1` 不进入 TEXT 叶；同步 README `:292` 与测试。
- [ ] D10.4 `\alpha` 单一路径：按 README「`\` 是普通字面字符」，引擎继续走
      字面 TEXT；删 [typed-run.lisp](../../../eikonal.math/typed-run.lisp) 的反斜杠
      符号分支（含前导 `\` 的标识符路径）与 `check-token-classifier` 的
      `\alpha`→ALPHA 断言，分类器对 `\alpha` 返回 pending；README/测试只留字面
      TEXT 的预期。
- [ ] D10.5 回归与文档：headless 键入表 + 窗口各敲一遍；断言保留已写字符、
      不出现未键入的 `*`、标点不改变字体/可编辑性；更新
      [check-formula-input.lisp](../../../eikonal.math/tests/check-formula-input.lisp)
      的 `:153`/`:458`/`:1156` 旧预期与 README `:230`。

## 4. 完成判据

分窗撤销不串；CJK 块文档 caret 正常；布局改动只需改一个入口；
200k 行键入 p95 不退化；数学输入不丢已写字符（`a,b`、`a√x`、`a/(b+c)`、
`\alpha+1` 各自保留键入内容，且不出现未键入的乘号）。
